#!/bin/sh
# Makes small qcow2 test disks for tests/test-windows-vm.ps1, using the real qemu-img.
# Usage: sh tests/make-qcow2-fixtures.sh <folder>      (needs qemu-img and python3)
# Writes disk.raw (the original), compressed.qcow2 (zlib, like Ubuntu's cloud images) and
# plain.qcow2 (uncompressed). The converter must turn both back into disk.raw exactly.
set -e
out="${1:?usage: make-qcow2-fixtures.sh <folder>}"
mkdir -p "$out"
python3 - "$out/disk.raw" <<'EOF'
import random
import sys
random.seed(42)
k = 1024
size = 2 * k * k + 96 * k  # ends in a partial 64 KiB cluster
data = bytes(random.getrandbits(8) for _ in range(512 * k))          # does not compress
data += (b"vhs-to-digital test pattern 0123456789\n" * 20000)[:512 * k]  # compresses well
data += bytes(512 * k)                                               # zeros: not stored
data += (b"\x55\xaa" * size)[:size - len(data)]
open(sys.argv[1], "wb").write(data)
EOF
qemu-img convert -f raw -O qcow2 -c "$out/disk.raw" "$out/compressed.qcow2"
qemu-img convert -f raw -O qcow2 "$out/disk.raw" "$out/plain.qcow2"
ls -l "$out"
