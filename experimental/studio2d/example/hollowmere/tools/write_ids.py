#!/usr/bin/env python3
"""Write state/ids.json (Library names -> ids) from a project dump.

Usage: python3 write_ids.py [state/project-N.full.json]
"""
import json
import sys
from pathlib import Path

STATE = Path(__file__).resolve().parent.parent / "state"


def main(path):
    lib = json.loads(Path(path).read_text())["result"]["library"]
    pages = {pg["name"]: pid for pid, pg in lib["pages"].items() if pg["name"].startswith("rpg-")}
    images = {pg["name"]: pg.get("image") for pg in lib["pages"].values() if pg["name"].startswith("rpg-")}
    slices = {}
    for sid, s in lib["slices"].items():
        n = s["name"]
        if n.startswith("rpg ") and " · frame" not in n:
            assert n not in slices, n
            slices[n] = sid
    chars = {c["name"]: {"id": cid, "clips": sorted(c["clips"]), "size": c["size"], "pivot": c["pivot"]}
             for cid, c in lib["characters"].items() if c["name"].startswith("rpg ")}
    out = {"pages": pages, "images": images, "slices": slices, "characters": chars,
           "terrain": pages["rpg-terrain.png"]}
    (STATE / "ids.json").write_text(json.dumps(out, indent=1))
    print(len(pages), "pages", len(slices), "slices", len(chars), "characters")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else STATE / "project-1.full.json")
