#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host test of installer/write_card.py (install.sh's card writer) on built install cards (build_card_install.py output):
# each card folder is written to a fresh FAT32 disk image (hdiutil, macOS; never a real card), then check / write /
# verify run as install.sh runs them, a second check must refuse the written card, and every manifest line of the card
# must be one of ours (on the joint card: wlcp/ and WLCP_* too, never taken for M.I.B. files).
#   write_card_test.sh CARD_DIR [CARD_DIR...]     (e.g. build/card1-install of a release, an experimental, a joint build)
set -u
T=$(cd "$(dirname "$0")" && pwd); WC="$T/../write_card.py"
FAILS=0
ok()  { echo "  ok   $*"; }
bad() { echo "  FAIL $*"; FAILS=$((FAILS+1)); }
W=$(mktemp -d "${TMPDIR:-/tmp}/pmcp-wct.XXXX")
for SRC in "$@"; do
    SRC=$(cd "$SRC" && pwd); n=$(basename "$(dirname "$SRC")")/$(basename "$SRC")
    echo "[write_card] $n ($(head -1 "$SRC/PMCP_CARD_MANIFEST.txt"))"
    awk 'NR>1 && NF!=3' "$SRC/PMCP_CARD_MANIFEST.txt" | grep -q . && bad "$n: a manifest line without 3 fields" || ok "manifest: every line SHA SIZE PATH"
    grep -q ' PMCP_PACKAGES.txt$' "$SRC/PMCP_CARD_MANIFEST.txt" && grep -q '^PKG map ' "$SRC/PMCP_PACKAGES.txt" \
        && ok "PMCP_PACKAGES.txt listed in the manifest, PKG lines in it" || bad "$n: PMCP_PACKAGES.txt"
    mib=$(python3 -I -c '
import importlib.util, sys
s = importlib.util.spec_from_file_location("wc", sys.argv[1]); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
print(" ".join(l.split()[2] for l in open(sys.argv[2]).read().splitlines()[1:] if not m.ours(l.split()[2])))' "$WC" "$SRC/PMCP_CARD_MANIFEST.txt")
    [ -z "$mib" ] && ok "write_card.py: every card file is ours (none taken for M.I.B.)" || bad "$n: taken for M.I.B.: $mib"
    kb=$(du -sk "$SRC" | cut -f1); mb=$(( kb / 1024 + 48 ))
    rm -f "$W/card.dmg"; mkdir -p "$W/mnt"
    hdiutil create -quiet -size ${mb}m -fs MS-DOS -volname PMCPT "$W/card.dmg" || { bad "$n: hdiutil create"; continue; }
    hdiutil attach -quiet -nobrowse -mountpoint "$W/mnt" "$W/card.dmg" || { bad "$n: hdiutil attach"; continue; }
    python3 -I "$WC" check install "$SRC" "$W/mnt" > "$W/out" 2>&1 && ok "check: empty card accepted" || { bad "$n: check"; tail -3 "$W/out"; }
    python3 -I "$WC" write install "$SRC" "$W/mnt" > "$W/out" 2>&1 && ok "write" || { bad "$n: write"; tail -3 "$W/out"; }
    python3 -I "$WC" verify install "$SRC" "$W/mnt" > "$W/out" 2>&1 && ok "verify: every file on the card" || { bad "$n: verify"; tail -3 "$W/out"; }
    python3 -I "$WC" check install "$SRC" "$W/mnt" > "$W/out" 2>&1 && bad "$n: a written card accepted again" || ok "check: a card that holds pmcp/ is refused"
    hdiutil detach -quiet "$W/mnt" || hdiutil detach -quiet -force "$W/mnt"
done
rm -rf "$W"
echo "FAILED CHECKS: $FAILS"
exit $FAILS
