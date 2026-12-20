#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of the AID map scale (pmcp_scale.c): the file -> percent -> DPI cases, and patch_scale.py applied to the
# pinned MacsInSpace source (each replacement once, the patched gal_hook.c compiles for the host as far as its own
# translation unit goes: -fsyntax-only with the hook's headers). Needs cc and python3; the patch check also needs the
# MacsInSpace clone (as build.sh: <workspace>/upstream/macsinspace or PMCP_MACS), skipped when it is missing.
set -euo pipefail
H=$(cd "$(dirname "$0")/.." && pwd)
WS=$(cd "$H/../../.." && pwd)
MACS="${PMCP_MACS:-$WS/upstream/macsinspace}"
COMMIT=$(sed -n 's/^COMMIT=\([0-9a-f]*\).*/\1/p' "$H/build.sh")
W=$(mktemp -d /tmp/pmcp-scale-test.XXXXXX)
trap 'rm -rf "$W"' EXIT
cc -O1 -g -Wall -Wextra -Werror -std=gnu99 -I"$H" "$H/pmcp_scale.c" "$H/test/scale_test.c" -o "$W/scale_test"
GAL_PMCP_SCALE_FILE="$W/AID_SCALE_AA" "$W/scale_test"
if git -C "$MACS" cat-file -e "$COMMIT^{commit}" 2>/dev/null; then
    mkdir "$W/src"
    git -C "$MACS" archive "$COMMIT" src | tar -x -C "$W/src"
    for p in patch_no_sd patch_keyframe patch_config_kf patch_rg patch_reassert patch_scale; do
        python3 -I "$H/$p.py" "$W/src" > /dev/null
    done
    grep -q 'event=config.aid_scale' "$W/src/src/gal_hook.c" && [ -f "$W/src/src/pmcp_scale.c" ] \
        || { echo "FAIL: patch_scale did not apply"; exit 1; }
    cc -std=gnu99 -fsyntax-only -Wall -I"$W/src/src" "$W/src/src/gal_hook.c" "$W/src/src/pmcp_scale.c" \
        && echo "ok    patch_scale on $COMMIT: gal_hook.c + pmcp_scale.c compile (syntax)" \
        || { echo "FAIL: patched gal_hook.c does not compile"; exit 1; }
else
    echo "skip  patch check: no MacsInSpace clone with $COMMIT at $MACS (set PMCP_MACS)"
fi
