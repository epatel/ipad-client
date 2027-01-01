"""A board that shows screen designs and diagrams from a folder in a browser, and follows each change.

It does not depend on the iPad: `python -m board <folder>` shows it in any browser on this computer.
"""

from .web import Board

__all__ = ["Board"]
