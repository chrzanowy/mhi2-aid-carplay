#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Release tests, bundle-independent part: one full set before every stable or RC release (never re-run what passed).
# A release tests only what is published: the release card. No experimental tree here (user 2026-12-20).
# Usage: installer/test/release_tests.sh OUTDIR        (OUTDIR must not exist; host only, no card, no unit)
# Needs build/ and mib/ in the repository (install.sh output or links to it) and:
#   PMCP_BACKUP           M.I.B. backup folder of the unit (run_tests and install.sh --backup)
#   PMCP_V190_SD, PMCP_V200_SD, PMCP_REQUIRE_OLD_CARDS=1   unzipped old release cards for the update tests (optional
#                         for run_tests; a release run sets all three), ASM_DIR as for run_tests
#   PMCP_RESCUE_SD        default build/rescue-flag
#   PMCP_FAULT_JOBS       workers of each fault_inject run (default here 3: two runs share the machine)
# Subset (to check this harness, not a release run): PMCP_TEST_ONLY (only these run_tests sections, split into the
# groups as the full set is), PMCP_FAULT_SCOPE (e.g. bridge, passed on to fault_inject).
#
# Sequential first (they read build/, which step 6 moves away while it runs): the release tree (build_sd.py,
# PMCP_WL_BUNDLE_OFF=1: the real wlcp.sh refuses on the fake unit, so CP is tested without the WL bundle and the joining
# with a fake bundle) and the fake-bundle tree (wl_card.sh). The inputs taken from build/ (rescue card, old release cards)
# are pinned to a path step 6 cannot move (their physical path, or a copy in OUTDIR/inputs). Then all steps in PARALLEL,
# each its own process with its own work dir (run_tests: mktemp /tmp/pmcp-test.*, fault_inject: /tmp/pmcp-fi.*, no
# fixed shared path; the trees are only read):
#   1.k run_tests.sh on the release tree, ksh, section group k   2.k the same, mksh (groups: see below)
#   3 fault_inject.sh on the release tree, ksh          4 the same, mksh
#   5 [70] joining with a fake WL bundle (PMCP_TEST_SCOPE=wl, always whole: PMCP_TEST_ONLY is not passed), ksh and mksh
#   6 ./install.sh --no-cards --backup $PMCP_BACKUP --skip-host-tests: its own tests would repeat 1-4 on the same
#     commit; this proves its build path: rc=0 and its sd tree equal to the release tree except the build id.
#     install.sh moves build/ to build.previous-*: its new build/ goes to OUTDIR/install-build, the earlier one back.
# Writes OUTDIR/summary.txt (one line per step: ok/FAIL counts, duration; then the wall time); exit 1 on any failure.
# Not here (done separately per release): the release card with the real WL bundle (build_sd.py, build_card_install.py,
# build_rescue.py, release/make_release.py), the manifest diff real vs no-bundle tree, and WL's own test_wlcp.sh.
set -u
T=$(cd "$(dirname "$0")" && pwd); PROJ=$(cd "$T/../.." && pwd)
OUT=${1:?usage: release_tests.sh OUTDIR}
[ ! -e "$OUT" ] || { echo "exists: $OUT"; exit 2; }
: "${PMCP_BACKUP:?set PMCP_BACKUP to the M.I.B. backup folder of the unit}"
export PMCP_BACKUP PMCP_RESCUE_SD=${PMCP_RESCUE_SD:-build/rescue-flag} PMCP_FAULT_JOBS=${PMCP_FAULT_JOBS:-3}
mkdir -p "$OUT/steps"; OUT=$(cd "$OUT" && pwd)
cd "$PROJ" || exit 2
[ -e build ] && [ -e mib ] || { echo "build/ and mib/ needed in $PROJ"; exit 2; }
S="$OUT/summary.txt"; T0=$SECONDS
echo "release tests $(git rev-parse --short HEAD) $(git status --short | wc -l | tr -d ' ') uncommitted, $(date)" > "$S"
[ -z "${PMCP_TEST_ONLY:-}${PMCP_FAULT_SCOPE:-}" ] || echo "SUBSET (not a release run): PMCP_TEST_ONLY='${PMCP_TEST_ONLY:-}' PMCP_FAULT_SCOPE='${PMCP_FAULT_SCOPE:-}'" >> "$S"

counts() {   # log -> "ok=N FAIL=N" (run_tests) or the fault_inject totals
    if grep -q '^FAULT CASES' "$1"; then grep '^FAULT CASES' "$1" | tail -1; return; fi
    echo "ok=$(grep -c '^  ok ' "$1") FAIL=$(grep -c '^  FAIL' "$1") $(grep 'FAILED CHECKS' "$1" | tail -1)"
}
step() {     # step N NAME LOG CMD...: run, then one result line in steps/N (rc, counts, duration)
    local n=$1 name=$2 log=$3 rc t0=$SECONDS st; shift 3
    "$@" > "$log" 2>&1; rc=$?
    st=PASS; if [ $rc -ne 0 ] || grep -qE '^FAILED CHECKS: [1-9]|FAILED: [1-9]' "$log"; then st=FAIL; fi
    grep -qE '^  ok |^FAULT CASES: [1-9]' "$log" || st=FAIL   # nothing checked is no pass
    printf '%s | %s %s | rc=%s | %s | %ss\n' "$st" "$n" "$name" "$rc" "$(counts "$log")" "$((SECONDS - t0))" > "$OUT/steps/$n"
}
# pin VAR: a path from build/ that step 6 would move: its physical path when build/ is a link, else a copy in OUTDIR
pin() {
    local v=${!1:-} p b
    [ -n "$v" ] && [ -e "$v" ] || return 0
    p=$(cd "$v" && pwd -P); b=$(cd build && pwd -P)
    case "$p" in "$b"/*) [ "$b" = "$(cd "$PROJ" && pwd -P)/build" ] && { mkdir -p "$OUT/inputs"; cp -R "$p" "$OUT/inputs/$1"; p="$OUT/inputs/$1"; } ;; esac
    export "$1=$p"; echo "input $1=$p" >> "$S"
}

# ---- sequential: the trees (they read build/)
mkdir -p "$OUT/rel"
PMCP_WL_BUNDLE_OFF=1 python3 -I installer/build_sd.py "$OUT/rel/sd" > "$OUT/rel/build.log" 2>&1; rc=$?
echo "build rel rc=$rc $(head -1 "$OUT/rel/sd/BUILD-MANIFEST.txt" 2>/dev/null) $((SECONDS - T0))s" | tee -a "$S"
[ $rc -eq 0 ] || { echo "FAIL | build rel" | tee -a "$S"; exit 1; }
t0=$SECONDS; WLOK=yes
bash installer/test/wl_card.sh "$OUT/wl-rel" > "$OUT/wl-rel.build.log" 2>&1 || WLOK=no
echo "build fake WL bundle tree: $WLOK $((SECONDS - t0))s" | tee -a "$S"
pin PMCP_RESCUE_SD; pin PMCP_V190_SD; pin PMCP_V200_SD

# ---- parallel
step6() {   # install.sh; no terminal, so it reads the answers from stdin: briefing (y, y, I ACCEPT) and workspace (y)
    local before moved log a b same rc st t0=$SECONDS
    before=$(ls -d build.previous-* 2>/dev/null)
    printf 'y\ny\nI ACCEPT\ny\n' | ./install.sh --no-cards --backup "$PMCP_BACKUP" --skip-host-tests > "$OUT/install.out" 2>&1; rc=$?
    moved=$(ls -d build.previous-* 2>/dev/null | grep -vxF -e "${before:-//none//}" | tail -1)
    if [ -n "$moved" ]; then
        mv build "$OUT/install-build" && mv "$moved" build && echo "install.sh: new build/ -> install-build, $moved -> build" > "$OUT/steps/6.note"
    fi
    log=$(sed -n 's/^  Log file: //p' "$OUT/install.out" | head -1); [ -f "$log" ] && mv "$log" "$OUT/"
    # sd tree equal to the release tree except the build id (BUILD-MANIFEST, the GEM esd label and pmcp.sh carry it)
    a=$(head -1 "$OUT/rel/sd/BUILD-MANIFEST.txt"); b=$(head -1 "$OUT/install-build/sd/BUILD-MANIFEST.txt" 2>/dev/null)
    same=no
    if [ -n "$b" ] && diff -r -x BUILD-MANIFEST.txt -x Launcher-sda0.esd -x pmcp.sh "$OUT/rel/sd" "$OUT/install-build/sd" > "$OUT/install-tree.diff" 2>&1 &&
       diff <(sed "s/$a/BUILD/g" "$OUT/rel/sd/pmcp/pmcp.sh") <(sed "s/$b/BUILD/g" "$OUT/install-build/sd/pmcp/pmcp.sh") >> "$OUT/install-tree.diff" &&
       diff <(tail -n +2 "$OUT/rel/sd/BUILD-MANIFEST.txt" | grep -vE ' (esd/Launcher-sda0\.esd|pmcp/pmcp\.sh)$') \
            <(tail -n +2 "$OUT/install-build/sd/BUILD-MANIFEST.txt" | grep -vE ' (esd/Launcher-sda0\.esd|pmcp/pmcp\.sh)$') >> "$OUT/install-tree.diff"; then
        same=yes
    fi
    st=PASS; [ $rc -eq 0 ] && [ $same = yes ] || st=FAIL
    printf '%s | 6 install.sh --no-cards --backup --skip-host-tests | rc=%s | sd tree = release tree except build id: %s (%s) | %ss\n' \
        "$st" "$rc" "$same" "$b" "$((SECONDS - t0))" > "$OUT/steps/6"
}
# groups: "estimated-seconds id id ..." per line, PMCP_RUN_GROUPS lines (sections from run_tests.sh's want lines)
groups() {
    python3 -I - "$T/run_tests.sh" "$T/section-times.txt" "${PMCP_RUN_GROUPS:-3}" "${PMCP_TEST_ONLY:-}" <<'PY'
import re, sys
deps, order = {}, []
for l in open(sys.argv[1]):
    m = re.match(r"^    if want ([0-9a-z ]+); then", l) or re.match(r"^    want ([0-9a-z]+) \|\| return 0", l)
    if m:
        a = m.group(1).split()
        if a[0] == "70": continue   # only with PMCP_TEST_SCOPE=wl: step 5 runs it
        if a[0] not in deps: order.append(a[0])
        deps[a[0]] = deps.get(a[0], []) + a[1:]
t = {}
try:
    for l in open(sys.argv[2]):
        p = l.split()
        if len(p) == 2 and p[1].isdigit(): t[p[0]] = max(t.get(p[0], 0), int(p[1]))
except OSError:
    pass
if sys.argv[4].split():   # a subset (PMCP_TEST_ONLY): only these sections are grouped
    order = [x for x in order if x in sys.argv[4].split()]
def clo(x, seen):
    if x not in seen:
        seen.add(x)
        for d in deps.get(x, []): clo(d, seen)
    return seen
cost = lambda ids: sum(t.get(y, 15) for y in ids)
G = [[set(), 0, []] for _ in range(max(1, int(sys.argv[3])))]
for x in sorted(order, key=lambda x: -cost(clo(x, set()))):
    c = clo(x, set())
    g = min(G, key=lambda g: g[1] + cost(c - g[0]))
    g[1] += cost(c - g[0]); g[0] |= c; g[2].append(x)
for g in G:
    if g[2]: print(g[1], " ".join(g[2]))
PY
}
P0=$SECONDS
# steps 1 (ksh) and 2 (mksh): run_tests in PMCP_RUN_GROUPS groups of sections per shell (default 3), each its own
# process; a section's dependencies run again in its group. Groups balanced by section-times.txt (seconds per section,
# measured; unknown sections count 15 s): greedy, the longest first into the group that ends earliest. Each group writes
# its measured times (timed.sh); OUTDIR/section-times.txt collects them (copy it to installer/test/ to rebalance).
n=1
for sh in ksh mksh; do
    k=0
    while read -r est ids; do
        k=$((k + 1))
        echo "group $n.$k ($sh, about ${est}s): $ids" >> "$OUT/steps/groups"
        step "$n.$k" "run_tests release $sh group $k" "$OUT/rel/tests-$sh-$k.log" \
            env PMCP_TEST_ONLY="$ids" bash installer/test/timed.sh "$OUT/rel/times-$sh-$k.txt" \
            bash installer/test/run_tests.sh "$OUT/rel/sd" $sh &
    done < <(groups)
    n=$((n + 1))
done
step 3 "fault_inject release ksh" "$OUT/rel/fault-ksh.log" bash installer/test/fault_inject.sh "$OUT/rel/sd" ksh &
step 4 "fault_inject release mksh" "$OUT/rel/fault-mksh.log" bash installer/test/fault_inject.sh "$OUT/rel/sd" mksh &
if [ $WLOK = yes ]; then
    step 5 "[70] fake WL bundle release ksh+mksh" "$OUT/wl-rel/tests.log" env -u PMCP_TEST_ONLY PMCP_TEST_SCOPE=wl bash installer/test/run_tests.sh "$OUT/wl-rel/card" ksh mksh &
else
    echo "FAIL | 5 wl_card.sh release (see wl-rel.build.log)" > "$OUT/steps/5"
fi
step6 &
wait

cat "$OUT"/rel/times-*.txt 2>/dev/null | sort > "$OUT/section-times.txt"
FAILS=0
for n in $(awk '{print $2}' "$OUT/steps/groups") 3 4 5 6; do
    if [ -s "$OUT/steps/$n" ]; then cat "$OUT/steps/$n"; else echo "FAIL | $n no result (step died)"; fi
    [ -s "$OUT/steps/$n.note" ] && cat "$OUT/steps/$n.note"
done > "$OUT/steps/all"
FAILS=$(grep -c '^FAIL' "$OUT/steps/all")
cat "$OUT/steps/groups" "$OUT/steps/all" | tee -a "$S"
echo "parallel part $((SECONDS - P0))s, wall time $((SECONDS - T0))s, failed steps: $FAILS" | tee -a "$S"
[ "$FAILS" -eq 0 ]
