"""Unit tests for shell scripts and hooks in this dotfiles repo."""

from __future__ import annotations

import json
import os
import socket
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
STATUSLINE_SCRIPT = REPO_ROOT / "config/claude/statusline.sh"
HERDR_HOOK_SCRIPT = REPO_ROOT / "config/claude/hooks/herdr-agent-state.sh"
KWIN_OVERVIEW_SCRIPT = REPO_ROOT / "config/kde/kwin-overview-gesture.sh"
TOUCHPAD_SPEED_SCRIPT = REPO_ROOT / "config/kde/apply-touchpad-speed.py"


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


class TestKwinOverviewGesture(unittest.TestCase):
    def _run_with_stub_gdbus(
        self, args: list[str], active_effects_output: str
    ) -> tuple[subprocess.CompletedProcess[str], list[str]]:
        with tempfile.TemporaryDirectory(prefix="kwin-gesture-") as tmp:
            tmp_path = Path(tmp)
            log_path = tmp_path / "calls.log"
            stub_path = tmp_path / "gdbus"
            stub_path.write_text(
                "#!/bin/sh\n"
                f'printf "%s\\n" "$*" >> "{log_path}"\n'
                'case "$*" in\n'
                "  *activeEffects*)\n"
                f'    printf "%s\\n" "{active_effects_output}"\n'
                "    ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            stub_path.chmod(0o755)
            env = {**os.environ, "GDBUS_BIN": str(stub_path)}
            res = run_script(["sh", str(KWIN_OVERVIEW_SCRIPT), *args], env=env)
            calls = (
                log_path.read_text(encoding="utf-8").splitlines()
                if log_path.exists()
                else []
            )
            return res, calls

    def test_open_invokes_overview_when_inactive(self) -> None:
        res, calls = self._run_with_stub_gdbus(["open"], "(<@as []>,)")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(len(calls), 2)
        self.assertIn("invokeShortcut Overview", calls[1])

    def test_open_is_noop_when_already_active(self) -> None:
        res, calls = self._run_with_stub_gdbus(["open"], "(<['blur', 'overview']>,)")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(len(calls), 1)

    def test_close_invokes_overview_when_active(self) -> None:
        res, calls = self._run_with_stub_gdbus(["close"], "(<['overview']>,)")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(len(calls), 2)
        self.assertIn("invokeShortcut Overview", calls[1])

    def test_close_is_noop_when_inactive(self) -> None:
        res, calls = self._run_with_stub_gdbus(["close"], "(<['blur']>,)")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(len(calls), 1)

    def test_invalid_action_fails_closed(self) -> None:
        res, calls = self._run_with_stub_gdbus(["toggle"], "(<@as []>,)")
        self.assertEqual(res.returncode, 2)
        self.assertEqual(calls, [])

    def test_missing_action_fails_closed(self) -> None:
        res, calls = self._run_with_stub_gdbus([], "(<@as []>,)")
        self.assertEqual(res.returncode, 2)
        self.assertEqual(calls, [])


class TestApplyTouchpadSpeed(unittest.TestCase):
    def _make_fake_sysfs(self, root: Path) -> tuple[Path, Path]:
        sysfs = root / "sysfs"
        # Touchpad device (05ac:0291 bcm5974 -> decimal 1452 / 657)
        tp_id = sysfs / "event7" / "device" / "id"
        tp_id.mkdir(parents=True)
        (sysfs / "event7" / "device" / "name").write_text("bcm5974\n", encoding="utf-8")
        (tp_id / "vendor").write_text("05ac\n", encoding="utf-8")
        (tp_id / "product").write_text("0291\n", encoding="utf-8")

        # Non-touchpad keyboard device (must be ignored)
        kb_id = sysfs / "event2" / "device" / "id"
        kb_id.mkdir(parents=True)
        (sysfs / "event2" / "device" / "name").write_text(
            "AT Keyboard\n", encoding="utf-8"
        )
        (kb_id / "vendor").write_text("0001\n", encoding="utf-8")
        (kb_id / "product").write_text("0001\n", encoding="utf-8")

        stub_udevadm = root / "udevadm"
        stub_udevadm.write_text(
            "#!/bin/sh\n"
            'case "$*" in\n'
            "  *event7*)\n"
            '    printf "ID_INPUT=1\\nID_INPUT_TOUCHPAD=1\\n"\n'
            "    ;;\n"
            "  *)\n"
            '    printf "ID_INPUT=1\\nID_INPUT_KEYBOARD=1\\n"\n'
            "    ;;\n"
            "esac\n",
            encoding="utf-8",
        )
        stub_udevadm.chmod(0o755)
        return sysfs, stub_udevadm

    def test_inserts_and_updates_touchpad_pointer_acceleration_idempotently(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory(prefix="tp-speed-") as tmp:
            tmp_path = Path(tmp)
            sysfs, udevadm = self._make_fake_sysfs(tmp_path)
            kcminputrc = tmp_path / "kcminputrc"
            kcminputrc.write_text(
                "[Keyboard]\nRepeatDelay=600\n\n"
                "[Libinput][Defaults][Touchpad]\nNaturalScroll=true\n",
                encoding="utf-8",
            )

            args = [
                "python3",
                str(TOUCHPAD_SPEED_SCRIPT),
                "--config",
                str(kcminputrc),
                "--speed",
                "0.336",
                "--sysfs-input-dir",
                str(sysfs),
                "--udevadm",
                str(udevadm),
            ]
            res1 = run_script(args)
            self.assertEqual(res1.returncode, 0, res1.stderr)
            first = kcminputrc.read_text(encoding="utf-8")
            self.assertIn(
                "[Libinput][1452][657][bcm5974]\nPointerAcceleration=0.336", first
            )
            self.assertIn("[Keyboard]\nRepeatDelay=600", first)
            self.assertNotIn("AT Keyboard", first)

            # Re-running must be idempotent and preserve existing keys in the group.
            res2 = run_script(args)
            self.assertEqual(res2.returncode, 0, res2.stderr)
            self.assertEqual(kcminputrc.read_text(encoding="utf-8"), first)

            # Updating the speed replaces the existing entry in place.
            args[args.index("0.336")] = "0.5"
            res3 = run_script(args)
            self.assertEqual(res3.returncode, 0, res3.stderr)
            updated = kcminputrc.read_text(encoding="utf-8")
            self.assertIn(
                "[Libinput][1452][657][bcm5974]\nPointerAcceleration=0.500", updated
            )
            self.assertEqual(updated.count("PointerAcceleration="), 1)

    def test_out_of_range_speed_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory(prefix="tp-speed-") as tmp:
            tmp_path = Path(tmp)
            res = run_script(
                [
                    "python3",
                    str(TOUCHPAD_SPEED_SCRIPT),
                    "--config",
                    str(tmp_path / "kcminputrc"),
                    "--speed",
                    "2.5",
                ]
            )
            self.assertNotEqual(res.returncode, 0)
            self.assertFalse((tmp_path / "kcminputrc").exists())


if __name__ == "__main__":
    unittest.main()
