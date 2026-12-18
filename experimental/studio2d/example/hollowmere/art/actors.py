"""Characters: a 16x24 paper-doll rig (head rows 0-12, body 13-18, legs 19-23) and monsters.

Every character returns {state: {facing: [Canvas, ...]}} plus per-state durations.
Facings are down, up, left, right; left is the mirror of right.
"""
from __future__ import annotations

import math

from canvas import Canvas, rng

W, H = 16, 24

HERO_KEY = {
    "o": "ink1", "H": "w3", "h": "w2", "j": "w4", "S": "sk3", "s": "sk2", "q": "pk2", "e": "ink0",
    "R": "re3", "r": "re2", "T": "bl3", "t": "bl2", "u": "bl4", "b": "w1", "B": "au3",
    "P": "b1", "p": "b0", "F": "w2", "f": "w1",
}

HEAD = {
    "down": [
        "................",
        "....oooooooo....",
        "...oHHHjjHHHo...",
        "..oHHHjjjHHHHo..",
        "..oHHHHjHHHHHo..",
        "..oHHHHHHHHHHo..",
        "..ohHHHHHHHHho..",
        "..ohHHhHHhHHho..",
        "..ohhSShhSShho..",
        "..ohSSSSSSSSho..",
        "..oSSeSSSSeSSo..",
        "..oSSeSSSSeSSo..",
        "...oqSSSSSSqo...",
    ],
    "up": [
        "................",
        "....oooooooo....",
        "...oHHHHHHHHo...",
        "..oHHHjjHHHHHo..",
        "..oHHjjHHHHHHo..",
        "..oHHHHHHHHHHo..",
        "..ohHHHHHHHHho..",
        "..ohHHHHHHHHho..",
        "..ohhHHHHHHhho..",
        "..ohhHHHHHHhho..",
        "..ohhhHHHHhhho..",
        "..oohhhhhhhhoo..",
        "...osSSSSSSso...",
    ],
    "right": [
        "................",
        "....ooooooo.....",
        "...oHHHHjjHo....",
        "..oHHHHHHjjHo...",
        "..oHHHHHHHHHHo..",
        ".oHHHHHHHHHHHHo.",
        ".ohHHHHHHHHhHHo.",
        ".ohHHHHHHhSShHo.",
        ".ohHHHHHhSSSSSo.",
        ".ohhHHHhSSSSeSo.",
        "..ohhHhSSSSSeSo.",
        "..ohhhhSSSSSSo..",
        "...oohhsSSSSo...",
    ],
}

BODY = {
    "down": [
        "....orRRRRro....",
        "...otRRRRRRto...",
        "..otTTTrRTTTto..",
        "..otTTTrRTTTto..",
        "..oSobbBBbboSo..",
        "...otTTTTTTto...",
    ],
    "up": [
        "....orRRRRro....",
        "...otRRRRRRto...",
        "..otTTTRRTTTto..",
        "..otTTTrrTTTto..",
        "..oSobbbbbboSo..",
        "...otTTTTTTto...",
    ],
    "right": [
        "....orRRRRRo....",
        "..orRtTTTTto....",
        "..oroTTuuTto....",
        "....oTTuuTto....",
        "....obbSSbbo....",
        "....otTTTTto....",
    ],
}

# Side-view arm swing: rows 2-4 of the body with the sleeve and hand moved.
SIDE_SWING = {
    "forward": ["..oroTTTuuto....", "....oTTTuuuo....", "....obbbbSSo...."],
    "back": ["..orouuTTTto....", "....ouuTTTto....", "....oSSbbbbo...."],
}

LEGS = {
    "stand": [
        "....oPPooPPo....",
        "....oPPooPPo....",
        "....oFFooFFo....",
        "....ofFooFfo....",
        ".....oo..oo.....",
    ],
    "liftR": [
        "....oPPooPPo....",
        "....oPPooFFo....",
        "....oFFooFfo....",
        "....ofFo.oo.....",
        ".....oo.........",
    ],
    "side_stand": [
        ".....oPPPPo.....",
        ".....oPPPPo.....",
        ".....oFFFFo.....",
        ".....oFFFFFo....",
        "......ooooo.....",
    ],
    "side_stride": [
        ".....oPPPPo.....",
        "....opPooPPo....",
        "...opPo..oPPo...",
        "..ofFo....oFFo..",
        "..ooo......ooo..",
    ],
    "side_stride2": [
        ".....oPPPPo.....",
        "....oPPoopPo....",
        "...oPPo..opPo...",
        "..oFFo....ofFo..",
        "..ooo......ooo..",
    ],
    "side_pass": [
        ".....oPPPPo.....",
        ".....oPPPPo.....",
        ".....oPPFFo.....",
        ".....oFFoo......",
        "......oo........",
    ],
}


def mirror_rows(rows):
    return [r[::-1] for r in rows]


LEGS["liftL"] = mirror_rows(LEGS["liftR"])


def compose(head, body, legs, key, bob=0, head_dy=0):
    """bob=-1 lifts head and body one pixel; the top leg row fills the gap."""
    c = Canvas(W, H)
    legs_c = Canvas.ascii(legs, key)
    c.blit(legs_c, 0, 19)
    if bob:
        c.blit(Canvas.ascii([legs[0]], key), 0, 18)
    c.blit(Canvas.ascii(body, key), 0, 13 + bob)
    c.blit(Canvas.ascii(head, key), 0, 0 + bob + head_dy)
    return c


def humanoid(key, head=HEAD, body=BODY, legs=LEGS, swing=SIDE_SWING, walk=True):
    """States idle (2 frames) and walk (4 frames) in four facings."""
    states = {"idle": {}, "walk": {}}
    for facing in ("down", "up", "right"):
        hd, bd = head[facing], body[facing]
        stand = legs["side_stand"] if facing == "right" else legs["stand"]
        states["idle"][facing] = [compose(hd, bd, stand, key), compose(hd, bd, stand, key, head_dy=1)]
        if not walk:
            continue
        if facing == "right":
            fwd = bd[:2] + swing["forward"] + bd[5:]
            back = bd[:2] + swing["back"] + bd[5:]
            states["walk"][facing] = [
                compose(hd, fwd, legs["side_stride"], key),
                compose(hd, bd, legs["side_pass"], key, bob=-1),
                compose(hd, back, legs["side_stride2"], key),
                compose(hd, bd, mirror_side_pass(legs["side_pass"]), key, bob=-1),
            ]
        else:
            states["walk"][facing] = [
                compose(hd, bd, legs["stand"], key),
                compose(hd, bd, legs["liftR"], key, bob=-1),
                compose(hd, bd, legs["stand"], key),
                compose(hd, bd, legs["liftL"], key, bob=-1),
            ]
    for state in list(states):
        if not states[state]:
            del states[state]
            continue
        states[state]["left"] = [f.flipx() for f in states[state]["right"]]
    return states


def mirror_side_pass(rows):
    out = list(rows)
    out[2] = ".....oFFPPo....."
    out[3] = "......ooFFo....."
    out[4] = "........oo......"
    return out


DURATIONS = {"idle": [700, 500], "walk": [140, 140, 140, 140], "hurt": [90, 90, 90], "attack": [90, 90, 160]}


def hero():
    return humanoid(HERO_KEY)


# ---------- villagers: palette swaps plus accessories ----------

def recolor_key(base, **swaps):
    k = dict(base)
    k.update(swaps)
    return k


def with_rows(rows_by_facing, edits):
    """edits: {facing: {row_index: new_row}}"""
    out = {f: list(r) for f, r in rows_by_facing.items()}
    for facing, rows in edits.items():
        for i, row in rows.items():
            out[facing][i] = row
    return out


DRESS_LEGS = dict(LEGS)
DRESS_LEGS["stand"] = [
    "...otTTTTTTto...",
    "...otTTTTTTto...",
    "..otTTTTTTTTto..",
    "..otttttttttto..",
    "...oooo..oooo...",
]
DRESS_LEGS["side_stand"] = [
    "....otTTTTto....",
    "....otTTTTTto...",
    "...otTTTTTTto...",
    "...otttttttto...",
    "....ooo..ooo....",
]

ELDER_HEAD = with_rows(HEAD, {
    "down": {0: ".....oooooo.....", 1: "....oHjjjjHo....", 2: "...oHHjjjjHHo...", 10: "..oSSeSSSSeSSo..",
             8: "..ohSShhhhSSho..", 12: "...oqSSssSSqo..."},
    "up": {0: ".....oooooo.....", 1: "....oHjjjjHo...."},
    "right": {0: "...ooooo........", 1: "..oHjjjHooo.....", 2: "..oHHjjHHjjHo...",
              8: ".ohHHHHHhSssSSo."},
})
ELDER_KEY = recolor_key(HERO_KEY, H="wh1", h="wh0", j="wh2", T="pu3", t="pu2", u="pu4", R="pu4", r="pu3",
                        b="au1", B="au3", P="pu2", p="pu1", F="w2", f="w1")

BRAM_HEAD = with_rows(HEAD, {
    "down": {1: "....oooooooo....", 2: "...oSSSkkSSSo...", 3: "..oSSSSkkSSSSo..", 4: "..oSSSSSSSSSSo..",
             5: "..ohSSSSSSSSho..", 6: "..ohSSSSSSSSho..", 7: "..ohSShSShSSho..", 8: "..ohSSSSSSSSho..",
             9: "..ohSSSSSSSSho..", 11: "..oSShhhhhhSSo..", 12: "...ohhhhhhhho..."},
    "up": {1: "....oooooooo....", 2: "...oSSSkkSSSo...", 3: "..oSSSSkkSSSSo..", 4: "..oSSSSSSSSSSo..",
           5: "..ohSSSSSSSSho..", 6: "..ohSSSSSSSSho.."},
    "right": {2: "...oSSSSkkSo....", 3: "..oSSSSSSkkSo...", 4: "..oSSSSSSSSSSo..",
              5: ".ohSSSSSSSSSSSo.", 6: ".ohhSSSSSSSSSSo.", 7: ".ohhSSSSSSSSSSo.",
              11: "..ohhhhSShhhho..", 12: "...oohhhhhhho..."},
})
BRAM_BODY = with_rows(BODY, {
    "down": {0: "....oTTTTTTo....", 1: "...otTwwwwTto...", 2: "..otTwwwwwwTto..", 3: "..otTwwwwwwTto..",
             4: "..oSowwwwwwoSo..", 5: "...otwwwwwwto..."},
    "up": {0: "....oTTTTTTo....", 1: "...otTTTTTTto..."},
    "right": {0: "....oTTTTTTo....", 1: "..otTTTTTwwo....", 2: "..otTTuuTwwo....", 3: "....oTTuuwwo....",
              4: "....obbSSwwo....", 5: "....otTTTwwo...."},
})
BRAM_KEY = recolor_key(HERO_KEY, h="w1", T="m3", t="m2", u="m4", w="wh1", k="sk4", P="w2", p="w1")

WREN_HEAD = with_rows(HEAD, {
    "down": {1: "...oooooooooo...", 2: "..oGGGGGGGGGGo..", 3: ".oGGgGGGGGGgGGo.", 4: ".oGgHHHHHHHHgGo.",
             5: ".oGgHHHHHHHHgGo.", 6: ".oGgHHHHHHHHgGo.", 7: ".oGghHHhHHhHgGo."},
    "up": {1: "...oooooooooo...", 2: "..oGGGGGGGGGGo..", 3: ".oGGGGGGGGGGGGo.", 4: ".oGGGGGGGGGGGGo.",
           5: ".oGGGGGGGGGGGGo.", 6: ".oGGGGGGGGGGGGo.", 7: ".oGGGGGGGGGGGGo.", 8: ".ogGGGGGGGGGGgo.",
           9: ".ogGGGGGGGGGGgo.", 10: "..ogGGGGGGGGgo..", 11: "..ooggggggggoo.."},
    "right": {1: "...oooooooo.....", 2: "..oGGGGGGGGo....", 3: ".oGGGGGGGGGGo...", 4: ".oGGGGGGGGHHGo..",
              5: "oGGGGGGGGHHHHo..", 6: "oGGGGGGGHHhHHo..", 7: "oGgGGGGhHhSShHo.", 8: "oGgGGGGhSSSSSSo.",
              9: ".ogGGGhSSSSSeSo.", 10: ".oggGhSSSSSSeSo."},
})
WREN_KEY = recolor_key(HERO_KEY, G="m3", g="m2", H="r3", h="r2", j="r4", T="d3", t="d2", u="d4", R="g4",
                       r="g3", P="w2", p="w1")

TOMAS_HEAD = with_rows(HEAD, {
    "down": {1: "....oooooooo....", 2: "...oAAAaaAAAo...", 3: "..oAAAaaaAAAAo..", 4: "..oAAAAaAAAAAo..",
             5: "..oAAAAAAAAAAo..", 6: "..oAAAAAAAAAAo..", 7: ".oCCCCCCCCCCCCo.", 8: "..ohSSSSSSSSho.."},
    "up": {2: "...oAAAAAAAAo...", 3: "..oAAAAaAAAAAo..", 4: "..oAAAaaAAAAAo..", 5: "..oAAAAAAAAAAo..",
           6: "..oAAAAAAAAAAo..", 7: ".oCCCCCCCCCCCCo."},
    "right": {2: "...oAAAAaaAo....", 3: "..oAAAAAAaaAo...", 4: "..oAAAAAAAAAAo..",
              5: ".oAAAAAAAAAAAAo.", 6: ".oAAAAAAAAAAAAo.", 7: "oCCCCCCCCCCCCCo."},
})
TOMAS_KEY = recolor_key(HERO_KEY, A="st4", a="st5", C="st2", T="st3", t="st2", u="st4", R="re3", r="re2",
                        P="b1", p="b0")

PIP_KEY = recolor_key(HERO_KEY, H="au2", h="au1", j="au3", T="re3", t="re2", u="re4", R="au3", r="au2",
                      P="w2", p="w1")


def villager(key, head=HEAD, body=BODY, legs=LEGS, walk=False):
    return humanoid(key, head, body, legs, walk=walk)


def elder():
    states = villager(ELDER_KEY, ELDER_HEAD, BODY, DRESS_LEGS)
    for facing, frames in states["idle"].items():
        for f in frames:
            x = 13 if facing in ("down", "up") else (12 if facing == "right" else 3)
            for y in range(13, 24):
                f.put(x, y, "w2")
            f.put(x, 12, "w3")
            f.put(x, 23, "w1")
    return states


def bram():
    return villager(BRAM_KEY, BRAM_HEAD, BRAM_BODY)


def wren():
    return villager(WREN_KEY, WREN_HEAD, BODY, DRESS_LEGS)


def tomas():
    states = villager(TOMAS_KEY, TOMAS_HEAD)
    for facing, frames in states["idle"].items():
        for f in frames:
            x = 14 if facing != "left" else 1
            for y in range(2, 24):
                f.put(x, y, "w3" if y > 4 else "st5")
            f.put(x, 1, "st6")
    return states


def pip():
    return villager(PIP_KEY, walk=True)


# ---------- skeleton ----------

SKULL_KEY = {"o": "ink1", "B": "bn3", "b": "bn2", "l": "bn4", "e": "ink0", "r": "re3", "d": "bn1",
             "P": "bn2", "p": "bn1", "F": "bn3", "f": "bn2", "T": "bn3", "t": "bn2", "u": "bn4",
             "S": "bn3", "s": "bn2", "R": "st2", "q": "bn2", "H": "bn3", "h": "bn2", "j": "bn4"}
SKULL = {
    "down": [
        "................",
        "................",
        "....oooooooo....",
        "...oBBBllBBBo...",
        "..oBBBBllBBBBo..",
        "..oBBBBBBBBBBo..",
        "..oBBBBBBBBBBo..",
        "..obeeBBBBeebo..",
        "..obeerBBreebo..",
        "..obBBBooBBBbo..",
        "...obBBBBBBbo...",
        "....oBoBoBoo....",
        ".....oooooo.....",
    ],
    "up": [
        "................",
        "................",
        "....oooooooo....",
        "...oBBBBBBBBo...",
        "..oBBBllBBBBBo..",
        "..oBBllBBBBBBo..",
        "..oBBBBBBBBBBo..",
        "..obBBBBBBBBbo..",
        "..obBBBBBBBBbo..",
        "..obbBBBBBBbbo..",
        "...obbbbbbbbo...",
        "....obbbbbbo....",
        ".....oooooo.....",
    ],
    "right": [
        "................",
        "................",
        "....ooooooo.....",
        "...oBBBBllBo....",
        "..oBBBBBBBllBo..",
        "..oBBBBBBBBBBo..",
        "..obBBBBBBBBBo..",
        "..obBBBBBBeeBo..",
        "..obBBBBBBerBo..",
        "..obbBBBBBBoBo..",
        "...obbBBBBBBBo..",
        "....oobBoBoBo...",
        "......oooooo....",
    ],
}
RIBS = {
    "down": [
        ".....oBBBBo.....",
        "...ooBoBBoBoo...",
        "..oBoBBooBBoBo..",
        "..oBooBBBBooBo..",
        "..obo.oddo.obo..",
        ".....oddddo.....",
    ],
    "up": [
        ".....oBBBBo.....",
        "...ooBBBBBBoo...",
        "..oBoBoBBoBoBo..",
        "..oBo.oBBo.oBo..",
        "..obo.oBBo.obo..",
        ".....oddddo.....",
    ],
    "right": [
        "......oBBo......",
        ".....oBooBo.....",
        ".....oBBoBo.....",
        ".....oBoBBo.....",
        ".....oBBbo......",
        ".....oddddo.....",
    ],
}
BONE_SWING = {
    "forward": [".....oBBoBBo....", ".....oBoBoBo....", ".....oddoBBo...."],
    "back": ["....oBBoBBo.....", "....oBoBoBo.....", "....oBBoddo....."],
}
BONE_LEGS = {
    "stand": [
        ".....oBo.oBo....",
        ".....oBo.oBo....",
        ".....oBo.oBo....",
        "....oBBo.oBBo...",
        "....ooo...ooo...",
    ],
    "liftR": [
        ".....oBo.oBo....",
        ".....oBo.oBo....",
        ".....oBo.oBBo...",
        "....oBBo.ooo....",
        "....ooo.........",
    ],
    "side_stand": [
        "......oBBo......",
        "......oBBo......",
        "......oBBo......",
        "......oBBBo.....",
        "......ooooo.....",
    ],
    "side_stride": [
        "......oBBo......",
        ".....oBooBo.....",
        "....oBo..oBo....",
        "...oBBo...oBBo..",
        "...ooo....ooo...",
    ],
    "side_stride2": [
        "......oBBo......",
        ".....obooBo.....",
        "....obo..oBo....",
        "...obBo...oBBo..",
        "...ooo....ooo...",
    ],
    "side_pass": [
        "......oBBo......",
        "......oBBo......",
        "......oBBo......",
        "......oBBBo.....",
        "......ooooo.....",
    ],
}
BONE_LEGS["liftL"] = mirror_rows(BONE_LEGS["liftR"])


def skeleton():
    states = humanoid(SKULL_KEY, SKULL, RIBS, BONE_LEGS, BONE_SWING)
    states["hurt"] = {}
    for facing, frames in states["idle"].items():
        base = frames[0]
        states["hurt"][facing] = [base.flash(), base.shift(-1 if facing != "left" else 1, 0), base]
    return states


# ---------- slime family (procedural) ----------

def slime_frame(w, h, squash, eye_dx, eye_dy, ramp=("sl0", "sl1", "sl2", "sl3", "sl4"), lift=0, crown=False,
                gem=False, scale=1.0):
    c = Canvas(w, h)
    rx = (w / 2 - 1.5) * (1 + 0.18 * squash) * (0.9 if crown else 1)
    ry = (h * (0.34 if crown else 0.42) - 1) * (1 - 0.22 * squash)
    cx = w / 2
    base_y = h - 1 - lift
    cy = base_y - ry
    if lift:
        c.ellipse(cx, h - 1.5, rx * 0.7, 1.4, "ink1", 110)
    else:
        c.ellipse(cx, h - 1.5, rx * 0.95, 1.6, "ink1", 90)
    body = Canvas(w, h)
    for y in range(h):
        for x in range(w):
            px, py = (x + 0.5 - cx) / rx, (y + 0.5 - cy) / ry
            if py > 0:
                py *= 1.35
            r2 = px * px + py * py
            if r2 <= 1:
                light = -0.55 * px - 0.75 * py
                t = 0.5 + light * 0.45 - r2 * 0.25
                idx = 1 + int(max(0, min(2.999, t * 3)))
                if r2 > 0.82 and py > 0:
                    idx = 1
                body.put(x, y, ramp[idx])
    hx, hy = int(cx - rx * 0.45), int(cy - ry * 0.55)
    body.put(hx, hy, ramp[4])
    body.put(hx + 1, hy, ramp[4])
    body.put(hx, hy + 1, ramp[4])
    if gem:
        gx, gy = int(cx), int(cy + ry * 0.3)
        body.ellipse(gx + 0.5, gy + 0.5, 5, 4, ramp[3])
        for dy, row in enumerate(["..a..", ".aba.", "abcba", ".aba.", "..a.."]):
            for dx, ch in enumerate(row):
                if ch != ".":
                    body.put(gx - 2 + dx, gy - 2 + dy, {"a": "au2", "b": "au4", "c": "au5"}[ch])
    ex = int(cx + eye_dx * rx * 0.35)
    ey = int(cy + eye_dy * ry * 0.2 - ry * 0.05)
    sep = max(2, int(rx * 0.45))
    big = w > 24
    for k in (-1, 1) if eye_dy > -2 else ():
        xx = ex + k * sep - (1 if k < 0 else 0)
        body.rect(xx, ey, 1 + big, 2 + big, "ink0")
        body.put(xx, ey, "wh3")
        if big:
            outer, inner = (xx - 1, xx + 2) if k < 0 else (xx + 2, xx - 1)
            step = 1 if inner > outer else -1
            for i, x in enumerate(range(outer, inner + step, step)):
                body.put(x, ey - 3 + i // 2, "ink0")
    out = body.outline(0.7)
    c.blit(out, 0, 0)
    if crown:
        top = int(cy - ry)
        crown_rows = [
            "...o....o....o...",
            "..oYo..oYo..oYo..",
            "..oYYooYYYooYYo..",
            ".oYYYYYYYYYYYYYo.",
            ".oYrYYYYcYYYYrYo.",
            ".oYYYYYYYYYYYYYo.",
            ".oyyyyyyyyyyyyyo.",
            "..ooooooooooooo..",
        ]
        crown_c = Canvas.ascii(crown_rows, {"o": "ink1", "Y": "au3", "y": "au2", "r": "re3", "c": "cy3"})
        c.blit(crown_c, int(cx - crown_c.w / 2), top - crown_c.h + 3)
    return c


def slime():
    look = {"down": (0, 1), "up": (0, -3), "right": (1, 0), "left": (-1, 0)}
    states = {"idle": {}, "walk": {}, "hurt": {}}
    for facing, (ex, ey) in look.items():
        states["idle"][facing] = [slime_frame(16, 16, 0, ex, ey), slime_frame(16, 16, 0.5, ex, ey)]
        states["walk"][facing] = [slime_frame(16, 16, 0.9, ex, ey), slime_frame(16, 16, -0.6, ex, ey, lift=2),
                                  slime_frame(16, 16, -0.3, ex, ey, lift=3), slime_frame(16, 16, 0.6, ex, ey)]
        base = slime_frame(16, 16, 0.3, ex, ey)
        states["hurt"][facing] = [base.flash(), slime_frame(16, 16, 1.0, ex, ey), base]
    return states


def slime_king():
    w, h = 48, 40
    look = {"down": (0, 1), "up": (0, -2), "right": (1, 0), "left": (-1, 0)}
    states = {"idle": {}, "walk": {}, "hurt": {}}
    kw = dict(crown=True, gem=True)
    for facing, (ex, ey) in look.items():
        states["idle"][facing] = [slime_frame(w, h, 0, ex, ey, **kw), slime_frame(w, h, 0.25, ex, ey, **kw),
                                  slime_frame(w, h, 0.4, ex, ey, **kw), slime_frame(w, h, 0.2, ex, ey, **kw)]
        states["walk"][facing] = [slime_frame(w, h, 0.8, ex, ey, **kw), slime_frame(w, h, -0.5, ex, ey, lift=4, **kw),
                                  slime_frame(w, h, -0.4, ex, ey, lift=6, **kw), slime_frame(w, h, 0.9, ex, ey, **kw)]
        base = slime_frame(w, h, 0.3, ex, ey, **kw)
        states["hurt"][facing] = [base.flash(), slime_frame(w, h, 0.9, ex, ey, **kw), base]
    return states


# ---------- bat and shroomling ----------

BAT_KEY = {"o": "ink1", "B": "pu2", "b": "pu1", "l": "pu3", "e": "re4", "w": "wh3", "m": "pu0"}
BAT_FRAMES = [
    [
        "o..............o",
        "ob...........bo.",
        "obbo..oBBo..obbo",
        ".obbboBBBBobbbo.",
        "..obblBeeBlbbo..",
        "...ooBBBBBBoo...",
        ".....oBwwBo.....",
        "......oooo......",
    ],
    [
        "................",
        "................",
        "..oo..oBBo..oo..",
        ".obbboBBBBobbbo.",
        "obbblBeeBBlbbbbo"[:16],
        "o.ooBBBBBBBoo..o",
        ".....oBwwBo.....",
        "......oooo......",
    ],
    [
        "................",
        "................",
        "......oBBo......",
        "....ooBBBBoo....",
        "...obBBeeBBbo...",
        "..obbBBBBBBbbo..",
        ".obbo.oBwwBo.obbo"[:16],
        "obo....oooo...ob",
    ],
]


def bat():
    frames = []
    for rows in BAT_FRAMES:
        fixed = [r.ljust(16, ".")[:16] for r in rows]
        c = Canvas(16, 16)
        c.blit(Canvas.ascii(fixed, BAT_KEY), 0, 2)
        c.ellipse(8, 15, 3, 1, "ink1", 80)
        frames.append(c)
    cycle = [frames[0], frames[1], frames[2], frames[1]]
    states = {"idle": {}, "walk": {}, "hurt": {}}
    for facing in ("down", "up", "left", "right"):
        states["idle"][facing] = cycle
        states["walk"][facing] = cycle
        states["hurt"][facing] = [frames[1].flash(), frames[1], frames[1]]
    return states


SHROOM_KEY = {"o": "ink1", "R": "re3", "r": "re2", "l": "re4", "w": "wh2", "W": "wh1", "S": "bn3", "s": "bn2",
              "e": "ink0"}
SHROOM = [
    "................",
    ".....oooooo.....",
    "...ooRRlwRRoo...",
    "..oRRwRRRRwRRo..",
    ".oRRRRRRRwwRRRo.",
    ".orRwwRRRRRRRro.",
    ".orrRRRRRRRRrro.",
    "..oorrrrrrrroo..",
    "....oSSSSSSo....",
    "....oSeSSeSo....",
    "....oSeSSeSo....",
    "....osSSSSso....",
    ".....osssso.....",
]


def shroomling():
    body = Canvas.ascii(SHROOM, SHROOM_KEY)
    legs = [
        [".....oso.oso....", ".....oo...oo...."],
        [".....oso..oso...", ".....oo....oo..."],
        ["......oso.oso...", "......oo..oo...."],
        ["....oso..oso....", "....oo...oo....."],
    ]
    frames = []
    for i, lg in enumerate(legs):
        c = Canvas(16, 16)
        c.ellipse(8, 15.2, 4, 1, "ink1", 80)
        c.blit(Canvas.ascii(lg, SHROOM_KEY), 0, 14)
        c.blit(body, 0, 1 - (i % 2))
        frames.append(c)
    states = {"idle": {}, "walk": {}, "hurt": {}}
    for facing in ("down", "up", "left", "right"):
        f = frames if facing != "left" else [x.flipx() for x in frames]
        states["idle"][facing] = [f[0], f[1]]
        states["walk"][facing] = f
        states["hurt"][facing] = [f[0].flash(), f[0].shift(1, 0), f[0]]
    return states


# ---------- Mochi the cat ----------

CAT_KEY = {"o": "ink1", "C": "wh1", "c": "wh0", "O": "au2", "e": "ink0", "p": "pk2", "n": "pk1"}
CAT_SIDE = [
    "...........o.o..",
    "..........oCoCo.",
    "..o.......oCCCo.",
    ".oCo......oCeCeo"[:16],
    ".oCo.oooooOCCpo.",
    "..oCoCOOCCCCCo..",
    "...oCCCCOOCCo...",
    "...oCCCCCCCCo...",
    "...ocooocooco...",
    "...oo..oo..oo...",
]


def mochi():
    side = Canvas.ascii([r.ljust(16, ".")[:16] for r in CAT_SIDE], CAT_KEY)
    frames = []
    for i in range(4):
        c = Canvas(16, 16)
        c.ellipse(8, 15, 5, 1, "ink1", 80)
        c.blit(side, 0, 5 - (1 if i % 2 else 0))
        frames.append(c)
    states = {"idle": {}, "walk": {}}
    for facing in ("down", "up", "left", "right"):
        f = frames if facing in ("right", "down") else [x.flipx() for x in frames]
        states["idle"][facing] = [f[0], f[0]]
        states["walk"][facing] = f
    return states


def roster():
    """name -> (states, size, durations)."""
    return {
        "rpg hero": (hero(), (16, 24)),
        "rpg slime": (slime(), (16, 16)),
        "rpg skeleton": (skeleton(), (16, 24)),
        "rpg bat": (bat(), (16, 16)),
        "rpg shroomling": (shroomling(), (16, 16)),
        "rpg slime king": (slime_king(), (48, 40)),
        "rpg elder maren": (elder(), (16, 24)),
        "rpg bram": (bram(), (16, 24)),
        "rpg wren": (wren(), (16, 24)),
        "rpg tomas": (tomas(), (16, 24)),
        "rpg pip": (pip(), (16, 24)),
        "rpg mochi": (mochi(), (16, 16)),
    }
