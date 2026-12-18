"""Build Hollowmere maps: offline previews, operation batches, and sending through the endpoint.

  python3 build.py preview [map...]      render maps/preview/<map>.png (+ -debug.png)
  python3 build.py ops [map...]          write maps/ops/<map>-NN.json and print sizes
  python3 build.py send [map...] [--links-only]
"""
from __future__ import annotations

import json
import os
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "tools"))

import lib  # noqa: E402
import village  # noqa: E402

BUILDERS = {"village": village.village, "house": village.house}
try:
    import woods  # noqa: E402
    BUILDERS["woods"] = woods.woods
except ImportError:
    pass
try:
    import cave  # noqa: E402
    BUILDERS["cave"] = cave.cave
except ImportError:
    pass


START = "map-rpg-village"
FALLBACK_START = "map-native-20261001"
# The player record: the hero's sprite, its clips on each view and its body (cells).
PLAYER = {
    "sprite": lib.IDS["characters"]["rpg hero"]["id"],
    "clips": {"top": {"idle": "idle", "walk": "walk"},
              "side": {"idle": "idle", "walk": "walk", "jump": "walk", "fall": "idle", "climb": "walk"}},
    "body": {"top": {"radius": 0.17}, "side": {"w": 0.6, "h": 0.9}},
}


def library():
    """The Studio Library dump, or with PREVIEW_LIBRARY=check the offline intake result of the
    current kit (art/check-library.json from tools/check_kit.luau)."""
    if os.environ.get("PREVIEW_LIBRARY") == "check":
        return json.loads((HERE.parent / "art/check-library.json").read_text())
    env = json.loads((HERE.parent / "state/project-1.full.json").read_text())
    return env["result"]["library"]


def main(argv):
    cmd = argv[0]
    links_only = "--links-only" in argv
    names = [a for a in argv[1:] if not a.startswith("--")] or list(BUILDERS)
    builds = {n: BUILDERS[n]() for n in names}
    if cmd == "preview":
        art_dir = os.environ.get("PREVIEW_ART")
        art = lib.Art(library(), art_dir)
        out = HERE / "preview" / Path(art_dir).name if art_dir else HERE / "preview"
        out.mkdir(parents=True, exist_ok=True)
        for n, b in builds.items():
            lib.render(b, art, out / f"{n}.png")
            lib.render(b, art, out / f"{n}-debug.png", debug=True)
            print(n, f"{b.w}x{b.h}", "objects", len(b.objects), "cells", sum(len(c) for c in b.cells.values()),
                  "colliders", len(b.colliders), "exits", len(b.exits), "spawns", len(b.spawns))
        return 0
    if cmd == "ops":
        out = HERE / "ops"
        out.mkdir(exist_ok=True)
        for n, b in builds.items():
            batches = b.operations() + b.link_operations()
            for i, ops in enumerate(batches, 1):
                (out / f"{n}-{i:02}.json").write_text(json.dumps(ops, separators=(",", ":")))
            print(n, len(batches), "requests, largest", max(len(json.dumps(o)) for o in batches), "bytes")
        return 0
    if cmd == "send":
        from studio_mcp import DEFAULT_STUDIO, Bridge, endpoint_call
        log = HERE / "ops" / "send-log.jsonl"
        log.parent.mkdir(exist_ok=True)
        bridge = Bridge()
        try:
            plan = []
            replace = "--replace" in argv
            if replace:
                removals = [{"kind": "removeMap", "mapId": b.id, "startMapId": FALLBACK_START} for b in builds.values()]
                plan.append(("remove", 1, removals))
            if not links_only:
                for n, b in builds.items():
                    plan += [(n, i, ops) for i, ops in enumerate(b.operations(), 1)]
                    if replace and b.id == START:
                        # Play opens the fallback map until this runs, so keep it right after the start map.
                        plan.append(("start", 1, [{"kind": "setProject", "patch": {"startMapId": START}}]))
            for n, b in builds.items():
                plan += [(n, f"link{i}", ops) for i, ops in enumerate(b.link_operations(), 1)]
            if not links_only and not replace and any(b.id == START for b in builds.values()):
                # A new project: the start map and the player's sprite, as the original place has them.
                plan.append(("project", 1, [
                    {"kind": "setProject", "patch": {"startMapId": START}},
                    {"kind": "setPlayer", "record": PLAYER},
                ]))
            skip = next((int(a.split("=", 1)[1]) for a in argv if a.startswith("--skip=")), 0)
            for n, i, ops in plan[skip:]:
                payload = {"command": "apply", "operations": ops, "label": f"Hollowmere {n} {i}"}
                response = endpoint_call(bridge, payload, DEFAULT_STUDIO)
                result = response.get("result") or {}
                if response.get("ok") and isinstance(result, dict) and result.get("review"):
                    review = result["review"]
                    digest = (review.get("report") or {}).get("digest") or review.get("digest")
                    payload["reviewDigest"] = digest
                    response = endpoint_call(bridge, payload, DEFAULT_STUDIO)
                    result = response.get("result") or {}
                with log.open("a") as handle:
                    handle.write(json.dumps({"map": n, "batch": i, "ok": response.get("ok"),
                                             "error": response.get("error"),
                                             "result": json.dumps(result)[:1500]}) + "\n")
                status = "ok" if response.get("ok") else "FAILED"
                print(n, i, status, json.dumps(response.get("error"))[:600] if not response.get("ok") else "")
                if not response.get("ok"):
                    return 1
                time.sleep(0.05)
        finally:
            bridge.close()
        return 0
    raise SystemExit(__doc__)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
