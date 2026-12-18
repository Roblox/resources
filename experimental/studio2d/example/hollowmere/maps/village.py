"""Hollowmere village (48 x 36) and the Elder's house (14 x 10)."""
from __future__ import annotations

from common import (FLOWERS, GRASS, GRASS_W, PEBBLES, TUFTS, dress, fence_col, fence_row, fx_pools, marker,
                    monster, npc, pool, trees)
from lib import INDEX, T, MapBuild, Mask, cell_px

VILLAGE = "map-rpg-village"
HOUSE = "map-rpg-house"
WOODS = "map-rpg-woods"

ELDER_HOUSE = (24, 9)      # pivot cell edge: x = 24 * T, y = 9 * T
LAKE = (26.0, 30.0, 7.2, 6.3)
BRIDGE_ROWS = (26, 27)
BRIDGE_U = (18, 34)
GATE = (41.5, 13)          # gate pivot: x = 41.5 * T, y = 13 * T


def village():
    b = MapBuild(VILLAGE, "Hollowmere", 48, 36, cells_high=12, seed=7)
    b.base("ground", GRASS, GRASS_W)

    # ---- ground overlays ----------------------------------------------------
    cx, cy, rx, ry = LAKE
    water = Mask(b.w, b.h).disc(cx, cy, rx, squash=ry / rx)
    water.disc(cx + 3.5, cy + 2.5, 5.0).disc(cx - 4.0, cy + 3.0, 4.5)
    water.rough(b.rng, 0.12).clean()
    sand = water.grow(1)
    sand.rough(b.rng, 0.2).clean()

    dirt = Mask(b.w, b.h)
    dirt.path([(3, 18), (41.5, 18)], 2.6)                       # main road
    dirt.path([(41.5, 18), (41.5, 6), (47.5, 6)], 2.6)          # north to the gate and the east exit
    dirt.path([(12, 18), (12, 26.5), (18.5, 26.5)], 2.2)        # down to the farm and the bridge
    dirt.path([(13, 18), (13, 14.5)], 2.0)                      # shop door
    dirt.path([(6.5, 18), (6.5, 9.7)], 1.8)                     # farm cottage
    dirt.path([(32, 18), (32, 10.8)], 1.8)                      # moss cottage
    dirt.path([(8, 27.2), (8, 26.2)], 1.6)                      # Wren's door
    dirt.path([(16, 26.5), (16, 25.6)], 1.6)                    # stone cottage door
    dirt.disc(36.5, 28, 3.2).disc(40, 30, 3.0)                  # trampled meadow
    dirt.rough(b.rng, 0.15).clean()
    dirt = dirt.minus(sand)

    cobble = Mask(b.w, b.h).disc(24, 14, 5.2, squash=0.82)
    cobble.rough(b.rng, 0.12).clean()

    b.layer("dirt", "Dirt")
    b.terrain("dirt", dirt, "dirt")
    b.layer("sand", "Shore")
    b.terrain("sand", sand, "sand")
    b.layer("cobble", "Plaza")
    b.terrain("cobble", cobble, "cobble")
    b.layer("water", "Lake")
    b.terrain("water", water, "water")

    b.layer("deck", "Bridge")
    deck = INDEX["deck"]
    for u in range(BRIDGE_U[0], BRIDGE_U[1] + 1):
        b.put("deck", u, BRIDGE_ROWS[0], deck["deck ew north"])
        b.put("deck", u, BRIDGE_ROWS[1], deck["deck ew south"])

    b.layer("detail", "Flowers")
    covered = lambda u, v: (dirt.cell_any(u, v) or sand.cell_any(u, v) or cobble.cell_any(u, v)
                            or water.cell_any(u, v))
    b.scatter("detail", FLOWERS, 150, lambda u, v: 3 < v < 34 and 2 < u < 46 and not covered(u, v))
    b.scatter("detail", TUFTS, 210, lambda u, v: 2 < v < 35 and not covered(u, v))
    b.scatter("detail", PEBBLES, 24, lambda u, v: dirt.cell_full(u, v))

    # ---- buildings ------------------------------------------------------------
    ex, ey = ELDER_HOUSE
    b.obj("rpg elder house", ex * T, ey * T, key="elder-house", name="Elder's house")
    b.obj("rpg shop", 13 * T, 14 * T, key="shop", name="Bram's shop")
    b.obj("rpg stall", 17.8 * T, 16.2 * T, key="stall", name="Bram's stall")
    b.obj("rpg cottage red", 6.5 * T, 9.5 * T, key="cottage-farm")
    b.obj("rpg cottage moss", 32 * T, 10.5 * T, key="cottage-pip")
    b.obj("rpg cottage red", 8 * T, 26 * T, key="cottage-wren", name="Wren's cottage")
    b.obj("rpg cottage blue", 16 * T, 25.4 * T, key="cottage-stone")

    # ---- plaza ------------------------------------------------------------------
    b.obj("rpg well", 24 * T, 14 * T, key="well", name="Old well")
    b.obj("rpg campfire · animation", 20.5 * T, 15.6 * T, key="campfire", name="Campfire",
          collision={"mode": "on", "shapes": [{"shape": "rect", "offset": {"x": 0, "y": -4},
                                               "size": {"w": 12, "h": 7}}]})
    b.obj("rpg bench", 20.5 * T, 13.6 * T, key="bench-1")
    b.obj("rpg bench", 27.5 * T, 15.4 * T, key="bench-2")
    b.obj("rpg notice board", 27.5 * T, 10.2 * T, key="notice", name="Notice board")
    b.obj("rpg flower pot", 22 * T, 9.6 * T)
    b.obj("rpg flower pot", 26 * T, 9.6 * T)
    lamps = [(19, 10), (29, 10), (19, 16), (29, 16), (36, 16), (10, 16)]
    for i, (u, v) in enumerate(lamps, 1):
        b.obj(None, *cell_px(u, v), key=f"lamp-{i}", name="Lamp post", tags=["lamp"],
              states={"dark": "rpg lamp post", "lit": "rpg lamp post lit"}, state="dark")
    b.obj(None, 24 * T, 12.2 * T, key="sunstone-well", name="Sunstone", hidden=True,
          states={"glow": "rpg sunstone · animation"}, state="glow")

    # ---- shop corner -------------------------------------------------------------
    for x, y, art in [(10.4, 14.6, "rpg barrel"), (11.4, 14.8, "rpg crate"), (15.8, 14.4, "rpg barrel"),
                      (19.9, 16.4, "rpg crate"), (19.9, 15.3, "rpg crate")]:
        b.obj(art, x * T, y * T)

    # ---- farm and Wren's garden ---------------------------------------------------
    for x, y in [(11.3, 22.6), (12.8, 22.4), (11.8, 21.4)]:
        b.obj("rpg hay", x * T, y * T)
    b.obj("rpg barrel", 4.4 * T, 26.6 * T)
    b.obj("rpg apple tree", 3.6 * T, 23.2 * T)
    fence_row(b, 3, 10, 27, skip=(7, 8))
    fence_row(b, 3, 10, 33)
    fence_col(b, 3, 28, 32)
    fence_col(b, 10, 28, 32)
    garden = [(u, v) for v in range(28, 33) for u in range(4, 10)]
    for u, v in garden:
        b.put("detail", u, v, b.rng.choice(FLOWERS))
    for i, (u, v) in enumerate([(4, 29), (6, 30), (8, 29), (5, 31), (9, 31), (7, 32)]):
        b.obj("rpg herb" if i % 2 else "rpg flower pot", *cell_px(u, v))

    # ---- bridge rails ----------------------------------------------------------------
    for i, u in enumerate(range(BRIDGE_U[0], BRIDGE_U[1] + 1, 5)):
        x = (u + 2.5) * T
        b.obj("rpg bridge rail back", x, BRIDGE_ROWS[0] * T, key=f"rail-back-{i + 1}")
        b.obj("rpg bridge rail front", x, (BRIDGE_ROWS[1] + 1) * T, key=f"rail-front-{i + 1}")

    # ---- lake dressing -----------------------------------------------------------------
    for x, y, art in [(21, 31, "rpg lily"), (23.5, 33, "rpg lily flower"), (29, 32, "rpg lily"),
                      (31.5, 29.5, "rpg lily flower"), (27, 34.5, "rpg lily"), (20, 29, "rpg reeds"),
                      (32.6, 25.4, "rpg reeds"), (19.4, 32.5, "rpg reeds"), (33.5, 31, "rpg reeds")]:
        b.obj(art, x * T, y * T)
    for i, (x, y) in enumerate([(24, 31.5), (28.5, 30.5), (26, 33.8), (22.5, 29.5)], 1):
        b.obj("rpg water sparkle · animation", x * T, y * T, key=f"sparkle-{i}")

    # ---- the meadow -----------------------------------------------------------------------
    fence_row(b, 33, 47, 21)
    fence_col(b, 33, 22, 25)
    for x, y, art in [(38, 24, "rpg rock"), (44, 26.5, "rpg rock 2"), (45.5, 33, "rpg bush"),
                      (35.5, 33.5, "rpg bush 2"), (42, 34.6, "rpg berry bush")]:
        b.obj(art, x * T, y * T)
    for _ in range(26):
        u, v = b.rng.uniform(34.5, 46.5), b.rng.uniform(22.5, 34.8)
        b.obj("rpg tall grass", u * T, v * T)
    slime_spots = [(37, 25), (41, 24.5), (44.5, 28.5), (39, 29.5), (36, 31.5), (42.5, 32.5), (45, 23.5), (38.5, 34)]
    for i, (u, v) in enumerate(slime_spots, 1):
        monster(b, f"slime-{i}", "rpg slime", u * T, v * T, facing="left" if i % 2 else "down")

    # ---- east gate and the outer road -------------------------------------------------------
    gx, gy = GATE
    b.obj(None, gx * T, gy * T, key="gate-east", name="East gate",
          states={"closed": "rpg gate", "open": "rpg gate open"}, state="closed")
    fence_row(b, 34, 39, 12)
    fence_row(b, 43, 47, 12)
    b.obj("rpg signpost", 39.6 * T, 16.2 * T, key="sign-east", name="Signpost")

    # ---- borders ----------------------------------------------------------------------------
    keep_north = lambda u, v: 19 <= u <= 29 and v > 1.2
    trees(b, 0, -1, 34, 3, keep=keep_north)
    trees(b, 34, -1, 48, 1.5)
    trees(b, 0, 3, 2.5, 34)
    trees(b, 0, 33.5, 18, 36.5)
    trees(b, 35, 1.5, 38, 11)
    b.block("north woods", 0, 0, 34 * T, 2.6 * T)
    b.block("north-east woods", 34 * T, 0, 48 * T, 1.2 * T)
    b.block("west woods", 0, 0, 2.2 * T, 36 * T)
    b.block("south woods", 0, 34.4 * T, 18 * T, 36 * T)
    b.block("gate woods", 34 * T, 0, 38.2 * T, 12.9 * T)
    for x, y, art in [(3.4, 12.8, "rpg bush"), (17.6, 7.6, "rpg bush 2"), (18.2, 5.6, "rpg oak small"),
                      (29.4, 4.4, "rpg birch"), (33, 13.5, "rpg bush"), (20.4, 21.6, "rpg bush"),
                      (4.5, 20.5, "rpg berry bush"), (35.5, 19.6, "rpg bush 2"), (2.8, 15.5, "rpg stump"),
                      (14.5, 31.5, "rpg log"), (16.5, 33.4, "rpg rock 2"), (10.6, 11.6, "rpg bush"),
                      (27.6, 21.4, "rpg rock"), (36.6, 14.6, "rpg rock"), (22.2, 22.4, "rpg mushrooms"),
                      (30.4, 22.0, "rpg bush"), (5.0, 16.0, "rpg rock"), (34.4, 16.4, "rpg mushrooms"),
                      (12.4, 30.6, "rpg bush 2"), (19.6, 34.2, "rpg rock"), (31.2, 13.2, "rpg flower pot")]:
        b.obj(art, x * T, y * T)

    # ---- people ------------------------------------------------------------------------------
    npc(b, "npc-bram", "rpg bram", 17.8 * T, 14.7 * T)
    marker(b, "mark-bram", 17.8 * T, 14.7 * T, hidden=True)
    npc(b, "npc-wren", "rpg wren", 6.5 * T, 29.6 * T)
    marker(b, "mark-wren", 6.5 * T, 29.6 * T)
    npc(b, "npc-pip", "rpg pip", 28.6 * T, 12.6 * T, facing="left")
    marker(b, "mark-pip", 28.6 * T, 12.6 * T)
    npc(b, "npc-tomas", "rpg tomas", 44.5 * T, 14.2 * T, facing="left")
    marker(b, "mark-tomas", 44.5 * T, 14.2 * T, hidden=True)
    b.obj(None, 27.4 * T, 12.9 * T, key="mochi-home", name="Mochi", hidden=True, facing="right",
          states={"idle": ("char", "rpg mochi", "idle")}, state="idle", collision={"mode": "off"})

    # ---- dressing: small props in open grass, never on paths, doors, spawns or the garden ---------
    garden_box = lambda u, v: 2 <= u <= 11 and 26 <= v <= 34
    near_door = lambda u, v: any(abs(u - du) < 2.5 and 0 <= v - dv < 3 for du, dv in
                                 [(24, 9), (13, 14), (6.5, 9.5), (32, 10.5), (8, 26), (16, 25.4)])
    near_spawn = lambda u, v: abs(u - 33) < 2 and abs(v - 26) < 2
    open_grass = lambda u, v: (3 <= u <= 45 and 3 <= v <= 33 and not covered(u, v) and not garden_box(u, v)
                               and not near_door(u, v) and not near_spawn(u, v) and not dirt.cell_any(u, v + 1))
    dress(b, ["rpg mushrooms", "rpg stump", "rpg rock", "rpg bush", "rpg berry bush", "rpg tall grass",
              "rpg log", "rpg bush 2", "rpg rock 2"], 34, open_grass, gap=2.2,
          weights=[4, 2, 3, 4, 2, 4, 1, 2, 1])

    # ---- runtime pools ----------------------------------------------------------------------------
    fx_pools(b)
    pool(b, "fx-firework", {"gold": "rpg firework gold · animation", "rose": "rpg firework rose · animation",
                            "sky": "rpg firework sky · animation"}, 6)

    # ---- play data --------------------------------------------------------------------------------
    b.spawn("start", 24, 17, default=True)
    b.spawn("from-house", 24, 10)
    b.spawn("from-woods", 45, 6)
    b.spawn("meadow", 33, 26)
    b.exit("door-elder", ex - 1, ey - 1, 2, 2, HOUSE, "from-village", mode="interact",
           name="Elder's door", object_key="elder-house")
    b.exit("east-road", 47, 4, 1, 4, WOODS, "from-village", name="To Whisperwood")
    return b


def house():
    w, h = 16, 12
    b = MapBuild(HOUSE, "Elder Maren's house", w, h, cells_high=h, seed=11)
    parts = INDEX["wallparts"]
    wood = INDEX["wood"]
    for v in range(b.h):
        for u in range(b.w):
            b.put("ground", u, v, b.rng.choice(wood))
    cap, upper, lower = INDEX["wallcap"], INDEX["wallupper"], INDEX["walllower"]
    windows = {4, 11}
    for u in range(1, w - 1):
        b.put("ground", u, 0, cap[0] if u % 3 else b.rng.choice(cap[1:]))
        b.put("ground", u, 1, upper[2] if u in windows else upper[0] if u % 5 else upper[1])
        b.put("ground", u, 2, lower[u % 2])
    b.put("ground", 0, 0, parts["corner left"])
    b.put("ground", w - 1, 0, parts["corner right"])
    for v in range(1, h - 1):
        b.put("ground", 0, v, parts["side left"])
        b.put("ground", w - 1, v, parts["side right"])
    b.put("ground", 0, h - 1, parts["bottom left"])
    b.put("ground", w - 1, h - 1, parts["bottom right"])
    door = (7, 8)
    for u in range(1, w - 1):
        b.put("ground", u, h - 1, parts["threshold"] if u in door else parts["bottom"])

    # back wall: hearth on the left, books and cupboard on the right, a window over each half
    b.obj("rpg fireplace · animation", 2.5 * T, 3.5 * T, key="fireplace", name="Fireplace")
    b.obj("rpg cupboard", 7 * T, 3.6 * T)
    b.obj("rpg bookshelf", 9.2 * T, 3.4 * T)
    b.obj("rpg bookshelf", 13.4 * T, 3.4 * T)
    b.obj("rpg chest", 6 * T, 3.9 * T)
    # living area: table on the rug, the bed in the corner
    b.obj("rpg rug", 6 * T, 8.4 * T, key="rug")
    b.obj("rpg table", 6 * T, 7.3 * T, key="table")
    b.obj("rpg chair", 4.6 * T, 7.5 * T)
    b.obj("rpg chair", 7.4 * T, 7.5 * T)
    b.obj("rpg bed", 13.8 * T, 7.4 * T, key="bed")
    b.obj("rpg barrel", 1.7 * T, 6.6 * T)
    b.obj("rpg crate", 1.8 * T, 8.0 * T)
    b.obj("rpg plant", 1.7 * T, 10.6 * T)
    b.obj("rpg plant", 14.3 * T, 10.6 * T)
    b.obj("rpg bench", 12 * T, 10.4 * T)
    b.obj("rpg flower pot", 11.4 * T, 3.9 * T)
    npc(b, "npc-maren", "rpg elder maren", 10.5 * T, 6.6 * T)
    marker(b, "mark-maren", 10.5 * T, 6.6 * T)
    fx_pools(b)
    b.spawn("from-village", door[0], h - 2, default=True)
    b.exit("door-out", door[0], h - 1, 2, 1, VILLAGE, "from-house", name="Front door")
    return b
