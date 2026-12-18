import sys
from pathlib import Path

import objects
from preview import checker

group = sys.argv[1] if len(sys.argv) > 1 else "village"
items = getattr(objects, group)()
S, pad, maxw = 3, 4, 340
x = y = rowh = 0
places = []
for name, obj in items.items():
    c = obj.canvas
    if x + c.w > maxw:
        x, y, rowh = 0, y + rowh + pad, 0
    places.append((x, y, obj))
    x += c.w + pad
    rowh = max(rowh, c.h)
H = y + rowh
sheet = checker(maxw * S, H * S, size=6)
for x, y, obj in places:
    sheet.alpha_composite(obj.canvas.image(S), (x * S, y * S))
    if obj.hit:
        from PIL import ImageDraw
        d = ImageDraw.Draw(sheet)
        for hx, hy, hw, hh in obj.hit:
            d.rectangle([(x + hx) * S, (y + hy) * S, (x + hx + hw) * S - 1, (y + hy + hh) * S - 1],
                        outline=(255, 60, 200, 255))
path = Path(__file__).with_name("preview") / f"objects-{group}.png"
sheet.convert("RGB").save(path)
print(path, sheet.size)
