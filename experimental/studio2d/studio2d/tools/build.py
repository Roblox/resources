#!/usr/bin/env python3
"""Build the plugin, check its complete code inventory, and write a receipt."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

PACKAGE = Path(__file__).resolve().parents[1]
REPOSITORY = PACKAGE.parent
DIST = PACKAGE / "dist"
RECEIPT = "Studio2D.receipt.json"
PINNED = {"rojo": ("rojo-rbx/rojo", "7.7.0"), "lune": ("lune-org/lune", "0.10.5")}


def tool(name: str, explicit: str | None = None) -> str:
    owner, version = PINNED[name]
    candidates = [explicit] if explicit else [str(Path.home() / ".rokit/tool-storage" / owner / version / name), shutil.which(name)]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            result = subprocess.run([candidate, "--version"], capture_output=True, text=True, check=True)
            if version in result.stdout:
                return candidate
    raise ValueError(f"Install pinned {name} {version} with rokit, or pass --{name}")


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_inventory() -> dict:
    inventory = {}
    for path in sorted((PACKAGE / "src").rglob("*.luau")):
        relative = path.relative_to(PACKAGE / "src").as_posix()
        parts = relative.split("/")
        if not ((parts[0] in {"Shared", "Runtime", "Plugin", "Boot"} and len(parts) == 2) or relative in {"TileMap.luau", "World.luau"}):
            raise ValueError("Unexpected source boundary: " + relative)
        name = re.sub(r"(?:\.server|\.client)?\.luau$", "", relative)
        kind = "Script" if path.name.endswith(".server.luau") else "LocalScript" if path.name.endswith(".client.luau") else "ModuleScript"
        node = {"className": kind, "sourceSha256": digest(path)}
        if kind != "ModuleScript":
            node["disabled"] = parts[0] == "Boot"
        inventory[name] = node
    return inventory


def fingerprint(value: dict) -> str:
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def versions() -> dict:
    source = (PACKAGE / "src/Shared/Version.luau").read_text()
    return {key: re.search(r"\b" + key + r'\s*=\s*"([^"]+)"', source)[1] for key in ("editor", "runtime", "protocol", "dress")}


def runtime_fingerprint(inventory: dict) -> str:
    return fingerprint({key: value for key, value in inventory.items() if not key.startswith("Plugin/")})


def check_runtime_version(inventory: dict) -> None:
    ledger = json.loads((PACKAGE / "runtime-fingerprints.json").read_text())
    known = ledger.get(versions()["runtime"])
    if known is not None and known != runtime_fingerprint(inventory):
        raise ValueError("Runtime changed after this version was installed. Bump Version.runtime before building.")


def xml_inventory(path: Path) -> dict:
    document = ET.parse(path).getroot()
    roots = document.findall("Item")
    if len(roots) != 1 or roots[0].get("class") != "Model":
        raise ValueError("Plugin must have one Model root")
    result = {}

    def visit(node, prefix):
        values = {prop.get("name"): prop.text or "" for prop in node.find("Properties")}
        path = prefix + values.get("Name", "")
        kind = node.get("class")
        if kind in {"Script", "LocalScript", "ModuleScript"}:
            item = {"className": kind, "sourceSha256": hashlib.sha256(values.get("Source", "").encode()).hexdigest()}
            if kind != "ModuleScript":
                item["disabled"] = values.get("Disabled", "false") == "true"
            result[path] = item
        elif kind != "Folder":
            raise ValueError("Unexpected packaged instance: " + path + " (" + str(kind) + ")")
        for child in node.findall("Item"):
            visit(child, path + "/")

    for child in roots[0].findall("Item"):
        visit(child, "")
    return result


def build(output: Path, rojo: str, verify: bool = False, lune: str | None = None) -> dict:
    expected = source_inventory()
    check_runtime_version(expected)
    source_hash = fingerprint(expected)
    runtime_hash = runtime_fingerprint(expected)
    manifest = json.loads((PACKAGE / "plugin.project.json").read_text())

    def absolute_paths(node):
        for key, value in node.items():
            if key == "$path":
                node[key] = str(PACKAGE / value)
            elif isinstance(value, dict):
                absolute_paths(value)

    absolute_paths(manifest["tree"])
    manifest["tree"]["$attributes"] = {"Studio2DSource": source_hash, "Studio2DRuntimeSource": runtime_hash}
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="studio2d-manifest-") as temporary:
        project = Path(temporary) / "plugin.project.json"
        project.write_text(json.dumps(manifest, indent=2) + "\n")
        for extension in ("rbxm", "rbxmx"):
            subprocess.run([rojo, "build", str(project), "--output", str(output / ("Studio2D." + extension)), "--color", "never"], cwd=REPOSITORY, check=True, capture_output=True, text=True)
    actual = xml_inventory(output / "Studio2D.rbxmx")
    if actual != expected:
        delta = [path for path in sorted(actual.keys() | expected.keys()) if actual.get(path) != expected.get(path)]
        raise ValueError("Package differs from source: " + ", ".join(delta))
    active = [path for path, item in actual.items() if item.get("disabled") is False]
    if active != ["Plugin/Main"]:
        raise ValueError("Only Plugin/Main may run in the plugin package: " + str(active))
    receipt = {"format": "studio2d-build-v2", "versions": versions(), "sourceSha256": source_hash,
               "runtimeSha256": runtime_hash, "inventory": expected,
               "artifacts": {name: digest(output / name) for name in ("Studio2D.rbxm", "Studio2D.rbxmx")}}
    (output / RECEIPT).write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n")
    if verify:
        subprocess.run([lune or tool("lune"), "run", "studio2d/tools/test.luau", "--package", str(output / "Studio2D.rbxm")], cwd=REPOSITORY, check=True)
    return receipt


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rojo")
    parser.add_argument("--lune")
    parser.add_argument("--output-dir", type=Path, default=DIST)
    parser.add_argument("--check", action="store_true", help="Build to a temporary directory and compare existing artifacts")
    parser.add_argument("--verify", action="store_true", help="Run source contracts against the actual binary package")
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory(prefix="studio2d-build-") as directory:
            output = Path(directory)
            receipt = build(output, tool("rojo", args.rojo), args.verify, tool("lune", args.lune) if args.verify else None)
            names = list(receipt["artifacts"]) + [RECEIPT]
            if args.check:
                stale = [name for name in names if not (args.output_dir / name).is_file() or digest(output / name) != digest(args.output_dir / name)]
                if stale:
                    raise ValueError("Missing or stale artifacts: " + ", ".join(stale))
                print("Exact package matches source and receipt")
            else:
                args.output_dir.mkdir(parents=True, exist_ok=True)
                for name in names:
                    shutil.copyfile(output / name, args.output_dir / name)
                    print(args.output_dir / name)
            print(f"{len(receipt['inventory'])} code entries; source {receipt['sourceSha256']}; runtime {receipt['versions']['runtime']}")
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError, ET.ParseError) as error:
        detail = (error.stderr or "") if isinstance(error, subprocess.CalledProcessError) else ""
        print(f"BUILD FAILED: {error}\n{detail}".rstrip(), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
