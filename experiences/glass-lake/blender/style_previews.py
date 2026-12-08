"""Render one preview image per skating style for pickers, such as the stop menu's style cards.

Each image catches the style at its most recognizable moment, on a transparent background with the
skater's shadow on the ice, lit by a warm sunset key and a cool aurora fill. The cards are about
twice as wide as they are tall and crop to fill, so the images are 2:1 with the skater centred.

Run headless from the project root:
    Blender --background blender/skater.blend --python-expr "import sys; sys.path.insert(0, 'blender'); import style_previews; style_previews.render('build/style_previews')"
"""

import math
import os

import bpy
from mathutils import Vector

import r15_rig
import skate_cycles

# Style -> frame of its run cycle to show
MOMENTS = {
    "Graceful": 21,  # gliding with the free leg lifted behind
    "Speed": 13,  # full sideways push from the crouch
    "Casual": 10,  # end of a short push, arms swinging
    "Showtime": 27,  # arabesque glide, arms overhead
}
SIZE = (512, 256)
CAMERA_TARGET = Vector((0.0, 0.0, 3.4))  # framed for Showtime's raised arms so every style shares a scale
CAMERA_DISTANCE = 23.0
CAMERA_AZIMUTH = -35.0  # degrees; negative orbits toward the skater's right, where the first push extends
CAMERA_ELEVATION = 7.0


def _light(name, kind, energy, color, location, size=4.0):
    data = bpy.data.lights.new(name, kind)
    data.energy = energy
    data.color = color
    if kind == "AREA":
        data.size = size
    light = bpy.data.objects.new(name, data)
    light.location = location
    light.rotation_euler = (CAMERA_TARGET - Vector(location)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(light)
    return light


def _camera():
    data = bpy.data.cameras.new("PreviewCamera")
    data.lens = 50
    camera = bpy.data.objects.new("PreviewCamera", data)
    azimuth, elevation = math.radians(CAMERA_AZIMUTH), math.radians(CAMERA_ELEVATION)
    offset = Vector((math.sin(azimuth) * math.cos(elevation), -math.cos(azimuth) * math.cos(elevation), math.sin(elevation)))
    camera.location = CAMERA_TARGET + offset * CAMERA_DISTANCE
    camera.rotation_euler = (-offset).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(camera)
    return camera


def render(out_dir, samples=96):
    scene = bpy.context.scene
    arm = bpy.data.objects[r15_rig.ARMATURE_NAME]
    lineup = bpy.data.collections.get("Lineup")
    ice = bpy.data.objects.get("Ice")

    saved = {
        "engine": scene.render.engine,
        "film": scene.render.film_transparent,
        "resolution": (scene.render.resolution_x, scene.render.resolution_y, scene.render.resolution_percentage),
        "camera": scene.camera,
        "action": arm.animation_data.action,
        "frame": scene.frame_current,
    }
    temporary = [
        _camera(),
        _light("PreviewKey", "AREA", 1600, (1.0, 0.78, 0.6), (-9.0, -6.0, 9.0), size=6.0),
        _light("PreviewFill", "AREA", 500, (0.62, 0.56, 1.0), (10.0, -8.0, 4.0), size=8.0),
        _light("PreviewRim", "AREA", 1400, (1.0, 0.55, 0.85), (2.0, 10.0, 7.0), size=5.0),
    ]
    scene.camera = temporary[0]
    saved["view"] = scene.view_settings.view_transform
    scene.view_settings.view_transform = "Standard"  # keep the outfit colors true instead of film-desaturated
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    scene.render.resolution_x, scene.render.resolution_y = SIZE
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    if lineup:
        lineup.hide_render = True
    if ice:
        ice.is_shadow_catcher = True

    os.makedirs(out_dir, exist_ok=True)
    written = []
    try:
        for style_name, frame in MOMENTS.items():
            action = bpy.data.actions[skate_cycles.STYLES[style_name].run_action]
            arm.animation_data.action = action
            arm.animation_data.action_slot = action.slots[0]
            scene.frame_set(frame)
            scene.render.filepath = os.path.join(out_dir, f"style_preview_{style_name}.png")
            bpy.ops.render.render(write_still=True)
            written.append(scene.render.filepath)
    finally:
        for obj in temporary:
            data = obj.data
            bpy.data.objects.remove(obj, do_unlink=True)
            if isinstance(data, bpy.types.Camera):
                bpy.data.cameras.remove(data)
            else:
                bpy.data.lights.remove(data)
        scene.view_settings.view_transform = saved["view"]
        scene.render.engine = saved["engine"]
        scene.render.film_transparent = saved["film"]
        scene.render.resolution_x, scene.render.resolution_y, scene.render.resolution_percentage = saved["resolution"]
        scene.camera = saved["camera"]
        arm.animation_data.action = saved["action"]
        arm.animation_data.action_slot = saved["action"].slots[0]
        scene.frame_set(saved["frame"])
        if lineup:
            lineup.hide_render = False
        if ice:
            ice.is_shadow_catcher = False
    return written
