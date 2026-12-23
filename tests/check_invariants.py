#!/usr/bin/env python3
"""Verify repo-level chezmoi invariants across the target machine matrix."""

from __future__ import annotations

import re
import sys
import tempfile
from pathlib import Path

from chezmoi_harness import (
    PROFILES,
    Finding,
    RenderedProfile,
    emit_findings,
    render_profile,
    stage_source,
)

PROMPT_WORK_KEY_RE = re.compile(r'prompt(?:String|Bool)Once\s+\.\s+"(work_[a-z0-9_]+)"')
GET_WORK_KEY_RE = re.compile(r'\bget\s+\.\s+"(work_[a-z0-9_]+)"')
INCLUDE_PATH_RE = re.compile(r'\binclude\s+"([^"]+)"')
FLATPAK_ID_RE = re.compile(r"^[A-Za-z0-9_-]+(?:\.[A-Za-z0-9_-]+){2,}$")


def check_no_non_dotfile_root_leaks(rendered: RenderedProfile) -> list[Finding]:
    """Ensure no repo-tooling file without a leading dot is deployed into ~/."""
    findings: list[Finding] = []
    seen_roots: set[str] = set()
    for rel in rendered.managed:
        top = rel.split("/", 1)[0]
        if top.startswith(".") or top in seen_roots:
            continue
        seen_roots.add(top)
        findings.append(
            Finding(
                rendered.profile.name,
                ".chezmoiignore",
                "chezmoiignore-leak",
                f"top-level entry '{top}' would be deployed to ~/{top}; add it to .chezmoiignore",
            )
        )
    return findings


def check_profile_expectations(rendered: RenderedProfile) -> list[Finding]:
    """Verify OS- and work-scoped files match the target profile."""
    findings: list[Finding] = []
    profile = rendered.profile
    managed_set = set(rendered.managed)

    work_only = (
        ".config/user-packages/work.nix",
        ".claude/skills/atlassian",
        ".agents/skills/atlassian",
    )
    for target in work_only:
        present = target in managed_set
        if profile.work and not present:
            findings.append(
                Finding(
                    profile.name,
                    ".chezmoiignore",
                    "work-inclusion",
                    f"expected work target '{target}' to be managed on work profile",
                )
            )
        if not profile.work and present:
            findings.append(
                Finding(
                    profile.name,
                    ".chezmoiignore",
                    "work-exclusion",
                    f"work-only target '{target}' leaked into non-work profile",
                )
            )

    darwin_only = ".local/share/nix-first-bin/git"
    has_darwin_shim = darwin_only in managed_set
    if profile.os_name == "darwin" and not has_darwin_shim:
        findings.append(
            Finding(
                profile.name,
                ".chezmoiignore",
                "darwin-inclusion",
                f"expected '{darwin_only}' on darwin profile",
            )
        )
    if profile.os_name != "darwin" and has_darwin_shim:
        findings.append(
            Finding(
                profile.name,
                ".chezmoiignore",
                "darwin-exclusion",
                f"darwin-only target '{darwin_only}' leaked into {profile.os_name} profile",
            )
        )

    gpg_conf = rendered.dest_dir / ".gnupg/gpg-agent.conf"
    if gpg_conf.is_file():
        expected_pinentry = (
            "pinentry-mac" if profile.os_name == "darwin" else "pinentry-curses"
        )
        content = gpg_conf.read_text(encoding="utf-8")
        if expected_pinentry not in content:
            findings.append(
                Finding(
                    profile.name,
                    "private_dot_gnupg/private_gpg-agent.conf.tmpl",
                    "pinentry-mismatch",
                    f"expected '{expected_pinentry}' for os={profile.os_name}",
                )
            )

    nix_fish = rendered.dest_dir / ".config/fish/conf.d/nix.env.fish"
    nix_fish_non_empty = nix_fish.is_file() and bool(
        nix_fish.read_text(encoding="utf-8").strip()
    )
    if profile.os_name == "darwin" and not nix_fish_non_empty:
        findings.append(
            Finding(
                profile.name,
                "dot_config/private_fish/conf.d/nix.env.fish.tmpl",
                "nix-fish-empty",
                "expected non-empty nix.env.fish on darwin",
            )
        )
    if profile.os_name != "darwin" and nix_fish_non_empty:
        findings.append(
            Finding(
                profile.name,
                "dot_config/private_fish/conf.d/nix.env.fish.tmpl",
                "nix-fish-leaked",
                f"expected empty/absent nix.env.fish on {profile.os_name}",
            )
        )

    return findings


def check_symlink_targets(rendered: RenderedProfile) -> list[Finding]:
    """Verify symlinks into managed home directories resolve to real targets."""
    findings: list[Finding] = []
    dest_str = str(rendered.dest_dir)
    nix_profile_prefix = f"{dest_str}/.nix-profile/"

    for rel in rendered.managed:
        link_path = rendered.dest_dir / rel
        if not link_path.is_symlink():
            continue
        raw_target = str(link_path.readlink())
        if raw_target.startswith(nix_profile_prefix):
            continue
        resolved = Path(raw_target)
        if not resolved.is_absolute():
            resolved = (link_path.parent / resolved).resolve()
        if not resolved.exists():
            source_path = rendered.source_map.get(rel, rel)
            findings.append(
                Finding(
                    rendered.profile.name,
                    source_path,
                    "broken-symlink",
                    f"symlink target '{raw_target}' does not exist in rendered home",
                )
            )
    return findings


def check_work_key_parity(repo_root: Path) -> list[Finding]:
    """Verify .chezmoi.toml.tmpl work_* keys match template `get .` call sites."""
    config_tmpl = repo_root / ".chezmoi.toml.tmpl"
    declared = set(PROMPT_WORK_KEY_RE.findall(config_tmpl.read_text(encoding="utf-8")))

    referenced: dict[str, list[str]] = {}
    for tmpl in sorted(repo_root.rglob("*.tmpl")):
        if ".git" in tmpl.parts or ".direnv" in tmpl.parts:
            continue
        rel = str(tmpl.relative_to(repo_root))
        if rel == ".chezmoi.toml.tmpl":
            continue
        for key in GET_WORK_KEY_RE.findall(tmpl.read_text(encoding="utf-8")):
            referenced.setdefault(key, []).append(rel)

    findings: list[Finding] = []
    for key, files in sorted(referenced.items()):
        if key not in declared:
            findings.append(
                Finding(
                    "repo",
                    files[0],
                    "undeclared-work-key",
                    f"template references '{key}', which is not prompted in .chezmoi.toml.tmpl",
                )
            )

    for key in sorted(declared - set(referenced)):
        findings.append(
            Finding(
                "repo",
                ".chezmoi.toml.tmpl",
                "unused-work-key",
                f"key '{key}' is prompted in .chezmoi.toml.tmpl but never read by any template",
            )
        )

    return findings


def check_run_onchange_includes(repo_root: Path) -> list[Finding]:
    """Verify every `include` path in run_onchange_* exists and covers user-packages."""
    findings: list[Finding] = []
    user_pkg_hashed: set[str] = set()

    for script in sorted(repo_root.glob("run_onchange_*.tmpl")):
        rel = script.name
        text = script.read_text(encoding="utf-8")
        for inc_path in INCLUDE_PATH_RE.findall(text):
            if not (repo_root / inc_path).is_file():
                findings.append(
                    Finding(
                        "repo",
                        rel,
                        "missing-include",
                        f"include target '{inc_path}' does not exist",
                    )
                )
            if rel == "run_onchange_install-user-packages.sh.tmpl":
                user_pkg_hashed.add(inc_path)

    user_pkg_dir = repo_root / "dot_config/user-packages"
    for entry in sorted(user_pkg_dir.iterdir()):
        if not entry.is_file() or entry.name == "flatpaks.txt":
            continue
        expected = str(entry.relative_to(repo_root))
        if expected not in user_pkg_hashed:
            findings.append(
                Finding(
                    "repo",
                    "run_onchange_install-user-packages.sh.tmpl",
                    "unhashed-user-package-file",
                    f"'{expected}' is not hashed in run_onchange_install-user-packages.sh.tmpl",
                )
            )

    return findings


def check_flatpaks_manifest(repo_root: Path) -> list[Finding]:
    """Validate flatpaks.txt section headers and reverse-DNS Flatpak app IDs."""
    manifest = repo_root / "dot_config/user-packages/flatpaks.txt"
    rel = str(manifest.relative_to(repo_root))
    findings: list[Finding] = []
    scope: str | None = None

    for lineno, raw in enumerate(
        manifest.read_text(encoding="utf-8").splitlines(), start=1
    ):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if line in ("[user]", "[system]"):
            scope = line
            continue
        if scope is None:
            findings.append(
                Finding(
                    "repo",
                    rel,
                    "flatpaks-format",
                    f"line {lineno}: entry '{line}' appears before any [user]/[system] header",
                )
            )
            continue
        if not FLATPAK_ID_RE.match(line):
            findings.append(
                Finding(
                    "repo",
                    rel,
                    "flatpaks-format",
                    f"line {lineno}: '{line}' is not a valid reverse-DNS Flatpak app ID",
                )
            )

    return findings


def check_all(repo_root: Path) -> list[Finding]:
    """Run all repo-level invariant checks."""
    findings: list[Finding] = []
    findings.extend(check_work_key_parity(repo_root))
    findings.extend(check_run_onchange_includes(repo_root))
    findings.extend(check_flatpaks_manifest(repo_root))

    with tempfile.TemporaryDirectory(prefix="chezmoi-invariants-") as tmp:
        workspace = Path(tmp)
        staged = stage_source(repo_root, workspace / "src")

        for profile in PROFILES:
            rendered, render_errors = render_profile(
                staged, profile, workspace, with_stat_fixtures=False
            )
            if render_errors or rendered is None:
                findings.extend(render_errors)
                continue
            findings.extend(check_no_non_dotfile_root_leaks(rendered))
            findings.extend(check_profile_expectations(rendered))
            findings.extend(check_symlink_targets(rendered))

    return findings


def main() -> int:
    repo_root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path.cwd()
    findings = check_all(repo_root)
    return emit_findings(
        findings,
        suite="invariants",
        reproduce_cmd="nix build --print-build-logs .#checks.$(nix eval --impure --raw --expr builtins.currentSystem).invariants",
    )


if __name__ == "__main__":
    sys.exit(main())
