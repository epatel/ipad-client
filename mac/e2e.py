"""End-to-end test: this script plays Claude Code, and a UI test in the simulator plays the user.

    python mac/e2e.py xcodebuild test ...

It has its own key, so it does not reach an iPad that is paired with this Mac.
"""

import http.server
import json
import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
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
        for part in result["content"]:
            if "Saved as " in part.get("text", ""):
                self.saved.append(pathlib.Path(part["text"].split("Saved as ")[1].split(". ")[0]))
        return result


MARKS = [
    {"type": "ellipse", "box": [40, 110, 400, 170]},
    {"type": "arrow", "points": [[620, 300], [520, 220], [410, 150]]},
    {"type": "text", "at": [560, 310], "text": "Good choice"},
    {"type": "rectangle", "box": [180, 680, 820, 920]},
]


class WebPage(http.server.BaseHTTPRequestHandler):
    """A web server that only local visitors reach. The simulator shares the network of the Mac,
    so it listens on ::1 while the app asks for 127.0.0.1: then only the tunnel can reach it."""

    visits = 0

    def do_GET(self):
        WebPage.visits += self.path == "/"
        body = f"<body style='font: 40px sans-serif'><h1>Hello from the Mac</h1><p>Visit {self.visits}</p>".encode()
        self.send_response(200)
        self.send_header("Last-Modified", "Thu, 01 Jan 2026 00:00:00 GMT")  # invites the browser to keep a copy
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def start_web_server():
    class Server(http.server.ThreadingHTTPServer):
        address_family = socket.AF_INET6

    with socket.create_server(("127.0.0.1", 0)) as probe:  # free there too, or the app reaches another program
        port = probe.getsockname()[1]
    server = Server(("::1", port), WebPage)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return f"http://127.0.0.1:{port}/"


def read_project_card(claude, folder):
    """Without a card Claude gets the brief to write one, and with a card it gets the card."""
    card = pathlib.Path(folder).resolve() / "cards" / "ipad-client.md"
    about = claude.call("get_project_card")["content"][0]["text"]
    assert "not prepared" in about and f"writing the card {card}" in about, about
    prompt = claude.request("prompts/get", {"name": "prepare"})["messages"][0]["content"]["text"]
    assert str(card) in prompt, prompt
    card.parent.mkdir()
    card.write_text("# ipad-client\nStart it with {make start}")  # braces are not for us to fill in
    about = claude.call("get_project_card")["content"][0]["text"]
    assert about.endswith("Start it with {make start}"), about


def converse(claude, web):
    deadline = time.monotonic() + 60
    while claude.call("get_drawing").get("isError"):  # until the app has started
        assert time.monotonic() < deadline, "the app did not connect"
        time.sleep(1)
    about, picture = claude.call("wait_for_drawing", timeout_minutes=1.5)["content"]
    expected = "drawn on top of a page you showed. Ticked boxes: Yes, with everything, No."
    assert expected in about["text"] and picture["type"] == "image", about
    claude.call("report_progress", text="Checking your answer")
    claude.write({"method": "notifications/claude/channel/permission_request", "params": {
        "request_id": "abcde", "tool_name": "Bash", "description": "Delete the old build",
        "input_preview": json.dumps({"command": "rm -rf build", "description": "Delete the old build"}),
    }})
    time.sleep(8)  # the UI test looks at both
    assert "Drawn on page" in claude.call("draw_on_ipad", marks=MARKS)["content"][0]["text"]
    claude.call("open_web_page", url=web)
    about = claude.call("wait_for_drawing", timeout_minutes=1)["content"][0]["text"]
    assert f"a capture of the web page {web}" in about, about
    claude.call("open_web_page", url=web)
    converse_in_groups(claude)


def converse_in_groups(claude):
    about = claude.call("wait_for_drawing", timeout_minutes=2)["content"][0]["text"]  # the user is ready for it
    last = int(about.split(".")[0].removeprefix("Page "))  # pages of earlier tests can come before it
    first, third = last + 1, last + 3
    shown = claude.call("show_group_on_ipad", pages=[{"text": f"Screen {name}\n[ ] Good"} for name in "ABC"])
    assert "3 pages shown" in shown["content"][0]["text"], shown
    parts = claude.call("wait_for_drawing", timeout_minutes=1)["content"]
    texts = [part["text"] for part in parts if part["type"] == "text"]
    assert len(parts) == 4 and f"2 pages, sent together. Page {first}," in texts[0] and f"Page {third}," in texts[1], texts
    assert claude.call("draw_on_ipad", marks=MARKS[:1]).get("isError"), "it must say which page"
    assert f"Drawn on page {third}" in claude.call("draw_on_ipad", marks=MARKS[:1], page=third)["content"][0]["text"]


def converse_on_board(claude, folder):
    design = pathlib.Path(folder).resolve() / "designs" / "login.html"
    design.parent.mkdir()
    design.write_text("<h1>Log in here</h1>")
    claude.call("open_board", folder=str(design.parent), screen="login")
    about = claude.call("wait_for_drawing", timeout_minutes=1)["content"][0]["text"]
    assert f"which shows {design}" in about, about
    ink = [json.loads(path.read_text()) for path in (design.parent / ".history" / "login").glob("ink-*.json")]
    assert len(ink) == 1 and [stroke["scrolls"] for stroke in ink[0]] == [True, False], ink
    design.write_text("<h1>Welcome back</h1>")  # the UI test sees it without a call
    time.sleep(3)
    claude.call("show_on_ipad", text="Is this better?")


def main(ui_test):
    with tempfile.TemporaryDirectory(prefix="e2e-") as folder:
        claude = Claude(folder)
        read_project_card(claude, folder)
        claude.call("show_on_ipad", text=PAGE)
        user = subprocess.Popen(ui_test, env=os.environ | {"TEST_RUNNER_CLAUDE_DRAW_KEY": KEY})
        try:
            converse(claude, start_web_server())
            converse_on_board(claude, folder)
            passed = user.wait() == 0
        finally:
            user.terminate()
            claude.server.stdin.close()
            claude.server.wait(10)
    if "--keep" not in sys.argv:
        for path in claude.saved:
            path.unlink()
    if not passed:
        raise SystemExit("the UI test failed")
    print("End-to-end test passed.")


if __name__ == "__main__":
    main([argument for argument in sys.argv[1:] if argument != "--keep"])
