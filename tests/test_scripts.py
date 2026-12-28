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


if __name__ == "__main__":
    unittest.main()
