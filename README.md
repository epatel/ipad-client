# ipad-client

[![License: MIT](https://img.shields.io/github/license/epatel/ipad-client)](LICENSE)
![iPadOS 16 or later](https://img.shields.io/badge/iPadOS-16%2B-black?logo=apple)
![Python 3.13 or later](https://img.shields.io/badge/Python-3.13%2B-3776AB?logo=python&logoColor=white)
![Swift 5](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)
![MCP server](https://img.shields.io/badge/MCP-server-D9541F)
[![Code health](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/epatel/ipad-client/badges/aihealth.json)](https://github.com/epatel/ai-health)
[![Made with Claude](https://img.shields.io/badge/made_with-Claude-D97757?logo=claude&logoColor=white)](https://claude.com/claude-code)

Talk with Claude Code by drawing on an iPad with an Apple Pencil. Write or sketch, press **Send**,
and Claude answers on the iPad with text and pictures that you can draw on.

## Set up once

You need a Mac with Xcode, `uv` and Claude Code, and an iPad with iPadOS 16 or later.

1. Clone this repo, and choose the team that signs the app. The team ID is on
   [developer.apple.com/account](https://developer.apple.com/account) under Membership details:

   ```sh
   echo "DEVELOPMENT_TEAM = <team ID>" > ipad/Signing.local.xcconfig
   ```

   If Xcode says that the app's ID is taken, add a line `APP_ID = <an ID of your own>`.
2. Connect the iPad by USB, and unlock it and trust the Mac. Turn on Developer Mode in its settings, under
   Privacy & Security.
3. `make device` builds the app and installs it on the iPad, through Xcode's window. With a free Apple
   developer team the app works for 7 days. Then run this again.
4. `make pair` shows a QR code. Scan it with the iPad's Camera app and tap the link. Allow the app to
   find devices on the local network.
5. `make install` makes the iPad available to Claude Code in all your projects, with the skill
   `design-board`. Keep the folder, because both are used from it.

The Mac and the iPad must be on the same network. If macOS asks, allow incoming connections.

## Use it

In any project, start Claude Code with this command and say "let's talk on the iPad":

```sh
claude --dangerously-load-development-channels server:ipad
```

Plain `claude` works too, but then Claude only sees a drawing when it is waiting for one, not each
time you press Send. In this folder, `make start` does it for you.

- The Pencil draws. Fingers scroll and zoom. Both tick checkboxes.
- Several Claude sessions can use the iPad at the same time. Each has its own stack of pages, and the
  name next to Send shows whose is open. Tap it to open another one, or to move the page there.
- The template button puts a background on the page: dots, a grid, lines, a phone, a browser and more.
  You can change it later, and your ink stays.
- The stack button next to Send sends several pages together. Claude can show several pages together too:
  the button at the top right, such as "2 of 4", steps through them.
- Claude can draw on your page too, in orange. The eye button hides and shows that.
- Claude can open a web page, also one that runs on your Mac. **Capture** makes a page of what you see,
  to draw on and send, and **Send view** sends it as it is. The globe button goes back to the web page.
  The compass button opens it in Safari. A page that runs on your Mac works there for about half a
  minute after you leave the app. Put the two apps side by side to use it for longer.
- The first time in a project, Claude offers to prepare it: a subagent looks through the project and writes
  `cards/ipad-client.md`, with how to see it running, its screens, its look and its parts. Later sessions read that
  card first. Commit it to share it. `/mcp__ipad__prepare` brings it up to date.
- Claude can open a design board: app and web screens or architecture diagrams from a folder in your project,
  in device frames, with variants side by side and earlier versions. It follows each change by itself. The Pencil
  draws right on it, and **Send view** sends what you see and stays there. Ink belongs to the version that you
  drew on: after a change it is gone, and the arrows next to "version" bring both back. Without a
  Pencil, **Draw** lets a finger or the mouse draw. Ask for it with "let's design the checkout on the board". `make board DIR=<folder>` shows
  a board in a browser without Claude. Diagrams need internet, because Mermaid is loaded from a CDN.
- After Send, a panel shows what Claude is doing. Tap it to see the earlier steps.
- When Claude Code asks for a permission on the Mac, the iPad shows what it asks. You answer on the Mac.
- The moon button switches to dark mode, and the sun button back. Hold it to follow the iPad's setting,
  as at first.
- Drawings from all projects are saved in `drawings/` in this folder.
- `make pair NEW=1` makes a new key, for example if someone else saw the QR code.
- To remove it from your projects: `make uninstall`

## License

MIT. See [LICENSE](LICENSE).
