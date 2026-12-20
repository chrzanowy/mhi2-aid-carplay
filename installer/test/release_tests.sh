#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Release tests, bundle-independent part: one full set before every release (never re-run what passed).
# Usage: installer/test/release_tests.sh OUTDIR        (OUTDIR must not exist; host only, no card, no unit)
# Needs build/ and mib/ in the repository (install.sh output or links to it) and:
#   PMCP_BACKUP           M.I.B. backup folder of the unit (run_tests and install.sh --backup)
#   PMCP_V190_SD, PMCP_V200_SD, PMCP_REQUIRE_OLD_CARDS=1   unzipped old release cards for the update tests (optional
#                         for run_tests; a release run sets all three), ASM_DIR as for run_tests
#   PMCP_RESCUE_SD        default build/rescue-flag
# Steps (trees are built with PMCP_WL_BUNDLE_OFF=1: the real wlcp.sh refuses on the fake unit, so CP is tested without
# the WL bundle and the joining with a fake bundle):
#   1. release tree: run_tests.sh full, ksh and mksh
#   2. experimental tree: run_tests.sh full, ksh and mksh
#   3. fault_inject.sh on the release tree, ksh and mksh
#   4. fault_inject.sh PMCP_FAULT_SCOPE=bridge on the experimental tree, ksh and mksh
#   5. [70] joining with a fake WL bundle (wl_card.sh + PMCP_TEST_SCOPE=wl), release and experimental card
#   6. ./install.sh --no-cards --backup $PMCP_BACKUP (expects rc=0); it moves build/ to build.previous-*: its new
#      build/ goes to OUTDIR/install-build and the earlier build/ is put back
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
    local f
    if grep -q '^FAULT CASES' "$1"; then grep '^FAULT CASES' "$1" | tail -1; return; fi
    f=$(grep -c '^  FAIL' "$1")
    echo "ok=$(grep -c '^  ok ' "$1") FAIL=$f $(grep 'FAILED CHECKS' "$1" | tail -1)"
}
step() {     # step NAME LOG CMD...: run, record rc, counts, duration
    local name=$1 log=$2 rc t0=$SECONDS st; shift 2
    "$@" > "$log" 2>&1; rc=$?
    st=PASS; if [ $rc -ne 0 ] || grep -qE '^FAILED CHECKS: [1-9]|FAILED: [1-9]' "$log"; then st=FAIL; FAILS=$((FAILS + 1)); fi
    printf '%s | %s | rc=%s | %s | %ss\n' "$st" "$name" "$rc" "$(counts "$log")" "$((SECONDS - t0))" | tee -a "$S"
}
build() {    # build NAME [ENV...]: no-bundle tree OUT/NAME/sd
    local n=$1 rc; shift; mkdir -p "$OUT/$n"
    env PMCP_WL_BUNDLE_OFF=1 "$@" python3 -I installer/build_sd.py "$OUT/$n/sd" > "$OUT/$n/build.log" 2>&1; rc=$?
    echo "build $n rc=$rc $(head -1 "$OUT/$n/sd/BUILD-MANIFEST.txt" 2>/dev/null)" | tee -a "$S"
    [ $rc -eq 0 ] || { echo "FAIL | build $n" | tee -a "$S"; exit 1; }
}
build rel; build exp PMCP_BUILD_EXPERIMENTAL=1
step "1 run_tests release ksh+mksh" "$OUT/rel/tests.log" bash installer/test/run_tests.sh "$OUT/rel/sd" ksh mksh
step "2 run_tests experimental ksh+mksh" "$OUT/exp/tests.log" bash installer/test/run_tests.sh "$OUT/exp/sd" ksh mksh
step "3 fault_inject release ksh" "$OUT/rel/fault-ksh.log" bash installer/test/fault_inject.sh "$OUT/rel/sd" ksh
step "3 fault_inject release mksh" "$OUT/rel/fault-mksh.log" bash installer/test/fault_inject.sh "$OUT/rel/sd" mksh
step "4 fault_inject bridge experimental ksh" "$OUT/exp/fault-bridge-ksh.log" env PMCP_FAULT_SCOPE=bridge bash installer/test/fault_inject.sh "$OUT/exp/sd" ksh
step "4 fault_inject bridge experimental mksh" "$OUT/exp/fault-bridge-mksh.log" env PMCP_FAULT_SCOPE=bridge bash installer/test/fault_inject.sh "$OUT/exp/sd" mksh
for k in rel exp; do
    if [ $k = exp ]; then e=PMCP_BUILD_EXPERIMENTAL=1; else e=PMCP_NONE=; fi
    if env "$e" bash installer/test/wl_card.sh "$OUT/wl-$k" > "$OUT/wl-$k.build.log" 2>&1; then
        step "5 [70] fake WL bundle $k ksh+mksh" "$OUT/wl-$k/tests.log" env PMCP_TEST_SCOPE=wl bash installer/test/run_tests.sh "$OUT/wl-$k/card" ksh mksh
    else
        echo "FAIL | 5 wl_card.sh $k (see wl-$k.build.log)" | tee -a "$S"; FAILS=$((FAILS + 1))
    fi
done
# 6. install.sh: answers for the briefing (2x y, I ACCEPT) and the workspace (y); no terminal -> read from stdin
before=$(ls -d build.previous-* 2>/dev/null)
t0=$SECONDS; printf 'y\ny\nI ACCEPT\ny\n' | ./install.sh --no-cards --backup "$PMCP_BACKUP" > "$OUT/install.out" 2>&1; rc=$?
moved=$(ls -d build.previous-* 2>/dev/null | grep -vxF -e "${before:-//none//}" | tail -1)
if [ -n "$moved" ]; then
    mv build "$OUT/install-build" && mv "$moved" build && echo "install.sh: new build/ -> install-build, $moved -> build" >> "$S"
fi
log=$(sed -n 's/^  Log file: //p' "$OUT/install.out" | head -1); [ -f "$log" ] && mv "$log" "$OUT/"
st=PASS; [ $rc -eq 0 ] || { st=FAIL; FAILS=$((FAILS + 1)); }
printf '%s | %s | rc=%s | inner: %s; %s | %ss\n' "$st" "6 install.sh --no-cards --backup" "$rc" \
    "$(grep -o 'FAILED CHECKS: [0-9]*' "$OUT/install.out" | tail -1)" "$(grep -o 'FAULT CASES: [0-9]*, FAILED: [0-9]*' "$OUT/install.out" | tail -1)" \
    "$((SECONDS - t0))" | tee -a "$S"
echo "total ${SECONDS}s, failed steps: $FAILS" | tee -a "$S"
[ $FAILS -eq 0 ]
