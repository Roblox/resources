"""The record every object generator returns."""
from __future__ import annotations

from dataclasses import dataclass, field

from canvas import Canvas


@dataclass
class Obj:
    canvas: Canvas
    hit: list | None = None
    kind: str = "prop"
    tags: list = field(default_factory=list)
    properties: dict = field(default_factory=dict)
