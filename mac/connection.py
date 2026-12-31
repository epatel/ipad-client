"""Connections from the drawing app on the iPad.

The server listens, and the app finds it with Bonjour. The app comes and goes, because
iPadOS suspends it in the background. So a page stays in the outbox until the app
confirms it, and is sent again when the app connects.
"""

import asyncio
import base64
import collections
import dataclasses
import datetime
import json
import pathlib
import socket
import time
import uuid

import pairing

DRAWINGS = pairing.ROOT / "drawings"
MAX_MESSAGE = 64 << 20
CONFIRM_SECONDS = 5
MAX_STEPS = 12  # that the user can see


@dataclasses.dataclass
class Drawing:
    path: pathlib.Path
    page: int
    on_reply: bool
    ticked: list | None = None  # labels of the ticked boxes; None if the page has no boxes
    page_id: str = ""
    top: float = 0  # the part of the page that the picture shows, in units of 1/1000 page width
    height: float = 0
    captured_from: str | None = None  # address, if the page is a capture of a web page


async def read_message(reader):
    size = int.from_bytes(await reader.readexactly(4))
    if size > MAX_MESSAGE:
        raise ValueError(f"message of {size} bytes")
    return json.loads(await reader.readexactly(size))


def frame(message):
    data = json.dumps(message).encode()
    return len(data).to_bytes(4) + data


def save(message):
    image = base64.b64decode(message["image"])
    kind = "png" if image.startswith(b"\x89PNG") else "jpg"
    name = datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    DRAWINGS.mkdir(exist_ok=True)
    path = DRAWINGS / f"{name}.{kind}"
    path.write_bytes(image)
    return Drawing(
        path, message["page"], message["on_reply"], message.get("ticked"),
        message["page_id"], message["top"], message["height"], message.get("captured_from"),
    )


async def copy(reader, writer):
    while data := await reader.read(1 << 16):
        writer.write(data)
        await writer.drain()
    if writer.can_write_eof():
        writer.write_eof()


def keep_alive(writer):
    """Notice within half a minute that an iPad went to sleep or left the network."""
    sock = writer.get_extra_info("socket")
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPALIVE, 10)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPINTVL, 5)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPCNT, 3)


class Ipad:
    def __init__(self, on_unclaimed):
        """on_unclaimed(drawings) is awaited when Send is pressed and nobody waits."""
        self.on_unclaimed = on_unclaimed
        self.drawings = asyncio.Queue()  # lists of drawings that were sent together
        self.waiters = 0
        self.steps = []  # what Claude is doing: (text, start time)
        self.question = None  # what Claude Code asks permission for
        self.apps = set()  # a writer for each connected app
        self.outbox = collections.OrderedDict()  # id: message that no app has confirmed
        self.looked_at = []  # the drawings that Claude saw last
        self.web_ports = set()  # ports on this Mac that the app may reach
        self.confirmations = {}  # id: future
        self.snapshots = {}  # id: future
        self.server = None

    @property
    def is_connected(self):
        return bool(self.apps)

    async def listen(self):
        """Start accepting apps, and return the port."""
        sock = socket.create_server(("::", 0), family=socket.AF_INET6, dualstack_ipv6=True)
        self.server = await asyncio.start_server(self._serve, sock=sock, ssl=pairing.server_tls())
        return sock.getsockname()[1]

    async def close(self):
        self.server.close()
        for app in list(self.apps):
            app.close()

    async def _serve(self, reader, writer):
        keep_alive(writer)
        try:
            hello = await read_message(reader)
            if hello["type"] == "tunnel":
                await self._tunnel(hello["port"], reader, writer)
            else:
                await self._talk(reader, writer)
        except (OSError, EOFError):
            pass  # the app went away
        finally:
            writer.close()

    async def _talk(self, reader, writer):
        self.apps.add(writer)
        groups = collections.defaultdict(dict)  # incomplete ones: id: {index: message}
        try:
            writer.write(frame(self._activity()))
            for message in list(self.outbox.values()):
                writer.write(frame(message))
            while True:
                await self._received(await read_message(reader), writer, groups)
        finally:
            self.apps.discard(writer)

    async def _tunnel(self, port, reader, writer):
        """Connect the app's web view to a web server on this Mac, which may accept only local visitors."""
        if port not in self.web_ports:
            return
        web_reader, web_writer = await asyncio.open_connection("localhost", port)
        upload = asyncio.create_task(copy(reader, web_writer))
        try:
            await copy(web_reader, writer)
        finally:
            upload.cancel()
            await asyncio.gather(upload, return_exceptions=True)
            web_writer.close()

    async def _received(self, message, writer, groups):
        match message["type"]:
            case "shown":
                self.outbox.pop(message["id"], None)
                self._resolve(self.confirmations, message["id"], message)
            case "snapshot":
                self._resolve(self.snapshots, message["id"], save(message))
            case "drawing":
                if messages := self._complete(message, groups):
                    await self._sent(messages, writer)

    @staticmethod
    def _complete(message, groups):
        """The messages that were sent together, or None if more of them must come."""
        group = message.get("group")
        if not group:
            return [message]
        messages = groups[group["id"]]
        messages[group["index"]] = message
        if len(messages) < group["count"]:
            return None
        del groups[group["id"]]
        return [messages[index] for index in sorted(messages)]

    async def _sent(self, messages, writer):
        """Pages are confirmed only when all have come, so that after a lost connection none is missing."""
        drawings = [save(message) for message in messages]
        claimed = self.waiters > 0
        self.drawings.put_nowait(drawings)
        for message in messages:
            writer.write(frame({"type": "received", "id": message["id"]}))
        if not claimed:
            self._broadcast({"type": "status", "text": "Queued for Claude"})
            await self.on_unclaimed(drawings)

    @staticmethod
    def _resolve(futures, key, result):
        future = futures.get(key)
        if future and not future.done():
            future.set_result(result)

    def _broadcast(self, message):
        for app in self.apps:
            app.write(frame(message))

    def _activity(self):
        now = time.monotonic()
        steps = [{"text": text, "age": round(now - began, 1)} for text, began in self.steps]
        activity = {"type": "activity", "steps": steps, "waiting": self.waiters > 0}
        return activity | ({"question": self.question} if self.question else {})

    def _show_steps(self, steps):
        self.steps = steps[-MAX_STEPS:]
        self.question = None  # Claude goes on, so it is answered
        self._broadcast(self._activity())

    def report(self, text):
        """Show the user what Claude is doing now, or that it has finished if the text is empty."""
        self._show_steps([*self.steps, (text, time.monotonic())] if text else [])

    def show_question(self, question_id, tool, about, details):
        """Show that Claude Code waits for a permission. It does not tell when the user has answered."""
        self.question = {"id": question_id, "tool": tool, "about": about, "details": details}
        self._broadcast(self._activity())

    async def _ask(self, futures, message):
        """Send a message and return the app's answer, or None if it does not come in time."""
        future = futures[message["id"]] = asyncio.get_running_loop().create_future()
        self._broadcast(message)
        try:
            return await asyncio.wait_for(future, CONFIRM_SECONDS)
        except asyncio.TimeoutError:
            return None
        finally:
            del futures[message["id"]]

    async def _deliver(self, message):
        """Return the app's confirmation, or None if the message has to wait for the app to connect."""
        self._show_steps([])  # this is the answer that the user was waiting for
        message["id"] = str(uuid.uuid4())
        self.outbox[message["id"]] = message
        return await self._ask(self.confirmations, message)

    async def show(self, text, image, group=None):
        page = {"type": "show", "text": text}
        if image:
            page["image"] = base64.b64encode(image).decode()
        if group:
            page["group"] = group
        return await self._deliver(page)

    async def show_group(self, pages):
        """Show pages that belong together, each a text and an image. Return whether all have arrived."""
        group = {"id": str(uuid.uuid4()), "count": len(pages)}
        showing = [self.show(*page, group | {"index": index}) for index, page in enumerate(pages, 1)]
        return all(await asyncio.gather(*showing))

    async def draw(self, page_id, marks, replace):
        return await self._deliver({"type": "draw", "page_id": page_id, "marks": marks, "replace": replace})

    async def browse(self, url, ports):
        """Open a web page. The app reaches the ports through its connection to this server."""
        self.web_ports.update(ports)
        return await self._deliver({"type": "browse", "url": url, "ports": sorted(ports)})

    async def snapshot(self):
        """Return the page on screen as a Drawing, or None if no app answers."""
        if not self.is_connected:
            return None
        drawing = await self._ask(self.snapshots, {"type": "snapshot", "id": str(uuid.uuid4())})
        self.looked_at = [drawing] if drawing else self.looked_at
        return drawing

    async def wait_for_drawing(self, timeout):
        """Return the drawings that were sent together, or None on timeout."""
        drawings = await self._next_drawing(timeout) if self.drawings.empty() else self.drawings.get_nowait()
        if drawings:
            self.looked_at = drawings
            self.report("Looking at your page" if len(drawings) == 1 else f"Looking at your {len(drawings)} pages")
        return drawings

    async def _next_drawing(self, timeout):
        self.waiters += 1
        self._show_steps([])
        try:
            return await asyncio.wait_for(self.drawings.get(), timeout)
        except asyncio.TimeoutError:
            return None
        finally:
            self.waiters -= 1
            self._show_steps([])
