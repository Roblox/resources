"""Joyful pirouette played when two skaters bump into each other.

A crouch and little hop with the arms flung up, three fast revolutions on the left skate with the
arms overhead and the right foot drawn up to the knee, then the arms open wide and the skater
settles back into a neutral stance so regular skating blends back in. It plays over locomotion
while the character keeps travelling, so the spin moves across the ice.

Three full turns end on the opposite quaternion sign from the start, so this clip can't loop
seamlessly and is written without Blender's cycle modifier.
"""

import idle_fidgets
from idle_fidgets import Fidget

_ARMS_UP = {
    "r_arm": (15, 155, 0),
    "l_arm": (15, 155, 0),
    "r_elbow": 12,
    "l_elbow": 12,
    "r_wrist": (0, 0, -10),
    "l_wrist": (0, 0, -10),
}
_SPINNING = {
    "support": "left",
    "pin_left": (-0.3, 0.0),
    "chest": (6, 0, 0),
    "head": (12, 0, 0),
    "l_hip": (6, 0, 0),
    "l_knee": -8,
    "r_hip": (50, -40, 35),
    "r_knee": -110,
    "r_toe": -40,
    **_ARMS_UP,
}

PIROUETTE = Fidget(
    "ContactPirouette",
    80,
    (
        (8, {"root": (-8, 0, 0), "chest": (-6, 0, 0), "l_hip": (22, 0, 0), "r_hip": (22, 0, 0), "l_knee": -38,
             "r_knee": -38, "r_arm": (0, 25, -30), "l_arm": (0, 25, -30), "r_elbow": 20, "l_elbow": 20}),
        (14, {"support": "air", "lift": 0.35, "root": (2, 40, 0), "chest": (6, 0, 0), "head": (10, 0, 0),
              "l_knee": -6, "r_knee": -20, "l_toe": -30, "r_toe": -35, **_ARMS_UP}),
        (20, {**_SPINNING, "root": (-2, 140, 0)}),
        (25, {**_SPINNING, "root": (-2, 260, 0)}),
        (30, {**_SPINNING, "root": (-2, 380, 0)}),
        (35, {**_SPINNING, "root": (-2, 500, 0)}),
        (40, {**_SPINNING, "root": (-2, 620, 0)}),
        (45, {**_SPINNING, "root": (-2, 740, 0)}),
        (50, {**_SPINNING, "root": (-2, 860, 0)}),
        (55, {**_SPINNING, "root": (-2, 980, 0)}),
        (61, {**_SPINNING, "root": (-2, 1080, 0), "r_arm": (20, 120, 0), "l_arm": (20, 120, 0)}),
        (67, {"root": (0, 1080, 0), "chest": (8, 0, 0), "head": (10, 0, 0), "l_hip": (10, 0, 0), "r_hip": (10, 0, 0),
              "l_knee": -18, "r_knee": -18, "r_arm": (10, 95, 0), "l_arm": (10, 95, 0), "r_elbow": 10, "l_elbow": 10}),
        (73, {"root": (0, 1080, 0), "l_hip": (3, 0, 0), "r_hip": (3, 0, 0), "l_knee": -6, "r_knee": -6,
              "r_arm": (8, 40, 0), "l_arm": (8, 40, 0), "r_elbow": 12, "l_elbow": 12}),
    ),
    priority="Action2",
    cyclic=False,
)

MOVES = (PIROUETTE,)
MOVES_BY_ACTION = {m.action: m for m in MOVES}


def build_all():
    return idle_fidgets.write_fidgets(MOVES)
