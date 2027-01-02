"""Fetch one file out of the Godot 4.7.2 export templates (.tpz, 1.3 GB) without
downloading all of it: reads the zip directory with HTTP range requests.

    python3 -I tools/fetch_template.py linux_release.x86_64 out/Shardbound

Used for the release-build test (`--play`, see PROGRESS.md "How to verify").
"""
import os, sys, struct, zlib, urllib.request
URL = "https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz"
if len(sys.argv) != 3:
    sys.exit(__doc__)
url, want, out = URL, "templates/" + sys.argv[1], sys.argv[2]
def rng(a, b):
    r = urllib.request.Request(url, headers={"Range": "bytes=%d-%d" % (a, b)})
    return urllib.request.urlopen(r).read()
size = int(urllib.request.urlopen(urllib.request.Request(url, method="HEAD")).headers["Content-Length"])
tail = rng(size - 65536, size - 1)
i = tail.rfind(b"PK\x05\x06")
cd_size, cd_off = struct.unpack("<II", tail[i+12:i+20])
if cd_off == 0xFFFFFFFF:   # zip64
    j = tail.rfind(b"PK\x06\x06")
    cd_size, cd_off = struct.unpack("<QQ", tail[j+40:j+56])
cd = rng(cd_off, cd_off + cd_size - 1)
p = 0
while p < len(cd):
    (sig, _, _, _, meth, _, _, crc, csz, usz, nl, el, cl, _, _, _, lho) = struct.unpack("<IHHHHHHIIIHHHHHII", cd[p:p+46])
    name = cd[p+46:p+46+nl].decode()
    extra = cd[p+46+nl:p+46+nl+el]
    if csz == 0xFFFFFFFF or usz == 0xFFFFFFFF or lho == 0xFFFFFFFF:
        q = 0
        while q < len(extra):
            hid, hl = struct.unpack("<HH", extra[q:q+4])
            if hid == 1:
                vals = list(struct.unpack("<%dQ" % (hl // 8), extra[q+4:q+4+hl]))
                if usz == 0xFFFFFFFF: usz = vals.pop(0)
                if csz == 0xFFFFFFFF: csz = vals.pop(0)
                if lho == 0xFFFFFFFF: lho = vals.pop(0)
            q += 4 + hl
    if name.endswith(want):
        h = rng(lho, lho + 29)
        fnl, fel = struct.unpack("<HH", h[26:30])
        data = rng(lho + 30 + fnl + fel, lho + 30 + fnl + fel + csz - 1)
        raw = zlib.decompress(data, -15) if meth == 8 else data
        open(out, "wb").write(raw)
        os.chmod(out, 0o755)
        print("got", name, len(raw))
        sys.exit(0)
    p += 46 + nl + el + cl
print("not found"); sys.exit(1)
