---
name: design-board
description: Iterate with the user on the design of app or web screens, or on a system architecture, as plain HTML and Mermaid files that a ready-made board frames, compares and reloads live, on the iPad or in a browser. Use when the user wants to design, sketch, mock up, compare or redesign a screen, flow or architecture before or instead of writing the real code.
---

# Design on the board

The `open_board` tool of the `ipad` MCP server is the viewer. Its description lists the files and frames.
Do not build a viewer, device frame, variant switcher, dark mode switch or reload of your own.

## The loop

1. Put the designs in `designs/` in the project, unless it has a place for them.
2. Look at the project first. If it has colors, fonts or components, copy their values into `theme.css`, light
   and dark, so that the designs look like the product. If it has none, choose a direction that fits the
   subject and set it there.
3. Write the first files, then call `open_board`. For an open question, make 2 or 3 variants that differ in
   structure, not in color. Say in each `<title>` what it tries. For a clear request, make one.
4. Call `wait_for_drawing`. The user draws on the board and presses Send view, or Capture. The answer
   names the files in the picture, and the marks on it are edits to those files. Marks disappear from the board when
   you change that file, so handle all of them, and say which you left out. An address with `?version=3` is an earlier version: the user may want it back.
5. Edit the files in place. The board reloads, so do not call `open_board` again. Then wait again.
6. When the user picks a variant, delete the others and go on with that one. Ask before deleting a variant
   that they did not turn down.

Without the iPad, give the user the address that `open_board` returns, and let them answer in the chat.

## Screens

- Use realistic content, with long names and an empty or error state where that matters.
- Change only what was asked. Keep the names of files, because the user refers to them.
- On a phone, keep the top 54 and the bottom 34 pixels free of controls.
- Make things that get tapped at least 44 pixels high.
- Write plain HTML and CSS. Use the variables of the theme instead of fixed colors, so that dark mode works.
- A screen needs JavaScript only if the behavior is what you are designing.

## Architectures

- One question for each diagram: the parts, one flow, or where it runs. Use several files instead of one big one.
- Prefer at most about 12 boxes, because the whole diagram must be readable at once on the iPad.
- The frame is square. Start with `flowchart TB`: a long row from left to right gets too small to read.
- Name boxes as the code does, and label arrows with what goes over them.
- For alternatives, use variants: `sync/queue.mmd` and `sync/polling.mmd`.

## When it is approved

The file is then the specification. Build the real thing from it with the project's own components, and do not
paste the HTML into an app that is not made of HTML. Keep the approved file unless the user wants it gone.
