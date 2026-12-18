# Prepare artwork for Studio2D

Studio2D imports finished images; it is not an image generator or pixel editor.
Use an art editor, an asset pack you can legally use, or a generator of your choice.
The same PNG import workflow applies to all three.

Start with a PNG. Add metadata when you want explicit names, cuts, or animation;
it is not required to import artwork.

## Compatible artwork brief

Copy this brief to your artist or art tool and replace each part in angle
brackets. Style and view are yours; objects do not have to be one tile in size.
The example kit is for 16 × 16 tiles; scale its numbers to your tile size. Studio2D
does not contact a generator or require an API account.

```text
Create artwork for Studio2D: <paintable ground tiles, independent decorative objects, or both>.

Artwork requested: <the setting and items you want>.

Style / view: <your style and view>. No fixed palette or aesthetic is required.

Ground grid: <W> x <H> final PNG pixels per tile. Objects can be any size; they need not fit one tile.

DELIVERABLE

Export original PNG files, not screenshots or a scene mockup. One art pixel equals one final PNG pixel. Do not upscale pixel art for delivery. Keep raw generations separately if cleanup is needed.

Use genuine alpha around objects, not a painted checkerboard or a colored placeholder. Opaque ground tiles are valid. Do not bake labels, outlines of cut boxes, grid lines or UI into the images. Keep independently placeable objects separated; do not accidentally join their pixels.

Ground and objects on separate pages are an easy default, not a required format. Ground fills each grid cell; keep its cell dimensions, margins and spacing uniform. Make intended repeatable edges visually tileable. Keep independently editable parts (for example roof and wall) as separately named objects only when requested; do not invent gameplay, depth or collision.

Prefer pages up to 1024 x 1024 for a simple upload. Larger pages are supported within import limits; every crop must fit a single upload part of at most 1024 x 1024. Never resize art merely to fit an upload.

METADATA, IF YOU CAN VERIFY IT

Supply kit.json alongside the PNGs, or put them together in one ZIP with relative paths. Set its format field to studio2d.kit.v1, as in the example below. Measure actual output dimensions and object bounds first. A requested layout is not proof the generated image followed it. Never fabricate precise rectangles from a rough visual estimate. If geometry cannot be verified, deliver PNGs without guessed JSON; Studio2D can review and correct their cuts.

sheets[].file is a relative PNG path; size is [width,height] in final pixels. grid has w,h,marginX,marginY,spacingX,spacingY. A grid creates a tile for every nonempty slot; use sheets[].slices for named objects, rect [x,y,width,height] measured from the top-left, zero-based. Do not add a grid over an objects-only page. One page may have both intentionally. Keep filenames and slice names stable for reimport.

The example uses non-blocking decor (kind decor, collision none). This is an explicit default, not inferred collision. Add different behavior only if requested. Object sizes and names below are EXAMPLES, not a required layout or item count. Adapt them to verified final pixels:

{"format":"studio2d.kit.v1","sheets":[{"file":"ground.png","size":[32,32],"grid":{"w":16,"h":16,"marginX":0,"marginY":0,"spacingX":0,"spacingY":0}},{"file":"objects.png","size":[38,20],"slices":[{"name":"object_a","rect":[2,2,16,16],"kind":"decor","collision":"none"},{"name":"object_b","rect":[20,2,16,16],"kind":"decor","collision":"none"}]}]}

CHECK AND IMPORT

Check actual dimensions, alpha, grid alignment, every named rectangle and repeated tile seams. Report what was verified and what still needs human review. Ordinary paintable tiles are not automatically connecting terrain. The kit reader does not accept terrain-set mappings; 16 corner tiles are not the supported 16 edge cases. Do not claim autotiling from tile count alone.

In Studio2D Edit, use Import and select the PNGs with kit.json (or their ZIP). Inspect cuts, names and collision, then Import through the normal plugin-owned upload. No LLM, companion or command line is required. Metadata cuts currently need external metadata correction, or import the PNG alone to adjust initial cuts; later Edit cuts opens the existing page without another upload. Importing art does not place it in a map. Paint ground from Terrain and place individual decor from Objects. Upload permission/beta availability still applies; Undo does not delete uploaded assets.
```

Remove the ground lines and the `ground.png` sheet for objects only, or the object lines and the `objects.png` sheet for ground only.

## Image checklist

- Export PNGs at their final pixel dimensions. One image pixel is one art pixel
  on import; do not leave a generated enlargement that still needs normalization.
- Keep object backgrounds genuinely transparent. Do not draw checkerboards,
  labels, grid lines, or a background color intended to stand for transparency.
  Opaque ground tiles are fine, and partial transparency is supported.
- Keep separately placeable objects apart. Give roof and wall pieces separate
  rectangles if you want to place them independently.
- Make tile size, spacing, and margins consistent. Test repeatable ground tiles
  side by side, not only as individual images.
- Keep stable filenames and object names for reimport. Preserve originals.
- Prefer pages no larger than 1024 × 1024 for straightforward uploading. Larger
  pages need image parts; each individual crop must fit wholly within one part.
  Upload preparation must not downscale the art to make it fit.

Generated images may not obey the requested grid or dimensions. Inspect the
actual PNG before describing it with metadata. If the layout is uncertain, import
the PNG alone and correct its cuts visually rather than supplying guessed coordinates.

## Optional kit metadata

A kit is `kit.json` using `studio2d.kit.v1`, alongside the PNG files it names.
Coordinates refer to the final image, start at its top-left, and are zero-based.
Rectangles are `[x, y, width, height]`.

This example describes two 16-pixel ground tiles and one tree:

```json
{
  "format": "studio2d.kit.v1",
  "sheets": [
    {"file": "ground.png", "size": [32, 16], "grid": {"w": 16, "h": 16}},
    {"file": "objects.png", "size": [36, 52], "slices": [
      {"name": "tree", "rect": [2, 2, 32, 48], "kind": "decor", "collision": "none"}
    ]}
  ]
}
```

The PNGs must actually match these dimensions and rectangles. The example does
not include image files and is not a manifest to paste over unrelated artwork.

`grid` can also specify `marginX`, `marginY`, `spacingX`, and `spacingY`, all zero
by default. It creates a tile for each nonempty grid slot. `slices` names individual
rectangles. A mixed sheet may use both intentionally; do not add a grid over an
objects-only sheet just because the art was generated as an atlas.

Ground and objects on separate pages are convenient, not mandatory. Collision,
pivots, and animation should describe intentional behavior, not guesses based on
a filename. The [data model](studio2d-data-model.md#generating-compatible-artwork)
and [kit reader](../studio2d/src/Plugin/KitReader.luau) define the supported format.

## Import and revise

1. Choose **Import** and select the PNGs and optional kit together, or use a ZIP
   preserving their relative paths.
2. Review the proposed cuts and collision. Bare PNGs can be cut directly in the
   initial workspace. If kit/Aseprite metadata supplies incorrect initial cuts,
   correct that metadata or import the PNG alone for visual cutting.
3. Check the upload creator and click **Import**. The plugin publishes and verifies
   the image parts and adds the definitions to the Library in one transaction.
4. Paint ground from Terrain and place decor from Objects. Importing a sheet does
   not assemble a map automatically.
5. Use **Edit cuts…** to revise imported cuts without uploading the same art
   again. Use **Reimport…** when the source files themselves change.

No companion process, manual Asset Manager step, or AI service is required.
Publishing still requires the Studio beta and creator permissions described in
[Getting started](../studio2d/README.md). Cancel and Undo do not delete published
Roblox assets.

## Terrain, animation, and collision

**Paintable tiles are not automatically connected terrain.** The kit reader does
not read terrain-set mappings. Studio2D supports 16-edge and 47-blob terrain forms;
a set of 16 four-corner tiles is not the same topology. Use ordinary painting
until the intended terrain mapping is explicitly configured and checked.

For animation, supply frames, timing, and facings deliberately. Aseprite input is
a JSON export with its page PNGs; follow the [export profile](studio2d-data-model.md#aseprite-conversion-boundary).
Native `.aseprite` files and Tiled scenes are not supported import formats.

A same-layout collision PNG can supply geometry separately from visible art and
is not uploaded. Keep doorways and supports explicit. Geometry that cannot fit
the supported shape limits needs correction, splitting, or an explicitly accepted
approximation. Imported art does not imply a game rule or traversable elevation.
