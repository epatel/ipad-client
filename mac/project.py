"""What Claude should know about the project it works in, before it uses the iPad there.

It is a card in the project, so that it is shared with the team and every session starts with it.
"""

import os
import pathlib

CARD = pathlib.PurePath("cards", "ipad-client.md")
MAX_CARD = 20_000  # characters. A longer one is no longer a card
BRIEF = pathlib.Path(__file__).with_name("prepare.md")


def folder():
    return pathlib.Path(os.environ.get("CLAUDE_PROJECT_DIR") or os.getcwd()).resolve()


def read_card(project):
    """The card, or an empty text if the project is not prepared."""
    try:
        return (project / CARD).read_text(errors="replace")[:MAX_CARD].strip()
    except (FileNotFoundError, NotADirectoryError):
        return ""


def brief(project):
    """The task for the subagent that prepares the project, or looks at it again."""
    return BRIEF.read_text().replace("{project}", str(project)).replace("{card}", str(project / CARD))
