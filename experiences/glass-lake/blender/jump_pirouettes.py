"""Jumping pirouettes for the R15 rig, one per skating style, played when the skater jumps.

Each clip starts at takeoff, spins in the air, lands at LAND_FRAME, glides out of the landing and
settles into the neutral stance so skating blends back in. The game eases gravity while the skater
is airborne and plays the clip so LAND_FRAME meets the ice. The takeoff frame keeps the lowest foot
on the ice; after that the hips stay at their standing height ("free" support in
idle_fidgets.build_pose), because the jump itself carries the character up.

Shape keys set the body's positions; the turn is added on top as root yaw, easing in after takeoff
and out before the landing. Spins are counter-clockwise like the other pirouettes, landing on the
right skate (except Casual's two-footed landing).

Key specs use idle_fidgets.build_pose; the root's yaw is ignored and comes from the spin instead.
"""

from dataclasses import dataclass

import bpy

import idle_fidgets
import r15_rig
import skate_cycles as sc

LAND_FRAME = 22  # the game times playback so this frame meets the ice
SPIN_KEY_STEP = 2  # frames between turn keys; keeps each step well under 180 degrees
SPIN_RAMP = 0.2  # fraction of the turn spent speeding up, and again slowing down


@dataclass(frozen=True)
class JumpSpin:
    action: str
    length: int  # frames at 30 fps
    turns: int
    spin: tuple  # first and last frame of the turn
    keys: tuple  # (frame, spec) shape keys
    priority: str = "Action3"
    cyclic: bool = False  # the landing doesn't lead back into the takeoff


def spin_progress(u):
    """Fraction of the turn done at *u* (0 to 1): even acceleration, a steady middle, even braking."""
    r = SPIN_RAMP
    if u <= 0.0:
        return 0.0
    if u >= 1.0:
        return 1.0
    if u < r:
        return u * u / (2 * r * (1 - r))
    if u > 1 - r:
        return 1 - (1 - u) ** 2 / (2 * r * (1 - r))
    return (u - r / 2) / (1 - r)


def _zero_like(value):
    return tuple(0 for _ in value) if isinstance(value, tuple) else 0


def _blend(a, b, t):
    """Spec between shape keys *a* and *b*; modes (support, contact) come from *a*."""
    out = {}
    for name in set(a) | set(b):
        va, vb = a.get(name), b.get(name)
        present = va if va is not None else vb
        if isinstance(present, (str, bool)):
            out[name] = va if name in a else vb
            continue
        va = _zero_like(present) if va is None else va
        vb = _zero_like(present) if vb is None else vb
        if isinstance(present, tuple):
            out[name] = tuple(x + (y - x) * t for x, y in zip(va, vb))
        else:
            out[name] = va + (vb - va) * t
    return out


def _shape_at(keys, frame):
    for (f0, a), (f1, b) in zip(keys, keys[1:]):
        if frame == f0:
            return dict(a)
        if f0 < frame < f1:
            return _blend(a, b, (frame - f0) / (f1 - f0))
    return dict(keys[-1][1])


def jump_keys(jump):
    """(frame, Roblox-space pose) pairs and per-frame foot reports for a jump spin."""
    shapes = (*jump.keys, (jump.length, {}))
    first, last = jump.spin
    frames = sorted({f for f, _ in shapes} | set(range(first, last + 1, SPIN_KEY_STEP)) | {last})
    keys, reports = [], {}
    for frame in frames:
        spec = _shape_at(shapes, frame)
        pitch, _yaw, roll = spec.get("root", (0, 0, 0))
        yaw = 360 * jump.turns * spin_progress((frame - first) / (last - first))
        spec["root"] = (pitch, yaw, roll)
        pose, reports[frame] = idle_fidgets.build_pose(spec)
        keys.append((frame, pose))
    return keys, reports


_CROSSED = {  # legs together, right ankle crossed over the left
    "r_hip": (8, -10, -8),
    "r_knee": -8,
    "r_toe": -40,
    "l_hip": (4, 0, 0),
    "l_knee": -4,
    "l_toe": -40,
}
_CROWN = {  # arms rounded overhead
    "r_arm": (15, 155, 0),
    "l_arm": (15, 155, 0),
    "r_elbow": 25,
    "l_elbow": 25,
    "r_wrist": (0, 0, -10),
    "l_wrist": (0, 0, -10),
}
_WIDE = {  # arms out to the sides for balance
    "r_arm": (15, 88, 0),
    "l_arm": (15, 88, 0),
    "r_elbow": 10,
    "l_elbow": 10,
    "r_wrist": (0, 0, -6),
    "l_wrist": (0, 0, -6),
}

# A single turn with the arms in a crown, opening to a classic landing: arms wide and the free leg
# stretched behind.
_GRACEFUL_AIR = {"support": "free", "root": (0, 0, 0), "chest": (6, 0, 0), "head": (8, 0, 0), **_CROSSED, **_CROWN}
_GRACEFUL_LANDED = {
    "support": "right",
    "root": (-8, 0, 3),
    "chest": (8, 0, 0),
    "head": (8, 0, 0),
    "r_hip": (26, 0, 0),
    "r_knee": -44,
    "l_hip": (-40, 0, 12),
    "l_knee": -2,
    "l_toe": -50,
    **_WIDE,
}
GRACEFUL = JumpSpin(
    "JumpPirouette_Graceful",
    45,
    1,
    (1, 20),
    (
        (0, {"support": "air", "root": (-4, 0, 0), "chest": (4, 0, 0), "head": (4, 0, 0), "l_hip": (-4, 0, 2),
             "l_knee": -4, "l_toe": -35, "r_hip": (45, -10, 4), "r_knee": -55, "r_toe": -20,
             "r_arm": (25, 75, 35), "l_arm": (25, 75, 35), "r_elbow": 25, "l_elbow": 25}),
        (4, _GRACEFUL_AIR),
        (16, _GRACEFUL_AIR),
        (19, {"support": "free", "chest": (6, 0, 0), "head": (8, 0, 0), "r_hip": (14, 0, 2), "r_knee": -18,
              "r_toe": -20, "l_hip": (-12, 0, 6), "l_knee": -6, "l_toe": -40, "r_arm": (15, 115, 0),
              "l_arm": (15, 115, 0), "r_elbow": 18, "l_elbow": 18}),
        (LAND_FRAME, _GRACEFUL_LANDED),
        (30, {**_GRACEFUL_LANDED, "root": (-5, 0, 2), "chest": (10, 0, 0), "r_hip": (16, 0, 0), "r_knee": -24,
              "l_hip": (-38, 0, 10), "r_arm": (15, 84, 0), "l_arm": (15, 84, 0)}),
        (38, {"chest": (4, 0, 0), "l_hip": (6, 0, 0), "r_hip": (6, 0, 0), "l_knee": -12, "r_knee": -12,
              "r_arm": (10, 45, 0), "l_arm": (10, 45, 0), "r_elbow": 12, "l_elbow": 12}),
    ),
)

# A tight double with the arms hugged to the chest, landing low in the racer's crouch with the
# free leg out to the side and the arms mid-swing.
_SPEED_AIR = {
    "support": "free",
    "root": (0, 0, 0),
    "chest": (2, 0, 0),
    "head": (4, 0, 0),
    **_CROSSED,
    "r_arm": (45, 15, 40),
    "l_arm": (45, 15, 40),
    "r_elbow": 115,
    "l_elbow": 115,
}
_SPEED_LANDED = {
    "support": "right",
    "root": (-28, 0, 2),
    "chest": (-8, 0, 0),
    "head": (-4, 0, 0),
    "r_hip": (60, 0, 0),
    "r_knee": -80,
    "l_hip": (-10, -20, 38),
    "l_knee": -24,
    "l_toe": -10,
    "r_arm": (0, 14, -60),
    "r_elbow": 6,
    "l_arm": (0, -14, 40),
    "l_elbow": 24,
}
SPEED = JumpSpin(
    "JumpPirouette_Speed",
    44,
    2,
    (1, 20),
    (
        (0, {"support": "air", "root": (-10, 0, 0), "chest": (-4, 0, 0), "l_hip": (-2, 0, 2), "l_knee": -10,
             "l_toe": -35, "r_hip": (55, -10, 4), "r_knee": -70, "r_toe": -20, "r_arm": (35, 30, 40),
             "l_arm": (35, 30, 40), "r_elbow": 60, "l_elbow": 60}),
        (4, _SPEED_AIR),
        (17, _SPEED_AIR),
        (20, {"support": "free", "root": (-10, 0, 0), "chest": (-4, 0, 0), "r_hip": (30, 0, 2), "r_knee": -40,
              "r_toe": -15, "l_hip": (-6, -10, 14), "l_knee": -10, "l_toe": -20, "r_arm": (0, 20, -30),
              "l_arm": (0, 0, 20), "r_elbow": 10, "l_elbow": 20}),
        (LAND_FRAME, _SPEED_LANDED),
        (30, {**_SPEED_LANDED, "root": (-24, 0, 1), "r_hip": (50, 0, 0), "r_knee": -66, "l_hip": (-4, -16, 30),
              "l_knee": -40, "r_arm": (0, 10, -30), "l_arm": (0, -10, 20)}),
        (37, {"root": (-12, 0, 0), "l_hip": (20, 0, 0), "r_hip": (20, 0, 0), "l_knee": -30, "r_knee": -30,
              "r_arm": (0, 10, 0), "l_arm": (0, 10, 0), "r_elbow": 10, "l_elbow": 10}),
    ),
)

# A loose single with the knees tucked up and the arms out, landing on both feet with a little
# wobble before settling.
_CASUAL_AIR = {
    "support": "free",
    "root": (-6, 0, 0),
    "chest": (-4, 0, 0),
    "l_hip": (45, 0, 6),
    "l_knee": -80,
    "l_toe": -20,
    "r_hip": (45, 0, 6),
    "r_knee": -80,
    "r_toe": -20,
    "r_arm": (10, 55, 10),
    "l_arm": (10, 55, 10),
    "r_elbow": 40,
    "l_elbow": 40,
}
CASUAL = JumpSpin(
    "JumpPirouette_Casual",
    42,
    1,
    (1, 19),
    (
        (0, {"support": "air", "root": (-2, 0, 0), "chest": (2, 0, 0), "l_hip": (-2, 0, 2), "l_knee": -8,
             "l_toe": -30, "r_hip": (30, -6, 3), "r_knee": -40, "r_toe": -20, "r_arm": (0, 30, 30),
             "l_arm": (0, 30, 30), "r_elbow": 30, "l_elbow": 30}),
        (4, _CASUAL_AIR),
        (15, _CASUAL_AIR),
        (19, {"support": "free", "l_hip": (12, 0, 4), "r_hip": (12, 0, 4), "l_knee": -20, "r_knee": -20,
              "l_toe": -15, "r_toe": -15, "r_arm": (10, 60, 0), "l_arm": (10, 60, 0), "r_elbow": 30,
              "l_elbow": 30}),
        (LAND_FRAME, {"root": (-6, 0, 0), "chest": (-2, 0, 3), "l_hip": (26, 0, 4), "r_hip": (26, 0, 4),
                      "l_knee": -40, "r_knee": -40, "r_arm": (10, 90, 10), "l_arm": (10, 70, -10),
                      "r_elbow": 20, "l_elbow": 20}),
        (27, {"root": (-3, 0, 2), "chest": (0, 0, -5), "l_hip": (14, 0, 4), "r_hip": (14, 0, 4), "l_knee": -24,
              "r_knee": -24, "r_arm": (10, 70, -10), "l_arm": (10, 95, 10), "r_elbow": 20, "l_elbow": 20}),
        (32, {"root": (-2, 0, -1), "chest": (0, 0, 4), "l_hip": (10, 0, 3), "r_hip": (10, 0, 3), "l_knee": -16,
              "r_knee": -16, "r_arm": (10, 80, 5), "l_arm": (10, 75, 0), "r_elbow": 20, "l_elbow": 20}),
        (37, {"l_hip": (4, 0, 2), "r_hip": (4, 0, 2), "l_knee": -8, "r_knee": -8, "r_arm": (5, 30, 0),
              "l_arm": (5, 30, 0), "r_elbow": 20, "l_elbow": 20}),
    ),
)

# A double with the arms stretched high, opening into a star: back arched, the right arm up, the
# left sweeping out behind and the free leg lifted high, held through the glide.
_SHOWTIME_AIR = {
    "support": "free",
    "root": (0, 0, 0),
    "chest": (8, 0, 0),
    "head": (10, 0, 0),
    **_CROSSED,
    "r_arm": (10, 165, 0),
    "l_arm": (10, 165, 0),
    "r_elbow": 10,
    "l_elbow": 10,
    "r_wrist": (0, 0, -12),
    "l_wrist": (0, 0, -12),
}
_SHOWTIME_STAR = {
    "support": "right",
    "root": (-12, 0, 3),
    "chest": (14, 0, 0),
    "head": (12, 0, 0),
    "r_hip": (28, 0, 0),
    "r_knee": -46,
    "l_hip": (-55, 0, 12),
    "l_toe": -60,
    "r_arm": (15, 150, 0),
    "l_arm": (-20, 92, -15),
    "r_elbow": 8,
    "l_elbow": 8,
    "r_wrist": (0, 0, -10),
    "l_wrist": (0, 0, -10),
}
SHOWTIME = JumpSpin(
    "JumpPirouette_Showtime",
    50,
    2,
    (1, 20),
    (
        (0, {"support": "air", "root": (-6, 0, 0), "chest": (8, 0, 0), "head": (6, 0, 0), "l_hip": (-4, 0, 2),
             "l_knee": -4, "l_toe": -40, "r_hip": (50, -10, 4), "r_knee": -45, "r_toe": -30,
             "r_arm": (20, 110, 20), "l_arm": (20, 110, 20), "r_elbow": 15, "l_elbow": 15}),
        (4, _SHOWTIME_AIR),
        (17, _SHOWTIME_AIR),
        (20, {"support": "free", "chest": (10, 0, 0), "head": (10, 0, 0), "r_hip": (14, 0, 2), "r_knee": -16,
              "r_toe": -20, "l_hip": (-25, 0, 8), "l_knee": -6, "l_toe": -45, "r_arm": (15, 150, 0),
              "l_arm": (-10, 95, -10), "r_elbow": 8, "l_elbow": 8}),
        (LAND_FRAME, _SHOWTIME_STAR),
        (32, {**_SHOWTIME_STAR, "root": (-16, 0, 3), "chest": (16, 0, 0), "head": (14, 0, 0), "r_hip": (22, 0, 0),
              "r_knee": -30, "l_hip": (-62, 0, 12)}),
        (42, {"chest": (6, 0, 0), "l_hip": (6, 0, 0), "r_hip": (6, 0, 0), "l_knee": -12, "r_knee": -12,
              "r_arm": (10, 60, 0), "l_arm": (10, 60, 0), "r_elbow": 12, "l_elbow": 12}),
    ),
)

JUMPS = (GRACEFUL, SPEED, CASUAL, SHOWTIME)
JUMPS_BY_ACTION = {j.action: j for j in JUMPS}


def build_all():
    arm = bpy.data.objects[r15_rig.ARMATURE_NAME]
    previous = arm.animation_data.action
    reports = {}
    for jump in JUMPS:
        keys, reports[jump.action] = jump_keys(jump)
        sc.write_action(arm, jump.action, keys, cyclic=jump.cyclic)
    arm.animation_data.action = previous
    arm.animation_data.action_slot = previous.slots[0]
    return reports
