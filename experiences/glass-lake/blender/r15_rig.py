"""Build a default-proportion Roblox R15 rig as a Blender armature with box body parts.

Each bone is named after the R15 part it drives and its head sits exactly on that
part's R15 joint, so bone poses convert straight back to Roblox joint transforms
(see ``roblox_export.py``).

Run inside Blender:
    exec(compile(open(path).read(), path, "exec"), {"__name__": "__main__"})
"""

import bmesh
import bpy
from mathutils import Matrix, Vector

# Roblox: X right, Y up, character faces -Z.
# Blender: Z up, character faces -Y with its right side at -X (Blender's usual convention).
ROBLOX_TO_BLENDER = Matrix(((-1.0, 0.0, 0.0), (0.0, 0.0, 1.0), (0.0, 1.0, 0.0)))

# (joint, part0, part1, C0 position, C1 position), read from a default R15 character built by
# Players:CreateHumanoidModelFromDescription. Every joint's rotation is identity.
JOINTS = (
    ("Root", "HumanoidRootPart", "LowerTorso", (0.0, -1.0, 0.0), (0.0, -0.19997, 0.0)),
    ("Waist", "LowerTorso", "UpperTorso", (0.0, 0.20002, 0.0), (0.0, -0.849, 0.0)),
    ("Neck", "UpperTorso", "Head", (0.0, 0.84903, 0.0), (0.0, -0.5758, 0.0)),
    ("LeftShoulder", "UpperTorso", "LeftUpperArm", (-0.9716, 0.59751, 0.0), (0.50053, 0.41892, 0.0)),
    ("LeftElbow", "LeftUpperArm", "LeftLowerArm", (0.0, -0.35489, 0.0), (0.0, 0.27482, 0.0)),
    ("LeftWrist", "LeftLowerArm", "LeftHand", (0.0, -0.53217, 0.0), (0.0, 0.13157, 0.0)),
    ("RightShoulder", "UpperTorso", "RightUpperArm", (0.9716, 0.59751, 0.0), (-0.50053, 0.41892, 0.0)),
    ("RightElbow", "RightUpperArm", "RightLowerArm", (0.0, -0.35501, 0.0), (0.0, 0.27471, 0.0)),
    ("RightWrist", "RightLowerArm", "RightHand", (0.0, -0.53217, 0.0), (0.0, 0.13157, 0.0)),
    ("LeftHip", "LowerTorso", "LeftUpperLeg", (-0.5, -0.19997, 0.0), (0.0, 0.47139, 0.0)),
    ("LeftKnee", "LeftUpperLeg", "LeftLowerLeg", (0.0, -0.44935, 0.0), (0.0, 0.41319, 0.0)),
    ("LeftAnkle", "LeftLowerLeg", "LeftFoot", (0.0, -0.59649, 0.0), (0.0, 0.10602, 0.0)),
    ("RightHip", "LowerTorso", "RightUpperLeg", (0.5, -0.19997, 0.0), (0.0, 0.47139, 0.0)),
    ("RightKnee", "RightUpperLeg", "RightLowerLeg", (0.0, -0.44917, 0.0), (0.0, 0.41336, 0.0)),
    ("RightAnkle", "RightLowerLeg", "RightFoot", (0.0, -0.59649, 0.0), (0.0, 0.10602, 0.0)),
)

PART_SIZES = {
    "HumanoidRootPart": (2.0, 2.0, 1.0),
    "LowerTorso": (1.9914, 0.4007, 1.004),
    "UpperTorso": (1.9432, 1.698, 1.004),
    "Head": (1.159, 1.182, 1.1606),
    "LeftUpperArm": (1.0011, 1.2416, 1.0019),
    "LeftLowerArm": (1.0011, 1.1175, 1.0019),
    "LeftHand": (0.9843, 0.3158, 1.0283),
    "RightUpperArm": (1.0011, 1.2416, 1.0019),
    "RightLowerArm": (1.0011, 1.1175, 1.0019),
    "RightHand": (0.9843, 0.3158, 1.0283),
    "LeftUpperLeg": (0.9928, 1.3629, 0.9727),
    "LeftLowerLeg": (0.9928, 1.3007, 0.9728),
    "LeftFoot": (1.0089, 0.312, 1.0011),
    "RightUpperLeg": (0.9928, 1.3629, 0.9727),
    "RightLowerLeg": (0.9928, 1.3007, 0.9728),
    "RightFoot": (1.0089, 0.312, 1.0011),
}

# Bones whose tail sits on a child's joint; the rest get a tail from their own part's extent.
CHAIN_TAIL = {
    "LowerTorso": "UpperTorso",
    "UpperTorso": "Head",
    "LeftUpperArm": "LeftLowerArm",
    "LeftLowerArm": "LeftHand",
    "RightUpperArm": "RightLowerArm",
    "RightLowerArm": "RightHand",
    "LeftUpperLeg": "LeftLowerLeg",
    "LeftLowerLeg": "LeftFoot",
    "RightUpperLeg": "RightLowerLeg",
    "RightLowerLeg": "RightFoot",
}

SKIN = (0.96, 0.80, 0.41, 1.0)
DRESS = (0.46, 0.20, 0.64, 1.0)
SLEEVE = (0.58, 0.34, 0.78, 1.0)
TIGHTS = (0.13, 0.14, 0.30, 1.0)
BOOT = (0.95, 0.95, 0.97, 1.0)
PART_COLORS = {
    "LowerTorso": DRESS,
    "UpperTorso": DRESS,
    "Head": SKIN,
    "LeftUpperArm": DRESS,
    "RightUpperArm": DRESS,
    "LeftLowerArm": SLEEVE,
    "RightLowerArm": SLEEVE,
    "LeftHand": SKIN,
    "RightHand": SKIN,
    "LeftUpperLeg": TIGHTS,
    "RightUpperLeg": TIGHTS,
    "LeftLowerLeg": TIGHTS,
    "RightLowerLeg": TIGHTS,
    "LeftFoot": BOOT,
    "RightFoot": BOOT,
}

COLLECTION_NAME = "Skater"
ARMATURE_NAME = "R15"


def to_blender(v):
    return ROBLOX_TO_BLENDER @ Vector(v)


def rest_layout():
    """Rest positions (Roblox space, HumanoidRootPart at the origin) of every part and joint."""
    part_pos = {"HumanoidRootPart": Vector((0.0, 0.0, 0.0))}
    joint_pos = {}
    parent = {}
    for _joint, part0, part1, c0, c1 in JOINTS:
        joint_pos[part1] = part_pos[part0] + Vector(c0)
        part_pos[part1] = joint_pos[part1] - Vector(c1)
        parent[part1] = part0
    return part_pos, joint_pos, parent


def ground_offset(part_pos):
    """Height of the HumanoidRootPart centre above the ground when the feet rest on it."""
    foot = part_pos["LeftFoot"]
    return -(foot.y - PART_SIZES["LeftFoot"][1] / 2)


def bone_tail(name, part_pos, joint_pos):
    if name in CHAIN_TAIL:
        return joint_pos[CHAIN_TAIL[name]]
    size = Vector(PART_SIZES[name])
    center = part_pos[name]
    if name == "HumanoidRootPart":
        return center + Vector((0.0, 0.0, -1.0))
    if name == "Head":
        return center + Vector((0.0, size.y / 2, 0.0))
    if name.endswith("Hand"):
        return center - Vector((0.0, size.y / 2, 0.0))
    if name.endswith("Foot"):
        return Vector((center.x, center.y, center.z - size.z / 2))
    raise KeyError(name)


def view3d_context():
    for window in bpy.context.window_manager.windows:
        for area in window.screen.areas:
            if area.type == "VIEW_3D":
                region = next(r for r in area.regions if r.type == "WINDOW")
                return {"window": window, "screen": window.screen, "area": area, "region": region}
    raise RuntimeError("No 3D viewport is open")


def material(name, rgba):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.diffuse_color = rgba
    mat.roughness = 0.6
    if mat.node_tree:
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        if bsdf:
            bsdf.inputs["Base Color"].default_value = rgba
    return mat


def box_mesh(name, size):
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size.x, v.co.y * size.y, v.co.z * size.z))
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def blender_size(roblox_size):
    return Vector(abs(c) for c in ROBLOX_TO_BLENDER @ Vector(roblox_size))


def parent_to_bone(obj, arm, bone_name, world_matrix):
    """Parent *obj* to a bone so that it sits at *world_matrix* in the rest pose."""
    bone = arm.data.bones[bone_name]
    obj.parent = arm
    obj.parent_type = "BONE"
    obj.parent_bone = bone_name
    bone_world = arm.matrix_basis @ bone.matrix_local @ Matrix.Translation((0.0, bone.length, 0.0))
    obj.matrix_parent_inverse = Matrix.Identity(4)
    obj.matrix_basis = bone_world.inverted() @ world_matrix


def add_box(collection, arm, name, bone_name, roblox_center, roblox_size, mat, bevel=0.06):
    obj = bpy.data.objects.new(name, box_mesh(name, blender_size(roblox_size)))
    collection.objects.link(obj)
    obj.data.materials.append(mat)
    if bevel:
        mod = obj.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel
        mod.segments = 3
    world = arm.matrix_basis @ Matrix.Translation(to_blender(roblox_center))
    parent_to_bone(obj, arm, bone_name, world)
    return obj


def clear_scene():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for blocks in (bpy.data.meshes, bpy.data.armatures, bpy.data.cameras, bpy.data.lights):
        for block in list(blocks):
            if block.users == 0:
                blocks.remove(block)
    old = bpy.data.collections.get(COLLECTION_NAME)
    if old:
        bpy.data.collections.remove(old)


def build():
    scene = bpy.context.scene
    clear_scene()

    collection = bpy.data.collections.new(COLLECTION_NAME)
    scene.collection.children.link(collection)

    part_pos, joint_pos, parent = rest_layout()
    hrp_height = ground_offset(part_pos)

    arm_data = bpy.data.armatures.new(ARMATURE_NAME)
    arm_data.display_type = "STICK"
    arm = bpy.data.objects.new(ARMATURE_NAME, arm_data)
    collection.objects.link(arm)
    arm.location = (0.0, 0.0, hrp_height)

    view_layer = bpy.context.view_layer
    view_layer.objects.active = arm
    arm.select_set(True)
    ctx = view3d_context()
    with bpy.context.temp_override(**ctx, active_object=arm, object=arm):
        bpy.ops.object.mode_set(mode="EDIT")
        edit_bones = arm_data.edit_bones
        names = ["HumanoidRootPart"] + [j[2] for j in JOINTS]
        for name in names:
            eb = edit_bones.new(name)
            head = joint_pos.get(name, part_pos[name])
            eb.head = to_blender(head)
            eb.tail = to_blender(bone_tail(name, part_pos, joint_pos))
            direction = (eb.tail - eb.head).normalized()
            eb.align_roll(Vector((0.0, 0.0, 1.0)) if abs(direction.z) < 0.7 else Vector((0.0, -1.0, 0.0)))
            eb.use_deform = False
        for name, parent_name in parent.items():
            edit_bones[name].parent = edit_bones[parent_name]
            edit_bones[name].use_connect = False
        bpy.ops.object.mode_set(mode="OBJECT")

    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"

    for name, color in PART_COLORS.items():
        size = Vector(PART_SIZES[name])
        if name.endswith(("LowerArm", "LowerLeg")):
            # R15 limb parts overlap with identical widths; inset so the faces don't flicker.
            size = Vector((size.x * 0.96, size.y, size.z * 0.96))
        add_box(collection, arm, name, name, part_pos[name], size, material("R15_" + name, color))

    head = part_pos["Head"]
    head_size = PART_SIZES["Head"]
    eye_mat = material("R15_Eye", (0.05, 0.05, 0.08, 1.0))
    for side, x in (("L", -0.22), ("R", 0.22)):
        center = head + Vector((x, 0.1, -head_size[2] / 2))
        add_box(collection, arm, "Eye." + side, "Head", center, (0.14, 0.24, 0.05), eye_mat, bevel=0.02)

    ice = bpy.data.objects.new("Ice", box_mesh("Ice", Vector((80.0, 80.0, 0.02))))
    collection.objects.link(ice)
    ice.location = (0.0, 0.0, -0.01)
    ice.data.materials.append(material("Ice", (0.74, 0.86, 0.96, 1.0)))
    ice.hide_select = True

    scene.render.fps = 30
    scene.frame_start = 0
    scene.frame_end = 59
    scene.frame_set(0)

    view_layer.objects.active = arm
    return {
        "hrp_height": hrp_height,
        "bones": len(arm_data.bones),
        "objects": [o.name for o in collection.objects],
    }


if __name__ == "__main__":
    result = build()
