import sys
from pathlib import Path

from PIL import Image

import actors
from preview import checker

out = Path(__file__).with_name("preview")
out.mkdir(exist_ok=True)
names = sys.argv[1:] or None
roster = actors.roster()
rows = []
for name, (states, size) in roster.items():
    if names and name not in names:
        continue
    for state, facings in states.items():
        line = []
        for facing in ("down", "up", "left", "right"):
            for f in facings.get(facing, []):
                line.append(f)
            line.append(None)
        rows.append((name, state, size, line))
S = 4
pad = 2
width = max(sum((f.w if f else 6) + pad for f in line) for *_, line in rows)
height = sum(size[1] + pad for _, _, size, _ in rows)
sheet = checker(width * S, height * S, size=8)
y = 0
for name, state, size, line in rows:
    x = 0
    for f in line:
        if f is None:
            x += 6
            continue
        sheet.alpha_composite(f.image(S), (x * S, y * S))
        x += f.w + pad
    y += size[1] + pad
path = out / ("actors.png" if not names else "actors-" + "-".join(n.split()[-1] for n in names) + ".png")
sheet.convert("RGB").save(path)
print(path, sheet.size)
