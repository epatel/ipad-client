"""What Claude can draw on a page of the user, and how it goes to the app."""

from typing import Annotated, Literal

from pydantic import BaseModel, Field

Point = Annotated[list[float], Field(min_length=2, max_length=2, description="[x, y]")]


class Path(BaseModel):
    """A line through the points. An arrow has its head at the last point."""

    type: Literal["line", "arrow"]
    points: Annotated[list[Point], Field(min_length=2)]

    def corners(self):
        return self.points


class Shape(BaseModel):
    """An outline that fills the box."""

    type: Literal["ellipse", "rectangle"]
    box: Annotated[list[float], Field(min_length=4, max_length=4, description="[left, top, right, bottom]")]

    def corners(self):
        return [self.box[:2], self.box[2:]]


class Label(BaseModel):
    """Text that starts at the point, its top left corner. It wraps at the right side of the page."""

    type: Literal["text"]
    at: Point
    text: str

    def corners(self):
        return [self.at]


Mark = Annotated[Path | Shape | Label, Field(discriminator="type")]


def for_app(mark, top):
    """The app wants points on the page, and the picture that Claude saw can start below its top."""
    message = {"kind": mark.type, "points": [[x, y + top] for x, y in mark.corners()]}
    if isinstance(mark, Label):
        message["text"] = mark.text
    return message
