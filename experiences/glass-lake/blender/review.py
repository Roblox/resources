"""Render viewport contact sheets (frames across, camera angles down) for reviewing a cycle."""

import os

import bpy
import numpy as np

import skate_cycles
import viewport

FRONT = {"azimuth": -30.0, "elevation": 6.0, "distance": 6.0, "target": (0.0, 0.0, 2.3)}
SIDE = {"azimuth": -90.0, "elevation": 4.0, "distance": 6.0, "target": (0.0, 0.0, 2.3)}
BACK = {"azimuth": 150.0, "elevation": 8.0, "distance": 6.0, "target": (0.0, 0.0, 2.3)}


def _render_frame(window, area, region, tmp_path):
    with bpy.context.temp_override(window=window, area=area, region=region):
        bpy.ops.render.opengl(write_still=False, view_context=True)
    bpy.data.images["Render Result"].save_render(tmp_path)
    image = bpy.data.images.load(tmp_path, check_existing=False)
    width, height = image.size
    pixels = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    bpy.data.images.remove(image)
    return pixels.reshape(height, width, 4)


def contact_sheet(path, action=None, frames=None, views=(FRONT, SIDE, BACK), size=(300, 380)):
    scene = bpy.context.scene
    render = scene.render
    saved = (render.resolution_x, render.resolution_y, render.resolution_percentage, scene.frame_current)
    render.resolution_x, render.resolution_y = size
    render.resolution_percentage = 100

    arm = bpy.data.objects["R15"]
    previous = arm.animation_data.action
    if action:
        arm.animation_data.action = bpy.data.actions[action]
        arm.animation_data.action_slot = bpy.data.actions[action].slots[0]
    if frames is None:
        frames = skate_cycles.style_of_action(arm.animation_data.action.name).keys

    area = viewport.view3d_area()
    region = next(r for r in area.regions if r.type == "WINDOW")
    window = next(w for w in bpy.context.window_manager.windows if any(a == area for a in w.screen.areas))
    tmp_path = os.path.join(os.path.dirname(path), ".frame.png")
    lineup = bpy.data.collections.get("Lineup")
    if lineup:
        lineup.hide_viewport = True

    rows = []
    for view in views:
        viewport.look(**view)
        row = []
        for frame in frames:
            scene.frame_set(frame)
            row.append(_render_frame(window, area, region, tmp_path))
        rows.append(np.concatenate(row, axis=1))
    sheet = np.concatenate(rows[::-1], axis=0)  # Blender images store rows bottom-up

    out = bpy.data.images.new("contact_sheet", sheet.shape[1], sheet.shape[0], alpha=True)
    out.pixels.foreach_set(sheet.ravel())
    out.filepath_raw = path
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)
    os.remove(tmp_path)
    if lineup:
        lineup.hide_viewport = False

    render.resolution_x, render.resolution_y, render.resolution_percentage = saved[:3]
    arm.animation_data.action = previous
    arm.animation_data.action_slot = previous.slots[0]
    scene.frame_set(saved[3])
    viewport.look()
    return path
