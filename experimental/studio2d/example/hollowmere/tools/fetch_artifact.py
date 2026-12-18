import hashlib, json, sys
from pathlib import Path
from studio_mcp import Bridge, run, DEFAULT_STUDIO

def fetch(name, pages, out, studio=DEFAULT_STUDIO, group=6):
    bridge = Bridge()
    parts = []
    try:
        for first in range(1, pages + 1, group):
            last = min(pages, first + group - 1)
            # Pages split the artifact by bytes and can cut a UTF-8 character, so they travel as hex.
            code = ('local a=game:GetService("ServerStorage").Studio2DAuthoring.Artifacts:FindFirstChild(%s) '
                    'local t={} for i=%d,%d do local s=a:FindFirstChild(string.format("Page%%04d",i)).Value '
                    't[#t+1]=(s:gsub(".",function(c) return string.format("%%02x",string.byte(c)) end)) end '
                    'return table.concat(t,",")') % (json.dumps(name), first, last)
            failed, text = run(bridge, code, "Edit", studio)
            if failed:
                raise RuntimeError(text[:500])
            parts.extend(bytes.fromhex(page) for page in text.strip().strip('"').split(","))
    finally:
        bridge.close()
    data = b"".join(parts).decode("utf-8")
    Path(out).write_text(data)
    return data

if __name__ == "__main__":
    name, pages, out, size, digest = sys.argv[1], int(sys.argv[2]), sys.argv[3], int(sys.argv[4]), sys.argv[5]
    data = fetch(name, pages, out)
    raw = data.encode()
    print("bytes", len(raw), "expected", size, "sha ok", hashlib.sha256(raw).hexdigest() == digest)
