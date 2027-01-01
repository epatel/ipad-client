"""Serves a board to browsers on this computer, and to the iPad through its tunnel."""

import http.server
import json
import mimetypes
import pathlib
import sys
import threading
import urllib.parse

from . import pages, screens, watch

HEARTBEAT = 10  # seconds. Writing is the only way to notice that a browser left
LOCAL = {"localhost", "127.0.0.1"}


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        if not isinstance(sys.exception(), ConnectionError):  # that is a browser that left
            super().handle_error(request, client_address)


class Board:
    """Serves one folder until it is closed."""

    def __init__(self, folder):
        self.folder = pathlib.Path(folder).expanduser().resolve()
        self.folder.mkdir(parents=True, exist_ok=True)
        self.watcher = watch.Watcher(self.folder)
        self._server = Server(("127.0.0.1", 0), Handler)
        self._server.board = self
        threading.Thread(target=self._server.serve_forever, daemon=True).start()

    @property
    def port(self):
        return self._server.server_port

    @property
    def url(self):
        return f"http://localhost:{self.port}/"

    @property
    def addresses(self):
        return [screen.address.strip("/") for screen in self.watcher.screens]

    def page(self, address):
        """The view behind an address of this board."""
        return pages.Page(self.watcher, pages.View.at(address))

    def files_at(self, address):
        """The files that the user sees at an address, or none if it is not on this board."""
        if urllib.parse.urlsplit(address).netloc != urllib.parse.urlsplit(self.url).netloc:
            return []
        page = self.page(address)
        return [
            self.watcher.history.path(screen, page.version) or self.folder / screen.file for screen in page.shown
        ]

    def find(self, file):
        """A file of the folder that may be served, or None."""
        path = (self.folder / file).resolve()
        if not path.is_relative_to(self.folder) or not path.is_file():
            return None
        return None if any(map(screens.is_hidden, path.relative_to(self.folder).parts)) else path

    def close(self):
        self.watcher.stop()
        self._server.shutdown()
        self._server.server_close()


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass  # stdout belongs to MCP

    def do_GET(self):
        # Another name means a web page elsewhere that made its own name point to this computer.
        if self.headers.get("Host", "").rpartition(":")[0] not in LOCAL:
            return self._answer(403, b"Use localhost.")
        path = urllib.parse.unquote(urllib.parse.urlsplit(self.path).path)
        if path == "/_board/changes":
            return self._stream_changes()
        if path.startswith("/_board/"):
            return self._send_file(pages.STATIC / pathlib.PurePosixPath(path).name)
        if path.startswith("/_files/"):
            return self._send_design(path.removeprefix("/_files/"))
        page = self.server.board.page(self.path)
        self._answer(404 if page.is_missing else 200, page.render().encode())

    def _send_design(self, file):
        path = self.server.board.find(file)
        if not path or path.suffix not in screens.KINDS:
            return self._send_file(path)
        page = self.server.board.page(self.path)
        for screen in page.all:
            if screen.file == file:
                path = page.watcher.history.path(screen, page.version) or path
        self._answer(200, pages.screen_page(file, path.read_text(errors="replace"), page.theme).encode())

    def _send_file(self, path):
        if not path or not path.is_file():
            return self._answer(404, b"Not found.", "text/plain")
        self._answer(200, path.read_bytes(), mimetypes.guess_type(path.name)[0] or "application/octet-stream")

    def _answer(self, status, body, kind="text/html; charset=utf-8"):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _stream_changes(self):
        query = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(self.path).query))
        since = self.headers.get("Last-Event-ID") or query.get("since", "")
        since = int(since) if since.isdecimal() else 0
        self.close_connection = True
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        watcher = self.server.board.watcher
        try:
            while not watcher.is_stopped:
                news = watcher.wait(since, HEARTBEAT)
                if news is None:
                    self.wfile.write(b":\n\n")
                    continue
                since, changed = news
                self.wfile.write(f"id: {since}\ndata: {json.dumps(changed)}\n\n".encode())
        except OSError:
            pass  # the browser left
