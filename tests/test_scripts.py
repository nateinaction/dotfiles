"""Unit tests for shell scripts and hooks in this dotfiles repo."""

from __future__ import annotations

import json
import os
import socket
import stat
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path

from chezmoi_harness import (
    PROFILES,
    render_profile,
    render_template_file,
    stage_source,
)

REPO_ROOT = Path(__file__).resolve().parent.parent
STATUSLINE_SCRIPT = REPO_ROOT / "dot_claude/executable_statusline.sh"
LINK_SKILLS_SCRIPT = REPO_ROOT / "run_after_link-mattpocock-skills.sh"
HERDR_HOOK_SCRIPT = REPO_ROOT / "dot_claude/hooks/executable_herdr-agent-state.sh"


def run_script(
    args: list[str],
    *,
    stdin: str = "",
    env: dict[str, str] | None = None,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        input=stdin,
        text=True,
        capture_output=True,
        env=env,
        timeout=15,
        check=False,
    )


class TestStatusline(unittest.TestCase):
    def test_full_payload_formats_model_context_and_rate_limit(self) -> None:
        payload = {
            "model": {"display_name": "Sonnet 4.6", "id": "claude-sonnet"},
            "context_window": {
                "total_input_tokens": 12450,
                "context_window_size": 200000,
                "used_percentage": 6.2,
            },
            "rate_limits": {"five_hour": {"used_percentage": 42.6}},
        }
        res = run_script(["bash", str(STATUSLINE_SCRIPT)], stdin=json.dumps(payload))
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stdout, "\033[2mSonnet 4.6  │  12.5k  │  5h: 43%\033[0m")

    def test_minimal_payload_falls_back_gracefully(self) -> None:
        payload = {
            "model": {"id": "claude-opus"},
            "context_window": {"total_input_tokens": 500, "context_window_size": 0},
        }
        res = run_script(["bash", str(STATUSLINE_SCRIPT)], stdin=json.dumps(payload))
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stdout, "\033[2mclaude-opus\033[0m")

    def test_sub_1k_tokens_omits_k_suffix(self) -> None:
        payload = {
            "model": {},
            "context_window": {"total_input_tokens": 850, "context_window_size": 1000},
        }
        res = run_script(["bash", str(STATUSLINE_SCRIPT)], stdin=json.dumps(payload))
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stdout, "\033[2munknown  │  850\033[0m")


class TestLinkMattpocockSkills(unittest.TestCase):
    def _make_vendor(self, home: Path, skills: list[str]) -> Path:
        repo = home / ".agents/vendor/mattpocock-skills"
        manifest_dir = repo / ".claude-plugin"
        manifest_dir.mkdir(parents=True)
        (manifest_dir / "plugin.json").write_text(
            json.dumps({"skills": skills}), encoding="utf-8"
        )
        return repo

    def test_links_valid_skills_and_is_idempotent(self) -> None:
        with tempfile.TemporaryDirectory(prefix="skills-test-") as tmp:
            home = Path(tmp)
            repo = self._make_vendor(home, ["./skills/tdd", "./skills/grill"])
            for name in ("tdd", "grill"):
                skill_dir = repo / "skills" / name
                skill_dir.mkdir(parents=True)
                (skill_dir / "SKILL.md").write_text("# skill\n", encoding="utf-8")

            env = {**os.environ, "HOME": str(home)}
            first = run_script(["sh", str(LINK_SKILLS_SCRIPT)], env=env)
            self.assertEqual(first.returncode, 0, first.stderr)
            second = run_script(["sh", str(LINK_SKILLS_SCRIPT)], env=env)
            self.assertEqual(second.returncode, 0, second.stderr)

            for name in ("tdd", "grill"):
                link = home / ".agents/skills" / name
                self.assertTrue(link.is_symlink())
                self.assertEqual(link.resolve(), (repo / "skills" / name).resolve())

    def test_rejects_path_traversal_outside_vendor_repo(self) -> None:
        with tempfile.TemporaryDirectory(prefix="skills-escape-") as tmp:
            home = Path(tmp)
            outside = home / "outside-skill"
            outside.mkdir()
            (outside / "SKILL.md").write_text("# evil\n", encoding="utf-8")
            self._make_vendor(home, ["../../../outside-skill"])

            env = {**os.environ, "HOME": str(home)}
            res = run_script(["sh", str(LINK_SKILLS_SCRIPT)], env=env)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("outside repo", res.stderr)

    def test_rejects_missing_skill_markdown(self) -> None:
        with tempfile.TemporaryDirectory(prefix="skills-missing-") as tmp:
            home = Path(tmp)
            repo = self._make_vendor(home, ["./skills/empty"])
            (repo / "skills/empty").mkdir(parents=True)

            env = {**os.environ, "HOME": str(home)}
            res = run_script(["sh", str(LINK_SKILLS_SCRIPT)], env=env)
            self.assertNotEqual(res.returncode, 0)
            self.assertIn("SKILL.md", res.stderr)


class TestHerdrHook(unittest.TestCase):
    def test_noop_outside_herdr_env(self) -> None:
        env = {k: v for k, v in os.environ.items() if not k.startswith("HERDR_")}
        res = run_script(["sh", str(HERDR_HOOK_SCRIPT), "session"], stdin="{}", env=env)
        self.assertEqual(res.returncode, 0, res.stderr)

    def test_reports_session_start_over_unix_socket(self) -> None:
        with tempfile.TemporaryDirectory(prefix="hs-") as tmp:
            sock_path = Path(tmp) / "h.sock"
            received: list[bytes] = []

            server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            server.bind(str(sock_path))
            server.listen(1)
            server.settimeout(5.0)

            def accept_once() -> None:
                try:
                    conn, _ = server.accept()
                    with conn:
                        received.append(conn.recv(4096))
                        conn.sendall(b'{"ok":true}\n')
                finally:
                    server.close()

            thread = threading.Thread(target=accept_once, daemon=True)
            thread.start()

            payload = {
                "hook_event_name": "SessionStart",
                "session_id": "sess-123",
                "transcript_path": "/tmp/transcript.jsonl",
                "source": "startup",
            }
            env = {
                **os.environ,
                "HERDR_ENV": "1",
                "HERDR_SOCKET_PATH": str(sock_path),
                "HERDR_PANE_ID": "pane-7",
            }
            res = run_script(
                ["sh", str(HERDR_HOOK_SCRIPT), "session"],
                stdin=json.dumps(payload),
                env=env,
            )
            thread.join(timeout=5.0)

            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(len(received), 1)
            msg = json.loads(received[0].decode("utf-8"))
            self.assertEqual(msg["method"], "pane.report_agent_session")
            self.assertEqual(msg["params"]["pane_id"], "pane-7")
            self.assertEqual(msg["params"]["agent_session_id"], "sess-123")


class TestFlatpakInstaller(unittest.TestCase):
    def test_parses_scopes_and_installs_only_missing_apps(self) -> None:
        with tempfile.TemporaryDirectory(prefix="flatpak-test-") as tmp:
            workspace = Path(tmp)
            staged = stage_source(REPO_ROOT, workspace / "src")
            rendered, errors = render_profile(
                staged, PROFILES[0], workspace, with_stat_fixtures=False
            )
            self.assertEqual(errors, [])
            assert rendered is not None

            script_text, err = render_template_file(
                rendered, "run_onchange_install-flatpaks.sh.tmpl"
            )
            self.assertIsNone(err)
            assert script_text is not None

            fake_bin = workspace / "bin"
            fake_bin.mkdir()
            log_file = workspace / "flatpak.log"
            stub = fake_bin / "flatpak"
            stub.write_text(
                "#!/usr/bin/env bash\n"
                f'echo "$*" >> "{log_file}"\n'
                'if [ "$1" = "list" ]; then\n'
                '  if [ "$3" = "--user" ]; then\n'
                '    printf "%s\\n" "com.discordapp.Discord"\n'
                "  fi\n"
                "fi\n",
                encoding="utf-8",
            )
            stub.chmod(stub.stat().st_mode | stat.S_IXUSR)

            env = {
                **os.environ,
                "HOME": str(rendered.dest_dir),
                "PATH": f"{fake_bin}:{os.environ.get('PATH', '')}",
            }
            res = run_script(["bash", "-s"], stdin=script_text, env=env)
            self.assertEqual(res.returncode, 0, res.stderr)

            calls = log_file.read_text(encoding="utf-8").splitlines()
            self.assertIn(
                "install --user --noninteractive --or-update flathub com.cassidyjames.butler",
                calls,
            )
            self.assertNotIn(
                "install --user --noninteractive --or-update flathub com.discordapp.Discord",
                calls,
            )
            self.assertIn(
                "install --system --noninteractive --or-update flathub org.mozilla.firefox",
                calls,
            )


if __name__ == "__main__":
    unittest.main()
