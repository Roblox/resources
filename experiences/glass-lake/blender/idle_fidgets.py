"""Idle fidgets for the R15 rig: short one-shot animations played now and then while standing still.

Each fidget starts and ends in the neutral standing pose so it blends in and out of any idle.
Key poses use Roblox joint space like skate_cycles. Left-side limbs take the values a right limb
would (raise, roll and yaw outward) and are mirrored automatically. Spec keys:
  root, chest, head, l_hip, r_hip, l_wrist, r_wrist: (pitch, yaw, roll)
  l_knee, r_knee, l_elbow, r_elbow, l_toe, r_toe: pitch
  l_arm, r_arm: (forward swing, raise, pitch) as in skate_cycles.arm_rot
  shift: (x, z) hip offset in studs
  support: "both" plants both feet flat on the ice; "left" or "right" plants only that foot; "air"
           lifts the lowest foot to `lift` studs above the ice; "free" leaves the hips at their
           standing height (plus `lift`) wherever the feet end up, for a character already airborne
  r_contact: solve the right knee so the right foot (toe angle r_toe) touches the ice
  pin_left: (x, z) where the left foot's centre stays, for pivoting on it
"""

from dataclasses import dataclass

import bpy
from mathutils import Matrix, Vector

import r15_rig
import skate_cycles as sc

HOLD = 3  # frames of neutral hold at each end so the clip eases in and out


@dataclass(frozen=True)
class Fidget:
    action: str
    length: int  # frames at 30 fps
    keys: tuple  # (frame, spec) pairs between the neutral ends
    priority: str = "Action"  # Roblox AnimationPriority name
    cyclic: bool = True  # loop in Blender for previewing; needs matching first and last rotations


def _mirror(m):
    return sc.MIRROR @ m @ sc.MIRROR


def _lowest(world, part):
    return sc.lowest_point(world, part) - sc.GROUND_Y


def build_pose(spec):
    """Roblox-space joint transforms for a key pose spec, with the planted feet on the ice."""
    g = spec.get
    pose = {
        "LowerTorso": sc.rot(*g("root", (0, 0, 0))),
        "UpperTorso": sc.rot(*g("chest", (0, 0, 0))),
        "Head": sc.rot(*g("head", (0, 0, 0))),
        "RightUpperLeg": sc.rot(*g("r_hip", (0, 0, 0))),
        "RightLowerLeg": sc.rot(g("r_knee", 0)),
        "LeftUpperLeg": _mirror(sc.rot(*g("l_hip", (0, 0, 0)))),
        "LeftLowerLeg": sc.rot(g("l_knee", 0)),
        "RightUpperArm": sc.arm_rot(*g("r_arm", (0, 0, 0))),
        "RightLowerArm": sc.rot(g("r_elbow", 0)),
        "RightHand": sc.rot(*g("r_wrist", (0, 0, 0))),
        "LeftUpperArm": _mirror(sc.arm_rot(*g("l_arm", (0, 0, 0)))),
        "LeftLowerArm": sc.rot(g("l_elbow", 0)),
        "LeftHand": _mirror(sc.rot(*g("l_wrist", (0, 0, 0)))),
    }
    support = g("support", "both")

    world = sc.forward_kinematics(pose)
    if support in ("both", "left"):
        pose["LeftFoot"] = sc.level_foot(world["LeftLowerLeg"])
    else:
        pose["LeftFoot"] = sc.rot(g("l_toe", 0))
    if support in ("both", "right"):
        pose["RightFoot"] = sc.level_foot(world["RightLowerLeg"])
    else:
        pose["RightFoot"] = sc.rot(g("r_toe", 0))
    world = sc.forward_kinematics(pose)
    planted = {"left": ("LeftFoot",), "right": ("RightFoot",), "free": ()}.get(support, ("LeftFoot", "RightFoot"))
    shift_x, shift_z = g("shift", (0.0, 0.0))
    ground = min(_lowest(world, f) for f in planted) if planted else 0.0
    offset = Vector((shift_x, g("lift", 0.0) - ground, shift_z))

    root_rotation = pose["LowerTorso"]
    pose["LowerTorso"] = Matrix.Translation(offset) @ root_rotation
    if "pin_left" in spec:
        foot = sc.forward_kinematics(pose)["LeftFoot"].to_translation()
        target_x, target_z = spec["pin_left"]
        offset += Vector((target_x - foot.x, 0.0, target_z - foot.z))
        pose["LowerTorso"] = Matrix.Translation(offset) @ root_rotation

    if g("r_contact"):

        def right_foot_height(knee):
            pose["RightLowerLeg"] = sc.rot(knee)
            return _lowest(sc.forward_kinematics(pose), "RightFoot")

        pose["RightLowerLeg"] = sc.rot(sc._bisect(right_foot_height, -130.0, 0.0))

    world = sc.forward_kinematics(pose)
    report = {"left_foot": round(_lowest(world, "LeftFoot"), 3), "right_foot": round(_lowest(world, "RightFoot"), 3)}
    return pose, report


# Rest weight on the left skate, lift the right one behind and look back at the blade, brush it
# off twice, then tap the toe pick on the ice twice and settle.
_LIFTED = {
    "support": "left",
    "shift": (-0.2, 0.0),
    "root": (-6, -10, 4),
    "chest": (-10, -22, -4),
    "head": (-28, -30, 0),
    "l_hip": (10, 0, 0),
    "l_knee": -14,
    "r_hip": (-8, -10, 6),
    "r_knee": -100,
    "r_toe": -25,
    "r_arm": (0, 18, -35),
    "r_elbow": 25,
    "l_arm": (10, 50, 0),
    "l_elbow": 15,
}
_TAP = {
    "support": "left",
    "shift": (-0.18, 0.0),
    "root": (-3, -4, 3),
    "chest": (-4, -8, -3),
    "head": (-22, -8, 0),
    "l_hip": (8, 0, 0),
    "l_knee": -12,
    "r_hip": (-14, -8, 3),
    "r_knee": -45,
    "r_toe": -50,
    "r_arm": (0, 14, -5),
    "r_elbow": 12,
    "l_arm": (5, 30, 0),
    "l_elbow": 12,
}
BLADE_CHECK = Fidget(
    "IdleBladeCheck",
    100,
    (
        (12, {"shift": (-0.12, 0.0), "root": (0, 0, 3), "chest": (0, 0, -3), "l_hip": (4, 0, 0), "l_knee": -8,
              "r_hip": (4, 0, 0), "r_knee": -10, "l_arm": (0, 12, 0), "r_arm": (0, 10, 0)}),
        (24, _LIFTED),
        (36, {**_LIFTED, "head": (-30, -33, 0), "r_arm": (0, 20, -45), "r_elbow": 40}),
        (44, {**_LIFTED, "r_arm": (0, 18, -30), "r_elbow": 20}),
        (52, {**_LIFTED, "head": (-30, -33, 0), "r_arm": (0, 20, -45), "r_elbow": 40}),
        (60, {**_TAP, "head": (-18, -10, 0), "r_hip": (-6, -6, 3), "r_toe": -30}),
        (68, {**_TAP, "r_contact": True}),
        (74, _TAP),
        (80, {**_TAP, "r_contact": True}),
        (90, {"shift": (-0.06, 0.0), "l_knee": -6, "r_knee": -6, "l_hip": (3, 0, 0), "r_hip": (3, 0, 0),
              "head": (-5, 0, 0), "l_arm": (0, 8, 0), "r_arm": (0, 8, 0)}),
    ),
)

# Cup the hands at the mouth, rub them together, blow into them, shiver, and drop the arms.
_HANDS = {
    "l_knee": -8,
    "r_knee": -8,
    "l_hip": (4, 0, 0),
    "r_hip": (4, 0, 0),
    "chest": (-8, 0, 0),
    "head": (-6, 0, 0),
    "r_arm": (35, 0, 50),
    "l_arm": (35, 0, 50),
    "r_elbow": 100,
    "l_elbow": 100,
}
_RUB_A = {**_HANDS, "r_arm": (35, 0, 54), "r_elbow": 95, "l_arm": (35, 0, 46), "l_elbow": 105}
_RUB_B = {**_HANDS, "r_arm": (35, 0, 46), "r_elbow": 105, "l_arm": (35, 0, 54), "l_elbow": 95}
_BLOW = {**_HANDS, "r_arm": (38, 0, 53), "l_arm": (38, 0, 53), "r_elbow": 106, "l_elbow": 106}
WARM_HANDS = Fidget(
    "IdleWarmHands",
    110,
    (
        (14, _HANDS),
        (20, _RUB_A),
        (25, _RUB_B),
        (30, _RUB_A),
        (35, _RUB_B),
        (40, _RUB_A),
        (45, _RUB_B),
        (54, {**_BLOW, "chest": (-3, 0, 0), "head": (-2, 0, 0)}),
        (64, {**_BLOW, "chest": (-12, 0, 0), "head": (-10, 0, 0)}),
        (70, {**_BLOW, "chest": (-10, 0, 3), "root": (0, 0, -1)}),
        (74, {**_BLOW, "chest": (-10, 0, -3), "root": (0, 0, 1)}),
        (78, {**_BLOW, "chest": (-10, 0, 3), "root": (0, 0, -1)}),
        (82, {**_BLOW, "chest": (-10, 0, -3), "root": (0, 0, 1)}),
        (86, {**_BLOW, "chest": (-8, 0, 0)}),
        (98, {"l_knee": -4, "r_knee": -4, "l_hip": (2, 0, 0), "r_hip": (2, 0, 0), "chest": (-3, 0, 0),
              "r_arm": (10, 8, 15), "l_arm": (10, 8, 15), "r_elbow": 30, "l_elbow": 30}),
    ),
)

# Wind up with the arms wide, pull into a two-revolution spin on the left skate with the right foot
# drawn up to the knee, then open out into a finishing pose with the arms raised.
_SPINNING = {
    "support": "left",
    "pin_left": (-0.3, 0.0),
    "chest": (2, 10, 0),
    "head": (4, 0, 0),
    "l_hip": (6, 0, 0),
    "l_knee": -10,
    "r_hip": (50, -40, 35),
    "r_knee": -110,
    "r_toe": -40,
    "r_arm": (40, 0, 70),
    "l_arm": (40, 0, 70),
    "r_elbow": 110,
    "l_elbow": 110,
}
_FINISH = {
    "support": "left",
    "pin_left": (-0.3, 0.0),
    "root": (-4, 720, 0),
    "chest": (6, 0, 0),
    "head": (8, 0, 0),
    "l_knee": -8,
    "r_hip": (-20, -30, 10),
    "r_toe": -55,
    "r_contact": True,
    "r_arm": (20, 150, 0),
    "l_arm": (20, 150, 0),
    "r_elbow": 8,
    "l_elbow": 8,
    "r_wrist": (0, 0, -10),
    "l_wrist": (0, 0, -10),
}
SPIN = Fidget(
    "IdleSpin",
    104,
    (
        (12, {"root": (-4, -25, 0), "chest": (0, -20, 0), "head": (0, 15, 0), "l_hip": (16, 0, 0), "l_knee": -24,
              "r_hip": (16, 0, 0), "r_knee": -24, "r_arm": (-25, 80, 0), "l_arm": (35, 80, 0),
              "r_elbow": 10, "l_elbow": 10}),
        (22, {**_SPINNING, "root": (-2, 30, 0), "r_arm": (10, 60, 0), "l_arm": (10, 60, 0), "r_elbow": 40, "l_elbow": 40}),
        (28, {**_SPINNING, "root": (-2, 110, 0)}),
        (34, {**_SPINNING, "root": (-2, 200, 0)}),
        (40, {**_SPINNING, "root": (-2, 290, 0)}),
        (46, {**_SPINNING, "root": (-2, 380, 0)}),
        (52, {**_SPINNING, "root": (-2, 470, 0)}),
        (58, {**_SPINNING, "root": (-2, 560, 0)}),
        (64, {**_SPINNING, "root": (-2, 650, 0)}),
        (72, {**_SPINNING, "root": (-3, 720, 0), "r_arm": (10, 60, 0), "l_arm": (10, 60, 0), "r_elbow": 30, "l_elbow": 30}),
        (80, _FINISH),
        (90, {**_FINISH, "chest": (8, 0, 0), "head": (10, 0, 0)}),
    ),
)

FIDGETS = (BLADE_CHECK, WARM_HANDS, SPIN)
FIDGETS_BY_ACTION = {f.action: f for f in FIDGETS}


def fidget_keys(fidget):
    keys, reports = [], {}
    for frame, spec in ((0, {}), (HOLD, {}), *fidget.keys, (fidget.length - HOLD, {}), (fidget.length, {})):
        pose, reports[frame] = build_pose(spec)
        keys.append((frame, pose))
    return keys, reports


def write_fidgets(fidgets):
    arm = bpy.data.objects[r15_rig.ARMATURE_NAME]
    previous = arm.animation_data.action
    reports = {}
    for fidget in fidgets:
        keys, reports[fidget.action] = fidget_keys(fidget)
        sc.write_action(arm, fidget.action, keys, cyclic=fidget.cyclic)
    arm.animation_data.action = previous
    arm.animation_data.action_slot = previous.slots[0]
    return reports


def build_all():
    return write_fidgets(FIDGETS)
