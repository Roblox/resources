#!/usr/bin/env python3
"""Run pinned Selene without changing the user's shared standard-library cache."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

import build

VERSION = "0.27.1"


def compatible_standard(text: str) -> str:
    """0.31's language metadata duplicates base: luau; keep every lint definition."""
    if not re.search(r"^lua_versions:", text, re.MULTILINE):
        return text
    match = re.search(r"^lua_versions:\s*\n((?:(?:[ \t]+|-[ \t])[^\n]*\n)*)", text, re.MULTILINE)
    if not match or not re.fullmatch(r"\s*-\s*luau\s*", match.group(1)) or not re.search(r"^base: luau\s*$", text, re.MULTILINE):
        raise ValueError("Unsupported Roblox standard language metadata; update the pinned lint tool explicitly")
    return text[:match.start()] + text[match.end():]


def standard_path() -> Path:
    if sys.platform == "darwin":
        return Path.home() / "Library/Caches/selene/roblox.yml"
    cache = Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache")))
    return cache / "selene/roblox.yml"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selene", type=Path)
    parser.add_argument("--roblox-std", type=Path, help="Explicit Roblox standard-library definitions")
    args = parser.parse_args()
    try:
        executable = args.selene or Path.home() / ".rokit/tool-storage/kampfkarren/selene" / VERSION / "selene"
        if not executable.is_file():
            executable = Path(shutil.which("selene") or "selene")
        version = subprocess.run([str(executable), "--version"], capture_output=True, text=True, check=True).stdout.strip()
        if version != "selene " + VERSION:
            raise ValueError("Use pinned Selene " + VERSION)
        standard = args.roblox_std or standard_path()
        source = str(build.PACKAGE)
        if not standard.is_file():
            # Selene's own normal first-run standard acquisition. No custom download path.
            return subprocess.run([str(executable), source], cwd=build.REPOSITORY).returncode
        definitions = compatible_standard(standard.read_text(encoding="utf-8"))
        with tempfile.TemporaryDirectory(prefix="studio2d-selene-") as directory:
            work = Path(directory)
            (work / "roblox_compat.yml").write_text(definitions, encoding="utf-8")
            shutil.copyfile(build.REPOSITORY / "studio2d.yml", work / "studio2d.yml")
            config = (build.REPOSITORY / "selene.toml").read_text(encoding="utf-8")
            if 'std = "studio2d+roblox"' not in config:
                raise ValueError("The project lint standard changed; update lint.py")
            (work / "selene.toml").write_text(config.replace('std = "studio2d+roblox"', 'std = "studio2d+roblox_compat"'), encoding="utf-8")
            return subprocess.run([str(executable), "--config", str(work / "selene.toml"), source], cwd=work).returncode
    except (OSError, ValueError, subprocess.CalledProcessError) as problem:
        print("LINT FAILED: " + str(problem), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
