"""Ice emotes: the shapes a skater traces on the ice so their foot carving draws a symbol or a short phrase.

Writes src/ReplicatedStorage/IceEmotes.luau, every stroke and hop as points SPACING apart, and
tools/out/ice_emotes_preview.png to check them, hops dotted. Run: python3 tools/make_ice_emotes.py

Shapes are in studs with x to the right and y away from the camera, and start where the skater stands. Skating sets
their scale: at emote pace the glide can't turn much tighter than a few studs, so loops need to be several studs
across. Between strokes the skater hops, leaping each time they land and leaving no marks, along a curve from the end
of one stroke to the start of the next; it leaves and joins them in line, through any control points given, so a hop
that has to turn right round loops out wide enough to skate. Curves go through their control points as centripetal
Catmull-Rom splines.
"""

import math
import pathlib
import struct
import zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
MODULE = ROOT / "src" / "ReplicatedStorage" / "IceEmotes.luau"
PREVIEW = ROOT / "tools" / "out" / "ice_emotes_preview.png"

SPACING = 2.0  # studs between points in the module
X_HEIGHT = 20.0  # studs; cursive letters are designed with an x-height of 1
CAP_HEIGHT = 36.0  # studs; block capitals are designed with a cap height of 1
CORNER = 0.08  # of the cap height: how far either side of a block capital's corner its rounding starts
SYMBOL_SIZE = 56.0  # studs across a symbol's longer side
SAMPLES = 24  # polyline points per Catmull-Rom span


def catmull_rom(points, samples=SAMPLES):
    """A centripetal Catmull-Rom spline through `points`, as a dense polyline."""
    if len(points) < 2:
        return list(points)
    padded = [points[0]] + list(points) + [points[-1]]
    out = []
    for i in range(1, len(padded) - 2):
        p0, p1, p2, p3 = padded[i - 1], padded[i], padded[i + 1], padded[i + 2]

        def knot(t, a, b):
            d = math.dist(a, b)
            return t + max(d, 1e-6) ** 0.5

        t0 = 0.0
        t1 = knot(t0, p0, p1)
        t2 = knot(t1, p1, p2)
        t3 = knot(t2, p2, p3)
        for s in range(samples):
            t = t1 + (t2 - t1) * s / samples

            def lerp(a, b, ta, tb):
                if tb - ta < 1e-9:
                    return a
                w = (t - ta) / (tb - ta)
                return (a[0] + (b[0] - a[0]) * w, a[1] + (b[1] - a[1]) * w)

            a1 = lerp(p0, p1, t0, t1)
            a2 = lerp(p1, p2, t1, t2)
            a3 = lerp(p2, p3, t2, t3)
            b1 = lerp(a1, a2, t0, t2)
            b2 = lerp(a2, a3, t1, t3)
            out.append(lerp(b1, b2, t1, t2))
    out.append(points[-1])
    return out


def resample(polyline, spacing=SPACING):
    """Points `spacing` apart along a polyline, keeping its ends."""
    out = [polyline[0]]
    carried = 0.0
    for a, b in zip(polyline, polyline[1:]):
        length = math.dist(a, b)
        position = spacing - carried
        while position <= length:
            w = position / length
            out.append((a[0] + (b[0] - a[0]) * w, a[1] + (b[1] - a[1]) * w))
            position += spacing
        carried = (carried + length) % spacing
    if math.dist(out[-1], polyline[-1]) > spacing * 0.3:
        out.append(polyline[-1])
    return out


def parametric(f, t0, t1, steps=600):
    return [f(t0 + (t1 - t0) * i / steps) for i in range(steps + 1)]


def fit(strokes, size):
    """Scales strokes so their longer side is `size`."""
    xs = [p[0] for s in strokes for p in s]
    ys = [p[1] for s in strokes for p in s]
    scale = size / max(max(xs) - min(xs), max(ys) - min(ys))
    return [[(x * scale, y * scale) for x, y in s] for s in strokes]


def rounded(corners, cut, steps=16):
    """Straight lines through `corners`, each turn rounded off from `cut` before the corner to `cut` after it."""
    out = [corners[0]]
    for a, p, b in zip(corners, corners[1:], corners[2:]):
        before = min(cut, math.dist(a, p) / 2) / math.dist(a, p)
        after = min(cut, math.dist(p, b) / 2) / math.dist(p, b)
        start = (p[0] + (a[0] - p[0]) * before, p[1] + (a[1] - p[1]) * before)
        end = (p[0] + (b[0] - p[0]) * after, p[1] + (b[1] - p[1]) * after)
        for i in range(steps + 1):
            t = i / steps
            out.append(tuple((1 - t) ** 2 * s + 2 * (1 - t) * t * c + t * t * e for s, c, e in zip(start, p, end)))
    out.append(corners[-1])
    return out


def hop(a, b, through):
    """The path from the end of stroke `a` to the start of stroke `b` through `through`, leaving and joining in line."""
    control = [a[-3], a[-1]] + list(through) + [b[0], b[2]]
    return catmull_rom(control)[SAMPLES:(len(control) - 2) * SAMPLES + 1]


def heart():
    def f(t):
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        return (x, y)

    # From the bottom tip, up the left lobe, through the notch, and round the right lobe back to the tip
    return fit([parametric(f, math.pi, 3 * math.pi)], SYMBOL_SIZE)


def snowflake():
    # A circle plus a smaller one turning the other way five times as fast: six lobes, each tip curling into a loop
    def f(t):
        x = math.cos(t) + 0.42 * math.cos(-5 * t)
        y = math.sin(t) + 0.42 * math.sin(-5 * t)
        # Turned so a tip points away from the camera, and the skater starts there
        return (-y, x)

    return fit([parametric(f, 0, 2 * math.pi, 1200)], SYMBOL_SIZE)


def figure_eight():
    # A lemniscate standing upright, so it reads as an 8: from the crossing, up and round the top loop, then the bottom
    def f(t):
        return (math.sin(t) * math.cos(t), math.sin(t))

    return fit([parametric(f, 0, 2 * math.pi)], SYMBOL_SIZE)


# Cursive phrases: control points with an x-height of 1, ascenders at about 2.2 and descenders at about -1.1. Each
# list is one stroke the skater keeps their feet down for
HELLO = [
    [
        (0.0, 0.0), (0.25, 0.35),
        # h: a tall loop, down to the baseline, then the hump
        (0.55, 1.3), (0.66, 2.0), (0.5, 2.28), (0.34, 2.0), (0.33, 1.0), (0.32, 0.05),
        (0.45, 0.62), (0.66, 0.95), (0.86, 0.72), (0.86, 0.25), (1.0, 0.02), (1.18, 0.1),
        # e
        (1.45, 0.45), (1.56, 0.8), (1.42, 0.98), (1.25, 0.8), (1.28, 0.3), (1.48, 0.02), (1.7, 0.1),
        # l
        (2.0, 1.1), (2.14, 1.9), (2.0, 2.28), (1.84, 1.95), (1.84, 0.9), (1.9, 0.2), (2.1, 0.0), (2.28, 0.1),
        # l
        (2.58, 1.1), (2.72, 1.9), (2.58, 2.28), (2.42, 1.95), (2.42, 0.9), (2.48, 0.2), (2.68, 0.0), (2.86, 0.1),
        # o, closing at the top and leaving with a flourish
        (3.08, 0.55), (3.3, 0.96), (3.56, 0.84), (3.6, 0.38), (3.44, 0.04), (3.2, 0.1), (3.14, 0.5), (3.34, 0.94),
        (3.62, 1.02), (3.9, 0.94),
    ]
]

SEE_YA = [
    [
        (0.0, 0.0), (0.3, 0.5),
        # s
        (0.52, 1.0), (0.6, 0.68), (0.72, 0.42), (0.68, 0.12), (0.48, 0.0), (0.3, 0.1), (0.38, 0.2), (0.58, 0.12),
        (0.8, 0.14),
        # e
        (1.06, 0.45), (1.17, 0.8), (1.03, 0.98), (0.86, 0.8), (0.89, 0.3), (1.09, 0.02), (1.31, 0.1),
        # e
        (1.57, 0.45), (1.68, 0.8), (1.54, 0.98), (1.37, 0.8), (1.4, 0.3), (1.6, 0.02), (1.84, 0.12),
    ],
    [
        # y: a cup, then down into the descender's loop and back up to the baseline. It starts close enough to the
        # end of "see" for a hop at emote pace to clear the gap
        (2.08, 0.5), (2.16, 0.96), (2.22, 0.42), (2.36, 0.05), (2.56, 0.2), (2.68, 0.96),
        (2.64, 0.0), (2.56, -0.78), (2.4, -1.1), (2.26, -0.95), (2.36, -0.45), (2.64, -0.06), (2.84, 0.16),
        # a: up to the top of the bowl, round it, and down its right side
        (3.2, 0.86), (3.0, 0.98), (2.82, 0.72), (2.86, 0.2), (3.04, 0.02), (3.22, 0.36), (3.27, 0.96),
        (3.25, 0.3), (3.36, 0.02), (3.56, 0.12),
    ],
]

# Block capitals: each list is one stroke's corners, with a cap height of 1, in an order that keeps the hops between
# them short and lets each leave heading roughly where the next stroke starts
AFK = [
    # A: the crossbar leftward, then up the left leg, over the apex and down the right
    [(0.656, 0.36), (0.144, 0.36)],
    [(0.0, 0.0), (0.4, 1.0), (0.8, 0.0)],
    # F: the middle bar, then the top bar leftward and down the stem
    [(1.1, 0.52), (1.48, 0.52)],
    [(1.6, 1.0), (1.1, 1.0), (1.1, 0.0)],
    # K: up the stem, then down the arm to it and out along the leg
    [(1.9, 0.0), (1.9, 1.0)],
    [(2.5, 1.0), (1.92, 0.44), (2.5, 0.0)],
]
AFK_HOPS = [
    # Round the outside of the A's left leg, into it from below
    [(-0.02, 0.36), (-0.15, 0.31), (-0.23, 0.17), (-0.22, 0.0), (-0.14, -0.13)],
    # Down past the A's foot, and up into the F's middle bar
    [(0.87, -0.14), (0.97, -0.2), (1.03, -0.08), (1.0, 0.2), (1.03, 0.45)],
    # Round the right of the F, into its top bar
    [(1.58, 0.53), (1.68, 0.6), (1.73, 0.74), (1.71, 0.88), (1.66, 0.97)],
    # Under the F, into the K's stem
    [(1.12, -0.18), (1.25, -0.32), (1.5, -0.38), (1.75, -0.32), (1.88, -0.18)],
    # Over the K, into its arm
    [(1.92, 1.12), (2.04, 1.22), (2.25, 1.26), (2.46, 1.22), (2.6, 1.12), (2.6, 1.04)],
]


def cursive(strokes):
    return [[(x * X_HEIGHT, y * X_HEIGHT) for x, y in catmull_rom(s)] for s in strokes], []


def block(strokes, hops):
    def studs(points):
        return [(x * CAP_HEIGHT, y * CAP_HEIGHT) for x, y in points]

    return [rounded(studs(s), CORNER * CAP_HEIGHT) for s in strokes], [studs(h) for h in hops]


# Each emote's maker returns its strokes in studs, and control points for the hops between them (any left out go
# straight across)
EMOTES = [
    ("heart", "Heart", "Skating a heart", lambda: (heart(), [])),
    ("snowflake", "Snowflake", "Skating a snowflake", lambda: (snowflake(), [])),
    ("figureEight", "Figure eight", "Skating a figure eight", lambda: (figure_eight(), [])),
    ("hello", "hello", "Writing hello", lambda: cursive(HELLO)),
    ("seeYa", "see ya", "Writing see ya", lambda: cursive(SEE_YA)),
    ("afk", "AFK", "Writing AFK", lambda: block(AFK, AFK_HOPS)),
]


def build():
    """Each emote's strokes and hops, resampled and moved so the first point is the origin."""
    built = []
    for name, title, caption, make in EMOTES:
        strokes, throughs = make()
        strokes = [resample(s) for s in strokes]
        throughs = list(throughs) + [[]] * (len(strokes) - 1 - len(throughs))
        hops = [resample(hop(a, b, through)) for a, b, through in zip(strokes, strokes[1:], throughs)]
        ox, oy = strokes[0][0]
        strokes, hops = ([[(x - ox, y - oy) for x, y in s] for s in group] for group in (strokes, hops))
        built.append((name, title, caption, strokes, hops))
    return built


def write_module(built):
    lines = [
        "--!strict",
        "-- Ice emotes: shapes a skater traces on the ice so their foot carving draws a symbol or a short phrase.",
        "-- Generated by tools/make_ice_emotes.py, which also renders tools/out/ice_emotes_preview.png; change the shapes",
        "-- there.",
        "--",
        "-- Each stroke is a list of points SPACING studs apart, in studs from where the skater starts: x to the right and y",
        "-- away from the camera, so the shape reads upright from the view the skater started it in. hops[i] is the way from",
        "-- the end of stroke i to the start of the next, ends included, which the skater crosses leaping so no line joins",
        "-- them.",
        "",
        "export type Emote = {",
        "\tname: string,",
        "\ttitle: string,",
        "\tcaption: string,",
        "\tstrokes: { { Vector2 } },",
        "\thops: { { Vector2 } },",
        "}",
        "",
        "local function path(coordinates: { number }): { Vector2 }",
        "\tlocal points = table.create(#coordinates // 2)",
        "\tfor i = 1, #coordinates, 2 do",
        "\t\ttable.insert(points, Vector2.new(coordinates[i], coordinates[i + 1]))",
        "\tend",
        "\treturn points",
        "end",
        "",
        "-- stylua: ignore start",
        "local LIST: { Emote } = {",
    ]

    def paths(field, group):
        if not group:
            lines.append(f"\t\t{field} = {{}},")
            return
        lines.append(f"\t\t{field} = {{")
        for s in group:
            numbers = ", ".join(f"{v:.2f}".rstrip("0").rstrip(".") if v != 0 else "0" for p in s for v in p)
            chunks = []
            line = "\t\t\tpath({ "
            for number in numbers.split(", "):
                piece = number + ", "
                if len((line + piece).expandtabs(4)) > 120:
                    chunks.append(line.rstrip())
                    line = "\t\t\t\t"
                line += piece
            chunks.append(line.rstrip(", ") + " }),")
            lines.extend(chunks)
        lines.append("\t\t},")

    for name, title, caption, strokes, hops in built:
        lines.append("\t{")
        lines.append(f'\t\tname = "{name}",')
        lines.append(f'\t\ttitle = "{title}",')
        lines.append(f'\t\tcaption = "{caption}",')
        paths("strokes", strokes)
        paths("hops", hops)
        lines.append("\t},")
    lines.append("}")
    lines.append("-- stylua: ignore end")
    lines.append("")
    lines.append(f"return table.freeze({{ SPACING = {SPACING:g}, LIST = table.freeze(LIST) }})")
    lines.append("")
    MODULE.write_text("\n".join(lines))


def write_png(path, width, height, pixels):
    raw = b"".join(b"\x00" + bytes(pixels[y * width * 3:(y + 1) * width * 3]) for y in range(height))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def write_preview(built):
    panel, cols = 360, 3
    rows = (len(built) + cols - 1) // cols
    width, height = panel * cols, panel * rows
    pixels = bytearray([28, 34, 58] * width * height)

    def plot(x, y, color):
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                px, py = int(x) + dx, int(y) + dy
                if 0 <= px < width and 0 <= py < height:
                    i = (py * width + px) * 3
                    pixels[i:i + 3] = bytes(color)

    for index, (_, _, _, strokes, hops) in enumerate(built):
        ox, oy = (index % cols) * panel, (index // cols) * panel
        xs = [p[0] for s in strokes + hops for p in s]
        ys = [p[1] for s in strokes + hops for p in s]
        scale = (panel - 60) / max(max(xs) - min(xs), max(ys) - min(ys), 1)
        cx, cy = (max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2
        for k, s in enumerate(strokes):
            color = (225, 240, 255) if k == 0 else (160, 225, 255)
            for a, b in zip(s, s[1:]):
                steps = max(2, int(math.dist(a, b) * scale))
                for j in range(steps + 1):
                    w = j / steps
                    x = a[0] + (b[0] - a[0]) * w
                    y = a[1] + (b[1] - a[1]) * w
                    plot(ox + panel / 2 + (x - cx) * scale, oy + panel / 2 - (y - cy) * scale, color)
        # Hops as a dot at every point
        for s in hops:
            for x, y in s:
                plot(ox + panel / 2 + (x - cx) * scale, oy + panel / 2 - (y - cy) * scale, (90, 130, 190))
        # The starting point, where the skater stands
        sx, sy = strokes[0][0]
        for dx in range(-4, 5):
            for dy in range(-4, 5):
                plot(ox + panel / 2 + (sx - cx) * scale + dx, oy + panel / 2 - (sy - cy) * scale + dy, (255, 140, 120))
    write_png(PREVIEW, width, height, pixels)


def main():
    built = build()
    write_module(built)
    write_preview(built)
    for name, _, _, strokes, hops in built:
        xs = [p[0] for s in strokes for p in s]
        ys = [p[1] for s in strokes for p in s]
        hop_lengths = [(len(h) - 1) * SPACING for h in hops]
        print(
            f"{name}: {sum(len(s) for s in strokes)} points in {len(strokes)} strokes, "
            f"{max(xs) - min(xs):.0f} x {max(ys) - min(ys):.0f} studs"
            + (f", hops about {', '.join(f'{g:.0f}' for g in hop_lengths)} studs" if hops else "")
        )


if __name__ == "__main__":
    main()
