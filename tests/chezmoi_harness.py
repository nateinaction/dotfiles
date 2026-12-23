"""Shared offline chezmoi rendering harness for CI checks and tests."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Any

# Home-relative paths probed via `stat` in fish templates. Pre-creating these in
# the temp destination lets those conditional templates render non-empty bodies
# so syntax validators actually exercise them.
HOME_STAT_FIXTURES: tuple[tuple[str, bool], ...] = (
    (".cargo/bin", True),
    ("google-cloud-sdk/path.fish.inc", False),
    ("Library/Python/3.9/bin", True),
)

# Entries skipped when staging a hermetic copy of the source tree.
STAGING_IGNORE_NAMES: frozenset[str] = frozenset(
    {
        ".git",
        ".direnv",
        ".chezmoiexternal.toml",
        ".pre-commit-config.yaml",
        "__pycache__",
    }
)


@dataclass(frozen=True)
class Profile:
    """Target machine profile for offline chezmoi rendering."""

    name: str
    os_name: str
    work: bool
    data: dict[str, Any]


@dataclass(frozen=True)
class Finding:
    """Single structured check failure mapped back to a repo source file."""

    profile: str
    source_path: str
    check: str
    message: str


@dataclass(frozen=True)
class RenderedProfile:
    """Result of applying a chezmoi profile to a temporary destination."""

    profile: Profile
    source_dir: Path
    dest_dir: Path
    config_path: Path
    state_path: Path
    cache_dir: Path
    managed: tuple[str, ...]
    source_map: dict[str, str]


# Target machine matrix: linux non-work, darwin non-work, darwin work.
# Darwin work runs both minimal (optional fields empty) and full (all populated)
# so template branches and JSON comma handling are checked for both shapes.
PROFILES: tuple[Profile, ...] = (
    Profile(name="linux-non-work", os_name="linux", work=False, data={}),
    Profile(name="darwin-non-work", os_name="darwin", work=False, data={}),
    Profile(name="darwin-work-minimal", os_name="darwin", work=True, data={}),
    Profile(
        name="darwin-work-full",
        os_name="darwin",
        work=True,
        data={
            "work_gcp_project": "example-gcp-project",
            "work_goprivate": "github.com/example-org/*",
            "work_atlassian_site": "https://example.atlassian.net",
            "work_jira_project": "EX",
            "work_claude_marketplace_name": "acme",
            "work_claude_marketplace_repo": "example-org/claude-plugins",
            "work_claude_plugins": "alpha@acme, beta@acme",
        },
    ),
)


def override_data_json(profile: Profile, dest_dir: Path) -> str:
    """Build the --override-data JSON payload for a profile."""
    payload: dict[str, Any] = {
        "chezmoi": {
            "os": profile.os_name,
            "homeDir": str(dest_dir),
        },
        "work": profile.work,
        **profile.data,
    }
    return json.dumps(payload, sort_keys=True)


def stage_source(repo_root: Path, stage_dir: Path) -> Path:
    """Copy the repo into stage_dir without git, direnv, or network externals."""

    def ignore(_dirpath: str, names: list[str]) -> set[str]:
        return {
            name
            for name in names
            if name in STAGING_IGNORE_NAMES or name.startswith("result")
        }

    shutil.copytree(repo_root, stage_dir, symlinks=True, ignore=ignore)
    # Sources copied from a read-only /nix/store path inherit 0555/0444 modes,
    # which blocks temp-dir teardown; restore owner write bits on staged copies.
    for root, dirs, files in os.walk(stage_dir):
        root_path = Path(root)
        root_path.chmod(root_path.stat().st_mode | 0o700)
        for name in dirs:
            d = root_path / name
            if not d.is_symlink():
                d.chmod(d.stat().st_mode | 0o700)
        for name in files:
            f = root_path / name
            if not f.is_symlink():
                f.chmod(f.stat().st_mode | 0o600)
    return stage_dir


def populate_stat_fixtures(dest_dir: Path) -> None:
    """Create home-scoped paths checked by `stat` in conditional templates."""
    for rel_path, is_dir in HOME_STAT_FIXTURES:
        target = dest_dir / rel_path
        if is_dir:
            target.mkdir(parents=True, exist_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text("# fixture\n", encoding="utf-8")


def chezmoi_base_cmd(
    source_dir: Path,
    dest_dir: Path,
    config_path: Path,
    state_path: Path,
    cache_dir: Path,
    override_json: str,
) -> list[str]:
    """Build the hermetic chezmoi invocation prefix."""
    return [
        "chezmoi",
        "--source",
        str(source_dir),
        "--destination",
        str(dest_dir),
        "--config",
        str(config_path),
        "--persistent-state",
        str(state_path),
        "--cache",
        str(cache_dir),
        "--override-data",
        override_json,
    ]


def run_cmd(
    args: list[str],
    *,
    stdin: str | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 30,
) -> subprocess.CompletedProcess[str]:
    """Run a command with explicit timeout and captured text output."""
    return subprocess.run(
        args,
        input=stdin,
        text=True,
        capture_output=True,
        env=env,
        timeout=timeout,
        check=False,
    )


def render_profile(
    staged_source: Path,
    profile: Profile,
    workspace: Path,
    *,
    with_stat_fixtures: bool = True,
) -> tuple[RenderedProfile | None, list[Finding]]:
    """Render a profile into workspace and map every target back to its source."""
    profile_root = workspace / profile.name
    dest_dir = profile_root / "dest"
    cache_dir = profile_root / "cache"
    config_path = profile_root / "chezmoi.toml"
    state_path = profile_root / "state.boltdb"

    dest_dir.mkdir(parents=True, exist_ok=True)
    cache_dir.mkdir(parents=True, exist_ok=True)
    config_path.write_text("", encoding="utf-8")

    if with_stat_fixtures:
        populate_stat_fixtures(dest_dir)

    override_json = override_data_json(profile, dest_dir)
    base = chezmoi_base_cmd(
        staged_source, dest_dir, config_path, state_path, cache_dir, override_json
    )

    apply_res = run_cmd([*base, "apply", "--exclude=scripts", "--force", "--no-tty"])
    if apply_res.returncode != 0:
        detail = (apply_res.stderr or apply_res.stdout).strip()
        return None, [Finding(profile.name, ".", "chezmoi-apply", detail)]

    managed_res = run_cmd([*base, "managed", "--exclude=scripts"])
    if managed_res.returncode != 0:
        detail = (managed_res.stderr or managed_res.stdout).strip()
        return None, [Finding(profile.name, ".", "chezmoi-managed", detail)]

    managed = tuple(
        line.strip() for line in managed_res.stdout.splitlines() if line.strip()
    )

    source_map = build_source_map(base, staged_source, dest_dir, managed)
    rendered = RenderedProfile(
        profile=profile,
        source_dir=staged_source,
        dest_dir=dest_dir,
        config_path=config_path,
        state_path=state_path,
        cache_dir=cache_dir,
        managed=managed,
        source_map=source_map,
    )
    return rendered, []


def build_source_map(
    base_cmd: list[str],
    staged_source: Path,
    dest_dir: Path,
    managed: tuple[str, ...],
) -> dict[str, str]:
    """Map rendered relative target paths back to repo-relative source paths."""
    file_targets = [
        rel
        for rel in managed
        if (dest_dir / rel).is_file() or (dest_dir / rel).is_symlink()
    ]
    if not file_targets:
        return {}

    target_abs = [str(dest_dir / rel) for rel in file_targets]
    res = run_cmd([*base_cmd, "source-path", *target_abs])
    if res.returncode != 0:
        return {}

    lines = [line.strip() for line in res.stdout.splitlines()]
    if len(lines) != len(file_targets):
        return {}

    mapping: dict[str, str] = {}
    for rel, src_abs in zip(file_targets, lines, strict=True):
        try:
            mapping[rel] = str(Path(src_abs).relative_to(staged_source))
        except ValueError:
            mapping[rel] = src_abs
    return mapping


def render_template_file(
    rendered: RenderedProfile,
    template_rel: str,
    *,
    init: bool = False,
) -> tuple[str | None, Finding | None]:
    """Render a single template file via `chezmoi execute-template`."""
    template_path = rendered.source_dir / template_rel
    override_json = override_data_json(rendered.profile, rendered.dest_dir)
    base = chezmoi_base_cmd(
        rendered.source_dir,
        rendered.dest_dir,
        rendered.config_path,
        rendered.state_path,
        rendered.cache_dir,
        override_json,
    )
    cmd = [*base, "execute-template"]
    if init:
        cmd.append("--init")

    content = template_path.read_text(encoding="utf-8")
    res = run_cmd(cmd, stdin=content)
    if res.returncode != 0:
        detail = (res.stderr or res.stdout).strip()
        return None, Finding(
            rendered.profile.name, template_rel, "chezmoi-template", detail
        )
    return res.stdout, None


def format_finding(finding: Finding) -> str:
    """Format a finding as a single concise, machine-actionable line."""
    return (
        f"[{finding.profile}] {finding.source_path}: {finding.check}: {finding.message}"
    )


def emit_findings(findings: list[Finding], *, suite: str, reproduce_cmd: str) -> int:
    """Print findings and optional GitHub Actions annotations; return exit code."""
    if not findings:
        print(f"OK: {suite}")
        return 0

    in_gha = os.environ.get("GITHUB_ACTIONS") == "true"
    for finding in findings:
        line = format_finding(finding)
        print(line)
        if in_gha:
            escaped = finding.message.replace("%", "%25").replace("\n", "%0A")
            print(
                f"::error file={finding.source_path},title={finding.check} ({finding.profile})::{escaped}"
            )

    print(f"\nFAILED: {suite} ({len(findings)} issue(s))")
    print(f"Reproduce locally: {reproduce_cmd}")
    return 1
