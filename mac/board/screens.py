"""The files behind a board: which are screens, and their earlier versions."""

import dataclasses
import html
import os
import pathlib
import re
import urllib.parse

from . import ink

KINDS = (".html", ".mmd")
SIZES = {
    "phone": (390, 844),
    "tablet": (820, 1180),
    "tablet-wide": (1180, 820),
    "browser": (1280, 800),
    "diagram": (1000, 1000),
}
HISTORY = ".history"
MAX_VERSIONS = 50
MAX_FILES = 2000
SKIPPED = {"node_modules"}


@dataclasses.dataclass(frozen=True)
class Screen:
    """`checkout/B.html` is variant B of the screen checkout. `login.html` has no variant."""

    name: str
    variant: str
    file: str  # within the folder

    @property
    def address(self):
        return urllib.parse.quote("/" + "/".join(filter(None, (self.name, self.variant))))

    @property
    def label(self):
        return " · ".join(filter(None, (self.name, self.variant)))


def is_hidden(name):
    """Hidden files are never served. Those with _ are, but they are parts of screens and not screens."""
    return name.startswith(".") or name in SKIPPED


def list_files(folder):
    """Each file in the folder with what changes when it is written."""
    files = {}
    for place, folders, names in os.walk(folder):
        folders[:] = [name for name in folders if not is_hidden(name)]
        for name in names:
            path = pathlib.Path(place, name)
            if is_hidden(name) or not path.is_file():
                continue
            stat = path.stat()
            files[path.relative_to(folder).as_posix()] = (stat.st_mtime_ns, stat.st_size)
        if len(files) > MAX_FILES:
            raise ValueError(f"{folder} has more than {MAX_FILES} files. Use a folder for designs only.")
    return files


def is_screen(path):
    is_part = any(part.startswith("_") for part in path.parts)
    return path.suffix in KINDS and len(path.parts) <= 2 and not is_part


def find_screens(files):
    screens = []
    for file in sorted(files, key=str.lower):
        path = pathlib.PurePosixPath(file)
        if not is_screen(path):
            continue
        name, variant = (path.parts[0], path.stem) if len(path.parts) == 2 else (path.stem, "")
        screens.append(Screen(name, variant, file))
    return screens


def describe(screen, source):
    """The frame around the screen, and its title if it has one."""
    if screen.file.endswith(".mmd"):
        return "diagram", ""
    frame = re.search(r"""<meta\s+name=["']?frame["']?\s+content=["']?([\w-]+)""", source, re.I)
    title = re.search(r"<title>(.*?)</title>", source, re.I | re.S)
    return (
        frame[1] if frame and frame[1] in SIZES else "phone",
        html.unescape(title[1]).strip() if title else "",
    )


class History:
    """Numbered copies of each screen, in a hidden folder that git ignores."""

    def __init__(self, folder):
        self.folder = folder
        self.place = folder / HISTORY

    def place_of(self, screen):
        return self.place / screen.name / screen.variant

    def make_place(self, screen):
        place = self.place_of(screen)
        place.mkdir(parents=True, exist_ok=True)
        (self.place / ".gitignore").write_text("*\n")
        return place

    def _copies(self, screen):
        place = self.place_of(screen)
        suffix = pathlib.PurePosixPath(screen.file).suffix
        return {int(path.stem): path for path in place.glob(f"*{suffix}") if path.stem.isdecimal()}

    def numbers(self, screen):
        return sorted(self._copies(screen))

    def path(self, screen, number):
        return self._copies(screen).get(number)

    def save(self, screen):
        """Keep the screen as it is now. Returns False if the last copy is the same."""
        content = (self.folder / screen.file).read_bytes()
        copies = self._copies(screen)
        last = max(copies, default=0)
        if last and copies[last].read_bytes() == content:
            return False
        place = self.make_place(screen)
        suffix = pathlib.PurePosixPath(screen.file).suffix
        (place / f"{last + 1:03}{suffix}").write_bytes(content)
        self._forget_oldest(screen)
        return True

    def _forget_oldest(self, screen):
        copies = self._copies(screen)
        oldest = sorted(copies)[:-MAX_VERSIONS]
        for number in oldest:
            copies.pop(number).unlink()
        if oldest:
            kept = [*copies.values(), self.folder / screen.file]
            ink.forget(self.place_of(screen), {ink.name_content(path.read_bytes()) for path in kept})
