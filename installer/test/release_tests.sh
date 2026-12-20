#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Release tests, bundle-independent part: one full set before every stable release (never re-run what passed).
# A stable release tests only what is published: the release card. No experimental tree here (user 2026-12-20).
# Usage: installer/test/release_tests.sh OUTDIR        (OUTDIR must not exist; host only, no card, no unit)
# Needs build/ and mib/ in the repository (install.sh output or links to it) and:
#   PMCP_BACKUP           M.I.B. backup folder of the unit (run_tests and install.sh --backup)
#   PMCP_V190_SD, PMCP_V200_SD, PMCP_REQUIRE_OLD_CARDS=1   unzipped old release cards for the update tests (optional
#                         for run_tests; a release run sets all three), ASM_DIR as for run_tests
#   PMCP_RESCUE_SD        default build/rescue-flag
# The release tree is built with PMCP_WL_BUNDLE_OFF=1 (the real wlcp.sh refuses on the fake unit, so CP is tested
# without the WL bundle and the joining with a fake bundle). Steps:
#   1. run_tests.sh full on the release tree, ksh and mksh
#   2. fault_inject.sh on the release tree, ksh and mksh
#   3. [70] joining with a fake WL bundle (wl_card.sh + PMCP_TEST_SCOPE=wl), release card, ksh and mksh
#   4. ./install.sh --no-cards --backup $PMCP_BACKUP --skip-host-tests: its own tests would repeat steps 1 and 2 on
#      the same commit; this proves its build path: rc=0 and its sd tree equal to the step 1 tree except the build id.
#      install.sh moves build/ to build.previous-*: its new build/ goes to OUTDIR/install-build, the earlier one back.
# Writes OUTDIR/summary.txt (one line per step: command, ok/FAIL counts, duration); exit 1 on any failure.
# Not here (done separately per release): the release card with the real WL bundle (build_sd.py, build_card_install.py,
# build_rescue.py, release/make_release.py), the manifest diff real vs no-bundle tree, and WL's own test_wlcp.sh.
set -u
T=$(cd "$(dirname "$0")" && pwd); PROJ=$(cd "$T/../.." && pwd)
OUT=${1:?usage: release_tests.sh OUTDIR}
[ ! -e "$OUT" ] || { echo "exists: $OUT"; exit 2; }
: "${PMCP_BACKUP:?set PMCP_BACKUP to the M.I.B. backup folder of the unit}"
export PMCP_BACKUP PMCP_RESCUE_SD=${PMCP_RESCUE_SD:-build/rescue-flag}
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
cd "$PROJ" || exit 2
[ -e build ] && [ -e mib ] || { echo "build/ and mib/ needed in $PROJ"; exit 2; }
S="$OUT/summary.txt"; FAILS=0
echo "release tests $(git rev-parse --short HEAD) $(git status --short | wc -l | tr -d ' ') uncommitted, $(date)" > "$S"

counts() {   # log -> "ok=N FAIL=N" (run_tests) or the fault_inject totals
    if grep -q '^FAULT CASES' "$1"; then grep '^FAULT CASES' "$1" | tail -1; return; fi
    echo "ok=$(grep -c '^  ok ' "$1") FAIL=$(grep -c '^  FAIL' "$1") $(grep 'FAILED CHECKS' "$1" | tail -1)"
}
step() {     # step NAME LOG CMD...: run, record rc, counts, duration
    local name=$1 log=$2 rc t0=$SECONDS st; shift 2
    "$@" > "$log" 2>&1; rc=$?
    st=PASS; if [ $rc -ne 0 ] || grep -qE '^FAILED CHECKS: [1-9]|FAILED: [1-9]' "$log"; then st=FAIL; FAILS=$((FAILS + 1)); fi
    printf '%s | %s | rc=%s | %s | %ss\n' "$st" "$name" "$rc" "$(counts "$log")" "$((SECONDS - t0))" | tee -a "$S"
}
mkdir -p "$OUT/rel"
PMCP_WL_BUNDLE_OFF=1 python3 -I installer/build_sd.py "$OUT/rel/sd" > "$OUT/rel/build.log" 2>&1; rc=$?
echo "build rel rc=$rc $(head -1 "$OUT/rel/sd/BUILD-MANIFEST.txt" 2>/dev/null)" | tee -a "$S"
[ $rc -eq 0 ] || { echo "FAIL | build rel" | tee -a "$S"; exit 1; }

step "1 run_tests release ksh+mksh" "$OUT/rel/tests.log" bash installer/test/run_tests.sh "$OUT/rel/sd" ksh mksh
step "2 fault_inject release ksh" "$OUT/rel/fault-ksh.log" bash installer/test/fault_inject.sh "$OUT/rel/sd" ksh
step "2 fault_inject release mksh" "$OUT/rel/fault-mksh.log" bash installer/test/fault_inject.sh "$OUT/rel/sd" mksh
if bash installer/test/wl_card.sh "$OUT/wl-rel" > "$OUT/wl-rel.build.log" 2>&1; then
    step "3 [70] fake WL bundle release ksh+mksh" "$OUT/wl-rel/tests.log" env PMCP_TEST_SCOPE=wl bash installer/test/run_tests.sh "$OUT/wl-rel/card" ksh mksh
else
    echo "FAIL | 3 wl_card.sh release (see wl-rel.build.log)" | tee -a "$S"; FAILS=$((FAILS + 1))
fi

# 4. install.sh; no terminal, so it reads the answers from stdin: briefing (y, y, I ACCEPT) and workspace (y)
before=$(ls -d build.previous-* 2>/dev/null)
t0=$SECONDS
printf 'y\ny\nI ACCEPT\ny\n' | ./install.sh --no-cards --backup "$PMCP_BACKUP" --skip-host-tests > "$OUT/install.out" 2>&1; rc=$?
moved=$(ls -d build.previous-* 2>/dev/null | grep -vxF -e "${before:-//none//}" | tail -1)
if [ -n "$moved" ]; then
    mv build "$OUT/install-build" && mv "$moved" build && echo "install.sh: new build/ -> install-build, $moved -> build" >> "$S"
fi
log=$(sed -n 's/^  Log file: //p' "$OUT/install.out" | head -1); [ -f "$log" ] && mv "$log" "$OUT/"
# sd tree equal to step 1's except the build id (BUILD-MANIFEST, the GEM esd label and pmcp.sh carry it)
a=$(head -1 "$OUT/rel/sd/BUILD-MANIFEST.txt"); b=$(head -1 "$OUT/install-build/sd/BUILD-MANIFEST.txt" 2>/dev/null)
same=no
if [ -n "$b" ] && diff -r -x BUILD-MANIFEST.txt -x Launcher-sda0.esd -x pmcp.sh "$OUT/rel/sd" "$OUT/install-build/sd" > "$OUT/install-tree.diff" 2>&1 &&
   diff <(sed "s/$a/BUILD/g" "$OUT/rel/sd/pmcp/pmcp.sh") <(sed "s/$b/BUILD/g" "$OUT/install-build/sd/pmcp/pmcp.sh") >> "$OUT/install-tree.diff" &&
   diff <(tail -n +2 "$OUT/rel/sd/BUILD-MANIFEST.txt" | grep -vE ' (esd/Launcher-sda0\.esd|pmcp/pmcp\.sh)$') \
        <(tail -n +2 "$OUT/install-build/sd/BUILD-MANIFEST.txt" | grep -vE ' (esd/Launcher-sda0\.esd|pmcp/pmcp\.sh)$') >> "$OUT/install-tree.diff"; then
    same=yes
fi
st=PASS; [ $rc -eq 0 ] && [ $same = yes ] || { st=FAIL; FAILS=$((FAILS + 1)); }
printf '%s | %s | rc=%s | sd tree = step 1 except build id: %s (%s) | %ss\n' "$st" \
    "4 install.sh --no-cards --backup --skip-host-tests" "$rc" "$same" "$b" "$((SECONDS - t0))" | tee -a "$S"
echo "total ${SECONDS}s, failed steps: $FAILS" | tee -a "$S"
[ $FAILS -eq 0 ]
