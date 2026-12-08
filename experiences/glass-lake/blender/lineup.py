"""Display-only copies of the R15 rig in a row, one per skating style, idle fidget, move, sprint and
jump, for side-by-side preview.

The main rig (R15) stays the one that exports; it heads the row showing the first style.
"""

import math

import bpy
from mathutils import Vector

import idle_fidgets
import jump_pirouettes
import pirouette
import r15_rig
import skate_cycles

FIDGET_LABELS = {"IdleBladeCheck": "Blade check", "IdleWarmHands": "Warm hands", "IdleSpin": "Spin"}
MOVE_LABELS = {"ContactPirouette": "Pirouette"}
GROUP_GAP = 0.5  # extra spacing (in rig widths) between skating styles, idles, moves, sprints and jumps

COLLECTION_NAME = "Lineup"
SPACING = 5.0
LABEL_HEIGHT = 6.6


def _copy_rig(source, name, offset, collection):
    rig = source.copy()
    rig.name = name
    collection.objects.link(rig)
    rig.location = source.location + offset
    for child in source.children:
        part = child.copy()
        part.name = f"{name}.{child.name}"
        collection.objects.link(part)
        part.parent = rig
        part.parent_type = "BONE"
        part.parent_bone = child.parent_bone
        part.matrix_parent_inverse = child.matrix_parent_inverse.copy()
        part.matrix_basis = child.matrix_basis.copy()
    return rig


def _label(text, location, collection):
    curve = bpy.data.curves.new(f"Label.{text}", "FONT")
    curve.body = text
    curve.align_x = "CENTER"
    curve.size = 0.8
    label = bpy.data.objects.new(f"Label.{text}", curve)
    label.location = location
    label.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    label.data.materials.append(r15_rig.material("Label", (0.95, 0.95, 1.0, 1.0)))
    collection.objects.link(label)
    return label


def build():
    old = bpy.data.collections.get(COLLECTION_NAME)
    if old:
        for obj in list(old.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.collections.remove(old)
    collection = bpy.data.collections.new(COLLECTION_NAME)
    bpy.context.scene.collection.children.link(collection)

    source = bpy.data.objects[r15_rig.ARMATURE_NAME]
    for index, (label, action_name, group, cyclic) in enumerate(_entries()):
        offset = Vector(((index + GROUP_GAP * group) * SPACING, 0.0, 0.0))
        if index == 0:
            rig = source
        else:
            rig = _copy_rig(source, f"Lineup.{label}", offset, collection)
        action = bpy.data.actions[action_name]
        rig.animation_data_create()
        if cyclic:
            rig.animation_data.action = action
            rig.animation_data.action_slot = action.slots[0]
        else:
            # One-shot clips that can't cycle repeat through an NLA strip instead.
            rig.animation_data.action = None
            strip = rig.animation_data.nla_tracks.new().strips.new(action_name, 0, action)
            strip.action_slot = action.slots[0]
            strip.repeat = 16
        _label(label, Vector((offset.x, 0.0, LABEL_HEIGHT)), collection)

    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 0, 1259  # long range so the loop point rarely shows
    scene.frame_set(0)
    return [o.name for o in collection.objects if o.type == "ARMATURE"]


def _entries():
    """(label, action, group, cyclic) for every rig in the row; groups are separated by a gap."""
    entries = [(name, style.run_action, 0, True) for name, style in skate_cycles.STYLES.items()]
    entries += [(FIDGET_LABELS[f.action], f.action, 1, f.cyclic) for f in idle_fidgets.FIDGETS]
    entries += [(MOVE_LABELS[m.action], m.action, 2, m.cyclic) for m in pirouette.MOVES]
    entries += [(f"{name} sprint", style.sprint_action, 3, True) for name, style in skate_cycles.STYLES.items()]
    entries += [(f"{j.action.split('_', 1)[1]} jump", j.action, 4, j.cyclic) for j in jump_pirouettes.JUMPS]
    return [e for e in entries if e[1] in bpy.data.actions]


def center(group=0):
    xs = [(i + GROUP_GAP * g) * SPACING for i, (_l, _a, g, _c) in enumerate(_entries()) if g == group]
    return Vector(((min(xs) + max(xs)) / 2, 0.0, 2.6))
