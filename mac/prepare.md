Prepare the project in {project} for working with its user on an iPad, by writing the card {card}.

Later sessions of Claude read this card before they show something on the iPad. There they sketch with the user,
show pictures, open the running app, and design screens and architecture diagrams on a board. The card must save them
from investigating the project again, so write what they need for that and nothing else.

## Investigate

Only read. Do not install, start, build or change anything in the project, except for the files named below. Start
with CLAUDE.md, AGENTS.md, README and the cards or docs they point to, then the build files, then the code. If the
card exists already, check each line of it against the project, correct it, and keep what people added by hand.

## Write the card

At most 60 lines. Leave out a section that does not apply, such as Screens for a library. Give paths from the
project's folder. Write only what you saw in a file. If something matters but you could not find it, say so in
one line under "Not known".

    # ipad-client

    How to work on this project with the user on the iPad.

    ## Project
    What it is and who uses it, in two lines. The words the project uses for its main things, as they must be
    spelled on the iPad.

    ## See it running
    The command that starts it, its address, and the ports that the page uses besides its own, for
    `open_web_page`. How to see it if it is not a web page, such as the command for a screenshot in a simulator.
    Mark commands "not tried".

    ## Screens
    The main screens: name, route if any, and file. At most 12.

    ## Look
    The files with colors, fonts and components. The frame for `open_board` that fits: phone, tablet,
    tablet-wide or browser.

    ## Designs
    The folder for `open_board`: `designs/`, unless the project has a place for designs. What is in it already.

    ## Architecture
    The main parts, at most 12, each with its folder and what it talks to. Use the names in the code, because
    they become the boxes in diagrams.

    ## Checks
    The commands to run after a change, before showing the result.

    ## Not known

Never write a password, token, key or personal detail. If one is needed to log in, name the file or the person's
part in it, such as "log in with the test user from .env.example".

## Two more files

- If the project has screens and its designs folder has no `theme.css`, write one, so that designs look like the
  product. Set --bg, --surface, --text, --muted, --accent, --on-accent, --line, --radius and --font under
  `:root`, and the dark colors under `:root[data-theme="dark"]`. Take the values from the project and name the file
  they come from in a comment. Leave out a variable that you have no value for.
- If the project has a list of its cards, such as CARDS.md or a section in CLAUDE.md, add one line for this card
  there, outside parts that a tool generates. Otherwise change no list: the iPad tools find the card.

## Answer

In at most 10 lines: which files you wrote, what you could not find, and what the user should check.
