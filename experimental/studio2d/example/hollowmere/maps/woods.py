"""Whisperwood (48 x 40): paths between walk-behind trees, a stream and log bridge, the ruined
arch, three guarded lantern clearings, Mochi's hideout and the shrine with the cave seal."""
from __future__ import annotations

from common import FLOWERS, FOREST, LEAVES, TUFTS, fx_pools, monster, trees
from lib import INDEX, T, MapBuild, Mask, cover

WOODS = "map-rpg-woods"
VILLAGE = "map-rpg-village"
CAVE = "map-rpg-cave"

ARCH = (33.5, 20)
SEAL = (36, 5.2)
LANTERNS = [(9, 30.4), (40.5, 25.2), (31, 34.2)]


def woods():
    b = MapBuild(WOODS, "Whisperwood", 48, 40, cells_high=12, seed=23)
    b.base("ground", FOREST, [5, 5, 4, 4, 2, 2])

    paths = Mask(b.w, b.h)
    paths.path([(-1, 19.5), (9, 19.5)], 2.4)
    paths.path([(9, 19.5), (8.2, 13), (7, 8.5)], 1.8)
    paths.path([(9, 19.5), (14, 15), (19, 13)], 2.2)
    paths.path([(25, 13), (30, 13)], 2.2)
    paths.path([(30, 13), (33, 10.5), (36, 8.5)], 2.2)
    paths.path([(9, 19.5), (10.2, 25), (9, 29.5)], 2.0)
    paths.path([(30, 13), (33.5, 16), (33.5, 22.5), (37, 24.5)], 1.7)
    paths.path([(25, 13), (26, 20), (27.2, 27), (29.5, 32)], 2.0)
    paths.rough(b.rng, 0.1).clean()

    clear = paths.grow(1)
    clear.disc(7, 7, 3.2).disc(9, 31.5, 4.3).disc(39.5, 25.5, 4.6).disc(30.5, 33.8, 4.2)
    clear.disc(36, 8, 4.8).rect(31, 5, 41, 10)
    clear.disc(20, 13, 1.8).disc(25, 13, 1.8)
    clear.rough(b.rng, 0.12).clean()

    stream = Mask(b.w, b.h).path([(22, -1), (22.6, 6), (21.8, 12.5), (22.6, 20), (21.6, 28), (22.4, 41)], 2.5)
    stream.rough(b.rng, 0.08).clean()
    bank = stream.grow(1)

    rock = Mask(b.w, b.h)
    dirt = paths.minus(bank)
    b.layer("dirt", "Paths")
    b.terrain("dirt", dirt, "dirt")
    b.layer("sand", "Banks")
    b.terrain("sand", bank.minus(stream), "sand")
    b.layer("water", "Stream")
    b.terrain("water", stream, "water")
    b.layer("deck", "Log bridge")
    deck = INDEX["deck"]
    for u in range(19, 26):
        b.put("deck", u, 12, deck["deck ew north"])
        b.put("deck", u, 13, deck["deck ew south"])
    b.layer("detail", "Undergrowth")
    walk = lambda u, v: clear.cell_any(u, v) or paths.cell_any(u, v)
    b.scatter("detail", FLOWERS, 40, lambda u, v: clear.cell_full(u, v) and not paths.cell_any(u, v))
    b.scatter("detail", TUFTS + LEAVES, 120, lambda u, v: not paths.cell_any(u, v) and not bank.cell_any(u, v))

    # ---- shrine -------------------------------------------------------------------
    b.obj("rpg cave mouth", 36 * T, 5 * T, key="cave-mouth", name="The Hollow")
    sx, sy = SEAL
    b.obj(None, sx * T, sy * T, key="seal", name="Ancient seal",
          states={"closed": "rpg seal", "open": "rpg seal open"}, state="closed")
    for x, y in [(32.5, 6.2), (39.5, 6.2)]:
        b.obj("rpg pillar", x * T, y * T)
    for x, y in [(31.2, 9.4), (41, 9.6)]:
        b.obj("rpg rock 2", x * T, y * T)
    for x, y, art in [(32.2, 4.6, "rpg boulder"), (39.8, 4.6, "rpg boulder"), (30.6, 3.4, "rpg rock 2"),
                      (41.6, 3.6, "rpg rock 2"), (33.8, 2.4, "rpg rock"), (38.4, 2.2, "rpg rock")]:
        b.obj(art, x * T, y * T)

    # ---- arch and lanterns ------------------------------------------------------------
    b.obj("rpg arch", ARCH[0] * T, ARCH[1] * T, key="arch", name="Ruined arch")
    for i, (u, v) in enumerate(LANTERNS, 1):
        b.obj(None, u * T, v * T, key=f"lantern-{i}", name="Shrine lantern", tags=["lantern"],
              states={"dark": "rpg shrine lantern", "lit": "rpg shrine lantern lit"}, state="dark")

    # ---- the stream ----------------------------------------------------------------------
    for x, y, art in [(21.2, 4, "rpg lily"), (22.8, 17.5, "rpg lily flower"), (21.6, 24, "rpg lily"),
                      (22.4, 33, "rpg lily flower"), (20.6, 9.5, "rpg reeds"), (23.6, 15.5, "rpg reeds"),
                      (20.8, 26.5, "rpg reeds"), (23.3, 30, "rpg reeds")]:
        b.obj(art, x * T, y * T)

    # ---- clearings dressing ------------------------------------------------------------------
    deco = [(5.2, 8.6, "rpg mushrooms"), (9.4, 5.4, "rpg stump"), (4.8, 6, "rpg berry bush"),
            (6, 33.8, "rpg log"), (12.5, 30, "rpg mushrooms"), (11.8, 34.6, "rpg rock"),
            (36.8, 22.8, "rpg stump"), (43, 27.5, "rpg log"), (41.8, 22.4, "rpg mushrooms"),
            (27.4, 35.8, "rpg rock 2"), (33.8, 31.4, "rpg mushrooms"), (34, 36.2, "rpg berry bush"),
            (16.5, 15.8, "rpg log"), (27.8, 11.6, "rpg stump"), (12.4, 21.2, "rpg mushrooms"),
            (3.2, 18, "rpg bush"), (3.6, 21.6, "rpg bush 2"), (28.6, 15.2, "rpg bush")]
    for x, y, art in deco:
        b.obj(art, x * T, y * T)
    for _ in range(22):
        c = b.rng.choice([(7, 7, 2.5), (9, 31.5, 3.4), (39.5, 25.5, 3.6), (30.5, 33.8, 3.2)])
        import math
        a, r = b.rng.uniform(0, 6.283), b.rng.uniform(1.6, c[2])
        b.obj("rpg tall grass", (c[0] + r * math.cos(a)) * T, (c[1] + r * math.sin(a)) * T)
    for i, (x, y) in enumerate([(7.5, 6.2), (10.4, 29.2), (38.2, 26.6), (32, 32.6), (35, 10.2)], 1):
        b.obj("rpg fireflies · animation", x * T, y * T, key=f"fireflies-{i}")
    for i, (x, y) in enumerate([(5.6, 5.8), (12.8, 32.8), (41.2, 8.8)], 1):
        b.obj("rpg herb glow", x * T, y * T, key=f"herb-{i}", name="Glowing herb", tags=["herb"])
    b.obj(None, 8.4 * T, 6.4 * T, key="mochi", name="Mochi", facing="left",
          states={"idle": ("char", "rpg mochi", "idle")}, state="idle", collision={"mode": "off"}, tags=["cat"])

    # ---- monsters ------------------------------------------------------------------------------
    guards = [("rpg slime", 7.2, 29.6, 1), ("rpg slime", 11, 32.4, 1), ("rpg shroomling", 8.4, 33.4, 1),
              ("rpg shroomling", 38.4, 24, 2), ("rpg shroomling", 41.6, 27, 2), ("rpg bat", 39.8, 22.8, 2),
              ("rpg bat", 29.4, 32.2, 3), ("rpg bat", 33, 35, 3), ("rpg slime", 29.2, 35.6, 3),
              ("rpg shroomling", 15.4, 14.8, 0), ("rpg bat", 34.6, 11.4, 0)]
    for i, (kind, x, y, lantern) in enumerate(guards, 1):
        key = monster(b, f"mon-{i}", kind, x * T, y * T, facing="left" if i % 2 else "down")
        if lantern:
            b.objects[-1]["properties"]["guard"] = f"lantern-{lantern}"

    # ---- forest walls ---------------------------------------------------------------------------
    blocked = {(u, v) for v in range(b.h) for u in range(b.w)
               if not walk(u, v) and not stream.cell_any(u, v)}
    for u0, v0, u1, v1 in cover(blocked, b.w, b.h):
        b.block("forest", u0 * T, v0 * T, u1 * T, v1 * T)
    no_tree = lambda u, v: (walk(int(u), int(v - 0.4)) or bank.cell_any(int(u), int(v - 0.4))
                            or rock.cell_any(int(u), int(v - 0.4)))
    trees(b, 0, -1, 48, 40.5, keep=no_tree, spacing=(2.0, 1.45))

    fx_pools(b)
    b.spawn("from-village", 1, 19, default=True)
    b.spawn("from-cave", 36, 7)
    b.exit("west-road", 0, 18, 1, 4, VILLAGE, "from-woods", name="To Hollowmere")
    b.exit("cave-mouth", 35, 3, 2, 2, CAVE, "from-woods", name="Into the Hollow", requires=("seal", "open"))
    return b
