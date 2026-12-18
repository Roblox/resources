#!/usr/bin/env python3
"""Inspect or install an exact Studio2D package. It does not prove that Studio loads the package."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import build


def target_path(explicit=None):
    if explicit:
        return Path(explicit).expanduser().absolute()
    if sys.platform == "darwin":
        return Path.home() / "Documents/Roblox/Plugins/Studio2D.rbxm"
    raise ValueError("Pass --plugin-path for your Studio Plugins Folder")


def candidate():
    receipt = json.loads((build.DIST / build.RECEIPT).read_text())
    assert receipt["format"] == "studio2d-build-v2", "Build the package first"
    assert receipt["sourceSha256"] == build.fingerprint(build.source_inventory()), "Source has changed; build again"
    for name, expected in receipt["artifacts"].items():
        assert build.digest(build.DIST / name) == expected, "Artifact differs from receipt: " + name
    return receipt


def install(target):
    receipt = candidate()
    if target.name != "Studio2D.rbxm" or target.is_symlink() or not target.parent.is_dir():
        raise ValueError("Use Studio2D.rbxm in your existing Plugins Folder")
    expected = receipt["artifacts"]["Studio2D.rbxm"]
    if target.exists() and build.digest(target) != expected:
        folder = build.REPOSITORY / "local/audit"
        folder.mkdir(parents=True, exist_ok=True)
        backup = Path(tempfile.mkdtemp(prefix="plugin-before-", dir=folder)) / "Studio2D.rbxm"
        shutil.copy2(target, backup)
        assert build.digest(backup) == build.digest(target), "Backup differs; installation cancelled"
        print("Previous plugin: " + str(backup))
    with tempfile.NamedTemporaryFile(prefix=".Studio2D-", suffix=".tmp", dir=target.parent, delete=False) as pending:
        temporary = Path(pending.name)
        pending.write((build.DIST / "Studio2D.rbxm").read_bytes())
        pending.flush()
        os.fsync(pending.fileno())
    try:
        os.replace(temporary, target)
    finally:
        temporary.unlink(missing_ok=True)
    assert build.digest(target) == expected, "Installed artifact differs"
    ledger_path = build.PACKAGE / "runtime-fingerprints.json"
    ledger = json.loads(ledger_path.read_text())
    ledger[receipt["versions"]["runtime"]] = receipt["runtimeSha256"]
    ledger_path.write_text(json.dumps(ledger, indent=2, sort_keys=True) + "\n")
    print("Installed: " + str(target))
    print("Loaded editor and installed game runtime still require separate native observation.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("doctor", "install"))
    parser.add_argument("--plugin-path", type=Path)
    parser.add_argument("--studio-report", type=Path)
    args = parser.parse_args()
    try:
        receipt = candidate()
        target = target_path(args.plugin_path)
        if args.command == "install":
            install(target)
        else:
            report = {"build": receipt["versions"], "source": receipt["sourceSha256"],
                      "installedFileMatches": target.is_file() and build.digest(target) == receipt["artifacts"]["Studio2D.rbxm"],
                      "loadedEditor": "not observed", "gameRuntime": "not observed"}
            if args.studio_report:
                observed = json.loads(args.studio_report.read_text())
                report["loadedEditor"] = observed.get("editor", "not observed")
                report["gameRuntime"] = observed.get("runtime", "not observed")
            print(json.dumps(report, indent=2))
            if not report["installedFileMatches"]:
                return 1
    except (AssertionError, OSError, ValueError, KeyError) as error:
        print("DELIVERY CHECK FAILED: " + str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
