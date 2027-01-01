# ipad-client

How to work on this project with the user on the iPad.

## Project
An iPad app and a Python MCP server on the Mac, for people who talk with Claude Code by drawing with an Apple Pencil.
Words: the app is ClaudeDraw. Page, Template, Session, Send, Send several pages, Capture, Send view, design board.

## See it running
It is a native app, not a web page, so `open_web_page` cannot show it. The app the user holds is this app: what it
shows now is the installed build, not the code. All commands are not tried.

- On the iPad: `make device` installs the current code, through Xcode's window. Needs `ipad/Signing.local.xcconfig`
  and the iPad on USB. It replaces the app that the user is talking through, so tell them first.
- In a simulator: `make e2e` runs server and app. The tests in `ipad/UITests/` take screenshots. To get them, run the
  command of `e2e` in `Makefile` with `-resultBundlePath <path>` added, then
  `xcrun xcresulttool export attachments --path <path> --output-path <folder>`, and show those with `show_group_on_ipad`.
- A change in `mac/` works only after Claude Code restarts. `make start` starts it with the iPad connected.
- The design board alone: `make board DIR=designs` prints its address, `http://localhost:<port>/`, with a new port
  each time. It uses no other port. With Claude, use `open_board` instead.

## Screens
All in `ipad/ClaudeDraw/`. There are no routes.

- Pair with your Mac: `DeskView.swift` (`pairing`), until the iPad is paired
- The page with its toolbar: `DeskView.swift` (`paper`), and `PaperView.swift` for the drawing surface
- Web page: `BrowserView.swift`, full screen over the page. The design board opens here too
- Send several pages: `SendSeveralView.swift`, a sheet with thumbnails
- Over the page: `ActivityView` in `Activity.swift` (what Claude is doing), `QuestionsView` in `Question.swift`
  (permission needed on the Mac), `ArrivalButton.swift` ("New from Claude"), `GroupStepper.swift` ("2 of 4")
- Toolbar menus: `TemplateMenu` in `Template.swift`, `AppearanceButton` in `Appearance.swift`

## Look
- iPadOS system look: system font, SF Symbols, system colors and the default accent. Panels are `.regularMaterial`
  with radius 20. There is no file with colors or shared components. The app icon is in `Assets.xcassets`.
- Own colors: paper in `PageLayout.swift`, Claude's orange marks (#d95421) in `Mark.swift`.
- The design board has its own look: `mac/board/static/board.css`, and `base.css` for the defaults of each screen.
- Frame: `tablet` upright, `tablet-wide` on its side. The app is for iPad only.

## Designs
`designs/`. It has `theme.css` and `architecture.mmd`, the parts below as a diagram. Diagrams need internet, because Mermaid comes from a CDN.

## Architecture
- `server.py` in `mac/`: the MCP tools. Talks to Claude Code over stdio, and uses the parts of `mac/` below
- `Ipad` in `mac/connection.py`: queues and sends pages. Talks to `Link` over encrypted TCP
- `pairing.py` and `bonjour.py` in `mac/`: the shared key with TLS, and how the app finds the server
- `permission.py` in `mac/`: permission questions from Claude Code, for the iPad
- `Board` in `mac/board/`: web server for a folder of designs. Talks to `Browser` through a tunnel
- `Desk` in `ipad/ClaudeDraw/`: connects `Notebook`, `Sessions` and `Browser`, and feeds `DeskView`
- `Sessions` in `ipad/ClaudeDraw/`: one `Link` for each Claude session on the Mac
- `Notebook` in `ipad/ClaudeDraw/`: the saved pages, a stack for each session
- `PageLayout` in `ipad/ClaudeDraw/`: draws a page, for `PaperView` (user) and `PagePicture` (Claude)
- `Browser` and `Tunnels` in `ipad/ClaudeDraw/`: the web page, and its connections to ports on the Mac

## Checks
`make test` (or `make test_mac`, `make test_app`), `make e2e`, `aihealth delta` before a commit, and `make device` after
each change in `ipad/`. The app must run on iPadOS 16.

## Not known
A documented way to open the app in a simulator by hand and take one screenshot: the project only has the UI tests.
