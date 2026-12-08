"""Point the 3D viewport at the skater for reviewing poses."""

import math

import bpy
from mathutils import Euler, Vector


def view3d_area():
    for window in bpy.context.window_manager.windows:
        for area in window.screen.areas:
            if area.type == "VIEW_3D":
                return area
    raise RuntimeError("No 3D viewport is open")


def look(azimuth=-30.0, elevation=6.0, distance=13.0, target=(0.0, 0.0, 2.6), lens=50.0):
    """Orbit the viewport around *target*. Azimuth 0 faces the skater; negative orbits to their right."""
    area = view3d_area()
    space = area.spaces.active
    r3d = space.region_3d
    r3d.view_perspective = "PERSP"
    r3d.view_rotation = Euler((math.radians(90.0 - elevation), 0.0, math.radians(azimuth)), "XYZ").to_quaternion()
    r3d.view_location = Vector(target)
    r3d.view_distance = distance
    space.lens = lens

    shading = space.shading
    shading.type = "SOLID"
    shading.color_type = "MATERIAL"
    shading.show_shadows = True

    overlay = space.overlay
    overlay.show_floor = False
    overlay.show_axis_x = False
    overlay.show_axis_y = False
    area.tag_redraw()
