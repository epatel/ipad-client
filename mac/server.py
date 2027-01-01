# /// script
# requires-python = ">=3.13"
# dependencies = ["mcp>=1.10,<2"]
# ///
"""MCP server connecting Claude to the drawing app on an iPad (see connection.py).

It is also a Claude Code "channel": when Send is pressed and Claude isn't
already waiting, Claude is told about it. That needs Claude Code to be started
with --dangerously-load-development-channels server:ipad
"""

import asyncio
import pathlib
import urllib.parse

import anyio
import pydantic
from mcp.server.fastmcp import FastMCP, Image
from mcp.server.fastmcp.exceptions import ToolError
from mcp.server.stdio import stdio_server
from mcp.shared.message import SessionMessage
from mcp.types import JSONRPCMessage, JSONRPCNotification

import bonjour
import marks as drawn
import permission
import project
from board import Board
from connection import Ipad

MAX_PICTURE = 30 << 20
MAX_GROUP = 12
LOCAL_HOSTS = {"localhost", "127.0.0.1", "::1"}
PICTURE_STARTS = (b"\x89PNG", b"\xff\xd8\xff")  # PNG, JPEG
NOT_CONNECTED = (
    "The iPad is not connected. Ask the user to open the ClaudeDraw app on it. "
    "If that does not help, both must be on the same network, and paired with `make pair`."
)

mcp = FastMCP(
    "ipad",
    instructions=(
        "The user has an iPad with an Apple Pencil and draws or writes on it by hand, in color. "
        "Call get_project_card once, before you first use the iPad in a session. "
        "For a conversation on the iPad, call show_on_ipad, then wait_for_drawing, "
        "look at what they sent, reply with show_on_ipad and wait again. Keep going until "
        "they say they are done. Their handwriting is the user talking to you. "
        "A <channel source=\"ipad\"> event means they pressed Send while you were "
        "not waiting: call wait_for_drawing to get the drawing, and answer with show_on_ipad. "
        "They look at the iPad, not at the terminal. So when an answer takes more than a few seconds, call "
        "report_progress before each step of the work. "
        "If you cannot go on, such as when an action is denied or needs their approval at the computer, "
        "say so with show_on_ipad: what stopped, why, and what they can do. "
        "Writing by hand is slow, so when you need an answer, offer checkboxes they can tick "
        "instead of asking them to write. Ask one thing at a time. When a picture says it better, "
        "such as a preview or a diagram, show that and let them mark changes on it. "
        "For several pictures that belong together, use show_group_on_ipad. They can send several pages at once too. "
        "To answer right where they drew, use draw_on_ipad. To look at a web page or an app you are "
        "building together, use open_web_page: they navigate, capture what they see and draw on it. "
        "To design screens or a system architecture together, use open_board: it frames and reloads plain "
        "HTML and Mermaid files, so do not build a viewer of your own. "
        "Read marks as edits: a circle or tick picks, a cross-out removes, an arrow moves. If you are not "
        "sure what a mark or word says, show how you read it and ask, above all before doing "
        "something that is hard to undo. Keep long details for the terminal."
    ),
)
outgoing = None  # stream to Claude Code, set while running
boards = {}  # folder: Board


async def announce(drawings):
    """Tell Claude about drawings nobody was waiting for."""
    note = JSONRPCNotification(
        jsonrpc="2.0",
        method="notifications/claude/channel",
        params={
            "content": "The user pressed Send on the iPad. Call wait_for_drawing to see the drawing.",
            "meta": {"page": ", ".join(str(drawing.page) for drawing in drawings)},
        },
    )
    await outgoing.send(SessionMessage(JSONRPCMessage(note)))


ipad = Ipad(announce)


def read_picture(path):
    try:
        data = pathlib.Path(path).expanduser().read_bytes()
    except OSError as e:
        raise ToolError(f"Could not read the picture: {e}") from None
    if not data.startswith(PICTURE_STARTS):
        raise ToolError(f"{path} is not a PNG or JPEG.")
    if len(data) > MAX_PICTURE:
        raise ToolError(f"{path} is larger than {MAX_PICTURE >> 20} MB.")
    return data


def describe(drawing):
    about = f"Page {drawing.page}"
    if drawing.captured_from:
        about += f", a capture of the web page {drawing.captured_from}"
        files = [str(file) for board in boards.values() for file in board.files_at(drawing.captured_from)]
        if files:
            about += f" which shows {', '.join(files)}"
    elif drawing.on_reply:
        about += ", drawn on top of a page you showed"
    if drawing.ticked is not None:
        about += f". Ticked boxes: {', '.join(drawing.ticked) or 'none'}"
    return (
        f"{about}. Saved as {drawing.path}. "
        f"For draw_on_ipad, this picture is 1000 wide and {drawing.height:.0f} high."
    )


NOT_PREPARED = """\
This project is not prepared for the iPad: it has no {card}.

If the user came to work on this project, offer to prepare it, before the work and once in a session. Use \
show_on_ipad if they are on the iPad, and the terminal if not:

# Prepare {name} for the iPad?
Claude looks through the project once and writes a card: how to see it running, its screens, its look and its parts. \
Later sessions start with that.
[ ] Yes, prepare it
[ ] Not now

If they want it, start a subagent with the brief below as its prompt, unchanged. Say with report_progress what is \
going on. Then read the card yourself, show the user in a few lines what it says and what is not known, and go on with \
what they came for. Do not commit the files unless they ask. If they do not want it, or only want to draw or \
talk, go on without it.

--- Brief for the subagent ---
{brief}"""

PREPARED = """\
This project is prepared for the iPad. Use the card below: do not investigate again what it says, and use its \
addresses, ports, folders, names and frame with open_web_page, open_board and in diagrams. It was true when it was \
written. If you find that a line is wrong, correct it in {card} and tell the user. If much is wrong, offer to \
prepare the project again: the user can start that with /mcp__ipad__prepare.

--- Card ---
{text}"""


@mcp.tool()
async def get_project_card() -> str:
    """Get what to know about this project before using the iPad: how to run it, its screens, look and parts.

    Call it once in a session, before the first use of the iPad. If the project is not prepared yet, it tells
    you how to offer that to the user, with the brief for a subagent that does it.
    """
    here = project.folder()
    text = project.read_card(here)
    if text:
        return PREPARED.format(card=project.CARD, text=text)
    return NOT_PREPARED.format(card=project.CARD, name=here.name, brief=project.brief(here))


@mcp.prompt()
def prepare() -> str:
    """Prepare this project for the iPad, or bring its card up to date."""
    return (
        "Start a subagent with the brief below as its prompt, unchanged. Then read the card, and tell me in a few "
        f"lines what it says and what is not known.\n\n{project.brief(project.folder())}"
    )


@mcp.tool()
async def show_on_ipad(text: str = "", image_path: str = "") -> str:
    """Show text and/or a picture on the user's iPad, as a new page they can draw on.

    The page is white, in color, and about 75 characters wide. A long page scrolls,
    but prefer short text. If the app is not open, the page appears when it is.

    To ask something, put the question and 2 to 5 short options on one page. Start each
    option with "[ ] " to make it a checkbox that the user ticks with the Pencil or a finger.
    Say "Tick one" or "Tick all that apply": the boxes do not limit it. End with
    "Something else:", because the space at the bottom of the page is for handwriting.
    wait_for_drawing then tells you which boxes are ticked.

    Args:
        text: Lines of text. "# " starts a heading, "- " a bullet and "[ ] " a checkbox.
            **bold**, *italic*, `code` and ``` code blocks work. No other markup.
        image_path: Absolute path of a PNG or JPEG on this computer, shown below the text.
    """
    if not text.strip() and not image_path:
        raise ToolError("Give a text, a picture or both.")
    image = await asyncio.to_thread(read_picture, image_path) if image_path else None
    if await ipad.show(text, image):
        return "Shown on the iPad."
    return f"Not shown yet: it will appear when the iPad connects. {NOT_CONNECTED}"


class GroupPage(pydantic.BaseModel):
    text: str = pydantic.Field("", description="As in show_on_ipad, above the picture. Keep it short.")
    image_path: str = pydantic.Field("", description="Absolute path of a PNG or JPEG on this computer.")


@mcp.tool()
async def show_group_on_ipad(pages: list[GroupPage]) -> str:
    """Show several pictures or texts that belong together, each on its own page, such as the screens of an app.

    The user sees the first page, steps through the others with a button that says "2 of 4". They can draw on all of
    them and send them together. wait_for_drawing then returns all pages that they sent.

    Args:
        pages: 2 to 12 pages, in order. Say on the first one what you want to know.
    """
    if not 2 <= len(pages) <= MAX_GROUP:
        raise ToolError(f"Give 2 to {MAX_GROUP} pages. For one page, use show_on_ipad.")
    if not all(page.text.strip() or page.image_path for page in pages):
        raise ToolError("Give each page a text, a picture or both.")
    contents = [
        (page.text, await asyncio.to_thread(read_picture, page.image_path) if page.image_path else None)
        for page in pages
    ]
    if await ipad.show_group(contents):
        return f"{len(pages)} pages shown on the iPad."
    return f"Not all shown yet: the rest will appear when the iPad connects. {NOT_CONNECTED}"


def seen_page(number):
    """The page to draw on, among those that Claude saw last."""
    if not ipad.looked_at:
        raise ToolError("Look at a page first, with wait_for_drawing or get_drawing.")
    if not number and len(ipad.looked_at) == 1:
        return ipad.looked_at[0]
    for drawing in ipad.looked_at:
        if drawing.page == number:
            return drawing
    numbers = ", ".join(str(drawing.page) for drawing in ipad.looked_at)
    raise ToolError(f"Say which page to draw on. You saw last: {numbers}.")


@mcp.tool()
async def draw_on_ipad(marks: list[drawn.Mark], replace: bool = False, page: int = 0) -> str:
    """Draw on the page of the user that you saw last, on top of their ink and in your own color.

    Use it to answer in place: point at something, circle it, correct it, complete a sketch,
    or write a short note next to it. For a longer answer, use show_on_ipad.

    Coordinates are parts of the picture you got from wait_for_drawing or get_drawing:
    x goes from 0 at the left to 1000 at the right, and y uses the same scale, from 0 at the
    top. The text with the picture says how high it is. Text is about 30 high per line, and a
    character about 12 wide. Put text where the page is empty. To check the result, call get_drawing.

    Args:
        marks: What to draw.
        replace: First remove everything that you drew on this page before.
        page: The number of the page. Needed only if you got several pages together.
    """
    seen = seen_page(page)
    answer = await ipad.draw(seen.page_id, [drawn.for_app(mark, seen.top) for mark in marks], replace)
    if not answer:
        return f"Not drawn yet: it will appear when the iPad connects. {NOT_CONNECTED}"
    if answer.get("missing"):
        raise ToolError("The user has deleted that page.")
    return f"Drawn on page {seen.page}."


@mcp.tool()
async def open_web_page(url: str, other_ports: list[int] = []) -> str:
    """Open a web page on the user's iPad, where they navigate it with a finger.

    With the Capture button they turn what they see into a page to draw on, and send it to
    you: call wait_for_drawing for it. A server on this computer works too, with its usual
    address such as http://localhost:3000, also if it accepts only local visitors.

    Args:
        url: An http or https address.
        other_ports: More ports on this computer that the page uses, such as the one of its API.
    """
    address = urllib.parse.urlsplit(url)
    if address.scheme not in ("http", "https") or not address.hostname:
        raise ToolError("Give a full address that starts with http:// or https://")
    ports = set(other_ports)
    if address.hostname in LOCAL_HOSTS:
        ports.add(address.port or {"http": 80, "https": 443}[address.scheme])
    if any(port < 1024 for port in ports):
        raise ToolError("The iPad can only use ports from 1024 on this computer.")
    if await ipad.browse(url, ports):
        return "Sent to the iPad. If the user is drawing, they open it when they are ready."
    return f"Not opened yet: it will open when the iPad connects. {NOT_CONNECTED}"


@mcp.tool()
async def open_board(folder: pathlib.Path, screen: str = "") -> str:
    """Show designs from a folder on the user's iPad: app and web screens, and architecture diagrams.

    The board puts each file in a frame, shows variants side by side, keeps earlier versions, and has
    a light and a dark mode. It reloads by itself when you write a file, so call this once, then just
    edit. The user draws right on it and sends the view: call wait_for_drawing, which also tells you
    the files in the picture. With the design-board skill you get advice on how to iterate.

    Files, in a folder for designs only, such as <project>/designs (made if it is missing):
    - login.html: a screen. Only write what is inside the body, and a <style>.
    - checkout/A.html, checkout/B.html: variants of one screen, side by side.
    - overview.mmd: a Mermaid diagram.
    - theme.css: loaded in every screen. Set --bg, --surface, --text, --muted, --accent, --on-accent,
      --line, --radius and --font there, and dark colors under [data-theme="dark"].
    - _parts/ or _name: not shown as screens. Pictures and other files can be anywhere.

    In a screen, <meta name="frame" content="phone"> chooses the frame: phone (390x844, the default), tablet
    (820x1180), tablet-wide or browser (1280x800). <title> is a short note next to the name, such as what
    is different in this variant. Links such as <a href="/login"> go to another screen.

    Args:
        folder: Absolute path of the folder with the designs.
        screen: What to open first, such as "checkout" or "checkout/B". Empty shows everything.
    """
    path = folder.expanduser()
    if not path.is_absolute():
        raise ToolError("Give the absolute path of the folder.")
    path = path.resolve()
    if path not in boards:
        try:
            boards[path] = await asyncio.to_thread(Board, path)
        except (OSError, ValueError) as e:
            raise ToolError(f"Could not open the board: {e}") from None
    board = boards[path]
    url = board.url + urllib.parse.quote(screen.strip("/"))
    if board.page(url).is_missing:
        raise ToolError(f"There is no screen {screen}. There are: {', '.join(board.addresses) or 'none yet'}.")
    about = f"The board is at {url}, also for a browser on this computer. It follows each change of a file."
    if await ipad.browse(url, {board.port}):
        return f"Sent to the iPad. {about}"
    return f"Not opened on the iPad yet: it will open when the iPad connects. {NOT_CONNECTED} {about}"


@mcp.tool()
async def report_progress(text: str) -> str:
    """Tell the user on the iPad what you are doing now, such as "Running the tests".

    Call it before each step when an answer takes more than a few seconds. The iPad shows the step
    with a clock, and the earlier steps on a tap. It ends by itself when you show or draw something,
    open a web page or wait for a drawing. So call it again if you then go on working.

    Args:
        text: A few plain words. An empty text ends it, when you stop without an answer on the iPad.
    """
    ipad.report(text.strip())
    return "Shown on the iPad." if ipad.is_connected else NOT_CONNECTED


@mcp.tool(structured_output=False)
async def wait_for_drawing(timeout_minutes: float = 10) -> list:
    """Wait for the user to press Send on the iPad, and return their drawing.

    They can send several pages together: then you get all of them, in order.
    Returns at once if a drawing is already queued. If the work after it takes a while, tell the user
    with report_progress. If it times out and the user is
    still drawing, call it again.

    Args:
        timeout_minutes: How long to wait, up to 25.
    """
    drawings = await ipad.wait_for_drawing(max(0, min(timeout_minutes, 25)) * 60)
    if drawings:
        answer = [part for drawing in drawings for part in (describe(drawing), Image(path=drawing.path))]
        if len(drawings) > 1:
            answer[0] = f"{len(drawings)} pages, sent together. {answer[0]}"
        if ipad.drawings.qsize():
            answer[0] += f" {ipad.drawings.qsize()} more queued."
        return answer
    if ipad.is_connected:
        return ["Nothing was sent yet. The app is still open."]
    return [f"Nothing was sent. {NOT_CONNECTED}"]


@mcp.tool(structured_output=False)
async def get_drawing() -> list:
    """Look at the page that is on the iPad right now, without waiting for Send.

    Use when the user refers to what they have drawn so far. To get a drawing
    they sent with the Send button, use wait_for_drawing.
    """
    drawing = await ipad.snapshot()
    if not drawing:
        raise ToolError(NOT_CONNECTED)
    return [describe(drawing), Image(path=drawing.path)]


async def main():
    global outgoing
    server = mcp._mcp_server  # FastMCP has no public way to declare a channel
    options = server.create_initialization_options(
        experimental_capabilities={"claude/channel": {}, "claude/channel/permission": {}}
    )
    async with stdio_server() as (incoming, outgoing):
        port = await ipad.listen()
        advertisement = bonjour.advertise(project.folder().name or "Claude", port)  # noqa: F841 - keep it alive
        send, others = anyio.create_memory_object_stream(0)
        try:
            async with asyncio.TaskGroup() as tasks:
                tasks.create_task(permission.watch(incoming, send, ipad.show_question))
                await server.run(others, outgoing, options)
        finally:
            await ipad.close()


if __name__ == "__main__":
    asyncio.run(main())
