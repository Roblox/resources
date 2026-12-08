"""Sample skating actions and write them out as Roblox KeyframeSequences.

export() writes a Luau script that rebuilds them in ReplicatedStorage.SkatingAnimations when run in
Studio's command bar or through MCP. export_rbxmx() writes a model file holding a Folder of them,
for Studio's Insert from File, which is the easier route for publishing many at once.
"""

import itertools
import os

import bpy
from mathutils import Matrix

import idle_fidgets
import jump_pirouettes
import pirouette
import r15_rig
import skate_cycles

# Roblox keyframes per second; poses interpolate linearly between them. One-shot moves have quick
# motions (hand rubbing, shivers, spins) that need denser sampling than the skating cycles, and jump
# spins turn fastest of all.
SAMPLES_PER_SECOND = 10
ONE_SHOT_SAMPLES_PER_SECOND = 20
JUMP_SAMPLES_PER_SECOND = 30
PARTS = [j[2] for j in r15_rig.JOINTS]  # parents always come before their children

BUILDER = """
local PARENT = {parents}

local function buildSequence(name, anim)
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = name
	sequence.Loop = anim.looped
	sequence.Priority = Enum.AnimationPriority[anim.priority]
	for index, values in anim.frames do
		local keyframe = Instance.new("Keyframe")
		keyframe.Time = (index - 1) / (#anim.frames - 1) * anim.length
		local root = Instance.new("Pose")
		root.Name = "HumanoidRootPart"
		root.Weight = 0
		root.Parent = keyframe
		local poses = {{ HumanoidRootPart = root }}
		local cursor = 1
		for _, part in PARTS do
			local x, y, z = 0, 0, 0
			if part == "LowerTorso" then
				x, y, z = values[cursor], values[cursor + 1], values[cursor + 2]
				cursor += 3
			end
			local pose = Instance.new("Pose")
			pose.Name = part
			pose.EasingStyle = Enum.PoseEasingStyle.Linear
			pose.CFrame = CFrame.new(x, y, z, values[cursor], values[cursor + 1], values[cursor + 2], values[cursor + 3])
			cursor += 4
			pose.Parent = poses[PARENT[part]]
			poses[part] = pose
		end
		keyframe.Parent = sequence
	end
	return sequence
end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local folder = ReplicatedStorage:FindFirstChild("SkatingAnimations")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "SkatingAnimations"
	folder.Parent = ReplicatedStorage
end
local built = {{}}
for name, anim in ANIMATIONS do
	local old = folder:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local sequence = buildSequence(name, anim)
	sequence.Parent = folder
	table.insert(built, ("%s: %d keyframes, %.2fs"):format(name, #anim.frames, anim.length))
end
return table.concat(built, "\\n")
"""


def _fmt(value, digits):
    text = f"{value:.{digits}f}".rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


def all_actions():
    skating = [
        name
        for style in skate_cycles.STYLES.values()
        for name in (style.walk_action, style.run_action, style.sprint_action)
    ]
    one_shots = (*idle_fidgets.FIDGETS, *pirouette.MOVES, *jump_pirouettes.JUMPS)
    return skating + [clip.action for clip in one_shots]


def clip_info(action_name):
    """(length in frames, looped, Roblox priority name, samples per second) for an action."""
    jump = jump_pirouettes.JUMPS_BY_ACTION.get(action_name)
    if jump:
        return jump.length, False, jump.priority, JUMP_SAMPLES_PER_SECOND
    one_shot = idle_fidgets.FIDGETS_BY_ACTION.get(action_name) or pirouette.MOVES_BY_ACTION.get(action_name)
    if one_shot:
        return one_shot.length, False, one_shot.priority, ONE_SHOT_SAMPLES_PER_SECOND
    style = skate_cycles.style_of_action(action_name)
    # Sprints layer over the run, which plays at Core, the lowest priority
    priority = "Movement" if action_name == style.sprint_action else "Core"
    return style.cycle, True, priority, SAMPLES_PER_SECOND


def sample_poses(arm, action_name):
    """([(seconds, {part: Roblox joint transform})], clip length in seconds) sampled from an action."""
    length_frames, _looped, _priority, samples_per_second = clip_info(action_name)
    action = bpy.data.actions[action_name]
    arm.animation_data.action = action
    arm.animation_data.action_slot = action.slots[0]
    conversion = skate_cycles.joint_to_bone(arm)
    scene = bpy.context.scene
    length = length_frames / skate_cycles.FRAME_RATE
    count = max(8, round(length * samples_per_second))
    samples = []
    for index in range(count + 1):
        time = length_frames * index / count
        scene.frame_set(int(time), subframe=time - int(time))
        poses = {}
        for part in PARTS:
            c = conversion[part]
            basis = arm.pose.bones[part].matrix_basis
            transform = (c @ basis.to_3x3() @ c.transposed()).to_4x4()
            if part == "LowerTorso":
                transform.translation = c @ basis.to_translation()
            poses[part] = transform
        samples.append((length * index / count, poses))
    return samples, length


def sample_action(arm, action_name):
    samples, length = sample_poses(arm, action_name)
    frames = []
    for _time, poses in samples:
        values = []
        for part in PARTS:
            transform = poses[part]
            if part == "LowerTorso":
                values += [_fmt(v, 3) for v in transform.to_translation()]
            quat = transform.to_quaternion()
            if quat.w < 0.0:
                quat.negate()
            values += [_fmt(v, 4) for v in (quat.x, quat.y, quat.z, quat.w)]
        frames.append("{" + ",".join(values) + "}")
    return frames, length


PRIORITY_TOKENS = {"Idle": 0, "Movement": 1, "Action": 2, "Action2": 3, "Action3": 4, "Action4": 5, "Core": 1000}
_CHILD_PARTS = {}
for _joint, _part0, _part1, _c0, _c1 in r15_rig.JOINTS:
    _CHILD_PARTS.setdefault(_part0, []).append(_part1)
_CFRAME_TAGS = ("X", "Y", "Z", "R00", "R01", "R02", "R10", "R11", "R12", "R20", "R21", "R22")


def _cframe_xml(transform):
    rotation = transform.to_quaternion().to_matrix()
    values = list(transform.to_translation()) + [rotation[r][c] for r in range(3) for c in range(3)]
    return '<CoordinateFrame name="CFrame">' + "".join(
        f"<{tag}>{_fmt(v, 5)}</{tag}>" for tag, v in zip(_CFRAME_TAGS, values)
    ) + "</CoordinateFrame>"


def _pose_xml(part, poses, referents):
    transform = poses.get(part, Matrix.Identity(4))
    children = "".join(_pose_xml(child, poses, referents) for child in _CHILD_PARTS.get(part, ()))
    weight = 0 if part == "HumanoidRootPart" else 1
    return (
        f'<Item class="Pose" referent="RBX{next(referents)}"><Properties><string name="Name">{part}</string>'
        f'{_cframe_xml(transform)}<float name="Weight">{weight}</float>'
        '<token name="EasingStyle">0</token><token name="EasingDirection">0</token></Properties>'
        f"{children}</Item>"
    )


def export_rbxmx(path, actions, folder_name="SkatingAnimationsUpload"):
    """Write the actions as KeyframeSequences in one Roblox model file (a Folder) for Insert from File."""
    arm = bpy.data.objects[r15_rig.ARMATURE_NAME]
    previous = arm.animation_data.action
    referents = itertools.count()
    out = [
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">',
        f'<Item class="Folder" referent="RBX{next(referents)}"><Properties><string name="Name">{folder_name}</string></Properties>',
    ]
    for name in actions:
        samples, _length = sample_poses(arm, name)
        _frames, looped, priority, _rate = clip_info(name)
        out.append(
            f'<Item class="KeyframeSequence" referent="RBX{next(referents)}"><Properties>'
            f'<string name="Name">{name}</string><bool name="Loop">{str(looped).lower()}</bool>'
            f'<token name="Priority">{PRIORITY_TOKENS[priority]}</token></Properties>'
        )
        for time, poses in samples:
            out.append(
                f'<Item class="Keyframe" referent="RBX{next(referents)}"><Properties>'
                f'<string name="Name">Keyframe</string><float name="Time">{_fmt(time, 5)}</float></Properties>'
                + _pose_xml("HumanoidRootPart", poses, referents)
                + "</Item>"
            )
        out.append("</Item>")
    out.append("</Item></roblox>")
    arm.animation_data.action = previous
    arm.animation_data.action_slot = previous.slots[0]
    bpy.context.scene.frame_set(0)

    os.makedirs(os.path.dirname(path), exist_ok=True)
    source = "\n".join(out) + "\n"
    with open(path, "w") as f:
        f.write(source)
    return {"path": path, "bytes": len(source), "animations": list(actions)}


def export(path, actions=None):
    arm = bpy.data.objects[r15_rig.ARMATURE_NAME]
    previous = arm.animation_data.action
    blocks = []
    for name in actions or all_actions():
        frames, length = sample_action(arm, name)
        _frames, looped, priority, _rate = clip_info(name)
        header = f"\t\tlength = {_fmt(length, 4)},\n\t\tlooped = {str(looped).lower()},\n\t\tpriority = \"{priority}\",\n"
        blocks.append(f"\t{name} = {{\n{header}\t\tframes = {{\n\t\t\t" + ",\n\t\t\t".join(frames) + "\n\t\t},\n\t}")
    arm.animation_data.action = previous
    arm.animation_data.action_slot = previous.slots[0]
    bpy.context.scene.frame_set(0)

    parts = "{" + ", ".join(f'"{p}"' for p in PARTS) + "}"
    parents = "{ " + ", ".join(f"{part1} = \"{part0}\"" for _j, part0, part1, _c0, _c1 in r15_rig.JOINTS) + " }"
    source = (
        "-- Generated by blender/roblox_export.py from blender/skater.blend. Do not edit by hand.\n"
        f"local PARTS = {parts}\n"
        "local ANIMATIONS = {\n" + ",\n".join(blocks) + ",\n}\n" + BUILDER.format(parents=parents)
    )
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(source)
    return {"path": path, "bytes": len(source)}
