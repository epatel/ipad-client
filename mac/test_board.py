"""Tests of the board as a browser sees it. Run with `make test_mac`."""

import http.client
import json
import pathlib
import tempfile
import unittest
import unittest.mock

from board import Board, ink, screens, watch


class BoardTest(unittest.TestCase):
    def setUp(self):
        place = tempfile.TemporaryDirectory()
        self.addCleanup(place.cleanup)
        self.folder = pathlib.Path(place.name).resolve() / "designs"
        self.write("login.html", "<h1>Log in</h1>")
        self.write("checkout/A.html", '<meta name="frame" content="browser"><title>Long &amp; wide</title>')
        self.write("checkout/B.html", "<h1>B</h1>")
        self.write("overview.mmd", "flowchart TB\n a --> b")
        self.write("_parts/row.html", "part")
        settled = unittest.mock.patch.object(watch, "SETTLED", 0)
        settled.start()
        self.addCleanup(settled.stop)
        self.board = Board(self.folder)
        self.addCleanup(self.board.close)

    def write(self, file, text):
        path = self.folder / file
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def get(self, path, host="localhost"):
        connection = http.client.HTTPConnection("127.0.0.1", self.board.port, timeout=5)
        self.addCleanup(connection.close)
        connection.request("GET", path, headers={"Host": f"{host}:{self.board.port}"})
        return connection.getresponse()

    def post_ink(self, file, message, origin=None):
        connection = http.client.HTTPConnection("localhost", self.board.port, timeout=5)
        self.addCleanup(connection.close)
        origin = origin or self.board.url.rstrip("/")
        connection.request("POST", f"/_board/ink/{file}", json.dumps(message), {"Origin": origin})
        return connection.getresponse().status

    def text(self, path):
        return self.get(path).read().decode()

    def unwatched(self):
        """A screen in a folder without a board, which would save versions at the same time."""
        folder = self.folder.parent / "unwatched"
        folder.mkdir()
        return screens.Screen("many", "", "many.html"), screens.History(folder)

    def wait_for_versions(self, file, count):
        """Each new version is told as a change, so wait for those."""
        history = self.board.watcher.history
        screen = next(screen for screen in self.board.watcher.screens if screen.file == file)
        for _ in range(20):
            seen = len(self.board.watcher.changes)
            if len(history.numbers(screen)) >= count:
                return screen
            self.board.watcher.wait(seen, 1)
        self.fail(f"{file} has versions {history.numbers(screen)}")

    def test_finds_screens_variants_and_diagrams(self):
        self.assertEqual(self.board.addresses, ["checkout/A", "checkout/B", "login", "overview"])
        everything = self.text("/")
        self.assertEqual(everything.count("<iframe"), 4)
        self.assertIn("Long &amp; wide", everything)
        self.assertIn('class="browser"', everything)
        self.assertEqual(self.text("/checkout").count("<iframe"), 2)
        self.assertEqual(self.text("/checkout/B").count("<iframe"), 1)
        self.assertEqual(self.get("/nothing").status, 404)

    def test_screen_gets_theme_and_diagram_is_escaped(self):
        self.assertIn('data-theme="dark"', self.text("/_files/login.html?theme=dark"))
        self.assertIn("a --&gt; b", self.text("/_files/overview.mmd"))

    def test_serves_only_the_folder_and_only_to_this_computer(self):
        (self.folder.parent / "secret.txt").write_text("secret")
        (self.folder / "link.txt").symlink_to(self.folder.parent / "secret.txt")
        self.write(".env", "secret")
        for path in ("/_files/../secret.txt", "/_files/%2e%2e/secret.txt", "/_files/link.txt", "/_files/.env"):
            self.assertEqual(self.get(path).status, 404, path)
        self.assertEqual(self.get("/", host="example.com").status, 403)

    def test_browser_hears_of_a_change(self):
        stream = self.get(f"/_board/changes?since={len(self.board.watcher.changes)}")
        self.write("login.html", "<h1>Welcome back</h1>")
        changed = []
        while "login.html" not in changed:
            line = stream.readline().decode()
            if line.startswith("data: "):
                changed = json.loads(line.removeprefix("data: "))
        self.assertIn("Welcome back", self.text("/_files/login.html"))

    def test_earlier_version_can_be_seen_again(self):
        self.wait_for_versions("login.html", 1)
        self.write("login.html", "<h1>Welcome back</h1>")
        self.wait_for_versions("login.html", 2)
        self.assertIn("Log in", self.text("/_files/login.html?version=1"))
        self.assertIn("Welcome back", self.text("/_files/login.html"))
        self.assertIn("version 2", self.text("/login"))
        self.assertEqual(
            self.board.files_at(self.board.url + "login?version=1"),
            [self.folder / ".history/login/001.html"],
        )

    def test_old_versions_make_place_for_new_ones(self):
        screen, history = self.unwatched()
        with unittest.mock.patch.object(screens, "MAX_VERSIONS", 3):
            for number in range(5):
                (history.folder / screen.file).write_text(str(number))
                history.save(screen)
        self.assertEqual(history.numbers(screen), [3, 4, 5])

    def test_ink_stays_with_the_version_it_was_drawn_on(self):
        self.wait_for_versions("login.html", 1)
        strokes = [{"scrolls": True, "width": 3, "points": [[1, 2], [3, 4]]}]
        content = json.loads(self.text("/_board/ink/login.html"))["content"]
        self.assertEqual(self.post_ink("login.html", {"content": content, "strokes": strokes}), 200)
        self.assertEqual(json.loads(self.text("/_board/ink/login.html"))["strokes"], strokes)
        self.write("login.html", "<h1>Welcome back</h1>")
        self.wait_for_versions("login.html", 2)
        self.assertEqual(json.loads(self.text("/_board/ink/login.html"))["strokes"], [])
        self.assertEqual(json.loads(self.text("/_board/ink/login.html?version=1"))["strokes"], strokes)

    def test_refuses_ink_from_elsewhere(self):
        good = {"content": "a" * 16, "strokes": [{}]}
        self.assertEqual(self.post_ink("login.html", good, origin="https://example.com"), 403)
        self.assertEqual(self.post_ink("nothing.html", good), 404)
        self.assertEqual(self.post_ink("login.html", good | {"content": "../../../secret1"}), 400)
        self.assertEqual(self.post_ink("login.html", []), 400)

    def test_ink_goes_with_the_version_it_belongs_to(self):
        screen, history = self.unwatched()
        place = history.make_place(screen)
        with unittest.mock.patch.object(screens, "MAX_VERSIONS", 2):
            for number in range(4):
                (history.folder / screen.file).write_text(str(number))
                ink.save(place, ink.name_content(str(number).encode()), [{}])
                history.save(screen)
        self.assertEqual([bool(ink.load(place, ink.name_content(str(n).encode()))) for n in range(4)], [0, 0, 1, 1])

    def test_address_leads_to_the_files(self):
        self.assertEqual(
            self.board.files_at(self.board.url + "checkout?theme=dark"),
            [self.folder / "checkout/A.html", self.folder / "checkout/B.html"],
        )
        self.assertEqual(self.board.files_at("http://localhost:1/login"), [])

    def test_refuses_a_folder_with_too_many_files(self):
        with unittest.mock.patch.object(screens, "MAX_FILES", 2), self.assertRaises(ValueError):
            screens.list_files(self.folder)
