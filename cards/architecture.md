# architecture

How the Mac side and the iPad side fit together, and the messages between them.

```mermaid
flowchart LR
    C1[Claude Code, project A] <-->|MCP over stdio| S1[mac/server.py]
    C2[Claude Code, project B] <-->|MCP over stdio| S2[mac/server.py]
    S1 <-->|encrypted TCP| A[ClaudeDraw on the iPad]
    S2 <-->|encrypted TCP| A
```

## Parts

- `mac/server.py`: the MCP tools `show_on_ipad`, `show_group_on_ipad`, `draw_on_ipad`, `get_project_card`, `open_web_page`, `open_board`, `report_progress`,
  `wait_for_drawing` and `get_drawing`.
- `mac/connection.py`: accepts the app, queues drawings, and keeps pages until the app confirms them.
- `mac/permission.py`: permission questions of Claude Code, to show on the iPad.
- `mac/marks.py`: what Claude can draw, and its place on the page. `Mark.swift` draws it.
- `mac/board/`: shows designs from a folder as web pages. It knows nothing of the iPad. See Design board.
- `mac/project.py`: the card of the project that Claude works in. `mac/prepare.md` is the brief to write it.
- `mac/bonjour.py`: advertises the server through macOS itself, so nothing stays behind after a crash.
- `mac/pairing.py`: the shared key and TLS. `mac/pair.py` shows the key as a QR code.
- `ipad/ClaudeDraw/Desk.swift`: connects the pages (`Notebook`) with the sessions (`Sessions`, one
  `Link` each).
- `ipad/ClaudeDraw/Browser.swift`: the web page that Claude opened. `Tunnel.swift` connects it to web
  servers on the Mac.
- `ipad/ClaudeDraw/PageLayout.swift`: places Claude's text, checkboxes and picture on a page.
  `PaperView.swift` shows the page, and `PagePicture.swift` makes the picture for Claude. Both use
  `PageLayout.draw`, so the user and Claude see the same.

There is one server for each Claude session, and no shared background process. The app connects to
all servers it finds. A server is named after its project folder, so a page finds its session again
after Claude Code restarts. The Mac listens because the app can then be opened at any time and needs
no address.

## Security

What arrives from the iPad is treated as the user talking, so nobody else may connect. Mac and iPad
share a 32-byte key in `pairing.local` (not in git) and in the iPad's keychain. TLS uses it as a
pre-shared key: it encrypts, and it proves both sides to each other without certificates. Apple's TLS
supports that only in TLS 1.2, and Python only from 3.13. Keep the key long and random: a short code
could be guessed offline from recorded traffic.

## Registration

`make install` registers `mac/server.py` at user scope under the name `ipad`, so every project has
it. In this repo `.mcp.json` uses the same name and takes precedence. Keep the two names equal: the
start flag `server:ipad` refers to them. The server runs with any working directory, so find its
files from `ROOT`, never from the current directory.

## Messages

Each message is JSON after its length in 4 bytes, highest first. `image` is base64.

| Direction | `type` | Other fields |
|---|---|---|
| iPad to Mac | `hello` | the first message. The Mac then sends what is in its outbox |
| iPad to Mac | `tunnel` | `port`: also a first message. After it the connection carries plain bytes to that port |
| Mac to iPad | `show` | `id`, `text`, `image` (optional), `group` (optional): a new page |
| Mac to iPad | `draw` | `id`, `page_id`, `replace`, `marks` (each with `kind`, `points` in page units, and `text`) |
| Mac to iPad | `browse` | `id`, `url`, `ports` (on the Mac, to make available through tunnels) |
| iPad to Mac | `shown` | `id` of a `show`, `draw` or `browse`, and `missing` if the page is deleted. The Mac then forgets it |
| iPad to Mac | `drawing` | `id`, `image` (PNG, or JPEG when that is much smaller), `page`, `on_reply` (drawn on a page from Claude), `ticked` (labels of ticked boxes, absent if the page has none), `page_id`, `top` and `height` (the part of the page in the picture), `captured_from` (address, for a capture of a web page), `group` (optional) |
| Mac to iPad | `received` | `id` of the drawing |
| Mac to iPad | `snapshot` | `id`: asks for the page on screen |
| iPad to Mac | `snapshot` | same fields as `drawing`, with the `id` of the request |
| Mac to iPad | `status` | `text` for the toolbar |
| Mac to iPad | `activity` | `steps` (each with `text` and `age` in seconds; the last is going on now), `waiting` (Claude waits for a drawing), `question` (optional: `id`, `tool`, `about` and `details` of a permission that Claude Code asks for). Always the whole state, also right after `hello` |

The app is installed separately, so it can be older than the server. It skips messages it does not
know. Add optional fields rather than change the meaning of one.

## Pages and checkboxes

- A page is 1000 units wide on every iPad and zoomed to fit. It is at least 1400 high.
- A finger ticks with a tap on the row of a checkbox. The Pencil ticks when it lands on the box, and
  leaves no ink there. Next to the box it writes. A second touch right after the first is ignored, so
  that a cross ticks too.
- Ink never ticks a box. So the ticks in the picture and `ticked` always agree.
- A page that is much taller than the screen is sent as the part around the marks. Otherwise the text
  would get too small to read.

## Groups

Pages that are sent together, in either direction, are separate messages with a `group`: `id`, `index`
(from 1) and `count`. So an older app or server still gets every page, only not as a group.

- From Claude, only the first page may come on screen. The others go behind it,
  and `GroupStepper.swift` steps through them.
- From the user, the Mac keeps the pages of a group until all are there, and confirms none before that. If
  the connection is lost halfway, it forgets them, and the app marks all as not sent.
- `Ipad.drawings` and `looked_at` hold lists. After a group, `draw_on_ipad` needs the page number.

## Templates

A template (`Template.swift`) is a background that the user chooses for a page, saved by its name with the
page. It is not ink. `PageLayout.draw` draws it below everything else, so Claude sees it too, in gray.
A page with text or a picture gets none, because they would overlap: choosing one there makes a new page.
A page with a template but no ink is not untouched paper, so a page from Claude does not replace it.

## What Claude is doing

The app cannot see when Claude works, so it shows only what the server knows: that Claude got a drawing,
and what Claude says with `report_progress`. An answer on the iPad or `wait_for_drawing` ends it. If
Claude stops without either, the app says after 10 minutes that there is no news.

The server's instructions ask Claude to say on the iPad when it is blocked, for example after a denial.

While Claude Code asks for a permission on the Mac, Claude is paused and cannot tell. So Claude Code itself
sends the question to the server (`mac/permission.py`), because the server declares
`claude/channel/permission`. That too needs the start flag for channels. Claude Code does not tell when the
question is answered. So it disappears when Claude next uses the iPad, or when the user closes it. A channel
may also answer with allow or deny. We do not: then a tap on the iPad could approve a command on the Mac.

## Dark mode

The app follows the iPad until the user chooses light or dark in it (`Appearance.swift`). PencilKit shows black ink in white then, and page text uses `UIColor.label`.
So does the paper around a picture. The picture for Claude is light, but with a picture on the page it is as
the user sees it (`PagePicture.data`): white ink on a dark capture must not arrive in black. A black or white
pen can be hard to see on a picture of the same color, and changes when the user changes the mode.

## Marks from Claude

Claude gives coordinates in units of 1/1000 of the picture's width, not in pixels, because its picture
can be scaled down on the way. The server adds `top` of the picture that Claude saw last
(`Ipad.looked_at`), and marks always go to that page, even if the user has turned to another one.
Marks are kept apart from the user's ink: the user can hide them but not erase them.

## Web pages

A server that is being developed often accepts only visitors from its own computer. So for a
`localhost` address the app listens on the same port of the iPad's own loopback address, and sends
each connection through the encrypted link. The web page keeps its usual address. The Mac connects
only to ports that Claude opened with `open_web_page`, and nothing new is open to the network.

A tunnel keeps its port as long as the web page needs it. Do not make a new one for a port before the
old one is gone: it fails without an error, and the web view then keeps showing the old page.

Safari uses the same tunnels after "Open in Safari". iPadOS suspends the app soon after it leaves the
screen, so `Desk.sleep` asks for extra time then (about 30 seconds). Side by side, the tunnels stay.

The app clears the browser's saved copies each time Claude opens a page. Otherwise the user would see
the old version after a change, because simple web servers send no rule about how long a copy is good.

## Prepared projects

`get_project_card` is the first call in a session. It has two answers: the card of the project, `cards/ipad-client.md`,
or how to offer the user to prepare it, with the brief for a subagent. It is a tool and not a part of the server's
instructions, because those are read once at the start, are short, and would be sent in every session. The brief is
not a skill, so that it works wherever the server does. The server only reads the card: Claude writes it, and uses
what it says with the other tools.

## Design board

`open_board` starts a web server in the MCP server, one for each folder, and opens it like any local web page.
So the app needs no part in it, and `python -m board` works without the iPad.

- The files are the only state: `name.html`, `name/variant.html` and `.mmd`. There is no list to keep in sync.
- The address always names what is visible, with variant, `theme` and `version`. A capture carries only the
  address, and `Board.files_at` turns it into the files that Claude must edit. So a link inside a screen moves
  the whole board instead of only its frame.
- `Watcher` polls the folder and numbers the changes. A browser asks for all after the number that it knows,
  because the iPad misses changes while it sleeps. Only the changed frames reload, to keep the place.
- A version is a copy in `.history/`, made when a file has been quiet for 2 seconds. It ignores itself in git.
  Theme and pictures have no versions.
- Ink is drawn by the web page (`static/ink.js`), not by PencilKit, so it scrolls and scales with the screen it is on and
  works with a mouse. Strokes are in the units of their screen. `.history/<screen>/ink-<hash>.json` keeps them by the
  content they were drawn on, so ink never lies on a design that changed. Claude sees it in the picture of Send view.
- iPadOS scrolls with the Pencil unless `touchstart` is cancelled. Only there can the Pencil be told from a finger.
- While the web page is open it covers the pages, so an answer on a page is offered with a button (`ArrivalButton`).
- The server accepts only the host names of this computer. Otherwise a web site could read the designs by
  pointing its own name to 127.0.0.1. Ink must also come from the board's own origin.
- Instructions are in two places on purpose: the tool describes the files, because it is always there, and the
  skill `design-board` how to iterate. `make install` links the skill into `~/.claude/skills`.

## How a drawing reaches Claude

- If `wait_for_drawing` is waiting, it returns the drawing.
- Otherwise the drawing is queued and a `notifications/claude/channel` event tells Claude to call
  `wait_for_drawing`. Claude Code drops these events silently unless it was started with
  `--dangerously-load-development-channels server:ipad`. The queue still holds the drawing.

## Invariants

- iPadOS suspends the app in the background, so a lost connection is normal. Pages wait in the Mac's
  outbox. A drawing that was not confirmed can be sent again.
- A page can arrive twice. The app recognises it by `id`.
- A page, marks or a web page from Claude do not take the screen while there is unsent ink. A button
  offers them.
- A page from Claude is never sent to another session unless the user moves it there.
- Each session has its own stack of pages. The session of the page on screen decides which stack is open,
  so the two cannot disagree. Sessions that are gone stay in the menu as long as they have pages.
- Pages without a session have no name in that menu. So they join the first session whose stack opens.
- Pages are saved on the iPad, and every received drawing in `drawings/`, which is not in git.
