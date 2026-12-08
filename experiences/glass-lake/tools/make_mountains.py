"""Generates the panoramic mountain silhouettes that ring the lake.

Landscape.client wraps the panorama around the player on 24 curved beams, one per 15 degrees of azimuth, and
mirrors them under the ice. Strip k covers azimuths 15k to 15(k + 1) degrees, measured like Aurora.client
(x = cos, z = sin), so azimuth increases to the right when looking outward. Pixels are square at the ring radius.

Beam textures map image X across the beam's width and image Y along its length, so each strip is stored rotated:
rows run along the horizon with azimuth increasing down the image, and columns run up from the mountain base, which
sits just past EDGE_MARGIN clear columns.

Three ranges are composited back to front: a hazy far range, a snowy middle range, and dark near massifs. The
mountains only fill the half of the horizon facing the setting sun and sink into the lake toward either end. The
moon's half is a low forest of dark spruces, past a stretch of open lake at either end of the mountains and thinning
toward them, with a clearing where the moon sets. The sun is drawn four and a half times its real size, setting into a gap in
the ranges right of the tallest massif. It's behind the mountains, so their faces are in shadow: dark rock
and dim snow, lighter only where distance hazes them. The snow stays neutral so the additive beams layered on top
can tint it with whatever aurora is overhead, and Landscape.client dims the whole panorama away from the sun.

The sky's own sun disk draws over beams, so it's turned off and the sun is drawn here instead, into strips of its own
laid out like the mountain strips, with the mountains already cut out of it, for additive beams in the same place.

Village lights at the foot of the mountains go in their own thin strips, laid out like the mountain strips, for
additive beams on top of them. A few of them pulse now and then, each with a glow on a strip of its own laid out the
same way, so it lines up with its light and draws in the same order.

Writes tools/out/mountains_{k}.png, sun_{k}.png and lights_{k}_{group}.png for the strips that have anything on
them, and pulse_{n}.png (upload each as an Image asset), and mountains_preview.png.
"""

import math
import pathlib
import random
import struct
import zlib
from array import array
from dataclasses import dataclass

OUT = pathlib.Path(__file__).parent / "out"
RADIUS = 700  # studs; must match Landscape.client
# Roblox draws transparent things in order of how deep their middles are along the camera's view, and the film
# camera's wide lens shows about 65 degrees either side, so a strip much wider than 15 degrees could have its middle
# behind the camera while its end still shows, and be drawn in the wrong order with what's behind it
STRIPS = 24
STRIP_WIDTH = 256
# Beams wrap their texture along their length too, so a strip's two ends would blend with each other into a thin seam
# where it meets the next. So each strip's image carries, after its own columns, the next strip's first SEAM_PAD
# columns and the previous strip's last SEAM_PAD, enough to outlast the smaller copies the texture is drawn from at a
# distance, and Landscape.client stretches only its own columns over the beam (STRIP_SPAN)
SEAM_PAD = 8
IMAGE_LENGTH = STRIP_WIDTH + 2 * SEAM_PAD
HEIGHT = 256
WIDTH = STRIPS * STRIP_WIDTH
# Clear pixels written below the base and above the top of every strip: beams wrap their texture across their width,
# so a strip's opaque base would otherwise bleed into its top edge as a thin line, and the margin has to outlast the
# smaller copies the texture is drawn from at a distance. Landscape.client widens the beams to match
EDGE_MARGIN = 16
SUPERSAMPLE = 2
STUDS_PER_PIXEL = 2 * math.pi * RADIUS / WIDTH

SUN_AZIMUTH = 203.5  # Lighting:GetSunDirection() at ClockTime 17.9
# The drawn sun is four and a half times the size of a real one and setting into a gap in the ranges right of the massif, a
# little right of where the light comes from. Its center is below the horizon and only the top SUN_TOP degrees of
# the disk rise above the ice, which is all that hides it. Landscape.client draws it dimmer than a small sun would
# be, so the large disk doesn't flood the bloom
DISK_AZIMUTH = 223.0
SUN_DISK = 9.9  # degrees of radius
SUN_TOP = 6.75
SUN_ELEVATION = SUN_TOP - SUN_DISK  # of the disk's center
SUN_GLOW = 2.0  # degrees over which the glow outside the disk falls off
SUN_CORE = (255, 244, 222)
SUN_HALO = (255, 168, 112)
# The sun's window: 640 pixels (37.5 degrees) of azimuth centered on the sun, 256 pixels up from the ice, cut into
# the strips it overlaps
SUN_WINDOW = 640
SUN_ROWS = 256
# Where the massif stands, left of the sun
MASSIF_AZIMUTH = 195.0
MIST = (58, 50, 92)
# Degrees either side of the sun that the mountains reach, and how far before that they sink into the lake
MOUNTAIN_SPAN = 90
MOUNTAIN_FADE = 25
# Every range's height is scaled by this, snow lines included
MOUNTAIN_SCALE = 1.15
# Village lights at the foot of the mountains, in their own additive strips LIGHT_ROWS tall: two towns of
# (azimuth, spread in degrees, lights at the shore, lights climbing the slopes), one either side of the sun's gap
LIGHT_ROWS = 96
VILLAGES = [(205, 4.0, 40, 24), (240, 4.0, 40, 24)]
# Climbing lights thin out up the slopes: their rise above the shore is spread exponentially over CLIMBER_RISE
# pixels, and they dim by up to half toward the top of the strip
CLIMBER_RISE = 16
# Lights crowd the shore: their height above it is spread exponentially over LIGHT_CLIMB pixels, and a light is
# only kept on a farther range with the given chance
LIGHT_CLIMB = 2.5
LIGHT_KEEP = {"near": 1.0, "mid": 0.7, "far": 0.25}
LIGHT_DEPTH_BRIGHTNESS = {"near": 1.0, "mid": 0.7, "far": 0.45}
# A light is a few pixels across so it still shows through the film camera's wide lens, and so it holds steady as
# the camera sways: a smaller core is drawn about a screen pixel wide, and its brightest pixel swings by a fifth or
# more as it drifts between pixels, tipping its bloom in and out. Lights stay LIGHT_SPACING pixels apart, so a
# village reads as a glow with points in it
LIGHT_CORE = 1.8
LIGHT_HALO = 4.0
LIGHT_SPACING = 4.5
LIGHT_COLORS = [(255, 196, 120), (255, 176, 96), (255, 224, 172)]
LIGHT_SEED = 21
# Each light joins one of this many interleaved sets, each in its own strips, for when neighboring lights need
# to be animated apart; steady lights need only one
LIGHT_GROUPS = 1
# A few of the lights pulse now and then: PULSE_COUNT of the brighter ones, at least PULSE_SPACING degrees apart, picked
# with their own seed so the towns don't change. Each gets a strip of its own, laid out like the lights' strips, with
# a glow on it: the light's own core inside a wide halo, PULSE_HALO pixels to 1/e
PULSE_COUNT = 5
PULSE_SPACING = 1.0
PULSE_SEED = 5
PULSE_HALO = 7.0

# The forest on the moon's half of the horizon: dark conifers on a low shore from FOREST_FROM round through 0 to
# FOREST_TO, with open lake between it and either end of the mountains. It thins and shortens over its last
# FOREST_FADE degrees toward them, and opens into a clearing under the moon, which Landscape.client draws low over
# it
FOREST_FROM = 292
FOREST_TO = 115
FOREST_FADE = 20
MOON_CLEARING = (336.5, 8)  # azimuth and half-width in degrees
CLEARING_FADE = 6
FOREST_SEED = 31
# Scales the whole forest: its trees, the spacing between them, the hills they stand on, and the tree line. The
# heights and spacings below are at a scale of 1, a low shoreline that reads as barely above the horizon
FOREST_SCALE = 2
# Back to front: (color, shortest and tallest tree in degrees, mean spacing in pixels, haze at the base)
FOREST_ROWS = [
    ((30, 27, 50), (0.7, 1.4), 6, 0.35),
    ((9, 9, 18), (1.2, 2.4), 7, 0.15),
]
TALL_SPRUCE = 0.06  # chance a front-row tree is a lone tall spruce, 2.6 to 3.2 degrees
NARROW_SPRUCE = 0.7  # chance a tree is a narrow spruce rather than a fuller one
FOREST_FLOOR = (12, 11, 22)
FOREST_FLOOR_HEIGHT = 4  # pixels, give or take half, at full presence
# The forest also covers the hills behind the shore: trees are rooted on each hill's ground line, so they stand on
# its ridges and slopes against the sky, in a hazier layer right on the crest and a darker one a little below it.
# They thin out toward the tree line, above which the summits are bare
HILL_TREE_SPACING = 3.0  # mean pixels between trees along the ground, per layer
HILL_TREE_HEIGHT = (0.55, 1.0)  # degrees
# Back to front: (color, how far below the ground line the trees are rooted, in pixels)
HILL_TREE_LAYERS = [
    ((30, 27, 50), (0.5, 2.5)),
    ((14, 13, 26), (3, 9)),
]
TREE_LINE = 2.9  # degrees above the ice


@dataclass
class Range:
    features: list  # (azimuth, height, width, sharpness) in degrees; sharpness 2 is Gaussian, lower is pointier
    base: float  # elevation in degrees away from every feature
    jitter: float  # degrees of fractal detail on a full-height ridge
    roughness: float  # 0.5 is smooth, 0.65 is jagged
    seed: int
    rock: tuple
    snow: tuple
    snow_line: float  # summit elevation in degrees where snow starts to stick
    snow_depth: float  # fraction of a summit's height that its snow reaches down
    contrast: float  # how much darker shadowed faces are than lit ones
    rim: float  # glow along the crest
    opacity: float
    mist: float  # haze where the range meets the ice
    # 1 where the range stands at full height, easing to 0 where it sinks into the lake; the sun's half by default
    mask: object = None


def ranges(massif):
    """The three ranges, far to near, with the sunset massif centered at the given azimuth."""
    far = Range(
        features=[
            (massif - 20, 1.4, 30, 2),
            (DISK_AZIMUTH, -1.6, 14, 4),  # the gap the sun sets into
            (100, 0.5, 30, 2),
            (330, 0.6, 30, 2),
        ],
        base=1.1,
        jitter=0.7,
        roughness=0.52,
        seed=3,
        rock=(48, 42, 80),
        snow=(72, 68, 110),
        snow_line=1.8,
        snow_depth=0.3,
        contrast=0.2,
        rim=0.05,
        opacity=0.92,
        mist=0.35,
    )
    mid = Range(
        features=[
            (massif, 3.5, 18, 2),  # snowy shoulders behind the massif
            (DISK_AZIMUTH, -3.0, 14, 4),  # the gap the sun sets into
            (150, 3.4, 13, 2),
            (248, 3.6, 14, 2),
            (120, 2.2, 18, 4),  # flat-topped glacier
            (288, 2.4, 20, 2),
            (30, 1.0, 25, 2),
        ],
        base=0.5,
        jitter=1.0,
        roughness=0.56,
        seed=7,
        rock=(26, 23, 44),
        snow=(62, 62, 98),
        snow_line=2.4,
        snow_depth=0.4,
        contrast=0.35,
        rim=0.15,
        opacity=1,
        mist=0.3,
    )
    near = Range(
        features=[
            # Serrated massif left of the setting sun, and a lone rounded peak right of it
            (massif, 4.0, 18, 1.8),
            (massif - 9, 1.8, 2.0, 1.2),
            (massif - 2, 2.0, 1.7, 1.2),
            (massif + 4, 1.7, 1.9, 1.2),
            (244, 5.0, 3.8, 2),
            # Mountains flanking it
            (160, 5.5, 10, 1.6),
            (252, 5.0, 11, 1.6),
            # Low dark shores further around the lake
            (130, 2.5, 12, 2),
            (285, 2.5, 14, 2),
        ],
        base=-1.8,
        jitter=1.3,
        roughness=0.6,
        seed=11,
        rock=(14, 12, 26),
        snow=(52, 54, 86),
        snow_line=3.0,
        snow_depth=0.45,
        contrast=0.45,
        rim=0.2,
        opacity=1,
        mist=0.2,
    )
    return far, mid, near


FAR, MID, NEAR = ranges(MASSIF_AZIMUTH)

# Gentle rolling ground behind the forest so its canopy rises and falls a little, dark under the trees that cover
# it; it follows the forest's own presence, so it sinks toward the forest's ends and the moon's clearing
HILLS = Range(
    features=[
        (azimuth, height * FOREST_SCALE, width, sharpness)
        for azimuth, height, width, sharpness in [
            (308, 1.6, 10, 2),
            (8, 2.0, 14, 2),
            (38, 1.4, 16, 2),
            (68, 2.2, 13, 2),
            (100, 1.4, 10, 2),
        ]
    ],
    base=-0.4 * FOREST_SCALE,
    jitter=0.35 * FOREST_SCALE,
    roughness=0.5,
    seed=41,
    rock=(20, 18, 36),
    snow=(70, 68, 108),
    snow_line=9,
    snow_depth=0.35,
    contrast=0.25,
    rim=0.05,
    opacity=1,
    mist=0.3,
    mask=lambda azimuth: forest_presence(azimuth),
)

SHADOW_SNOW = (34, 36, 62)
RAY_FREQUENCY = 7  # gullies per unit of run over drop


def px(elevation):
    return RADIUS * math.tan(math.radians(elevation)) / STUDS_PER_PIXEL


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def envelope(r, azimuth):
    h = r.base
    for center, height, width, sharpness in r.features:
        d = (azimuth - center + 180) % 360 - 180
        h += height * math.exp(-abs(d / width) ** sharpness)
    return h


def periodic_fractal(length, nodes, roughness, seed):
    """Midpoint displacement around a closed loop, normalized to unit deviation."""
    rng = random.Random(seed)
    values = [rng.gauss(0, 1) for _ in range(nodes)]
    amplitude = roughness
    while len(values) < length:
        refined = []
        for i, a in enumerate(values):
            b = values[(i + 1) % len(values)]
            refined.append(a)
            refined.append((a + b) / 2 + rng.gauss(0, amplitude))
        values = refined
        amplitude *= roughness
    mean = sum(values) / len(values)
    deviation = math.sqrt(sum((v - mean) ** 2 for v in values) / len(values))
    return [(v - mean) / deviation for v in values]


def value_noise(count, seed):
    """Smooth noise in [0, 1] with one lattice point per unit, repeating every count units."""
    rng = random.Random(seed)
    lattice = [rng.random() for _ in range(count)]

    def sample(t):
        i = math.floor(t)
        f = t - i
        f = f * f * (3 - 2 * f)
        a, b = lattice[i % count], lattice[(i + 1) % count]
        return a + (b - a) * f

    return sample


def summits(crest, window=10, prominence=6, surroundings=40):
    """Columns whose crest stands above everything within window pixels on either side, and clearly above the
    lowest ground within surroundings pixels, so small bumps on flat ground don't count."""
    found = []
    for x in range(WIDTH):
        c = crest[x]
        if c <= 2:
            continue
        if not all(c > crest[(x + d) % WIDTH] for d in range(1, window + 1)):
            continue
        if not all(c >= crest[x - d] for d in range(1, window + 1)):
            continue
        if c - min(crest[(x + d) % WIDTH] for d in range(-surroundings, surroundings + 1)) >= prominence:
            found.append((x, c))
    return found


def summit_faces(crest, seed):
    """Treats every summit as a cone at its own depth, lower summits mostly in front, and lists for each column the
    faces that reach it, front to back.

    A face is (depth, offset from its summit, summit height, lean of its ridge line, phase, cone height here)."""
    rng = random.Random(seed)
    covering = [[] for _ in range(WIDTH)]
    for x0, h in summits(crest):
        slope = rng.uniform(0.65, 1.1)
        lean = rng.uniform(-0.35, 0.35)
        depth = -0.5 * h + rng.uniform(-30, 30)
        for d in range(-int(h / slope) - 2, int(h / slope) + 3):
            face = (depth, d, h, lean, x0 * 0.618, h - slope * abs(d))
            covering[(x0 + d) % WIDTH].append(face)
    for faces in covering:
        faces.sort()
    return covering


def extent(azimuth):
    """1 where the mountains stand at full height, easing to 0 toward the edges of the sun's half of the horizon."""
    d = abs((azimuth - SUN_AZIMUTH + 180) % 360 - 180)
    t = clamp((MOUNTAIN_SPAN - d) / MOUNTAIN_FADE)
    return t * t * (3 - 2 * t)


def crest_heights(r):
    samples = WIDTH * SUPERSAMPLE
    fractal = periodic_fractal(samples, 12, r.roughness, r.seed)
    heights = []
    for i in range(samples):
        azimuth = (i + 0.5) / samples * 360
        e = envelope(r, azimuth)
        rise = (e + r.jitter * clamp(e / 3, 0.2, 1.5) * fractal[i]) * MOUNTAIN_SCALE
        # Outside its mask the ground sinks below the ice, so the range ends in low shores
        m = (r.mask or extent)(azimuth)
        heights.append(px(m * rise - (1 - m) * 2))
    return heights


def render():
    size = WIDTH * HEIGHT
    red, green, blue, alpha = (array("f", bytes(4 * size)) for _ in range(4))

    for r in (HILLS, FAR, MID, NEAR):
        subs = crest_heights(r)
        crest = [(subs[2 * x] + subs[2 * x + 1]) / 2 for x in range(WIDTH)]
        covering = summit_faces(crest, r.seed + 500)
        gullies = value_noise(4096, r.seed + 100)
        ribs = value_noise(4096, r.seed + 200)
        warp = value_noise(4096, r.seed + 300)
        snow_line = px(r.snow_line * MOUNTAIN_SCALE)
        snow_ramp = px((r.snow_line + 1) * MOUNTAIN_SCALE) - snow_line
        shadow_snow = lerp(r.snow, SHADOW_SNOW, r.contrast)

        def snowiness(h):
            return clamp((h - snow_line) / snow_ramp)

        def shade(face, y):
            # Each face is lit on one side of its summit's ridge line; gullies and ribs radiate from the summit
            _, offset, h, lean, phase, _ = face
            offset += 6 * (warp(y / 10 + phase) - 0.5)
            ray = offset / max(3.0, h - y) - lean
            gully = gullies(ray * RAY_FREQUENCY + phase)
            rib = ribs(ray * RAY_FREQUENCY * 1.7 + phase)
            reach = r.snow_depth * h * (0.35 + 0.9 * gully)
            snow = snowiness(h) * clamp((reach - (h - y)) / max(2.0, 0.1 * h))
            return clamp(0.5 - 4 * ray), rib, snow * clamp(1.6 - rib)

        def shade_crest(x, c, y):
            # Ground above every summit's cone: evenly lit, with snow hanging down from the crest itself
            reach = r.snow_depth * 0.5 * c * (0.4 + 0.8 * gullies(x / 6))
            return 0.6, 0.5, snowiness(c) * clamp((reach - (c - y)) / 3)

        for x in range(WIDTH):
            s0, s1 = subs[2 * x], subs[2 * x + 1]
            top = min(HEIGHT, math.ceil(max(s0, s1)))
            if top <= 0:
                continue
            c = crest[x]
            faces = covering[x]

            for y in range(top):
                coverage = (clamp(s0 - y) + clamp(s1 - y)) / 2 * r.opacity
                if coverage <= 0:
                    continue
                # The nearest face covering this pixel wins, with its edge softened over a pixel and a half
                lit = rib = snow = 0.0
                remaining = 1.0
                for face in faces:
                    w = clamp((face[5] - y - 0.5) / 1.5 + 0.5)
                    if w <= 0:
                        continue
                    l, b, s = shade(face, y)
                    lit += l * w * remaining
                    rib += b * w * remaining
                    snow += s * w * remaining
                    remaining *= 1 - w
                    if remaining < 0.01:
                        break
                if remaining >= 0.01:
                    l, b, s = shade_crest(x, c, y)
                    lit += l * remaining
                    rib += b * remaining
                    snow += s * remaining

                rock = tuple(ch * (1 - r.contrast * (1 - lit)) * (0.88 + 0.24 * rib) for ch in r.rock)
                color = lerp(rock, lerp(shadow_snow, r.snow, lit), snow)
                depth = c - (y + 0.5)
                color = lerp(color, r.snow, r.rim * (0.5 + 0.5 * lit) * math.exp(-max(depth, 0) / 1.3))
                color = lerp(color, MIST, r.mist * clamp(1 - y / 5))

                i = y * WIDTH + x
                under = alpha[i] * (1 - coverage)
                total = coverage + under
                red[i] = (color[0] * coverage + red[i] * under) / total
                green[i] = (color[1] * coverage + green[i] * under) / total
                blue[i] = (color[2] * coverage + blue[i] * under) / total
                alpha[i] = total

    render_forest(red, green, blue, alpha)

    # Transparent pixels take the far range's color so filtering doesn't halo the silhouette edge
    for i in range(size):
        if alpha[i] == 0:
            red[i], green[i], blue[i] = FAR.rock
    return red, green, blue, alpha


def forest_presence(azimuth):
    """1 inside the forest, easing to 0 toward its ends and the moon's clearing."""
    span = (FOREST_TO - FOREST_FROM) % 360
    along = (azimuth - FOREST_FROM) % 360
    if along > span:
        return 0.0
    center, half = MOON_CLEARING
    clearing = abs((azimuth - center + 180) % 360 - 180) - half
    t = clamp(min(min(along, span - along) / FOREST_FADE, clearing / CLEARING_FADE))
    return t * t * (3 - 2 * t)


def render_forest(red, green, blue, alpha):
    """Composites the forest over the panorama: spruces rooted along the hills' ground line up to the tree line, then
    a low shore floor and rows of spruces along it, back to front. Toward its ends the shore trees grow sparse and
    short, so the forest grades into open lake."""
    rng = random.Random(FOREST_SEED)

    def over(x, y, color, coverage, haze):
        if coverage <= 0 or not 0 <= y < HEIGHT:
            return
        color = lerp(color, MIST, haze * clamp(1 - y / (5 * FOREST_SCALE)))
        i = y * WIDTH + x % WIDTH
        under = alpha[i] * (1 - coverage)
        total = coverage + under
        red[i] = (color[0] * coverage + red[i] * under) / total
        green[i] = (color[1] * coverage + green[i] * under) / total
        blue[i] = (color[2] * coverage + blue[i] * under) / total
        alpha[i] = total

    def tree(cx, base, h, w, color, haze):
        # A spruce: a crown narrowing to a thin leader, in drooping tiers of ragged branches
        tiers = rng.randint(5, 9)
        for y in range(math.ceil(h)):
            t = (y + 0.5) / h
            saw = (t * tiers) % 1
            half = max(0.45, w * max(0.0, 1 - t) ** 1.1 * (1 - 0.35 * saw) * rng.uniform(0.85, 1.15))
            for x in range(math.floor(cx - half - 1), math.ceil(cx + half + 1) + 1):
                over(x, base + y, color, clamp(half - abs(x + 0.5 - cx) + 0.5) * clamp(h - y), haze)

    def spruce_width(h):
        return h * (rng.uniform(0.13, 0.2) if rng.random() < NARROW_SPRUCE else rng.uniform(0.24, 0.34))

    start = FOREST_FROM / 360 * WIDTH
    span = (FOREST_TO - FOREST_FROM) % 360 / 360 * WIDTH
    trees = tallest_tree = 0

    # Hillside trees first, since the shore and its trees stand in front of them
    hills = crest_of(HILLS)
    line = px(TREE_LINE * FOREST_SCALE)
    low, high = HILL_TREE_HEIGHT
    for color, (shallow, deep) in HILL_TREE_LAYERS:
        along = 0.0
        while True:
            along += max(1.5 * FOREST_SCALE, rng.expovariate(1 / (HILL_TREE_SPACING * FOREST_SCALE)))
            if along >= span:
                break
            cx = start + along
            ground = hills[math.floor(cx) % WIDTH]
            # None where the hills barely rise above the shore, fewer toward the tree line, none above it
            if ground < 4 * FOREST_SCALE or rng.random() > clamp((line - ground) / (0.25 * line)):
                continue
            h = px(rng.uniform(low, high) * FOREST_SCALE)
            root = rng.uniform(shallow, deep) * FOREST_SCALE
            tree(cx, math.floor(ground - root), h, spruce_width(h), color, 0)
            trees += 1

    floor = value_noise(512, FOREST_SEED + 1)
    for x in range(WIDTH):
        presence = forest_presence((x + 0.5) / WIDTH * 360)
        if presence <= 0:
            continue
        height = presence * FOREST_FLOOR_HEIGHT * FOREST_SCALE * (0.5 + floor(x / 40))
        for y in range(math.ceil(height)):
            over(x, y, FOREST_FLOOR, clamp(height - y), 0.3)

    for row, (color, (low, high), spacing, haze) in enumerate(FOREST_ROWS):
        along = 0.0
        while True:
            along += max(2.0 * FOREST_SCALE, rng.expovariate(1 / (spacing * FOREST_SCALE)))
            if along >= span:
                break
            cx = start + along
            presence = forest_presence(cx / WIDTH * 360)
            if rng.random() > presence:
                continue
            front = row == len(FOREST_ROWS) - 1
            if front and rng.random() < TALL_SPRUCE * presence:
                degrees = rng.uniform(2.6, 3.2) * FOREST_SCALE
            else:
                degrees = rng.uniform(low, high) * (0.55 + 0.45 * presence) * FOREST_SCALE
            h = px(degrees)
            tree(cx, 0, h, spruce_width(h), color, haze)
            trees += 1
            tallest_tree = max(tallest_tree, degrees)
    print(f"the forest has {trees} trees, the tallest {tallest_tree:.1f} degrees")


def chunk(tag, data):
    c = struct.pack(">I", len(data)) + tag + data
    return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def write_png(path, width, height, rows, color_type):
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, color_type, 0, 0, 0))
    raw = b"".join(b"\x00" + row for row in rows)
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def byte(v):
    return max(0, min(255, int(round(v))))


def with_margins(row):
    """One strip column of RGBA pixels, base first, with EDGE_MARGIN clear pixels at either end. They keep the color
    of the pixel beside them so filtering doesn't halo the edges."""
    below = bytes(row[0:3]) + b"\x00"
    above = bytes(row[-4:-1]) + b"\x00"
    return below * EDGE_MARGIN + bytes(row) + above * EDGE_MARGIN


def image_columns(k):
    """The panorama columns strip k's image holds, in order: its own, then the next strip's first SEAM_PAD and the
    previous strip's last SEAM_PAD."""
    start = k * STRIP_WIDTH
    end = start + STRIP_WIDTH
    return (list(range(start, end)) + [(end + i) % WIDTH for i in range(SEAM_PAD)]
            + [(start - SEAM_PAD + i) % WIDTH for i in range(SEAM_PAD)])


def write_strips(red, green, blue, alpha):
    """Writes the strips with anything on them and returns their indices; empty strips get no file."""
    written = []
    for k in range(STRIPS):
        path = OUT / f"mountains_{k}.png"
        if not any(alpha[y * WIDTH + x] > 0 for x in range(k * STRIP_WIDTH, (k + 1) * STRIP_WIDTH) for y in range(HEIGHT)):
            path.unlink(missing_ok=True)
            continue
        written.append(k)
        rows = []
        for x in image_columns(k):
            row = bytearray()
            for y in range(HEIGHT):
                i = y * WIDTH + x
                row += bytes((byte(red[i]), byte(green[i]), byte(blue[i]), byte(alpha[i] * 255)))
            rows.append(with_margins(row))
        write_png(path, HEIGHT + 2 * EDGE_MARGIN, IMAGE_LENGTH, rows, 6)
    return written


def tallest(alpha, from_azimuth, to_azimuth):
    """Elevation in degrees and azimuth of the highest opaque pixel between two azimuths."""
    best = (0.0, from_azimuth)
    for x in range(round(from_azimuth / 360 * WIDTH), round(to_azimuth / 360 * WIDTH)):
        column = x % WIDTH
        for y in range(HEIGHT - 1, -1, -1):
            if alpha[y * WIDTH + column] > 0.5:
                best = max(best, (elevation_at(y), (column + 0.5) / WIDTH * 360))
                break
    return best


def elevation_at(y):
    return math.degrees(math.atan((y + 0.5) * STUDS_PER_PIXEL / RADIUS))


def sun_light(azimuth, elevation):
    """The sun's light at a point in the sky, 0 to 255 per channel."""
    d = math.hypot((azimuth - DISK_AZIMUTH + 180) % 360 - 180, elevation - SUN_ELEVATION)
    core = clamp((SUN_DISK - d) / 0.2 + 0.5)
    halo = 0.45 * math.exp(-max(0.0, d - SUN_DISK) / SUN_GLOW) * (1 - core)
    return tuple(c * core + h * halo for c, h in zip(SUN_CORE, SUN_HALO))


def sun_window_start():
    return round(DISK_AZIMUTH / 360 * WIDTH) - SUN_WINDOW // 2


def sun_visible_area(alpha):
    """Square degrees of the sun's disk left showing above the ice and in front of the mountains."""
    start = sun_window_start()
    shown = 0.0
    for j in range(SUN_WINDOW):
        x = (start + j) % WIDTH
        azimuth = (x + 0.5) / WIDTH * 360
        for y in range(SUN_ROWS):
            if math.hypot((azimuth - DISK_AZIMUTH + 180) % 360 - 180, elevation_at(y) - SUN_ELEVATION) < SUN_DISK:
                rows = math.degrees(math.atan((y + 1) * STUDS_PER_PIXEL / RADIUS) - math.atan(y * STUDS_PER_PIXEL / RADIUS))
                shown += (1 - alpha[y * WIDTH + x]) * 360 / WIDTH * rows
    return shown


def write_sun(alpha):
    """The sun, with everything the mountains cover cut out of it, on sun_{k}.png for each strip its window overlaps,
    laid out like the mountain strips and clear outside the window. Returns those strips' indices."""
    start = sun_window_start()
    window = {}
    for j in range(SUN_WINDOW):
        x = (start + j) % WIDTH
        azimuth = (x + 0.5) / WIDTH * 360
        # The glow fades out toward the window's sides and top so it has no visible border
        edge = clamp(min(j, SUN_WINDOW - 1 - j) / 24)
        row = bytearray()
        for y in range(SUN_ROWS):
            light = sun_light(azimuth, elevation_at(y))
            peak = max(max(light), 1e-6)
            shown = (1 - alpha[y * WIDTH + x]) * edge * clamp((SUN_ROWS - 1 - y) / 24)
            row += bytes((byte(light[0] / peak * 255), byte(light[1] / peak * 255), byte(light[2] / peak * 255)))
            row += bytes((byte(peak * shown),))
        window[x] = with_margins(row)
    clear = with_margins(bytes((255, 255, 255, 0)) * SUN_ROWS)
    written = []
    for k in range(STRIPS):
        columns = range(k * STRIP_WIDTH, (k + 1) * STRIP_WIDTH)
        path = OUT / f"sun_{k}.png"
        if not any(x in window for x in columns):
            path.unlink(missing_ok=True)
            continue
        write_png(path, SUN_ROWS + 2 * EDGE_MARGIN, IMAGE_LENGTH, [window.get(x, clear) for x in image_columns(k)], 6)
        written.append(k)
    return written


def crest_of(r):
    """Height in pixels of a range's crest in each column."""
    subs = crest_heights(r)
    return [(subs[2 * x] + subs[2 * x + 1]) / 2 for x in range(WIDTH)]


def render_lights(alpha):
    """Village lights: warm points on solid ground near the foot of whichever range is in front, crowding the shore
    and rarer and dimmer on the farther ranges. Returns each group's weighted red, green, and blue sums and glow,
    LIGHT_ROWS rows tall, and every light placed as (x, y, strength, color, village)."""
    rng = random.Random(LIGHT_SEED)
    near, mid = crest_of(NEAR), crest_of(MID)
    size = WIDTH * LIGHT_ROWS
    groups = [tuple(array("f", bytes(4 * size)) for _ in range(4)) for _ in range(LIGHT_GROUPS)]
    spots = []
    lights = []
    reach = math.ceil(LIGHT_HALO * 2.5)

    def place(azimuth, y, village):
        x = round(azimuth / 360 * WIDTH) % WIDTH
        if y > LIGHT_ROWS - 6:
            return False
        if not all(alpha[(y + dy) * WIDTH + (x + dx) % WIDTH] > 0.99 for dy in (-2, 0, 2, 5) for dx in (-3, 0, 3)):
            return False
        if any(math.hypot((x - sx + WIDTH // 2) % WIDTH - WIDTH // 2, y - sy) < LIGHT_SPACING for sx, sy in spots):
            return False
        depth = "near" if near[x] > y + 5 else "mid" if mid[x] > y + 5 else "far"
        if rng.random() > LIGHT_KEEP[depth]:
            return False
        spots.append((x, y))
        strength = LIGHT_DEPTH_BRIGHTNESS[depth] * rng.uniform(0.55, 1.0) * (1 - 0.5 * y / LIGHT_ROWS)
        color = rng.choice(LIGHT_COLORS)
        lights.append((x, y, strength, color, village))
        red, green, blue, glow = groups[rng.randrange(LIGHT_GROUPS)]
        for dy in range(-reach, reach + 1):
            if not 0 <= y + dy < LIGHT_ROWS:
                continue
            for dx in range(-reach, reach + 1):
                d2 = dx * dx + dy * dy
                v = strength * (math.exp(-d2 / (2 * LIGHT_CORE ** 2)) + 0.25 * math.exp(-d2 / (2 * LIGHT_HALO ** 2)))
                i = (y + dy) * WIDTH + (x + dx) % WIDTH
                red[i] += color[0] * v
                green[i] += color[1] * v
                blue[i] += color[2] * v
                glow[i] += v
        return True

    for village, (center, spread, count, climbers) in enumerate(VILLAGES):
        made = tries = 0
        while made < count and tries < count * 12:
            tries += 1
            azimuth = center + rng.gauss(0, spread / 2)
            made += place(azimuth, 3 + min(int(rng.expovariate(1 / LIGHT_CLIMB)), 12), village)
        # Climbers only stick where the ground reaches their height, so they follow the slopes up
        made = tries = 0
        while made < climbers and tries < climbers * 30:
            tries += 1
            made += place(center + rng.gauss(0, spread), 6 + int(rng.expovariate(1 / CLIMBER_RISE)), village)
    return groups, lights


def pick_pulses(lights):
    """The lights that pulse: PULSE_COUNT of the brighter half, taken from each village in turn, at least
    PULSE_SPACING degrees apart, and far enough inside their strip that the glow fits on it, as (x, y, color), west to
    east."""
    reach = math.ceil(3 * PULSE_HALO)
    rng = random.Random(PULSE_SEED)
    bright = sorted(lights, key=lambda light: -light[2])[: len(lights) // 2]
    pools = [[light for light in bright if light[4] == v] for v in range(len(VILLAGES))]
    for pool in pools:
        rng.shuffle(pool)
    picked = []
    while len(picked) < PULSE_COUNT and any(pools):
        for pool in pools:
            while pool and len(picked) < PULSE_COUNT:
                x, y, _, color, _ = pool.pop()
                inside = reach <= x % STRIP_WIDTH < STRIP_WIDTH - reach
                if inside and all(abs(x - other) * 360 / WIDTH >= PULSE_SPACING for other, *_ in picked):
                    picked.append((x, y, color))
                    break
    return sorted(picked)


def write_pulses(pulses):
    """Writes pulse_{n}.png for each pulsing light: a strip laid out like the lights' strips, white, with a glow
    centered on the light that fades to nothing well inside the strip. Returns the strip each one is on."""
    strips = []
    for n, (x, y, _) in enumerate(pulses):
        k = x // STRIP_WIDTH
        rows = []
        for column in image_columns(k):
            row = bytearray()
            for up in range(LIGHT_ROWS):
                d2 = (column - x) ** 2 + (up - y) ** 2
                v = math.exp(-d2 / (2 * LIGHT_CORE ** 2)) + 0.35 * math.exp(-d2 / (2 * PULSE_HALO ** 2))
                row += bytes((255, 255, 255, byte(min(v, 1) * 255)))
            rows.append(with_margins(row))
        write_png(OUT / f"pulse_{n}.png", LIGHT_ROWS + 2 * EDGE_MARGIN, IMAGE_LENGTH, rows, 6)
        strips.append(k)
    return strips


def write_light_strips(groups):
    """Writes lights_{strip}_{group}.png for every group of each strip that has lights on it, laid out like the
    mountain strips, and returns those strips' indices."""
    written = []
    for k in range(STRIPS):
        columns = range(k * STRIP_WIDTH, (k + 1) * STRIP_WIDTH)
        lit = any(glow[y * WIDTH + x] > 0.004 for *_, glow in groups for x in columns for y in range(LIGHT_ROWS))
        for g, (red, green, blue, glow) in enumerate(groups):
            path = OUT / f"lights_{k}_{g}.png"
            if not lit:
                path.unlink(missing_ok=True)
                continue
            rows = []
            for x in image_columns(k):
                row = bytearray()
                for y in range(LIGHT_ROWS):
                    i = y * WIDTH + x
                    v = glow[i]
                    color = (red[i] / v, green[i] / v, blue[i] / v) if v > 0 else LIGHT_COLORS[0]
                    row += bytes((byte(color[0]), byte(color[1]), byte(color[2]), byte(min(v, 1) * 255)))
                rows.append(with_margins(row))
            write_png(path, LIGHT_ROWS + 2 * EDGE_MARGIN, IMAGE_LENGTH, rows, 6)
        if lit:
            written.append(k)
    return written


def preview_sky(azimuth, elevation):
    sunward = max(0.0, math.cos(math.radians(azimuth - SUN_AZIMUTH))) ** 4
    t = clamp(elevation / 25)
    away = lerp((150, 105, 150), (35, 28, 85), t)
    warm = lerp((255, 175, 110), (95, 60, 135), t)
    return tuple(min(255, s + l) for s, l in zip(lerp(away, warm, sunward), sun_light(azimuth, elevation)))


def write_preview(red, green, blue, alpha, lights):
    """Two rows of 180 degrees at half resolution, each with its reflection below, with the village lights added on
    top at the brightest of the pixels each preview pixel covers."""
    scale = 2
    half = WIDTH // 2
    above, below = HEIGHT // scale, 48
    rows = []
    for start in (0, half):
        for py in list(range(above - 1, -1, -1)) + [-1 - j for j in range(below)]:
            row = bytearray()
            for pxl in range(half // scale):
                x = start + pxl * scale
                y = py * scale if py >= 0 else (-1 - py) * scale
                acc = [0.0, 0.0, 0.0, 0.0]
                for dx in range(scale):
                    for dy in range(scale):
                        i = (y + dy) * WIDTH + x + dx
                        a = alpha[i]
                        acc[0] += red[i] * a
                        acc[1] += green[i] * a
                        acc[2] += blue[i] * a
                        acc[3] += a
                n = scale * scale
                a = acc[3] / n
                azimuth = (x + 0.5) / WIDTH * 360
                elevation = math.degrees(math.atan((y + 1) * STUDS_PER_PIXEL / RADIUS))
                sky = preview_sky(azimuth, elevation)
                land = tuple(v / acc[3] for v in acc[:3]) if acc[3] > 0 else sky
                color = lerp(sky, land, a)
                if y < LIGHT_ROWS:
                    block = [(y + dy) * WIDTH + x + dx for dx in range(scale) for dy in range(scale) if y + dy < LIGHT_ROWS]
                    i = max(block, key=lambda j: lights[3][j])
                    g = lights[3][i]
                    if g > 0:
                        color = tuple(c + lights[k][i] / g * min(g, 1) for k, c in enumerate(color))
                if py < 0:
                    color = lerp(tuple(v * 0.8 for v in color), (90, 125, 160), 0.2)
                row += bytes(byte(v) for v in color)
            rows.append(bytes(row))
        rows.append(bytes(3 * (half // scale)))
    write_png(OUT / "mountains_preview.png", half // scale, len(rows), rows, 2)


def main():
    OUT.mkdir(exist_ok=True)
    channels = render()
    written = write_strips(*channels)
    sun = write_sun(channels[3])
    groups, lights = render_lights(channels[3])
    lit = write_light_strips(groups)
    pulses = pick_pulses(lights)
    pulse_strips = write_pulses(pulses)
    combined = [array("f", map(sum, zip(*(group[c] for group in groups)))) for c in range(4)]
    write_preview(*channels, combined)
    print(f"wrote strips {written} and the sun on strips {sun} to {OUT}; {STUDS_PER_PIXEL:.3f} studs per pixel")
    print(f"placed {len(lights)} village lights in {LIGHT_GROUPS} groups on lights strips {lit}, "
          f"{LIGHT_ROWS * STUDS_PER_PIXEL:.1f} studs tall")
    print("pulsing lights for PULSES in Landscape.client, from pulse_{n}.png:")
    for n, ((x, y, color), k) in enumerate(zip(pulses, pulse_strips)):
        print(f"\tpulse_{n}: strip {k + 1}, color Color3.fromRGB({color[0]}, {color[1]}, {color[2]}), "
              f"azimuth {(x + 0.5) / WIDTH * 360:.2f}, {(y + 0.5) * STUDS_PER_PIXEL:.1f} studs up")
    peak, at = tallest(channels[3], MASSIF_AZIMUTH - 15, MASSIF_AZIMUTH + 15)
    print(f"the massif peaks at {peak:.1f} degrees (azimuth {at:.1f})")
    for name, (a, b) in {"left": (SUN_AZIMUTH - 90, MASSIF_AZIMUTH - 15), "right": (MASSIF_AZIMUTH + 15, SUN_AZIMUTH + 90)}.items():
        peak, at = tallest(channels[3], a, b)
        print(f"tallest {name} of it: {peak:.1f} degrees (azimuth {at:.1f})")
    print(f"mountain strips are {HEIGHT * STUDS_PER_PIXEL:.1f} studs tall, the sun's {SUN_ROWS * STUDS_PER_PIXEL:.1f}")
    shown = sun_visible_area(channels[3])
    print(f"{shown:.1f} square degrees of the sun show, {shown / (math.pi * SUN_DISK ** 2):.0%} of its disk")
    half = math.sqrt(max(0.0, SUN_DISK ** 2 - SUN_ELEVATION ** 2))
    peak, at = tallest(channels[3], DISK_AZIMUTH - half, DISK_AZIMUTH + half)
    print(f"the sun meets the horizon {half:.1f} degrees either side of azimuth {DISK_AZIMUTH}; "
          f"the tallest ground in between is {peak:.1f} degrees (azimuth {at:.1f})")


if __name__ == "__main__":
    main()
