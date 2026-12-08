"""Skating stroke cycles for the R15 rig: a walk, run and sprint per style.

Poses are written in Roblox joint space, the same space as a Roblox Pose.CFrame:
  pitch  rotates about the joint's X axis (+ swings a limb forward, - bends a knee)
  yaw    rotates about Y (+ turns toward the character's left)
  roll   rotates about Z (+ lifts a right-side limb outward)
Tables describe the first half of the cycle, where the right leg pushes and the left leg skates,
using right-side values. The second half mirrors everything onto the other side. Each table has
five keys spread evenly across that half.

A style's walk and run share the same length and key timing because Roblox's Animate script plays
walk and run together (blended by speed) at their authored rate between roughly 7 and 14 studs/sec.
Walk is the run blended toward the style's neutral posture.

A style's sprint also shares the run's length and key timing: the game blends it in over the run
while Shift is held, keeping the two tracks at the same point of the stride.

Run inside Blender with this folder on sys.path:
    import skate_cycles; skate_cycles.build_all()
"""

import math
from dataclasses import dataclass

import bpy
from bpy_extras import anim_utils
from mathutils import Matrix, Vector

import r15_rig

FRAME_RATE = 30
KEY_COUNT = 5  # keys per half cycle

# Push leg (right in the first half): on the ice at the first two keys, extended at the third,
# lifted behind in the glide at the fourth, and swinging back under the body at the fifth.
# Arms are (forward swing, raise, pitch): raise lifts the arm out to the side, pitch swings it
# forward (+) or back (-), and forward then turns it about the vertical axis.
GRACEFUL = {
    "root_shift": [0.10, 0.30, 0.36, 0.30, 0.12],  # studs toward the skating leg
    "root_pitch": [-9, -13, -13, -6, -9],  # forward lean from the hips
    "root_roll": [1, 5, 6, 4, 1],  # lean over the skating leg
    "root_yaw": [0, -7, -11, -10, -3],  # pushing hip opens back
    "chest_yaw": [2, 8, 12, 10, 4],  # shoulders relative to travel; + brings the right shoulder forward
    "chest_roll": [1, 4, 5, 4, 1],  # shoulders tilt with the lean
    "chest_lift": [4, 4, 4, 6, 4],
    "head_pitch": [3, 3, 3, 5, 3],
    "push_hip": [(4, -8, 4), (-12, -30, 22), (-20, -38, 26), (-46, -30, 14), (12, -10, 3)],
    "push_knee": [-32, -22, -3, -4, -42],  # starting guess; see Style.push_foot
    "push_edge": [4, 12, 8, 0, 0],  # inside-edge tilt while the blade pushes
    "push_toe": [None, None, None, -50, -12],  # None: keep the foot level on the ice
    "skate_hip": [(24, 0, -2), (32, 2, -4), (34, 2, -4), (14, 0, -2), (24, 0, -1)],
    "skate_knee": [-44, -62, -66, -24, -46],
    "push_arm": [(16, 56), (0, 60), (-10, 64), (-4, 74), (14, 60)],
    "push_elbow": [14, 12, 10, 10, 16],
    "push_wrist": [-6, -14, -20, -4, 0],
    "skate_arm": [(20, 56), (36, 54), (46, 54), (38, 68), (18, 58)],
    "skate_elbow": [14, 20, 26, 16, 14],
    "skate_wrist": [-8, -2, -4, -16, -8],
}

# Power stroking: lower and leaning into the push, longer extensions, and the arms dropped from
# their carriage into a fuller swing, the pushing side's arm going back as the leg drives out.
GRACEFUL_SPRINT = {
    "root_shift": [0.12, 0.36, 0.44, 0.36, 0.14],
    "root_pitch": [-18, -22, -22, -15, -18],
    "root_roll": [1, 6, 8, 5, 1],
    "root_yaw": [0, -9, -14, -12, -4],
    "chest_yaw": [3, 11, 16, 13, 5],
    "chest_roll": [1, 5, 6, 5, 1],
    "chest_lift": [4, 4, 4, 6, 4],
    "head_pitch": [6, 6, 6, 8, 6],
    "push_hip": [(12, -8, 4), (-2, -34, 26), (-12, -44, 32), (-52, -32, 16), (20, -10, 3)],
    "push_knee": [-40, -26, -3, -4, -52],
    "push_edge": [4, 14, 10, 0, 0],
    "push_toe": [None, None, None, -45, -12],
    "skate_hip": [(38, 0, -2), (46, 2, -4), (48, 2, -5), (28, 0, -2), (38, 0, -1)],
    "skate_knee": [-58, -76, -80, -36, -60],
    "push_arm": [(12, 42, -5), (6, 44, -30), (0, 46, -50), (4, 46, -28), (12, 42, 5)],
    "push_elbow": [16, 14, 12, 12, 18],
    "push_wrist": [-6, -12, -16, -4, 0],
    "skate_arm": [(14, 42, 15), (18, 40, 35), (22, 38, 50), (18, 42, 30), (14, 42, 5)],
    "skate_elbow": [18, 24, 28, 20, 16],
    "skate_wrist": [-8, -2, -4, -12, -8],
}

GRACEFUL_NEUTRAL = {
    "root_shift": 0.0,
    "root_pitch": -3,
    "root_roll": 0,
    "root_yaw": 0,
    "chest_yaw": 0,
    "chest_roll": 0,
    "chest_lift": 3,
    "head_pitch": 2,
    "push_hip": (0, -6, 2),
    "push_knee": -16,
    "push_edge": 0,
    "push_toe": -10,
    "skate_hip": (8, 0, -1),
    "skate_knee": -16,
    "push_arm": (14, 46),
    "push_elbow": 12,
    "push_wrist": -6,
    "skate_arm": (14, 46),
    "skate_elbow": 12,
    "skate_wrist": -6,
}

# Long-track racer: deep crouch with a flat back, long sideways pushes, and a pendulum arm swing
# that carries the pushing side's arm high behind while the other swings under the chest.
SPEED = {
    "root_shift": [0.12, 0.36, 0.46, 0.38, 0.14],
    "root_pitch": [-34, -36, -36, -32, -34],
    "root_roll": [1, 5, 7, 5, 1],
    "root_yaw": [0, -5, -8, -7, -2],
    "chest_yaw": [0, 4, 6, 5, 1],
    "chest_roll": [0, 2, 3, 2, 0],
    "chest_lift": [-14, -14, -14, -12, -14],
    "head_pitch": [-6, -6, -6, -6, -6],
    "push_hip": [(70, -10, 6), (58, -24, 26), (44, -30, 40), (30, -20, 14), (72, -8, 4)],
    "push_knee": [-90, -60, -10, -70, -110],
    "push_edge": [4, 14, 10, 0, 0],
    "push_toe": [None, None, None, -10, -5],
    "skate_hip": [(78, 0, -2), (84, 2, -4), (86, 2, -5), (76, 0, -3), (78, 0, -2)],
    "skate_knee": [-88, -96, -98, -84, -90],
    "push_arm": [(0, 10, -20), (0, 12, -55), (0, 14, -85), (0, 12, -50), (0, 10, 0)],
    "push_elbow": [8, 6, 4, 6, 10],
    "push_wrist": [0, -4, -8, -4, 0],
    "skate_arm": [(0, -12, 20), (0, -16, 45), (0, -18, 60), (0, -14, 35), (0, -10, 5)],
    "skate_elbow": [20, 26, 30, 24, 18],
    "skate_wrist": [0, 4, 6, 4, 0],
}

# Flat out: lower still, wider pushes, and both arms in a full pendulum swing.
SPEED_SPRINT = {
    "root_shift": [0.14, 0.42, 0.54, 0.44, 0.16],
    "root_pitch": [-40, -42, -42, -38, -40],
    "root_roll": [1, 6, 9, 6, 1],
    "root_yaw": [0, -6, -10, -8, -2],
    "chest_yaw": [0, 6, 9, 7, 2],
    "chest_roll": [0, 3, 4, 3, 0],
    "chest_lift": [-12, -12, -12, -10, -12],
    "head_pitch": [-6, -6, -6, -6, -6],
    "push_hip": [(78, -10, 6), (64, -26, 30), (54, -34, 46), (32, -22, 16), (80, -8, 4)],
    "push_knee": [-96, -64, -10, -80, -120],
    "push_edge": [4, 16, 12, 0, 0],
    "push_toe": [None, None, None, -10, -5],
    "skate_hip": [(86, 0, -2), (92, 2, -4), (94, 2, -5), (84, 0, -3), (86, 0, -2)],
    "skate_knee": [-96, -104, -106, -92, -98],
    "push_arm": [(0, 10, -10), (0, 12, -70), (0, 14, -110), (0, 12, -65), (0, 10, 10)],
    "push_elbow": [8, 6, 4, 6, 10],
    "push_wrist": [0, -4, -8, -4, 0],
    "skate_arm": [(0, -12, 30), (0, -18, 60), (0, -20, 80), (0, -16, 50), (0, -10, 15)],
    "skate_elbow": [20, 26, 30, 24, 18],
    "skate_wrist": [0, 4, 6, 4, 0],
}

SPEED_NEUTRAL = {
    **GRACEFUL_NEUTRAL,
    "root_pitch": -20,
    "chest_lift": -8,
    "head_pitch": -4,
    "push_hip": (40, -6, 3),
    "push_knee": -50,
    "push_toe": -8,
    "skate_hip": (42, 0, -1),
    "skate_knee": -50,
    "push_arm": (0, 8, -10),
    "push_elbow": 8,
    "push_wrist": 0,
    "skate_arm": (0, -8, 10),
    "skate_elbow": 16,
    "skate_wrist": 0,
}

# Relaxed rink skater: upright with soft knees, short quick pushes, arms loose at the sides
# swinging opposite the legs like a walk.
CASUAL = {
    "root_shift": [0.06, 0.16, 0.18, 0.14, 0.06],
    "root_pitch": [-4, -6, -6, -3, -4],
    "root_roll": [1, 3, 3, 2, 1],
    "root_yaw": [0, -4, -6, -5, -2],
    "chest_yaw": [1, 5, 8, 6, 2],
    "chest_roll": [0, 1, 2, 1, 0],
    "chest_lift": [2, 2, 2, 3, 2],
    "head_pitch": [1, 1, 1, 2, 1],
    "push_hip": [(4, -6, 3), (-6, -20, 12), (-12, -26, 16), (-20, -20, 8), (8, -8, 2)],
    "push_knee": [-26, -18, -4, -10, -36],
    "push_edge": [3, 8, 5, 0, 0],
    "push_toe": [None, None, None, -20, -8],
    "skate_hip": [(16, 0, -1), (20, 1, -2), (20, 1, -2), (12, 0, -1), (16, 0, -1)],
    "skate_knee": [-30, -38, -38, -22, -32],
    "push_arm": [(0, 14, 4), (0, 15, -12), (0, 16, -22), (0, 15, -14), (0, 14, 2)],
    "push_elbow": [22, 18, 14, 18, 24],
    "push_wrist": [0, 0, 0, 0, 0],
    "skate_arm": [(0, 14, 10), (0, 13, 22), (0, 12, 30), (0, 13, 20), (0, 14, 8)],
    "skate_elbow": [24, 30, 36, 30, 24],
    "skate_wrist": [0, 0, 0, 0, 0],
}

# Hurrying: leaning in with bent knees and quicker, wider pushes, arms pumping with bent elbows.
CASUAL_SPRINT = {
    "root_shift": [0.08, 0.22, 0.26, 0.20, 0.08],
    "root_pitch": [-12, -15, -15, -10, -12],
    "root_roll": [1, 4, 5, 3, 1],
    "root_yaw": [0, -6, -9, -7, -2],
    "chest_yaw": [2, 8, 12, 9, 3],
    "chest_roll": [0, 2, 3, 2, 0],
    "chest_lift": [0, 0, 0, 1, 0],
    "head_pitch": [4, 4, 4, 5, 4],
    "push_hip": [(10, -6, 3), (-4, -26, 16), (-8, -32, 22), (-28, -24, 10), (16, -8, 2)],
    "push_knee": [-34, -22, -4, -14, -44],
    "push_edge": [3, 10, 7, 0, 0],
    "push_toe": [None, None, None, -25, -8],
    "skate_hip": [(26, 0, -1), (32, 1, -2), (33, 1, -3), (22, 0, -1), (26, 0, -1)],
    "skate_knee": [-42, -52, -54, -32, -44],
    "push_arm": [(0, 12, 10), (0, 14, -25), (0, 15, -45), (0, 14, -25), (0, 12, 5)],
    "push_elbow": [60, 55, 50, 55, 60],
    "push_wrist": [0, 0, 0, 0, 0],
    "skate_arm": [(0, 12, 15), (0, 12, 40), (0, 11, 55), (0, 12, 35), (0, 12, 10)],
    "skate_elbow": [60, 70, 80, 70, 60],
    "skate_wrist": [0, 0, 0, 0, 0],
}

CASUAL_NEUTRAL = {
    **GRACEFUL_NEUTRAL,
    "push_arm": (0, 12, 0),
    "push_elbow": 20,
    "push_wrist": 0,
    "skate_arm": (0, 12, 0),
    "skate_elbow": 20,
    "skate_wrist": 0,
}

# Ice-dance showpiece: deep pushes into a near-horizontal arabesque glide with an arched back,
# the pushing side's arm sweeping out behind while the other reaches high overhead.
SHOWTIME = {
    "root_shift": [0.10, 0.34, 0.40, 0.30, 0.12],
    "root_pitch": [-8, -14, -14, -20, -8],
    "root_roll": [1, 6, 7, 5, 1],
    "root_yaw": [0, -9, -14, -12, -3],
    "chest_yaw": [3, 12, 18, 14, 5],
    "chest_roll": [1, 5, 7, 6, 2],
    "chest_lift": [4, 6, 6, 14, 5],
    "head_pitch": [4, 4, 5, 10, 4],
    "push_hip": [(4, -10, 4), (-14, -32, 24), (-24, -40, 28), (-58, -34, 16), (14, -12, 3)],
    "push_knee": [-32, -22, -3, -2, -44],
    "push_edge": [4, 12, 8, 0, 0],
    "push_toe": [None, None, None, -60, -15],
    "skate_hip": [(26, 0, -2), (36, 2, -4), (38, 2, -4), (26, 0, -2), (26, 0, -1)],
    "skate_knee": [-48, -70, -72, -28, -50],
    "push_arm": [(10, 50), (-10, 62), (-30, 78), (-36, 96), (6, 64)],
    "push_elbow": [16, 12, 8, 6, 18],
    "push_wrist": [-8, -18, -26, -6, 0],
    "skate_arm": [(20, 50), (40, 72), (54, 100), (44, 136), (18, 70)],
    "skate_elbow": [16, 22, 26, 14, 16],
    "skate_wrist": [-10, -4, -8, -24, -10],
}

# Big lunging strides with the arms sweeping wide like wings, back arched through the glide.
SHOWTIME_SPRINT = {
    "root_shift": [0.12, 0.40, 0.48, 0.36, 0.14],
    "root_pitch": [-20, -26, -26, -32, -20],
    "root_roll": [1, 7, 9, 6, 1],
    "root_yaw": [0, -11, -17, -14, -4],
    "chest_yaw": [4, 15, 22, 17, 6],
    "chest_roll": [1, 6, 8, 7, 2],
    "chest_lift": [4, 6, 6, 14, 5],
    "head_pitch": [6, 6, 7, 12, 6],
    "push_hip": [(10, -10, 4), (-8, -36, 28), (-18, -46, 34), (-64, -36, 18), (20, -12, 3)],
    "push_knee": [-40, -26, -3, -4, -50],
    "push_edge": [4, 14, 10, 0, 0],
    "push_toe": [None, None, None, -60, -15],
    "skate_hip": [(38, 0, -2), (48, 2, -4), (50, 2, -5), (36, 0, -2), (38, 0, -1)],
    "skate_knee": [-62, -84, -86, -40, -64],
    "push_arm": [(15, 86), (-15, 88), (-45, 90), (-60, 94), (5, 86)],
    "push_elbow": [14, 10, 6, 6, 16],
    "push_wrist": [-8, -18, -26, -6, 0],
    "skate_arm": [(25, 86), (50, 88), (70, 90), (60, 100), (20, 86)],
    "skate_elbow": [14, 18, 22, 12, 14],
    "skate_wrist": [-10, -4, -8, -24, -10],
}

SHOWTIME_NEUTRAL = {**GRACEFUL_NEUTRAL, "push_arm": (14, 50), "skate_arm": (14, 50)}

# How the push foot meets the ice at each key: ("contact", _) solves the knee so the blade sits on
# the ice; ("hip" | "knee", clearance) lifts the free foot at least that high by raising the leg
# behind or bending the knee further.
EXTENDED_RECOVERY = (("contact", 0.0), ("contact", 0.0), ("contact", 0.0), ("hip", 0.10), ("knee", 0.12))


@dataclass(frozen=True)
class Style:
    cycle: int  # frames per full cycle; even so the mirrored half starts on a whole frame
    run: dict
    neutral: dict
    run_action: str
    walk_action: str
    push_foot: tuple = EXTENDED_RECOVERY
    walk_amount: float = 0.5
    walk_arm_amount: float = 0.6
    sprint: dict = None
    sprint_action: str = None

    @property
    def half(self):
        return self.cycle // 2

    @property
    def keys(self):
        return tuple(round(self.half * k / KEY_COUNT) for k in range(KEY_COUNT))


STYLES = {
    "Graceful": Style(
        70,
        GRACEFUL,
        GRACEFUL_NEUTRAL,
        "SkateRun",
        "SkateWalk",
        sprint=GRACEFUL_SPRINT,
        sprint_action="SkateSprint_Graceful",
    ),
    "Speed": Style(
        66,
        SPEED,
        SPEED_NEUTRAL,
        "SkateRun_Speed",
        "SkateWalk_Speed",
        push_foot=(("contact", 0.0), ("contact", 0.0), ("contact", 0.0), ("knee", 0.10), ("knee", 0.10)),
        sprint=SPEED_SPRINT,
        sprint_action="SkateSprint_Speed",
    ),
    "Casual": Style(
        50,
        CASUAL,
        CASUAL_NEUTRAL,
        "SkateRun_Casual",
        "SkateWalk_Casual",
        push_foot=(("contact", 0.0), ("contact", 0.0), ("contact", 0.0), ("hip", 0.08), ("knee", 0.10)),
        sprint=CASUAL_SPRINT,
        sprint_action="SkateSprint_Casual",
    ),
    "Showtime": Style(
        90,
        SHOWTIME,
        SHOWTIME_NEUTRAL,
        "SkateRun_Showtime",
        "SkateWalk_Showtime",
        push_foot=(("contact", 0.0), ("contact", 0.0), ("contact", 0.0), ("hip", 0.15), ("knee", 0.15)),
        sprint=SHOWTIME_SPRINT,
        sprint_action="SkateSprint_Showtime",
    ),
}

HEAD_LEVELING = 0.85  # how much the head cancels torso tilt


def style_of_action(action_name):
    for style in STYLES.values():
        if action_name in (style.run_action, style.walk_action, style.sprint_action):
            return style
    raise KeyError(action_name)


def _lerp(a, b, t):
    if a is None or b is None:
        return b if a is None else a
    if isinstance(b, tuple):
        return tuple(_lerp(x, y, t) for x, y in zip(a, b))
    return a + (b - a) * t


def _padded_arms(params):
    """Arm tuples may omit pitch; pad them so walk blending lines up component by component."""
    padded = dict(params)
    for name in ("push_arm", "skate_arm"):
        value = padded[name]
        if isinstance(value, list):
            padded[name] = [tuple(v) + (0,) * (3 - len(v)) for v in value]
        else:
            padded[name] = tuple(value) + (0,) * (3 - len(value))
    return padded


def walk_params(style):
    run = _padded_arms(style.run)
    neutral = _padded_arms(style.neutral)
    params = {}
    for name, run_values in run.items():
        arm_part = "arm" in name or "elbow" in name or "wrist" in name
        amount = style.walk_arm_amount if arm_part else style.walk_amount
        params[name] = [_lerp(neutral[name], v, amount) for v in run_values]
    params["push_toe"] = [None if v is None else _lerp(neutral["push_toe"], v, 0.8) for v in run["push_toe"]]
    return params


def rot(pitch=0.0, yaw=0.0, roll=0.0):
    """Rx(pitch) @ Rz(roll) @ Ry(yaw): twist about the limb first, then raise, then swing."""
    return (
        Matrix.Rotation(math.radians(pitch), 4, "X")
        @ Matrix.Rotation(math.radians(roll), 4, "Z")
        @ Matrix.Rotation(math.radians(yaw), 4, "Y")
    )


def arm_rot(forward, raise_, pitch=0.0):
    """Right arm raised out to the side, swung forward/back, then turned about the vertical axis."""
    return (
        Matrix.Rotation(math.radians(forward), 4, "Y")
        @ Matrix.Rotation(math.radians(pitch), 4, "X")
        @ Matrix.Rotation(math.radians(raise_), 4, "Z")
    )


MIRROR = Matrix.Diagonal((-1.0, 1.0, 1.0, 1.0))
_JOINT_OF = {part1: (part0, Vector(c0), Vector(c1)) for _j, part0, part1, c0, c1 in r15_rig.JOINTS}
_ORDER = [j[2] for j in r15_rig.JOINTS]
_PART_POS, _, _ = r15_rig.rest_layout()
GROUND_Y = -r15_rig.ground_offset(_PART_POS)


def mirror_side(name):
    if name.startswith("Left"):
        return "Right" + name[4:]
    if name.startswith("Right"):
        return "Left" + name[5:]
    return name


def mirrored(pose):
    return {mirror_side(name): MIRROR @ m @ MIRROR for name, m in pose.items()}


def forward_kinematics(pose):
    """World (HumanoidRootPart-relative) matrices of every part for a Roblox-space pose."""
    world = {"HumanoidRootPart": Matrix.Identity(4)}
    for part in _ORDER:
        part0, c0, c1 = _JOINT_OF[part]
        transform = pose.get(part, Matrix.Identity(4))
        world[part] = world[part0] @ Matrix.Translation(c0) @ transform @ Matrix.Translation(-c1)
    return world


def lowest_point(world, part):
    sx, sy, sz = r15_rig.PART_SIZES[part]
    corners = [Vector((x * sx / 2, -sy / 2, z * sz / 2)) for x in (-1, 1) for z in (-1, 1)]
    return min((world[part] @ c).y for c in corners)


def level_foot(shin, toe=0.0, edge=0.0):
    """Ankle rotation that keeps the foot flat on the ice (keeping its heading), then points/tilts it."""
    shin = shin.to_3x3()
    forward = shin @ Vector((0.0, 0.0, -1.0))
    heading = math.atan2(-forward.x, -forward.z)
    desired = (
        Matrix.Rotation(heading, 3, "Y")
        @ Matrix.Rotation(math.radians(toe), 3, "X")
        @ Matrix.Rotation(math.radians(edge), 3, "Z")
    )
    return (shin.inverted() @ desired).to_4x4()


def _bisect(f, above, below, iterations=40):
    """Value between *above* (f > 0) and *below* (f <= 0) where f crosses zero, clamped to the ends."""
    if f(below) > 0.0:
        return below
    if f(above) <= 0.0:
        return above
    for _ in range(iterations):
        mid = (above + below) / 2
        if f(mid) > 0.0:
            above = mid
        else:
            below = mid
    return (above + below) / 2


def half_pose(p, k, push_foot):
    """Roblox-space joint transforms for key *k* of the right-push half."""
    shift = p["root_shift"][k]
    pose = {
        "LowerTorso": rot(p["root_pitch"][k], p["root_yaw"][k], p["root_roll"][k]),
        "UpperTorso": rot(p["chest_lift"][k], p["chest_yaw"][k] - p["root_yaw"][k], p["chest_roll"][k] - p["root_roll"][k]),
        "RightUpperLeg": rot(*p["push_hip"][k]),
        "RightLowerLeg": rot(p["push_knee"][k]),
        "LeftUpperLeg": MIRROR @ rot(*p["skate_hip"][k]) @ MIRROR,
        "LeftLowerLeg": rot(p["skate_knee"][k]),
        "RightUpperArm": arm_rot(*p["push_arm"][k]),
        "RightLowerArm": rot(p["push_elbow"][k]),
        "RightHand": rot(roll=p["push_wrist"][k]),
        "LeftUpperArm": MIRROR @ arm_rot(*p["skate_arm"][k]) @ MIRROR,
        "LeftLowerArm": rot(p["skate_elbow"][k]),
        "LeftHand": rot(roll=-p["skate_wrist"][k]),
    }

    world = forward_kinematics(pose)
    chest = world["UpperTorso"].to_3x3()
    level_head = (chest.inverted() @ Matrix.Rotation(math.radians(p["head_pitch"][k]), 3, "X")).to_quaternion()
    pose["Head"] = Matrix.Identity(3).to_quaternion().slerp(level_head, HEAD_LEVELING).to_matrix().to_4x4()

    pose["LeftFoot"] = level_foot(world["LeftLowerLeg"])
    world = forward_kinematics(pose)
    drop = GROUND_Y - lowest_point(world, "LeftFoot")
    pose["LowerTorso"] = Matrix.Translation((-shift, drop, 0.0)) @ pose["LowerTorso"]

    hip_pitch, hip_yaw, hip_roll = p["push_hip"][k]
    knee = p["push_knee"][k]

    def push_foot_height(hip_pitch, knee):
        pose["RightUpperLeg"] = rot(hip_pitch, hip_yaw, hip_roll)
        pose["RightLowerLeg"] = rot(knee)
        shin = forward_kinematics(pose)["RightLowerLeg"]
        toe = p["push_toe"][k]
        if toe is None:
            pose["RightFoot"] = level_foot(shin, edge=p["push_edge"][k])
        else:
            pose["RightFoot"] = rot(toe)
        return lowest_point(forward_kinematics(pose), "RightFoot") - GROUND_Y

    mode, clearance = push_foot[k]
    if mode == "contact":
        knee = _bisect(lambda x: push_foot_height(hip_pitch, x), -130.0, 0.0)
    elif push_foot_height(hip_pitch, knee) < clearance:
        if mode == "hip":
            hip_pitch = _bisect(lambda x: push_foot_height(x, knee) - clearance, -80.0, hip_pitch)
        else:
            knee = _bisect(lambda x: push_foot_height(hip_pitch, x) - clearance, -140.0, knee)
    push_foot_height(hip_pitch, knee)

    world = forward_kinematics(pose)
    report = {
        "drop": round(drop, 3),
        "push_hip_pitch": round(hip_pitch, 1),
        "push_knee": round(knee, 1),
        "skate_foot": round(lowest_point(world, "LeftFoot") - GROUND_Y, 3),
        "push_foot": round(lowest_point(world, "RightFoot") - GROUND_Y, 3),
    }
    return pose, report


def cycle_keys(p, style):
    """(frame, pose) pairs for a full cycle, ending with a copy of frame 0 so the loop closes."""
    p = _padded_arms(p)
    keys, reports = [], []
    for k, frame in enumerate(style.keys):
        pose, report = half_pose(p, k, style.push_foot)
        keys.append((frame, pose))
        keys.append((frame + style.half, mirrored(pose)))
        reports.append(report)
    keys.sort(key=lambda item: item[0])
    keys.append((style.cycle, keys[0][1]))
    return keys, reports


def joint_to_bone(arm):
    """Per-bone rotation C with Roblox joint transform T = C @ basis @ C^-1."""
    to_roblox = r15_rig.ROBLOX_TO_BLENDER.transposed()
    return {b.name: to_roblox @ b.matrix_local.to_3x3() for b in arm.data.bones}


def write_action(arm, name, keys, cyclic=True):
    """Key *keys* ((frame, Roblox-space pose) pairs) into a fresh action. Consecutive keys must be
    less than 180 degrees apart per joint; larger turns (like spins) need intermediate keys."""
    old = bpy.data.actions.get(name)
    if old:
        bpy.data.actions.remove(old)
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    arm.animation_data_create()
    arm.animation_data.action = action

    conversion = joint_to_bone(arm)
    for pb in arm.pose.bones:
        pb.location = (0.0, 0.0, 0.0)
        pb.rotation_quaternion = (1.0, 0.0, 0.0, 0.0)

    previous = {}
    for frame, pose in keys:
        for bone_name, transform in pose.items():
            pb = arm.pose.bones[bone_name]
            c = conversion[bone_name]
            basis_rot = c.transposed() @ transform.to_3x3() @ c
            quat = basis_rot.to_quaternion()
            last = previous.get(bone_name)
            if (quat.w < 0.0) if last is None else (quat.dot(last) < 0.0):
                quat.negate()
            previous[bone_name] = quat.copy()
            pb.rotation_quaternion = quat
            pb.keyframe_insert("rotation_quaternion", frame=frame, group=bone_name)
            if bone_name == "LowerTorso":
                pb.location = c.transposed() @ transform.to_translation()
                pb.keyframe_insert("location", frame=frame, group=bone_name)

    channelbag = anim_utils.action_get_channelbag_for_slot(action, arm.animation_data.action_slot)
    for fcurve in channelbag.fcurves:
        for point in fcurve.keyframe_points:
            point.interpolation = "BEZIER"
            point.handle_left_type = "AUTO_CLAMPED"
            point.handle_right_type = "AUTO_CLAMPED"
        if cyclic and not any(m.type == "CYCLES" for m in fcurve.modifiers):
            fcurve.modifiers.new("CYCLES")
        fcurve.update()
    return action


def show(style_name, walk=False, sprint=False):
    """Put a style's cycle on the main rig and fit the timeline to one loop."""
    style = STYLES[style_name]
    arm = bpy.data.objects[r15_rig.ARMATURE_NAME]
    name = style.sprint_action if sprint else style.walk_action if walk else style.run_action
    action = bpy.data.actions[name]
    arm.animation_data.action = action
    arm.animation_data.action_slot = action.slots[0]
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 0, style.cycle - 1
    scene.frame_set(0)


def build_all(styles=None, show_style="Graceful"):
    arm = bpy.data.objects[r15_rig.ARMATURE_NAME]
    reports = {}
    for style_name in styles or STYLES:
        style = STYLES[style_name]
        run_keys, reports[style.run_action] = cycle_keys(style.run, style)
        walk_keys, reports[style.walk_action] = cycle_keys(walk_params(style), style)
        write_action(arm, style.run_action, run_keys)
        write_action(arm, style.walk_action, walk_keys)
        if style.sprint:
            sprint_keys, reports[style.sprint_action] = cycle_keys(style.sprint, style)
            write_action(arm, style.sprint_action, sprint_keys)
    show(show_style)
    return reports
