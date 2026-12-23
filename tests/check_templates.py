#!/usr/bin/env python3
"""Render every chezmoi template across the target matrix and validate outputs."""

from __future__ import annotations

import json
import shutil
import sys
import tempfile
import tomllib
from pathlib import Path

from chezmoi_harness import (
    PROFILES,
    Finding,
    RenderedProfile,
    emit_findings,
    render_profile,
    render_template_file,
    run_cmd,
    stage_source,
)


def strip_jsonc_comments(text: str) -> str:
    """Remove // and /* ... */ comments from JSONC while preserving strings."""
    out: list[str] = []
    i = 0
    n = len(text)
    in_string = False
    escaped = False

    while i < n:  # bounded: i increases by at least 1 each iteration
        ch = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if in_string:
            out.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_string = False
            i += 1
        elif ch == '"':
            in_string = True
            out.append(ch)
            i += 1
        elif ch == "/" and nxt == "/":
            i += 2
            while i < n and text[i] != "\n":  # bounded by n
                i += 1
        elif ch == "/" and nxt == "*":
            i += 2
            closed = False
            while i + 1 < n:  # bounded by n
                if text[i] == "*" and text[i + 1] == "/":
                    i += 2
                    closed = True
                    break
                if text[i] == "\n":
                    out.append("\n")
                i += 1
            if not closed:
                raise ValueError("unclosed /* block comment")
        else:
            out.append(ch)
            i += 1

    return "".join(out)


def validate_json(path: Path, profile: str, source_path: str) -> list[Finding]:
    """Validate strict JSON syntax."""
    try:
        json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as err:
        return [Finding(profile, source_path, "json", str(err))]
    return []


def validate_jsonc(path: Path, profile: str, source_path: str) -> list[Finding]:
    """Validate JSONC syntax (comments stripped, strict JSON structure)."""
    try:
        stripped = strip_jsonc_comments(path.read_text(encoding="utf-8"))
        json.loads(stripped)
    except (ValueError, json.JSONDecodeError) as err:
        return [Finding(profile, source_path, "jsonc", str(err))]
    return []


def validate_toml_text(text: str, profile: str, source_path: str) -> list[Finding]:
    """Validate TOML syntax using stdlib tomllib."""
    try:
        tomllib.loads(text)
    except tomllib.TOMLDecodeError as err:
        return [Finding(profile, source_path, "toml", str(err))]
    return []


def validate_tool(
    cmd: list[str],
    *,
    profile: str,
    source_path: str,
    check_name: str,
    stdin: str | None = None,
) -> list[Finding]:
    """Run an external syntax validator and return a Finding on non-zero exit."""
    res = run_cmd(cmd, stdin=stdin)
    if res.returncode != 0:
        detail = (res.stderr or res.stdout).strip()
        return [Finding(profile, source_path, check_name, detail)]
    return []


def validate_rendered_file(
    rendered: RenderedProfile,
    rel_path: str,
    *,
    has_zsh: bool,
) -> list[Finding]:
    """Dispatch syntax checks for a single rendered file."""
    target = rendered.dest_dir / rel_path
    if target.is_symlink() or not target.is_file():
        return []

    profile = rendered.profile.name
    source_path = rendered.source_map.get(rel_path, rel_path)
    name = target.name
    suffix = target.suffix

    if suffix == ".fish":
        return validate_tool(
            ["fish", "--no-execute", str(target)],
            profile=profile,
            source_path=source_path,
            check_name="fish-syntax",
        )
    if suffix == ".json":
        return validate_json(target, profile, source_path)
    if suffix == ".jsonc":
        return validate_jsonc(target, profile, source_path)
    if suffix == ".toml":
        return validate_toml_text(
            target.read_text(encoding="utf-8"), profile, source_path
        )
    if name == ".bashrc":
        return validate_tool(
            ["bash", "-n", str(target)],
            profile=profile,
            source_path=source_path,
            check_name="bash-syntax",
        )
    if name == ".zshrc" and has_zsh:
        return validate_tool(
            ["zsh", "-n", str(target)],
            profile=profile,
            source_path=source_path,
            check_name="zsh-syntax",
        )
    return []


def validate_script_templates(
    rendered: RenderedProfile,
    script_templates: list[str],
    *,
    has_shellcheck: bool,
) -> list[Finding]:
    """Render run_*.sh.tmpl scripts and validate with bash -n and shellcheck."""
    findings: list[Finding] = []
    profile = rendered.profile.name
    for rel in script_templates:
        text, err = render_template_file(rendered, rel)
        if err is not None:
            findings.append(err)
            continue
        assert text is not None
        findings.extend(
            validate_tool(
                ["bash", "-n"],
                profile=profile,
                source_path=rel,
                check_name="bash-syntax",
                stdin=text,
            )
        )
        if has_shellcheck:
            findings.extend(
                validate_tool(
                    ["shellcheck", "--shell=bash", "-"],
                    profile=profile,
                    source_path=rel,
                    check_name="shellcheck",
                    stdin=text,
                )
            )
    return findings


def validate_init_template(rendered: RenderedProfile) -> list[Finding]:
    """Render .chezmoi.toml.tmpl with --init and validate the resulting TOML."""
    text, err = render_template_file(rendered, ".chezmoi.toml.tmpl", init=True)
    if err is not None:
        return [err]
    assert text is not None
    return validate_toml_text(text, rendered.profile.name, ".chezmoi.toml.tmpl")


def check_all(repo_root: Path) -> list[Finding]:
    """Render and validate all profiles in the target matrix."""
    has_zsh = shutil.which("zsh") is not None
    has_shellcheck = shutil.which("shellcheck") is not None
    script_templates = sorted(
        p.name for p in repo_root.glob("run_*.sh.tmpl") if p.is_file()
    )

    findings: list[Finding] = []
    with tempfile.TemporaryDirectory(prefix="chezmoi-templates-") as tmp:
        workspace = Path(tmp)
        staged = stage_source(repo_root, workspace / "src")

        for profile in PROFILES:
            rendered, render_errors = render_profile(staged, profile, workspace)
            if render_errors or rendered is None:
                findings.extend(render_errors)
                continue

            for rel in rendered.managed:
                findings.extend(validate_rendered_file(rendered, rel, has_zsh=has_zsh))

            findings.extend(
                validate_script_templates(
                    rendered, script_templates, has_shellcheck=has_shellcheck
                )
            )
            findings.extend(validate_init_template(rendered))

    return findings


def main() -> int:
    repo_root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path.cwd()
    findings = check_all(repo_root)
    return emit_findings(
        findings,
        suite="templates (linux-non-work, darwin-non-work, darwin-work)",
        reproduce_cmd="nix build --print-build-logs .#checks.$(nix eval --impure --raw --expr builtins.currentSystem).templates",
    )


if __name__ == "__main__":
    sys.exit(main())
