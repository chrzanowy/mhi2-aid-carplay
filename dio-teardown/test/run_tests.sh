#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Host tests for pmcp-teardown.so (component tests only, no card, no car).
#  1. unit tests of src/td_core.c with the host cc (macOS or Linux), real loopback sockets and threads;
#  2. unless PMCP_TD_NO_DOCKER=1: the same unit tests plus the LD_PRELOAD interposition test (fake core.so, fake
#     libairplay) on Linux, in the qnx65-armv7-toolchain:8.5 image (it carries a native gcc; debian:bookworm-slim has
#     no compiler), --network=none, sources mounted read-only.
# Exit status non-zero on any failure.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../src" && pwd)
B="$HERE/build"
CC=${CC:-cc}
rc=0
mkdir -p "$B/host"
echo "== host unit tests ($(uname -s), $CC)"
if "$CC" -std=gnu99 -O2 -Wall -Wextra -Werror -pthread -I"$SRC" "$SRC/td_core.c" "$HERE/td_unit.c" -o "$B/host/td_unit"; then
    "$B/host/td_unit" "$B/host/logs" || rc=1
else
    echo "FAILED build td_unit"; rc=1
fi
if [ "${PMCP_TD_NO_DOCKER:-0}" != 1 ]; then
    echo "== Linux unit + interposition tests (docker qnx65-armv7-toolchain:8.5, its native x86_64 gcc, QNX entrypoint and tools off)"
    mkdir -p "$B/linux"
    docker run --rm --network=none --platform=linux/amd64 --entrypoint /bin/sh -e LD_LIBRARY_PATH= -e PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin -v "$SRC":/src:ro -v "$HERE":/test:ro -v "$B/linux":/out \
        qnx65-armv7-toolchain:8.5 /test/linux_tests.sh /src /test /out || rc=1
fi
[ $rc = 0 ] && echo "ALL TESTS PASSED" || echo "TESTS FAILED"
exit $rc
