"""Show a board without Claude: python -m board <folder>"""

import sys
import threading

from . import Board

if len(sys.argv) != 2:
    sys.exit("Give one folder with designs.")
try:
    board = Board(sys.argv[1])
except (OSError, ValueError) as e:
    sys.exit(str(e))
print(f"{board.url}  (Ctrl-C stops it)", flush=True)
try:
    threading.Event().wait()
except KeyboardInterrupt:
    board.close()
