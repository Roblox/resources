from pathlib import Path

import tiles
from preview import blob_mask, composite, contact

out = Path(__file__).with_name("preview")
out.mkdir(exist_ok=True)
page, sheet, index = tiles.build()
contact(page.crop(0, 0, 21 * 16, 14 * 16), out / "terrain-page.png", 3)
w, h = 16, 10
composite(page, index, "grass", [("dirt", blob_mask(w, h, 3)), ("water", blob_mask(w, h, 7, 3))],
          w, h, out / "seam-grass.png")
composite(page, index, "grass", [("sand", blob_mask(w, h, 11)), ("cobble", blob_mask(w, h, 5, 3))],
          w, h, out / "seam-sand-cobble.png")
composite(page, index, "cavefloor", [("rock", blob_mask(w, h, 9, 5))], w, h, out / "seam-cave.png")
print(len(sheet["tiles"]), "tile facts;", len(sheet["solid"]), "solid;", len(sheet["clips"][0]["cells"]), "animated")
