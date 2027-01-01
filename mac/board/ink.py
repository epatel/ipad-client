"""What the user drew on the screens of a board.

Ink belongs to the exact content that it was drawn on. So it does not end up in the wrong place when the
design changes, and it is back when the user looks at the earlier version.
"""

import hashlib
import json
import re


def name_content(data):
    return hashlib.sha256(data).hexdigest()[:16]


def _path(place, content):
    return place / f"ink-{content}.json"


def load(place, content):
    try:
        return json.loads(_path(place, content).read_text())
    except FileNotFoundError:
        return []


def save(place, content, strokes):
    """Replace all strokes on this content."""
    if not re.fullmatch("[0-9a-f]{16}", content) or not isinstance(strokes, list):
        raise ValueError("not ink")
    if strokes:
        _path(place, content).write_text(json.dumps(strokes))
    else:
        _path(place, content).unlink(missing_ok=True)


def forget(place, kept):
    """Remove the ink on content that is gone."""
    paths = {_path(place, content) for content in kept}
    for path in place.glob("ink-*.json"):
        if path not in paths:
            path.unlink()
