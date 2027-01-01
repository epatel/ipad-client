"""The HTML of a board: the page around the screens, and what each screen gets for free."""

import dataclasses
import html
import pathlib
import string
import urllib.parse

from . import screens

STATIC = pathlib.Path(__file__).with_name("static")
PAGE = string.Template((STATIC / "page.html").read_text())
DIAGRAM = string.Template((STATIC / "diagram.html").read_text())


def link(address, label, current=False, **query):
    query = {key: value for key, value in query.items() if value}
    target = address + (f"?{urllib.parse.urlencode(query)}" if query else "")
    mark = ' aria-current="page"' if current else ""
    return f'<a href="{html.escape(target)}"{mark}>{html.escape(label)}</a>'


@dataclasses.dataclass(frozen=True)
class View:
    """What an address of the board asks for."""

    name: str = ""
    variant: str = ""
    theme: str = ""  # empty is light
    version: int = 0  # 0 is the file as it is now

    @classmethod
    def at(cls, address):
        parts = urllib.parse.urlsplit(address)
        query = dict(urllib.parse.parse_qsl(parts.query))
        name, _, variant = urllib.parse.unquote(parts.path).strip("/").partition("/")
        version = query.get("version", "")
        return cls(
            name, variant,
            theme="dark" if query.get("theme") == "dark" else "",
            version=int(version) if version.isdecimal() else 0,
        )


class Page:
    """One view of the board: all screens, the variants of one, or a single one."""

    def __init__(self, watcher, view):
        self.watcher = watcher
        self.name, self.theme, self.version = view.name, view.theme, view.version
        self.all = watcher.screens
        self.siblings = [screen for screen in self.all if screen.name == view.name]
        self.shown = self.siblings if view.name else self.all
        if view.variant:
            self.shown = [screen for screen in self.siblings if screen.variant == view.variant]
        self.single = self.shown[0] if view.name and len(self.shown) == 1 else None

    def path_of(self, screen):
        """The file to show: the version that was asked for, or the screen as it is now."""
        return self.watcher.history.path(screen, self.version) or self.watcher.folder / screen.file

    @property
    def is_missing(self):
        return bool(self.name) and not self.shown

    def render(self):
        return PAGE.substitute(
            title=html.escape(self.single.label if self.single else self.name or "Board"),
            theme=self.theme or "light",
            state=len(self.watcher.changes),
            view="single" if self.single else "variants" if self.name else "all",
            bar=self._bar(),
            rows=self._rows() or '<p class="empty">No screens yet. They appear here as soon as there are files.</p>',
        )

    def _bar(self):
        parts = [f"<nav>{link('/', 'All', not self.name, theme=self.theme)}{self._variants()}</nav>"]
        if self.single:
            parts.append(self._versions())
        here = self.single.address if self.single else urllib.parse.quote(f"/{self.name}")
        other = "" if self.theme else "dark"
        parts.append(link(here, "Dark" if other else "Light", theme=other, version=self.version))
        return "".join(parts)

    def _variants(self):
        if not self.name:
            return ""
        links = [link(urllib.parse.quote(f"/{self.name}"), self.name, self.shown == self.siblings, theme=self.theme)]
        if len(self.siblings) > 1:
            links += [
                link(screen.address, screen.variant or "–", screen == self.single, theme=self.theme)
                for screen in self.siblings
                if screen.variant
            ]
        return "".join(links)

    def _versions(self):
        numbers = self.watcher.history.numbers(self.single)
        if len(numbers) < 2:
            return ""
        at = numbers.index(self.version) if self.version in numbers else len(numbers) - 1

        def step(to, label):
            if not 0 <= to < len(numbers):
                return f"<span>{label}</span>"
            newest = to == len(numbers) - 1
            return link(self.single.address, label, theme=self.theme, version=0 if newest else numbers[to])

        return f'<nav class="versions">{step(at - 1, "‹")}<b>version {numbers[at]}</b>{step(at + 1, "›")}</nav>'

    def _rows(self):
        names = dict.fromkeys(screen.name for screen in self.shown)
        return "".join(
            f'<section class="row">{"".join(self._figure(s) for s in self.shown if s.name == name)}</section>'
            for name in names
        )

    def _figure(self, screen):
        path = self.path_of(screen)
        frame, title = screens.describe(screen, path.read_text(errors="replace"))
        width, height = screens.SIZES[frame]
        query = {key: value for key, value in (("theme", self.theme), ("version", self.version)) if value}
        source = f"/_files/{urllib.parse.quote(screen.file)}?{urllib.parse.urlencode(query)}"
        about = f" <span>{html.escape(title)}</span>" if title else ""
        return (
            f'<figure class="{frame}" style="--w:{width};--h:{height}">'
            f"<figcaption>{link(screen.address, screen.label, theme=self.theme)}{about}</figcaption>"
            f'<div class="device"><iframe src="{html.escape(source)}" data-file="{html.escape(screen.file)}"'
            f' data-address="{html.escape(screen.address)}" title="{html.escape(screen.label)}"></iframe></div>'
            f"</figure>"
        )


def screen_page(file, source, theme):
    """A screen as the browser gets it. Whole documents work too: browsers merge a second <html> and <head>."""
    start = (
        f'<!doctype html><html data-theme="{theme or "light"}"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width">'
        '<link rel="stylesheet" href="/_board/base.css"><link rel="stylesheet" href="/_files/theme.css">'
    )
    if file.endswith(".mmd"):
        return start + DIAGRAM.substitute(source=html.escape(source), look="dark" if theme else "neutral")
    return start + source
