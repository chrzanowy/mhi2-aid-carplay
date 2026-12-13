#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds pmcp-teardown.so (preload for the factory dio_manager, loaded before core.so) for QNX 6.5 armv7 (MU1161,
# AID 791) in the qnx65-armv7-toolchain:8.5 image, the same recipe as bridge/build.sh. Builds twice and requires the
# same sha256 (reproducible), strips, prints size, sha256, NEEDED, the exported and the imported symbols.
# Usage: dio-teardown/build.sh OUTDIR
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
[ $# -eq 1 ] || { echo "usage: $0 OUTDIR"; exit 2; }
OUT=$(mkdir -p "$1" && cd "$1" && pwd)
docker run --rm --network=none --platform=linux/amd64 -v "$HERE/src":/src:ro -v "$OUT":/out -w /src \
    qnx65-armv7-toolchain:8.5 bash -c '
set -e
export PATH=/opt/qnx650/host/linux/x86/usr/bin:$PATH QNX_HOST=/opt/qnx650/host/linux/x86 QNX_TARGET=/opt/qnx650/target/qnx6
P=arm-unknown-nto-qnx6.5.0eabi
CFLAGS="-O2 -Wall -Wextra -Werror -std=gnu99 -march=armv7-a -mfloat-abi=softfp -mfpu=vfpv3-d16 -fPIC -fvisibility=hidden -ffile-prefix-map=/src=."
build() { # output
    $P-gcc $CFLAGS -shared -Wl,-soname,pmcp-teardown.so pmcp_teardown.c td_core.c -lc -o "$1"
    $P-strip "$1"
}
build /out/pmcp-teardown.so
build /tmp/second
cmp /out/pmcp-teardown.so /tmp/second || { echo "NOT REPRODUCIBLE"; exit 1; }
echo "reproducible: two builds identical"
$P-gcc --version | head -1
f=/out/pmcp-teardown.so
$P-readelf -d "$f" | grep "NEEDED\|SONAME"
$P-readelf -W -D -s "$f" | awk "\$8 == \"UND\" && \$9 != \"\" {print \$9}" | sed "s/@.*//" | sort -u > "$f.imports.txt"
$P-readelf -W -D -s "$f" | awk "\$8 != \"UND\" && \$5 == \"FUNC\" && \$6 == \"GLOBAL\" {print \$9}" | sed "s/@.*//" | sort -u > "$f.exports.txt"
echo "exports: $(tr "\n" " " < "$f.exports.txt")"
echo "imports: $(tr "\n" " " < "$f.imports.txt")"
'
f="$OUT/pmcp-teardown.so"
echo "$(basename "$f"): $(wc -c < "$f" | tr -d ' ') bytes, sha256 $(shasum -a 256 "$f" | cut -d' ' -f1)"
