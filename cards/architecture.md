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

- `mac/server.py`: the MCP tools `show_on_ipad`, `wait_for_drawing` and `get_drawing`.
- `mac/connection.py`: accepts the app, queues drawings, and keeps pages until the app confirms them.
- `mac/bonjour.py`: advertises the server through macOS itself, so nothing stays behind after a crash.
- `mac/pairing.py`: the shared key and TLS. `mac/pair.py` shows the key as a QR code.
- `ipad/ClaudeDraw/Desk.swift`: connects the pages (`Notebook`) with the sessions (`Sessions`, one
  `Link` each).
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
| Mac to iPad | `show` | `id`, `text`, `image` (optional): a new page |
| iPad to Mac | `shown` | `id` of the page. The Mac then forgets it |
| iPad to Mac | `drawing` | `id`, `image` (PNG, or JPEG when that is much smaller), `page`, `on_reply` (drawn on a page from Claude), `ticked` (labels of ticked boxes, absent if the page has none) |
| Mac to iPad | `received` | `id` of the drawing |
| Mac to iPad | `snapshot` | `id`: asks for the page on screen |
| iPad to Mac | `snapshot` | same fields as `drawing`, with the `id` of the request |
| Mac to iPad | `status` | `text` for the toolbar |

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

## How a drawing reaches Claude

- If `wait_for_drawing` is waiting, it returns the drawing.
- Otherwise the drawing is queued and a `notifications/claude/channel` event tells Claude to call
  `wait_for_drawing`. Claude Code drops these events silently unless it was started with
  `--dangerously-load-development-channels server:ipad`. The queue still holds the drawing.

## Invariants

- iPadOS suspends the app in the background, so a lost connection is normal. Pages wait in the Mac's
  outbox. A drawing that was not confirmed can be sent again.
- A page can arrive twice. The app recognises it by `id`.
- A page from Claude does not take the screen while there is unsent ink. A button offers it.
- A page from Claude is never sent to another session unless the user picks that session.
- Pages are saved on the iPad, and every received drawing in `drawings/`, which is not in git.
