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
import uuid

import pairing

DRAWINGS = pairing.ROOT / "drawings"
MAX_MESSAGE = 64 << 20
CONFIRM_SECONDS = 5


@dataclasses.dataclass
class Drawing:
    path: pathlib.Path
    page: int
    on_reply: bool
    ticked: list | None = None  # labels of the ticked boxes; None if the page has no boxes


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
    return Drawing(path, message["page"], message["on_reply"], message.get("ticked"))


def keep_alive(writer):
    """Notice within half a minute that an iPad went to sleep or left the network."""
    sock = writer.get_extra_info("socket")
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPALIVE, 10)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPINTVL, 5)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_KEEPCNT, 3)


class Ipad:
    def __init__(self, on_unclaimed):
        """on_unclaimed(drawing) is awaited when Send is pressed and nobody waits."""
        self.on_unclaimed = on_unclaimed
        self.drawings = asyncio.Queue()
        self.waiters = 0
        self.apps = set()  # a writer for each connected app
        self.outbox = collections.OrderedDict()  # id: page that no app has confirmed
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
        self.apps.add(writer)
        try:
            for page in list(self.outbox.values()):
                writer.write(frame(page))
            while True:
                await self._received(await read_message(reader), writer)
        except (OSError, EOFError):
            pass  # the app went away
        finally:
            self.apps.discard(writer)
            writer.close()

    async def _received(self, message, writer):
        match message["type"]:
            case "shown":
                self.outbox.pop(message["id"], None)
                self._resolve(self.confirmations, message["id"], True)
            case "snapshot":
                self._resolve(self.snapshots, message["id"], save(message))
            case "drawing":
                drawing = save(message)
                claimed = self.waiters > 0
                self.drawings.put_nowait(drawing)
                writer.write(frame({"type": "received", "id": message["id"]}))
                if not claimed:
                    self._broadcast({"type": "status", "text": "Queued for Claude"})
                    await self.on_unclaimed(drawing)

    @staticmethod
    def _resolve(futures, key, result):
        future = futures.get(key)
        if future and not future.done():
            future.set_result(result)

    def _broadcast(self, message):
        for app in self.apps:
            app.write(frame(message))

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

    async def show(self, text, image):
        """Send a page. Return False if it has to wait for the app to connect."""
        page = {"type": "show", "id": str(uuid.uuid4()), "text": text}
        if image:
            page["image"] = base64.b64encode(image).decode()
        self.outbox[page["id"]] = page
        return bool(await self._ask(self.confirmations, page))

    async def snapshot(self):
        """Return the page on screen as a Drawing, or None if no app answers."""
        if not self.is_connected:
            return None
        return await self._ask(self.snapshots, {"type": "snapshot", "id": str(uuid.uuid4())})

    async def wait_for_drawing(self, timeout):
        """Return the next sent drawing, or None on timeout."""
        self.waiters += 1
        try:
            if self.drawings.empty():
                drawing = await asyncio.wait_for(self.drawings.get(), timeout)
            else:
                drawing = self.drawings.get_nowait()
        except asyncio.TimeoutError:
            return None
        finally:
            self.waiters -= 1
        self._broadcast({"type": "status", "text": "Claude is looking"})
        return drawing
