# testing-the-app

How to test the iPad app without a person holding the Pencil, and what only a person can test.

## In the simulator

- `make e2e` starts the real server. `mac/e2e.py` plays Claude Code, and the UI test in
  `ipad/UITests/` plays the user: it ticks a box, draws a line and presses Send. The test has its own
  key, so it never reaches an iPad that is paired with this Mac.
- The simulator shares the network of the Mac, so `localhost` there is the Mac itself. To test the
  tunnel anyway, the web server of the test listens on `::1` and the app asks for `127.0.0.1`.
- Another simulator: `make test_app SIMULATOR="iPad Air 13-inch (M3)"`.
- A finger draws in the simulator, because it has no Pencil. On an iPad only the Pencil draws.
- A UI test draws with `coordinate.press(forDuration: 0.05, thenDragTo:)`, and zooms with
  `paper.pinch(withScale:velocity:)`.
- Debug builds take the key from the environment variable `CLAUDE_DRAW_KEY`. `xcodebuild` passes a
  variable to the test only if its name starts with `TEST_RUNNER_`, and removes that prefix.
- To see the screenshots of a test, add `-resultBundlePath <path>`, then run
  `xcrun xcresulttool export attachments --path <path> --output-path <folder>`.
- `python3 mac/e2e.py --keep ...` keeps the received drawings. Compare them with the screenshots.

After a change to `PaperView.swift`, check that the ink stays in place on the content below it: when
zoomed in, after rotation, and after turning the page and back. PencilKit moves the ink by itself, and
our code moves the content.

## On the iPad

The app must run on iPadOS 16: the user's iPad is a first-generation 12.9-inch iPad Pro, which gets no
later version. So do not use `@Observable` or other API from iPadOS 17. The simulators here are newer
and do not show such a problem at run time, but the compiler does.

`make device` lets the Xcode window install the app, with AppleScript. The command line tools can't:
`devicectl` lists an iPad with iPadOS 16 as `unavailable`, and `xcodebuild test` refuses it with "Logic
Testing Unavailable". `xcrun xctrace list devices` shows its real state. If it is "Unknown" there,
unplug the iPad and plug it in again. The first time, Xcode copies about 3 GB of support files from it.

A person must test these, because the simulator cannot show them:

- drawing on the design board with the Pencil while a finger scrolls it: the simulator has only fingers, and
  its newer WebKit does not show the gaps that iPadOS 16 leaves in some SVG curves
- Pencil pressure, tilt and palm rejection, and scrolling and ticking with a finger
- pairing with the Camera app, and the question about the local network
- locking the iPad for a minute while Claude shows a page: the page must appear after unlocking
