"""The Hollow (40 x 30): torch-lit halls carved from rock, skeletons and bats, two crystals that
open the boss door, a treasure nook, and the Slime King's arena."""
from __future__ import annotations

import math

from common import PEBBLES, fx_pools, monster, pool
from lib import INDEX, T, MapBuild, Mask

CAVE = "map-rpg-cave"
WOODS = "map-rpg-woods"
BOSS_DOOR = (20, 10.6)
ARENA = (20, 4.6)


def cave():
    b = MapBuild(CAVE, "The Hollow", 40, 30, cells_high=12, seed=31)
    b.base("ground", INDEX["cavefloor"], [5, 5, 4, 4, 2, 2])

    open_ = Mask(b.w, b.h)
    open_.disc(20, 25, 3.6, squash=0.8).rect(18.6, 27, 21.4, 30)          # entry hall and mouth
    open_.path([(20, 24), (20, 16)], 3.2)                                  # north corridor
    open_.disc(20, 16, 4.8, squash=0.8)                                    # central hall
    open_.path([(16, 16), (7.5, 15)], 2.6).disc(6.5, 12.5, 4.0)            # west wing and crystal chamber
    open_.path([(24, 16), (32, 18)], 2.6).disc(33, 19, 4.0)                # east wing and crystal chamber
    open_.path([(33, 22), (32.5, 26)], 2.2).disc(32, 26.2, 2.6)            # treasure nook
    open_.path([(20, 12.5), (20, 9.5)], 3.0)                               # boss corridor
    open_.disc(ARENA[0], ARENA[1], 6.4, squash=0.62)                       # arena
    open_.rough(b.rng, 0.1).clean()
    rock = Mask(b.w, b.h)
    rock.a = ~open_.a
    b.layer("rock", "Rock")
    b.terrain("rock", rock, "rock")
    b.layer("detail", "Rubble")
    b.scatter("detail", INDEX["cavedetail"], 40, lambda u, v: open_.cell_full(u, v))

    # ---- torches along the walls -----------------------------------------------------
    torches = [(17.6, 22.6), (22.4, 22.6), (16.2, 13.6), (23.8, 13.6), (4.4, 10.2), (8.8, 10.2),
               (31, 16.6), (35.2, 16.8), (17.2, 1.8), (22.8, 1.8), (14.4, 3.2), (25.6, 3.2)]
    for i, (x, y) in enumerate(torches, 1):
        b.obj("rpg wall torch · animation", x * T, y * T, key=f"torch-{i}")

    # ---- dressing ----------------------------------------------------------------------
    deco = [(17.2, 15.6, "rpg pillar"), (22.8, 15.6, "rpg pillar"), (17.2, 18.8, "rpg pillar"),
            (22.8, 18.8, "rpg pillar"), (4.6, 14.6, "rpg bones"), (9, 13.8, "rpg bones 2"),
            (35.4, 21.2, "rpg bones"), (30.6, 20.8, "rpg glow mushrooms"), (21.8, 26.6, "rpg glow mushrooms"),
            (18.2, 24.4, "rpg stalagmite"), (23.6, 25.6, "rpg cave rock"), (8.2, 16.6, "rpg stalagmite"),
            (34.8, 17.6, "rpg stalagmite"), (14.8, 6.6, "rpg bones 2"), (25.4, 6.2, "rpg bones"),
            (16.4, 4.2, "rpg stalagmite"), (24, 7.4, "rpg cave rock"), (30.4, 26.8, "rpg glow mushrooms"),
            (3.8, 12.6, "rpg cave rock"), (12.6, 15.2, "rpg glow mushrooms")]
    for x, y, art in deco:
        b.obj(art, x * T, y * T)

    # ---- puzzle ---------------------------------------------------------------------------
    b.obj(None, 6.5 * T, 11.6 * T, key="crystal-1", name="Dark crystal", tags=["crystal"],
          states={"dark": "rpg crystal", "lit": "rpg crystal lit"}, state="dark")
    b.obj(None, 33.6 * T, 18.4 * T, key="crystal-2", name="Dark crystal", tags=["crystal"],
          states={"dark": "rpg crystal", "lit": "rpg crystal lit"}, state="dark")
    dx, dy = BOSS_DOOR
    b.obj(None, dx * T, dy * T, key="boss-door", name="Sealed door",
          states={"closed": "rpg boss door", "open": "rpg boss door open"}, state="closed")
    b.obj(None, 32 * T, 26 * T, key="chest-1", name="Old chest",
          states={"closed": "rpg chest", "open": "rpg chest open"}, state="closed")

    # ---- monsters ----------------------------------------------------------------------------
    roster = [("rpg skeleton", 18.6, 16.6), ("rpg skeleton", 21.8, 17.8), ("rpg skeleton", 5.4, 13.6),
              ("rpg skeleton", 8.2, 11.8), ("rpg bat", 32, 20.6), ("rpg bat", 35, 18.6), ("rpg bat", 20, 23.4)]
    for i, (kind, x, y) in enumerate(roster, 1):
        monster(b, f"mon-{i}", kind, x * T, y * T, facing="down")
    king = monster(b, "king", "rpg slime king", ARENA[0] * T, (ARENA[1] + 0.8) * T)
    b.objects[-1]["tags"] = ["monster", "boss"]
    b.objects[-1]["name"] = "Slime King"
    for i in range(1, 5):
        a = i * math.pi / 2.5
        monster(b, f"minion-{i}", "rpg slime", (ARENA[0] + 4 * math.cos(a)) * T, (ARENA[1] + 2 * math.sin(a)) * T)
        b.objects[-1]["hidden"] = True
        b.objects[-1]["properties"]["minion"] = True
    pool(b, "fx-shadow", {"play": "rpg landing shadow · animation"}, 1)
    b.obj(None, ARENA[0] * T, ARENA[1] * T, key="sunstone", name="Sunstone", hidden=True, tags=["pickup"],
          states={"glow": "rpg sunstone · animation"}, state="glow")

    fx_pools(b)
    b.spawn("from-woods", 20, 27, default=True)
    b.spawn("arena", 20, 8)
    b.exit("mouth", 19, 29, 2, 1, WOODS, "from-cave", name="To Whisperwood")
    return b
