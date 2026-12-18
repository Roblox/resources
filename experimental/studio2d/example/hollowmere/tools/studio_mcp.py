#!/usr/bin/env python3
"""Drive Studio's own StudioMCP bridge from disk files, so large generated
scripts (transfer batches, built requests) reach Studio byte for byte. An AI agent that
runs this tool does not have to read or repeat them.

  studio_mcp.py list
  studio_mcp.py exec FILE [--dm Edit|Server|Client] [--studio ID] [--out PATH]
  studio_mcp.py code 'return 1' [--dm ...]
  studio_mcp.py batches DIR [--from N]      run batch-NNNN.luau + status in order
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import threading
import time
from pathlib import Path

BINARY = "/Applications/RobloxStudio.app/Contents/MacOS/StudioMCP"
# The Studio to drive: `studio_mcp.py list` names each open one.
DEFAULT_STUDIO = os.environ.get("STUDIO2D_STUDIO", "")


class Bridge:
    def __init__(self):
        self.proc = subprocess.Popen(
            [BINARY], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )
        self.next_id = 0
        self.errors: list[str] = []
        threading.Thread(target=self._drain, daemon=True).start()
        self.request("initialize", {
            "protocolVersion": "2024-11-05",
            "capabilities": {},
            "clientInfo": {"name": "hollowmere-driver", "version": "1"},
        })
        self.notify("notifications/initialized", {})

    def _drain(self):
        for line in self.proc.stderr:
            self.errors.append(line.decode(errors="replace"))

    def _send(self, message):
        self.proc.stdin.write((json.dumps(message) + "\n").encode())
        self.proc.stdin.flush()

    def notify(self, method, params):
        self._send({"jsonrpc": "2.0", "method": method, "params": params})

    def request(self, method, params, timeout=600):
        self.next_id += 1
        ident = self.next_id
        self._send({"jsonrpc": "2.0", "id": ident, "method": method, "params": params})
        deadline = time.time() + timeout
        while time.time() < deadline:
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError("StudioMCP closed: " + "".join(self.errors[-5:]))
            message = json.loads(line)
            if message.get("id") == ident:
                if "error" in message:
                    raise RuntimeError(json.dumps(message["error"]))
                return message["result"]
        raise TimeoutError(method)

    def call(self, tool, arguments, timeout=600):
        result = self.request("tools/call", {"name": tool, "arguments": arguments}, timeout)
        text = "".join(part.get("text", "") for part in result.get("content", []))
        return bool(result.get("isError")), text

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=5)
        except Exception:
            self.proc.kill()


def run(bridge, code, dm, studio):
    return bridge.call("execute_luau", {"code": code, "datamodel_type": dm, "studio_id": studio})


def lua_string(text):
    marker = "="
    while "]" + marker + "]" in text:
        marker += "="
    return "[" + marker + "[" + text + "]" + marker + "]"


WRITE = ('local e=assert(game:GetService("ServerStorage"):FindFirstChild("Studio2DAuthoring"),"no endpoint") '
         'e.Request.Value={body} return "sent"')
READ = 'return game:GetService("ServerStorage").Studio2DAuthoring.Response.Value'


def endpoint_call(bridge, payload, studio, dm="Edit", timeout=120):
    """describe, then the command; responses are read in later calls than their writes."""
    stamp = str(int(time.time() * 1000))

    def send(body):
        encoded = json.dumps(body, separators=(",", ":"))
        if len(encoded.encode()) > 32768:
            raise ValueError(f"request is {len(encoded)} bytes, over the 32 KiB endpoint limit")
        failed, text = run(bridge, WRITE.format(body=lua_string(encoded)), dm, studio)
        if failed:
            raise RuntimeError(text)

    def wait_for(request_id):
        deadline = time.time() + timeout
        while time.time() < deadline:
            time.sleep(0.3)
            failed, text = run(bridge, READ, dm, studio)
            if failed:
                raise RuntimeError(text)
            try:
                body = json.loads(text)
            except ValueError:
                continue
            if body.get("requestId") == request_id:
                return body
        raise TimeoutError(request_id)

    send({"command": "describe", "requestId": "drv-describe-" + stamp})
    described = wait_for("drv-describe-" + stamp)
    body = dict(payload)
    body.setdefault("requestId", "drv-" + body["command"] + "-" + stamp + "-r")
    body["editorSession"] = described["editorSession"]
    body["sequence"] = described["nextSequence"]
    send(body)
    return wait_for(body["requestId"])


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list")
    for name in ("exec", "code"):
        p = sub.add_parser(name)
        p.add_argument("source")
        p.add_argument("--dm", default="Edit")
        p.add_argument("--studio", default=DEFAULT_STUDIO)
        p.add_argument("--out")
    p = sub.add_parser("batches")
    p.add_argument("dir")
    p.add_argument("--from", dest="start", type=int, default=1)
    p.add_argument("--studio", default=DEFAULT_STUDIO)
    p = sub.add_parser("request")
    p.add_argument("payload", help="JSON text or @file")
    p.add_argument("--dm", default="Edit")
    p.add_argument("--studio", default=DEFAULT_STUDIO)
    p.add_argument("--out")
    p.add_argument("--timeout", type=float, default=120)
    args = parser.parse_args()

    bridge = Bridge()
    try:
        if args.cmd == "list":
            print(bridge.call("list_roblox_studios", {})[1])
            return 0
        if args.cmd in ("exec", "code"):
            code = Path(args.source).read_text() if args.cmd == "exec" else args.source
            failed, text = run(bridge, code, args.dm, args.studio)
            if args.out:
                Path(args.out).write_text(text)
                print(("FAILED " if failed else "OK ") + f"{len(text)} bytes -> {args.out}")
            else:
                print(text)
            return 1 if failed else 0
        if args.cmd == "request":
            raw = Path(args.payload[1:]).read_text() if args.payload.startswith("@") else args.payload
            response = endpoint_call(bridge, json.loads(raw), args.studio, args.dm, args.timeout)
            text = json.dumps(response, indent=1)
            if args.out:
                Path(args.out).write_text(text)
                print(("ok " if response.get("ok") else "FAILED ") + f"{len(text)} bytes -> {args.out}")
                if not response.get("ok"):
                    print(json.dumps(response.get("error"))[:2000])
            else:
                print(text)
            return 0 if response.get("ok") else 1
        if args.cmd == "batches":
            folder = Path(args.dir)
            manifest = json.loads((folder / "manifest.json").read_text())
            log = folder / "run-log.jsonl"
            for n in range(args.start, manifest["batches"] + 1):
                failed, text = run(bridge, (folder / f"batch-{n:04}.luau").read_text(), "Edit", args.studio)
                status_code = (folder / f"status-{n:04}.luau").read_text()
                for _ in range(240):
                    time.sleep(0.5)
                    sfailed, status = run(bridge, status_code, "Edit", args.studio)
                    if not (sfailed or "Expected batch result is not available" in status):
                        break
                with log.open("a") as handle:
                    handle.write(json.dumps({"batch": n, "failed": failed, "result": text[:2000],
                                             "statusFailed": sfailed, "status": status[:4000]}) + "\n")
                try:
                    body = json.loads(status)
                except ValueError:
                    body = {}
                ok = not failed and not sfailed and body.get("ok") is True
                print(f"batch {n}/{manifest['batches']}: {'ok' if ok else 'STOP'}")
                if not ok:
                    print(text[:1500])
                    print(status[:3000])
                    return 1
            print("final status:", status[:6000])
            return 0
    finally:
        bridge.close()


if __name__ == "__main__":
    sys.exit(main())
