"""Kit v2's surfaces, one module each.

A module names its tile and paints it; tools/kit/paint_surfaces.py does the rest (seeding, the palette, the
180-degree turn of a top face, the pre-scale, the files and art/kit/tiles.json). Each module holds:

    TEXELS = 128          # native texels a side: 256 ground, 128 walls and roofs, 64 timber and iron
    SEED = 31             # its own seed; paint_surfaces mixes in the revision
    BASE = "Plaster"      # the Roblox base material its MaterialVariant names
    TOP = False           # True for a ground tile: painted as the field camera sees it, turned 180 before writing
    ABOUT = "..."         # one line: what it is and where it goes

    def paint(rng, n) -> tuple[colour, height, rough]:
        colour: (n, n, 3) uint8 or float RGB in the world palette's ramps (common.RAMPS)
        height: (n, n) float, 0 (deepest joint) to 1 (proudest face); paint_surfaces turns it into the normal map
        rough: (n, n) uint8 roughness (255 matte)

The light comes from the screen's upper left (common.LIGHT), as a front face shows the image; a ground tile
(TOP = True) is painted as the camera sees the ground, and paint_surfaces turns it 180 degrees because a top face
shows its image turned (how a MaterialVariant lays its image). Every tile wraps.
"""
