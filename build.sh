#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

echo "[1/4] Generating 4-bit patterns, RGB333 palettes, and LUTs..."
python3 tools/gen_assets.py

echo "[2/4] Assembling Terra-Dive (Z80N) with SjASMPlus..."
sjasmplus --nologo --zxnext --msg=war --lst=build/terra-dive.lst src/main.asm
cp build/terra-dive.nex ./terra-dive.nex

echo "[3/4] Packaging build/terra-dive.zip for JNext..."
rm -f build/terra-dive.zip
zip -j -q build/terra-dive.zip build/terra-dive.nex

echo "[4/4] Verifying .NEX V1.2 binary header, banks, and zip archive..."
python3 - <<'PY'
import struct, zipfile

with open("terra-dive.nex", "rb") as f:
    data = f.read()

magic = data[0:4].decode("ascii", errors="replace")
ver   = data[4:8].decode("ascii", errors="replace")
ram_req = data[8]
num_banks = data[9]
sp, pc = struct.unpack_from("<HH", data, 12)
core_maj, core_min, core_sub = data[135], data[136], data[137]
banks = [b for b in range(112) if data[18 + b] == 1]

print(f"  File       : terra-dive.nex ({len(data):,} bytes)")
print(f"  Header     : {magic} {ver}")
print(f"  RAM Req    : {'2 MB' if ram_req else '768 KB'} (byte={ram_req})")
print(f"  Core Min   : {core_maj}.{core_min}.{core_sub}")
print(f"  Entry PC/SP: ${pc:04X} / ${sp:04X}")
print(f"  16KB Banks : {num_banks} banks -> {banks}")
assert magic == "Next", "Invalid NEX magic!"
assert ver == "V1.2", f"Expected NEX V1.2, got {ver}"
assert ram_req == 1, "Expected 2 MB RAM requirement flag = 1"
assert (core_maj, core_min, core_sub) == (3, 0, 0), "Expected Core 3.0.0"
assert len(data) == 512 + num_banks * 16384, "Unexpected NEX file size!"

with zipfile.ZipFile("build/terra-dive.zip", "r") as zf:
    names = zf.namelist()
    print(f"  JNext Zip  : build/terra-dive.zip -> {names}")
    assert names == ["terra-dive.nex"], f"Unexpected zip contents: {names}"

print("  Verification PASSED.")
PY
