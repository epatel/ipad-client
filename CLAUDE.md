# ipad-client

Lets the user talk with Claude Code by drawing on an iPad with an Apple Pencil, and lets Claude
answer on it. A Python MCP server on the Mac (run with `uv`) talks to a SwiftUI and PencilKit app
over the local network.

## Commands

- Menu: `make`
- Test: `make test` (server only: `make test_mac`; app only, in the simulator: `make test_app`)
- Test server and app together in the simulator: `make e2e`
- Install the app on the connected iPad: `make device`. Do this after each change in `ipad/`.
- Run: `make start`

`mac/` is the Python MCP server, `ipad/` the Swift app. A change in `mac/` takes effect after a
restart of Claude Code. New Swift files need no change to the Xcode project: it follows the folders.

## Code health

- Before committing, run `aihealth delta` and fix new or worsened smells it reports in code you
  touched (exit code 1 = health degraded).
- `aihealth scan .` gives an overview of the codebase.
- Install once per person (needs Python 3.11+), v0.10.0:
  `uv tool install "git+https://github.com/epatel/ai-health@1e84e2788f3c2e715f6c7f25623e5a276b062e4f"`

## Cards

@CARDS.md

### Architecture
- [architecture](cards/architecture.md) — changing an MCP tool, the design board, a message between Mac and iPad, pairing or encryption, page layout, or how Send reaches Claude

### Testing
- [testing-the-app](cards/testing-the-app.md) — checking a change to the app in the simulator or on a real iPad, or simulating pen input

When you commit a change that adds non-obvious logic, settles an architectural choice,
or makes a card above wrong, update or add the card in that commit and keep this index
in sync. Proposed diffs and answers need no card edits. Cards stay self-contained: no
card links to another.
