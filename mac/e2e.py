"""End-to-end test: this script plays Claude Code, and a UI test in the simulator plays the user.

    python mac/e2e.py xcodebuild test ...

It has its own key, so it does not reach an iPad that is paired with this Mac.
"""

import json
import os
import pathlib
import subprocess
import sys
import tempfile
import time

import pairing

SERVER = ["uv", "run", "--quiet", "--script", str(pathlib.Path(__file__).with_name("server.py"))]
KEY = pairing.encode(b"end-to-end test, not a real key!")
PAGE = "# Shall we continue?\n[ ] Yes, with **everything**\n[ ] No\n\nSomething else:"


class Claude:
    """A minimal MCP client. It reads raw lines, because channel events are not standard MCP."""

    def __init__(self, folder):
        self.server = subprocess.Popen(
            SERVER, cwd=folder, text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            env=os.environ | {"CLAUDE_DRAW_KEY": KEY, "CLAUDE_PROJECT_DIR": folder},
        )
        self.last_id = 0
        self.saved = []  # drawings
        self.request("initialize", {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": {"name": "e2e", "version": "1"},
        })
        self.write({"method": "notifications/initialized"})

    def write(self, message):
        self.server.stdin.write(json.dumps({"jsonrpc": "2.0"} | message) + "\n")
        self.server.stdin.flush()

    def request(self, method, params):
        self.last_id += 1
        self.write({"id": self.last_id, "method": method, "params": params})
        for line in self.server.stdout:
            answer = json.loads(line)
            if answer.get("id") == self.last_id:
                return answer["result"]
        raise SystemExit("the server stopped")

    def call(self, tool, **arguments):
        result = self.request("tools/call", {"name": tool, "arguments": arguments})
        about = result["content"][0]["text"]
        print(f"{tool}: {about}", flush=True)
        if "Saved as " in about:
            self.saved.append(pathlib.Path(about.split("Saved as ")[1].removesuffix(".")))
        return result


def main(ui_test):
    with tempfile.TemporaryDirectory(prefix="e2e-") as folder:
        claude = Claude(folder)
        claude.call("show_on_ipad", text=PAGE)
        user = subprocess.Popen(ui_test, env=os.environ | {"TEST_RUNNER_CLAUDE_DRAW_KEY": KEY})
        try:
            deadline = time.monotonic() + 60
            while claude.call("get_drawing").get("isError"):  # until the app has started
                assert time.monotonic() < deadline, "the app did not connect"
                time.sleep(1)
            answer = claude.call("wait_for_drawing", timeout_minutes=1.5)["content"]
            passed = user.wait() == 0
        finally:
            user.terminate()
            claude.server.stdin.close()
            claude.server.wait(10)
    about = answer[0]["text"]
    assert "drawn on top of a page you showed. Ticked boxes: Yes, with everything, No." in about, about
    assert answer[1]["type"] == "image"
    if "--keep" not in sys.argv:
        for path in claude.saved:
            path.unlink()
    if not passed:
        raise SystemExit("the UI test failed")
    print("End-to-end test passed.")


if __name__ == "__main__":
    main([argument for argument in sys.argv[1:] if argument != "--keep"])
