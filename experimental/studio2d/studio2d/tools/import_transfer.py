#!/usr/bin/env python3
"""Compile bounded source-transfer batches for an existing Studio2D Edit endpoint.

No network, credentials, cropping or uploading. Humans use Import, not this tool.
An agent runs the generated batches in order. The batches hold the source bytes, so an AI
model never writes those bytes out itself.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import uuid

SCRIPT_BYTES = 20_000


def literal(value: str) -> str:
    marker = "="
    while "]" + marker + "]" in value:
        marker += "="
    return "[" + marker + "[" + value + "]" + marker + "]"


def status_program(request_id: str) -> str:
    return ('local endpoint=assert(game:GetService("ServerStorage"):FindFirstChild("Studio2DAuthoring"),"Activate Studio2D"); '
            'local value=game:GetService("HttpService"):JSONDecode(endpoint.Response.Value); '
            'assert(value.requestId == ' + literal(request_id)
            + ',"Expected batch result is not available; do not send the next batch"); return endpoint.Response.Value\n')


def compile_batches(paths: list[Path], transfer_id: str, settings=None, import_id=None):
    if not 1 <= len(paths) <= 16:
        raise ValueError("Choose 1–16 files; use a folder ZIP to preserve directory identities")
    if not transfer_id or len(transfer_id) > 96 or not all(c.isascii() and (c.isalnum() or c in "-_") for c in transfer_id):
        raise ValueError("Transfer ID must be 1–96 ASCII letters, digits, hyphens or underscores")
    client = Path(__file__).with_name("transfer_client.luau").read_text()
    records, files, names, total = [], [], set(), 0
    for index, path in enumerate(paths, 1):
        name = path.name
        if name in names:
            raise ValueError("Duplicate basenames: choose a ZIP preserving their folders")
        names.add(name)
        size = path.stat().st_size
        limit = 64 * 1024 * 1024 if path.suffix.lower() == ".zip" else 8 * 1024 * 1024
        if not 0 < size <= limit:
            raise ValueError("File exceeds the existing intake budget: " + name)
        total += size
        if total > 128 * 1024 * 1024:
            raise ValueError("Selected source exceeds 128 MiB")
        data = path.read_bytes()
        if len(data) != size:
            raise ValueError("Source changed while reading: " + name)
        info = {"name": name, "bytes": size, "hash": hashlib.sha256(data).hexdigest()}
        files.append(info)
        records.append({"command": "input_begin", "file": index, **info})
        for offset in range(0, size, 4096):
            records.append({"command": "input_chunk", "file": index, "index": offset // 4096 + 1, "hex": data[offset:offset + 4096].hex()})
    prepare = {"command": "import_prepare", "summary": True, "requireIntent": True}
    if settings is not None:
        prepare["settings"] = settings
    if import_id is not None:
        prepare["importId"] = import_id
    records.append(prepare)

    def render(number, rows):
        encoded = json.dumps(rows, separators=(",", ":"), ensure_ascii=True)
        return ("local client = (function()\n" + client + "\nend)()\nreturn client("
                + literal(transfer_id) + "," + str(number)
                + ",game:GetService(\"HttpService\"):JSONDecode(" + literal(encoded) + "))\n")

    batches, pending = [], []
    for record in records:
        if len(pending) >= 32 or len(render(len(batches) + 1, pending + [record]).encode()) > SCRIPT_BYTES:
            if not pending:
                raise ValueError("Initial settings exceed the transfer batch budget")
            batches.append(render(len(batches) + 1, pending))
            pending = []
        pending.append(record)
        if len(render(len(batches) + 1, pending).encode()) > SCRIPT_BYTES:
            raise ValueError("Transfer record exceeds the script budget")
    if pending:
        batches.append(render(len(batches) + 1, pending))
    status = status_program(f"{transfer_id}-batch-{len(batches)}")
    manifest = {"format": "studio2d.transfer.v1", "transferId": transfer_id, "sourceBytes": total,
                "files": files, "batches": len(batches), "scriptBytesLimit": SCRIPT_BYTES,
                "endpointRequests": len(batches) * 2, "sourceOperations": len(records),
                "publishesAssets": False, "activatesImport": False}
    return manifest, batches, status


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="+", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--id", default="transfer-" + uuid.uuid4().hex)
    parser.add_argument("--settings", type=Path)
    parser.add_argument("--import-id")
    args = parser.parse_args()
    if args.output.exists():
        parser.error("Use a new output directory; previous transfer evidence is preserved")
    settings = json.loads(args.settings.read_text()) if args.settings else None
    manifest, batches, status = compile_batches(args.files, args.id, settings, args.import_id)
    args.output.mkdir(parents=True)
    for index, code in enumerate(batches, 1):
        (args.output / f"batch-{index:04}.luau").write_text(code)
        (args.output / f"status-{index:04}.luau").write_text(status_program(f"{args.id}-batch-{index}"))
    (args.output / "status.luau").write_text(status)
    (args.output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(json.dumps({"output": str(args.output), **manifest}, indent=2))


if __name__ == "__main__":
    main()
