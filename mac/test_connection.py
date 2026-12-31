"""Tests with a fake app that connects as the iPad does. Run with `make test`."""

import asyncio
import base64
import logging
import os
import pathlib
import ssl
import tempfile
import unittest

import connection
import marks
import pairing

logging.disable()  # a refused connection is logged

KEY = b"k" * 32
PNG = b"\x89PNG fake"


def app_tls(key):
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    context.maximum_version = ssl.TLSVersion.TLSv1_2
    context.set_ciphers(pairing.CIPHER)
    context.set_psk_client_callback(lambda hint: ("ipad", key))
    return context


class ConnectionTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        os.environ["CLAUDE_DRAW_KEY"] = pairing.encode(KEY)
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        connection.DRAWINGS = pathlib.Path(folder.name)
        connection.CONFIRM_SECONDS = 0.3
        self.unclaimed = []

        async def on_unclaimed(drawings):
            self.unclaimed.append(drawings)

        self.ipad = connection.Ipad(on_unclaimed)
        self.port = await self.ipad.listen()
        self.addAsyncCleanup(self.ipad.close)

    async def connect(self, key=KEY, hello=None):
        reader, writer = await asyncio.open_connection("127.0.0.1", self.port, ssl=app_tls(key))
        self.addCleanup(writer.close)
        writer.write(connection.frame(hello or {"type": "hello"}))
        return reader, writer

    def send_drawing(self, writer, **extra):
        message = {"type": "drawing", "id": "d1", "page": 2, "on_reply": True,
                   "page_id": "p1", "top": 100, "height": 1400}
        message["image"] = base64.b64encode(PNG).decode()
        writer.write(connection.frame(message | extra))

    async def read(self, reader, activity=False):
        """The next message that is about activity, or the next one that is not."""
        while True:
            message = await asyncio.wait_for(connection.read_message(reader), 2)
            if (message["type"] == "activity") == activity:
                return message

    async def test_refuses_an_app_with_another_key(self):
        with self.assertRaises((ssl.SSLError, OSError)):
            await self.connect(b"x" * 32)
        self.assertFalse(self.ipad.is_connected)

    async def test_page_is_sent_until_an_app_confirms_it(self):
        self.assertFalse(await self.ipad.show("hello", None))
        reader, writer = await self.connect()
        first = await self.read(reader)
        self.assertEqual(first["text"], "hello")
        writer.close()

        reader, writer = await self.connect()
        self.assertEqual(await self.read(reader), first)
        writer.write(connection.frame({"type": "shown", "id": first["id"]}))
        showing = asyncio.create_task(self.ipad.show("next", PNG))
        page = await self.read(reader)
        self.assertEqual(base64.b64decode(page["image"]), PNG)
        writer.write(connection.frame({"type": "shown", "id": page["id"]}))
        self.assertTrue(await showing)
        self.assertFalse(self.ipad.outbox)

    async def test_waiting_claude_gets_the_drawing(self):
        reader, writer = await self.connect()
        waiting = asyncio.create_task(self.ipad.wait_for_drawing(2))
        await asyncio.sleep(0)
        self.send_drawing(writer, ticked=["Yes"])
        [drawing] = await waiting
        self.assertEqual((drawing.page, drawing.on_reply, drawing.ticked), (2, True, ["Yes"]))
        self.assertEqual(drawing.path.read_bytes(), PNG)
        self.assertEqual(await self.read(reader), {"type": "received", "id": "d1"})
        self.assertEqual(self.unclaimed, [])

    async def test_user_sees_what_claude_is_doing(self):
        async def activity(reader):
            message = await self.read(reader, activity=True)
            return [step["text"] for step in message["steps"]], message["waiting"]

        reader, writer = await self.connect()
        self.assertEqual(await activity(reader), ([], False))
        waiting = asyncio.create_task(self.ipad.wait_for_drawing(2))
        self.assertEqual(await activity(reader), ([], True))
        self.send_drawing(writer)
        await waiting
        self.assertEqual(await activity(reader), ([], False))
        self.assertEqual(await activity(reader), (["Looking at your page"], False))
        self.ipad.report("Running the tests")
        both = (["Looking at your page", "Running the tests"], False)
        self.assertEqual(await activity(reader), both)
        reader, _ = await self.connect()  # the iPad slept in between
        self.assertEqual(await activity(reader), both)
        await self.ipad.show("Done", None)
        self.assertEqual(await activity(reader), ([], False))

    async def test_permission_question_is_shown_until_claude_goes_on(self):
        reader, _ = await self.connect()
        await self.read(reader, activity=True)
        self.ipad.show_question("abcde", "Bash", "List files", "ls")
        asked = {"id": "abcde", "tool": "Bash", "about": "List files", "details": "ls"}
        self.assertEqual((await self.read(reader, activity=True))["question"], asked)
        self.ipad.report("Going on")
        self.assertNotIn("question", await self.read(reader, activity=True))

    async def test_unclaimed_drawing_is_announced_and_queued(self):
        reader, writer = await self.connect()
        self.send_drawing(writer)
        self.assertEqual((await self.read(reader))["type"], "received")
        self.assertEqual((await self.read(reader))["text"], "Queued for Claude")
        self.assertEqual(len(self.unclaimed), 1)
        self.assertEqual(await self.ipad.wait_for_drawing(0), self.unclaimed[0])
        self.assertIsNone(await self.ipad.wait_for_drawing(0))

    async def test_pages_sent_together_arrive_together(self):
        def send(writer, index):
            self.send_drawing(writer, id=f"d{index}", page=index, group={"id": "g", "index": index, "count": 2})

        reader, writer = await self.connect()
        send(writer, 1)
        await asyncio.sleep(0.05)
        writer.close()  # before the second page
        reader, writer = await self.connect()
        send(writer, 2)
        await asyncio.sleep(0.05)
        self.assertTrue(self.ipad.drawings.empty(), "the first page was not confirmed, so it comes again")
        send(writer, 1)
        self.assertEqual([(await self.read(reader))["id"] for _ in range(2)], ["d1", "d2"])
        self.assertEqual([drawing.page for drawing in await self.ipad.wait_for_drawing(1)], [1, 2])
        self.assertEqual(len(self.unclaimed), 1)

    async def test_group_of_pages_is_shown_in_order(self):
        reader, writer = await self.connect()
        showing = asyncio.create_task(self.ipad.show_group([("one", PNG), ("two", None)]))
        pages = [await self.read(reader) for _ in range(2)]
        self.assertEqual([(page["text"], page["group"]["index"]) for page in pages], [("one", 1), ("two", 2)])
        self.assertEqual(pages[0]["group"] | {"index": 2}, pages[1]["group"])
        for page in pages:
            writer.write(connection.frame({"type": "shown", "id": page["id"]}))
        self.assertTrue(await showing)

    async def test_marks_go_to_the_page_as_it_was_seen(self):
        mark = marks.Path(type="arrow", points=[[1, 2], [3, 4]])
        self.assertEqual(marks.for_app(mark, 100), {"kind": "arrow", "points": [[1, 102], [3, 104]]})
        reader, writer = await self.connect()
        self.send_drawing(writer)
        await self.read(reader)
        await self.read(reader)
        await self.ipad.wait_for_drawing(1)
        self.assertEqual((self.ipad.looked_at[0].page_id, self.ipad.looked_at[0].top), ("p1", 100))

    async def test_tunnel_reaches_only_opened_ports(self):
        async def web(reader, writer):
            writer.write(b"you said " + await reader.readline())
            writer.close()

        server = await asyncio.start_server(web, "127.0.0.1", 0)
        self.addCleanup(server.close)
        port = server.sockets[0].getsockname()[1]
        reader, _ = await self.connect(hello={"type": "tunnel", "port": port})
        self.assertEqual(await asyncio.wait_for(reader.read(), 2), b"")

        await self.ipad.browse(f"http://localhost:{port}", {port})
        reader, writer = await self.connect(hello={"type": "tunnel", "port": port})
        writer.write(b"hello\n")
        self.assertEqual(await asyncio.wait_for(reader.read(), 2), b"you said hello\n")
        self.assertFalse(self.ipad.is_connected, "a tunnel is not an app")

    async def test_snapshot(self):
        self.assertIsNone(await self.ipad.snapshot())
        reader, writer = await self.connect()
        await asyncio.sleep(0.05)
        asking = asyncio.create_task(self.ipad.snapshot())
        request = await self.read(reader)
        self.send_drawing(writer, type="snapshot", id=request["id"])
        self.assertEqual((await asking).page, 2)
        self.assertTrue(self.ipad.drawings.empty())


if __name__ == "__main__":
    unittest.main()
