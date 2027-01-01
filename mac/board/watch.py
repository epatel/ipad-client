"""Notices changes in the folder of a board."""

import threading
import time

from . import screens

INTERVAL = 0.3
SETTLED = 2  # seconds without a change before a version is kept, so a row of edits becomes one


class Watcher:
    """Numbers the changes, so that a browser that was away can ask for what it missed."""

    def __init__(self, folder):
        self.folder = folder
        self.history = screens.History(folder)
        self.files = screens.list_files(folder)
        self.changes = []  # sets of files. An empty one: only a version was added
        self._changed = threading.Condition()
        self._unsaved = {screen.file for screen in self.screens}
        self._last_change = 0
        self._stopped = threading.Event()
        self._thread = threading.Thread(target=self._watch, daemon=True)
        self._thread.start()

    @property
    def screens(self):
        return screens.find_screens(self.files)

    @property
    def is_stopped(self):
        return self._stopped.is_set()

    def _watch(self):
        while not self._stopped.wait(INTERVAL):
            try:
                self._look()
            except (OSError, ValueError):
                pass  # a file disappeared while looking, so look again

    def _look(self):
        files = screens.list_files(self.folder)
        changed = {file for file, _ in files.items() ^ self.files.items()}
        if changed:
            self.files = files
            self._unsaved |= changed
            self._last_change = time.monotonic()
            self._tell(changed)
        elif self._unsaved and time.monotonic() - self._last_change > SETTLED:
            self._save()

    def _save(self):
        unsaved, self._unsaved = self._unsaved, set()
        saved = [self.history.save(screen) for screen in self.screens if screen.file in unsaved]
        if any(saved):
            self._tell(set())

    def _tell(self, changed):
        with self._changed:
            self.changes.append(changed)
            self._changed.notify_all()

    def wait(self, since, timeout):
        """Return the number of the last change and the files changed after `since`. None if nothing happens."""
        with self._changed:
            if not self._changed.wait_for(lambda: len(self.changes) > since or self.is_stopped, timeout):
                return None
            return len(self.changes), sorted(set().union(*self.changes[since:]))

    def stop(self):
        self._stopped.set()
        with self._changed:
            self._changed.notify_all()
        self._thread.join()  # so that nothing is written after this
