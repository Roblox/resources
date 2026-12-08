"""Draft of a station relic for review before it goes into the game: the stonework, lighthouse lantern and
beams that src/StarterPlayerScripts/StationRelic.luau builds, laid out in Roblox studs and Roblox CFrame math
so the numbers carry straight across. Adds a glossy lake for real reflections, a dusk sky, the station disc
and an R15 skater (appended from skater.blend) for scale, and cameras for the game's follow view, a close
three-quarter view, the overhead map and a view from afar.

    Blender --background --python-expr "import sys; sys.path.insert(0, 'blender'); import relic; relic.main()"

Keep the dimensions in step with StationRelic.luau.
"""

import math
import os
import random

import bmesh
import bpy
from mathutils import Matrix, Vector

import r15_rig

HERE = os.path.dirname(os.path.abspath(__file__))
BLEND_PATH = os.path.join(HERE, "relic.blend")
SKATER_PATH = os.path.join(HERE, "skater.blend")
PREVIEW_DIR = os.path.join(os.path.dirname(HERE), "build", "relic_preview")

TO_BLENDER = r15_rig.ROBLOX_TO_BLENDER.to_4x4()

RING_RADIUS = 17
STEP_RADIUS = 5.5
SHAFT_HEIGHT = 9.5
BROKEN_HEIGHT = (4.5, 7)  # a broken shaft, so even the shortest stands taller than a skater
DRUM_HEIGHT = 3.1
LANTERN_HEIGHT = 21.75
BEAM_LENGTH = 120
BEAM_WIDTHS = (1.2, 10)  # at the lantern and at the far end
BEAM_RISE = math.radians(3)
SPOT_DIP = math.radians(15)

# The draft's column ring, by slot ("empty" slots are gaps); the game shuffles this per station
LAYOUT_ROTATION = math.radians(200)
LAYOUT = ("gate", "gate", "standing", "broken", "empty", "empty", "empty", "broken")
SWEEP_ANGLE = 0.0  # beams along Roblox +X and -X, across the follow camera's view


# Roblox CFrame math, as matrices in Roblox space
def cf(x=0.0, y=0.0, z=0.0):
    return Matrix.Translation((x, y, z))


def angles(rx=0.0, ry=0.0, rz=0.0):
    return Matrix.Rotation(rx, 4, "X") @ Matrix.Rotation(ry, 4, "Y") @ Matrix.Rotation(rz, 4, "Z")


def look_at(at, target):
    at, target = Vector(at), Vector(target)
    look = (target - at).normalized()
    right = look.cross(Vector((0.0, 1.0, 0.0))).normalized()
    up = right.cross(look)
    return Matrix(
        (
            (right.x, up.x, -look.x, at.x),
            (right.y, up.y, -look.y, at.y),
            (right.z, up.z, -look.z, at.z),
            (0.0, 0.0, 0.0, 1.0),
        )
    )


UPRIGHT = angles(0, 0, math.pi / 2)


def at(height):
    return Vector((0.0, height, 0.0))


def outward_at(angle):
    return Vector((math.cos(angle), 0.0, math.sin(angle)))


def srgb(r, g, b):
    def linear(c):
        c /= 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    return (linear(r), linear(g), linear(b), 1.0)


# Meshes in a Roblox part's local space, so a part's CFrame places them exactly
def box_mesh(size):
    mesh = bpy.data.meshes.new("Box")
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def cylinder_mesh(length, radius, segments=32):
    """A Roblox cylinder: its axis runs along local X."""
    verts = []
    for x in (-length / 2, length / 2):
        for k in range(segments):
            a = 2 * math.pi * k / segments
            verts.append((x, radius * math.cos(a), radius * math.sin(a)))
    faces = [(k, (k + 1) % segments, segments + (k + 1) % segments, segments + k) for k in range(segments)]
    faces.append(tuple(reversed(range(segments))))
    faces.append(tuple(range(segments, 2 * segments)))
    mesh = bpy.data.meshes.new("Cylinder")
    mesh.from_pydata(verts, [], faces)
    for poly in mesh.polygons[:segments]:
        poly.use_smooth = True
    mesh.validate()
    return mesh


def wedge_mesh(size):
    """A Roblox wedge: full bottom and back faces, sloping down toward the front (-Z)."""
    hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
    verts = [(-hx, -hy, -hz), (hx, -hy, -hz), (hx, -hy, hz), (-hx, -hy, hz), (-hx, hy, hz), (hx, hy, hz)]
    faces = [(0, 1, 2, 3), (3, 2, 5, 4), (0, 4, 5, 1), (0, 3, 4), (1, 5, 2)]
    mesh = bpy.data.meshes.new("Wedge")
    bm = bmesh.new()
    bm_verts = [bm.verts.new(v) for v in verts]
    for face in faces:
        bm.faces.new([bm_verts[i] for i in face])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    return mesh


def cone_mesh(length, r0, r1, segments=24):
    """An open cone along local +X, for a beam of light."""
    verts = []
    for x, r in ((0.0, r0), (length, r1)):
        for k in range(segments):
            a = 2 * math.pi * k / segments
            verts.append((x, r * math.cos(a), r * math.sin(a)))
    faces = [(k, (k + 1) % segments, segments + (k + 1) % segments, segments + k) for k in range(segments)]
    mesh = bpy.data.meshes.new("Beam")
    mesh.from_pydata(verts, [], faces)
    for poly in mesh.polygons:
        poly.use_smooth = True
    return mesh


# Materials
def node_material(name):
    mat = bpy.data.materials.new(name)
    if not mat.node_tree:
        mat.use_nodes = True
    return mat, mat.node_tree.nodes, mat.node_tree.links


def principled(name, color, roughness=0.8, **inputs):
    mat, nodes, _links = node_material(name)
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = roughness
    for key, value in inputs.items():
        bsdf.inputs[key].default_value = value
    mat.diffuse_color = color
    return mat


def stone(name, color):
    """Slate with a mottled tone and a little bump."""
    mat, nodes, links = node_material(name)
    bsdf = nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.85
    noise = nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 1.8
    noise.inputs["Detail"].default_value = 6.0
    ramp = nodes.new("ShaderNodeValToRGB")
    dark = tuple(c * 0.7 for c in color[:3]) + (1.0,)
    light = tuple(min(1.0, c * 1.15) for c in color[:3]) + (1.0,)
    ramp.color_ramp.elements[0].color = dark
    ramp.color_ramp.elements[1].color = light
    links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.25
    links.new(noise.outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    mat.diffuse_color = color
    return mat


def emissive(name, color, strength, alpha=1.0):
    return principled(name, color, 0.5, **{"Emission Color": color, "Emission Strength": strength, "Alpha": alpha})


def beam_material(name, color):
    """Glows at the lantern and fades out along the beam, like the game's beam transparency."""
    mat, nodes, links = node_material(name)
    for node in list(nodes):
        if node.type != "OUTPUT_MATERIAL":
            nodes.remove(node)
    output = next(n for n in nodes if n.type == "OUTPUT_MATERIAL")
    coords = nodes.new("ShaderNodeTexCoord")
    split = nodes.new("ShaderNodeSeparateXYZ")
    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (0.4, 0.4, 0.4, 1.0)
    ramp.color_ramp.elements[1].position = 1.0
    ramp.color_ramp.elements[1].color = (0.0, 0.0, 0.0, 1.0)
    middle = ramp.color_ramp.elements.new(0.3)
    middle.color = (0.12, 0.12, 0.12, 1.0)
    emission = nodes.new("ShaderNodeEmission")
    emission.inputs["Color"].default_value = color
    emission.inputs["Strength"].default_value = 1.5
    clear = nodes.new("ShaderNodeBsdfTransparent")
    mix = nodes.new("ShaderNodeMixShader")
    links.new(coords.outputs["Generated"], split.inputs["Vector"])
    links.new(split.outputs["X"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], mix.inputs["Fac"])
    links.new(clear.outputs["BSDF"], mix.inputs[1])
    links.new(emission.outputs["Emission"], mix.inputs[2])
    links.new(mix.outputs["Shader"], output.inputs["Surface"])
    return mat


class Relic:
    """Builds the relic into a collection, following StationRelic.luau piece for piece."""

    def __init__(self, collection, seed=1):
        self.collection = collection
        self.random = random.Random(seed)
        self.stone = stone("Stone", srgb(104, 110, 128))
        self.stone_dark = stone("StoneDark", srgb(76, 82, 98))
        self.snow = principled("Snow", srgb(230, 236, 246), 0.9, **{"Subsurface Weight": 0.15})
        self.water = emissive("FontWater", srgb(160, 225, 255), 2.5, alpha=0.8)
        self.lamp = emissive("Lamp", srgb(255, 214, 150), 12.0)
        self.glass = principled("LanternGlass", srgb(255, 236, 205), 0.05, **{"Transmission Weight": 1.0})
        self.beam = beam_material("Beam", srgb(255, 214, 150))

    def place(self, name, mesh, matrix, material):
        obj = bpy.data.objects.new(name, mesh)
        mesh.materials.append(material)
        obj.matrix_world = TO_BLENDER @ matrix
        self.collection.objects.link(obj)
        return obj

    def block(self, size, matrix, material, name="Block"):
        return self.place(name, box_mesh(size), matrix, material)

    def wedge(self, size, matrix, material, name="Wedge"):
        return self.place(name, wedge_mesh(size), matrix, material)

    def drum(self, base, radius, height, material, name="Drum"):
        matrix = cf(*(Vector(base) + Vector((0.0, height / 2, 0.0)))) @ UPRIGHT
        return self.place(name, cylinder_mesh(height, radius), matrix, material)

    def font(self):
        self.drum(at(0), STEP_RADIUS, 0.5, self.stone_dark, "Step")
        self.drum(at(0.5), STEP_RADIUS - 0.15, 0.06, self.snow, "StepSnow")
        self.drum(at(0.5), 4.3, 0.5, self.stone, "Step")
        self.drum(at(1), 4.15, 0.06, self.snow, "StepSnow")
        wall_length = 2 * 3.3 * math.tan(math.pi / 8)
        for i in range(8):
            out = outward_at(i * math.pi / 4)
            center = out * 3 + at(1.8)
            frame = look_at(center, center + out)
            self.block((wall_length, 1.6, 0.6), frame, self.stone, "BasinWall")
            if self.random.random() < 0.6:
                self.block((wall_length - 0.1, 0.12, 0.7), frame @ cf(0, 0.86, 0), self.snow, "BasinSnow")
        self.drum(at(1), 2.8, 0.4, self.stone_dark, "BasinFloor")
        self.drum(at(2.15), 2.75, 0.08, self.water, "Water")

    def spire(self):
        for base, radius, height, dark in (
            (1.4, 1.45, 2, True),
            (3.4, 1.25, 6, False),
            (9.4, 1.4, 0.3, True),
            (9.7, 1.1, 5.7, False),
            (15.4, 1.25, 0.3, True),
            (15.7, 0.95, 4.6, False),
            (20.3, 2.1, 0.35, True),
        ):
            self.drum(at(base), radius, height, self.stone_dark if dark else self.stone, "Spire")
        self.drum(at(20.65), 2, 0.06, self.snow, "GallerySnow")
        for i in range(8):
            angle = i * math.pi / 4
            self.block((0.14, 0.9, 0.14), cf(*(outward_at(angle) * 1.95 + at(21.15))), self.stone_dark, "Post")
            out = outward_at(angle + math.pi / 8)
            rail_center = out * 1.95 * math.cos(math.pi / 8) + at(21.6)
            rail = (2 * 1.95 * math.sin(math.pi / 8), 0.1, 0.1)
            self.block(rail, look_at(rail_center, rail_center + out), self.stone_dark, "Rail")
        self.drum(at(20.71), 1, 2.1, self.glass, "LanternGlass")
        self.drum(at(LANTERN_HEIGHT - 0.75), 0.55, 1.5, self.lamp, "Lamp")
        for i in range(4):
            mullion = outward_at((i + 0.5) * math.pi / 2) + at(21.76)
            self.block((0.12, 2.1, 0.12), cf(*mullion), self.stone_dark, "Mullion")
        for base, radius, height, material in (
            (22.81, 1.3, 0.3, self.stone_dark),
            (23.11, 1.25, 0.05, self.snow),
            (23.11, 0.95, 0.4, self.stone_dark),
            (23.51, 0.65, 0.35, self.stone_dark),
            (23.86, 0.35, 0.3, self.stone_dark),
            (24.16, 0.08, 1, self.stone_dark),
        ):
            self.drum(at(base), radius, height, material, "Roof")

    def shaft(self, base, height):
        r = self.random
        bottom = 0.0
        while bottom < height - 0.05:
            h = min(DRUM_HEIGHT, height - bottom)
            jitter = Vector((r.uniform(-0.06, 0.06), bottom, r.uniform(-0.06, 0.06)))
            material = self.stone_dark if r.random() < 0.3 else self.stone
            self.drum(Vector(base) + jitter, r.uniform(1.04, 1.12), h, material, "ColumnDrum")
            bottom += h

    def column(self, angle, kind):
        r = self.random
        out = outward_at(angle)
        foot = out * RING_RADIUS
        facing = look_at(foot, foot + out)
        self.block((3.2, 0.8, 3.2), facing @ cf(0, 0.4, 0), self.stone_dark, "ColumnBase")
        self.block((3.1, 0.1, 3.1), facing @ cf(0, 0.85, 0), self.snow, "BaseSnow")
        base = foot + Vector((0.0, 0.8, 0.0))
        top = None
        if kind in ("gate", "standing"):
            height = SHAFT_HEIGHT if kind == "gate" else SHAFT_HEIGHT + r.uniform(-0.4, 0.3)
            self.shaft(base, height)
            self.block((2.7, 0.7, 2.7), facing @ cf(0, 0.8 + height + 0.35, 0), self.stone, "Capital")
            self.block((3.1, 0.35, 3.1), facing @ cf(0, 0.8 + height + 0.875, 0), self.stone_dark, "Abacus")
            if kind == "standing":
                self.block((3, 0.14, 3), facing @ cf(0, 0.8 + height + 1.12, 0), self.snow, "CapitalSnow")
            top = base + Vector((0.0, height + 1.05, 0.0))
        elif kind == "broken":
            height = r.uniform(BROKEN_HEIGHT[0], BROKEN_HEIGHT[1])
            self.shaft(base, height)
            size = (2.2, r.uniform(0.8, 1.6), 2.2)
            frame = cf(*(base + Vector((0.0, height + size[1] / 2, 0.0)))) @ angles(0, r.uniform(0, 2 * math.pi), 0)
            self.wedge(size, frame, self.stone, "Break")
        return top

    def lintel(self, start, end):
        center = (start + end) / 2 + Vector((0.0, 0.7, 0.0))
        length = (end - start).length + 3.4
        frame = look_at(center, center + (end - start))
        self.block((2.6, 1.4, length), frame, self.stone, "Lintel")
        self.block((2.5, 0.14, length - 0.3), frame @ cf(0, 0.77, 0), self.snow, "LintelSnow")

    def colonnade(self):
        tops = []
        for slot, kind in enumerate(LAYOUT):
            if kind == "empty":
                continue
            top = self.column(LAYOUT_ROTATION + slot * math.pi / 4, kind)
            if kind == "gate":
                tops.append(top)
        self.lintel(tops[0], tops[1])

    def lights(self, angle):
        lamp_color = srgb(255, 214, 150)[:3]
        lantern = at(LANTERN_HEIGHT)
        self.light("LampLight", "POINT", cf(*lantern), lamp_color, 3000, radius=0.5)
        self.light("FontGlow", "POINT", cf(*at(2.4)), srgb(160, 225, 255)[:3], 250, radius=1.5)
        for i in range(2):
            flat = outward_at(angle + i * math.pi)
            direction = flat * math.cos(BEAM_RISE) + Vector((0.0, math.sin(BEAM_RISE), 0.0))
            beam = self.place("Beam", cone_mesh(BEAM_LENGTH, BEAM_WIDTHS[0] / 2, BEAM_WIDTHS[1] / 2),
                              look_at(lantern, lantern + direction) @ angles(0, math.pi / 2, 0), self.beam)
            beam.visible_shadow = False
            dip = flat * math.cos(SPOT_DIP) - Vector((0.0, math.sin(SPOT_DIP), 0.0))
            spot = self.light("BeamSpot", "SPOT", look_at(lantern, lantern + dip), lamp_color, 40000, radius=0.3)
            spot.data.spot_size = math.radians(30)
            spot.data.spot_blend = 0.5

    def light(self, name, kind, matrix, color, power, radius=0.2):
        data = bpy.data.lights.new(name, kind)
        data.color = color
        data.energy = power
        data.shadow_soft_size = radius
        obj = bpy.data.objects.new(name, data)
        obj.matrix_world = TO_BLENDER @ matrix
        self.collection.objects.link(obj)
        return obj

    def build(self):
        self.font()
        self.spire()
        self.colonnade()
        self.lights(SWEEP_ANGLE)


def build_lake(collection):
    ice = principled("Lake", srgb(22, 26, 44), 0.04, **{"Specular IOR Level": 0.6})
    lake = bpy.data.objects.new("Lake", box_mesh((1200, 1200, 0.02)))
    lake.data.materials.append(ice)
    lake.location = (0.0, 0.0, -0.01)
    collection.objects.link(lake)


def build_sky(scene):
    world = bpy.data.worlds.new("Dusk")
    scene.world = world
    if not world.node_tree:
        world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    background = nodes["Background"]
    background.inputs["Strength"].default_value = 1.6
    coords = nodes.new("ShaderNodeTexCoord")
    split = nodes.new("ShaderNodeSeparateXYZ")
    ramp = nodes.new("ShaderNodeValToRGB")
    elements = ramp.color_ramp.elements
    elements[0].position, elements[0].color = 0.0, (0.95, 0.36, 0.22, 1.0)
    elements[1].position, elements[1].color = 1.0, (0.012, 0.012, 0.05, 1.0)
    for position, color in ((0.06, (0.55, 0.13, 0.42, 1.0)), (0.3, (0.12, 0.05, 0.26, 1.0))):
        element = elements.new(position)
        element.color = color
    links.new(coords.outputs["Generated"], split.inputs["Vector"])
    links.new(split.outputs["Z"], ramp.inputs["Fac"])
    links.new(ramp.outputs["Color"], background.inputs["Color"])

    sun_data = bpy.data.lights.new("SettingSun", "SUN")
    sun_data.color = (1.0, 0.55, 0.35)
    sun_data.energy = 2.0
    sun_data.angle = math.radians(2)
    sun = bpy.data.objects.new("SettingSun", sun_data)
    # From just above the horizon toward the sunset (FilmCamera's HEADING in Roblox space)
    toward_sun = r15_rig.ROBLOX_TO_BLENDER @ Vector((-0.917, 0.05, -0.399))
    sun.rotation_euler = (-toward_sun).to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(sun)


def append_skater(collection):
    """The R15 skater from skater.blend, standing in the arrival ring facing the font, mid-glide."""
    with bpy.data.libraries.load(SKATER_PATH, link=False) as (source, loaded):
        loaded.collections = [r15_rig.COLLECTION_NAME]
        loaded.actions = ["SkateRun"]
    skater = loaded.collections[0]
    collection.children.link(skater)
    for obj in list(skater.objects):
        if obj.name.startswith("Ice"):
            bpy.data.objects.remove(obj, do_unlink=True)
    arm = next(o for o in skater.objects if o.type == "ARMATURE")
    action = loaded.actions[0]
    arm.animation_data_create()
    arm.animation_data.action = action
    arm.animation_data.action_slot = action.slots[0]
    position = r15_rig.ROBLOX_TO_BLENDER @ Vector((0.0, 0.0, 11.0))
    arm.location = (position.x, position.y, arm.location.z)
    facing = r15_rig.ROBLOX_TO_BLENDER @ Vector((0.0, 0.0, -1.0))
    arm.rotation_euler = (0.0, 0.0, math.atan2(facing.x, -facing.y))
    return arm


def camera(scene, name, matrix, lens=None, vertical_fov=None, ortho_scale=None):
    data = bpy.data.cameras.new(name)
    if ortho_scale:
        data.type = "ORTHO"
        data.ortho_scale = ortho_scale
    elif vertical_fov:
        data.sensor_fit = "VERTICAL"
        data.angle = vertical_fov
    else:
        data.lens = lens
    data.clip_end = 2000
    obj = bpy.data.objects.new(name, data)
    obj.matrix_world = TO_BLENDER @ matrix
    scene.collection.objects.link(obj)
    return obj


def build_cameras(scene):
    # The game's follow camera behind the skater: 12 degree pitch, 40 studs out, framed 10% low, 90 degree lens
    focus = Vector((0.0, 3.0 + 8.0, 11.0))
    to_camera = Vector((0.0, math.sin(math.radians(12)), math.cos(math.radians(12))))
    follow = look_at(focus + to_camera * 40, focus) @ angles(math.atan(2 * 0.1 * math.tan(math.radians(45))), 0, 0)
    camera(scene, "GameView", follow, vertical_fov=math.radians(90))
    camera(scene, "Closer", look_at(Vector((26.0, 7.0, 30.0)), Vector((0.0, 9.0, 0.0))), lens=30)
    camera(scene, "MapView", look_at(Vector((0.0, 150.0, 0.001)), Vector((0.0, 0.0, 0.0))), ortho_scale=58)
    camera(scene, "FromAfar", look_at(Vector((-120.0, 14.0, 230.0)), Vector((0.0, 12.0, 0.0))), lens=45)


VIEWS = {"GameView": (1600, 800), "Closer": (1280, 720), "MapView": (900, 900), "FromAfar": (1280, 720)}


def build():
    bpy.ops.wm.read_homefile(use_empty=True)
    scene = bpy.context.scene
    scene.name = "Relic"
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = True
    relic_collection = bpy.data.collections.new("Relic")
    scene.collection.children.link(relic_collection)
    Relic(relic_collection).build()
    world_collection = bpy.data.collections.new("Setting")
    scene.collection.children.link(world_collection)
    build_lake(world_collection)
    build_sky(scene)
    append_skater(world_collection)
    scene.frame_set(7)
    build_cameras(scene)
    scene.camera = bpy.data.objects["GameView"]
    return scene


def use_gpu(scene):
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for device in prefs.devices:
            device.use = True
        scene.cycles.device = "GPU"
    except (KeyError, TypeError, AttributeError):
        scene.cycles.device = "CPU"


def render(scene, views=None):
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    use_gpu(scene)
    paths = []
    for name in views or VIEWS:
        scene.camera = bpy.data.objects[name]
        scene.render.resolution_x, scene.render.resolution_y = VIEWS[name]
        scene.render.resolution_percentage = 100
        scene.render.filepath = os.path.join(PREVIEW_DIR, f"relic_{name}.png")
        bpy.ops.render.render(write_still=True)
        paths.append(scene.render.filepath)
    scene.camera = bpy.data.objects["GameView"]
    return paths


def main(render_views=True):
    scene = build()
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    if render_views:
        print("\n".join(render(scene)))
