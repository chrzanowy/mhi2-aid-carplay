#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Host tests for pmcp.sh against a fake unit tree built from our MU1161 backup, plus an execution
# test of the generated lsd.sh blocks (trial boot) over several simulated boots, plus the firmware profile tests
# (scripts/profile.py: validate, detect, a broken profile is refused).
#   run_tests.sh SD_BUILD_DIR SHELL [SHELL...]
#   PMCP_PROFILE=MU1161 (default): the firmware profile whose values (backup folder, lsd.jxe size, stock hashes, version
#   tag) the tests expect; the same variable as for build_sd.py.
#   PMCP_TEST_SCOPE=speedlimit runs the optional reader cases against a fresh unit.
#   PMCP_TEST_ONLY="60 61" runs only these sections and what they need (every section is wrapped in `if want ID DEPS`:
#   the previous section when it does not start from a fresh unit, and the sections defining the helpers it uses).
#   For a small change: the affected sections and one shell; the full run (both shells) once before a release.
# Each scenario starts from a fresh factory tree. Exit status is the number of failed checks.
set -u
SDB=$(cd "${1:?sd build dir}" && pwd); shift
# Several shells: one run, each shell in its own process and work dir, in parallel. Output is printed per shell, FAIL
# lines carry the shell name, and the exit status is the sum of all failed checks.
if [ $# -gt 1 ] && [ -z "${PMCP_TEST_ONE_SHELL:-}" ]; then
    _P=$(mktemp -d /tmp/pmcp-par.XXXX); _i=0
    for _s in "$@"; do PMCP_TEST_ONE_SHELL=1 bash "$0" "$SDB" "$_s" > "$_P/$_i.log" 2>&1 & _i=$((_i+1)); done
    wait
    _i=0; _sum=0; _skip=0
    for _s in "$@"; do
        _n=$(basename "$_s")
        sed "s#^  FAIL #  FAIL [$_n] #" "$_P/$_i.log" | grep -v '^FAILED CHECKS: \|^SKIPPED '
        _f=$(sed -n 's/^FAILED CHECKS: //p' "$_P/$_i.log"); [ -n "$_f" ] || { echo "  FAIL [$_n] no result (run died)"; _f=1; }
        _k=$(sed -n 's/^SKIPPED (earlier cards not present, update tests only): //p' "$_P/$_i.log")
        _sum=$((_sum + _f)); _skip=$((_skip + ${_k:-0})); _i=$((_i+1))
    done
    rm -rf "$_P"
    [ "$_skip" = 0 ] || echo "SKIPPED (earlier cards not present, update tests only): $_skip"
    echo "FAILED CHECKS: $_sum"
    [ $_sum -gt 255 ] && exit 255   # an exit status wraps at 256
    exit $_sum
fi
# sections to run (PMCP_TEST_ONLY), closed over the DEPS of their `if want ID DEPS` lines in this file
RUNSET=""
if [ -n "${PMCP_TEST_ONLY:-}" ]; then
    RUNSET=$(awk -v want="$PMCP_TEST_ONLY" '
        /^    if want [0-9a-z ]+; then/ { line = $0; sub(/^    if want /, "", line); sub(/; then.*/, "", line)
            n = split(line, a, " "); d = ""; for (i = 2; i <= n; i++) d = d " " a[i]; deps[a[1]] = d; known[a[1]] = 1 }
        /^    want [0-9a-z]+ \|\| return 0/ { known[$2] = 1 }
        END { n = split(want, q, " "); for (i = 1; i <= n; i++) {
                  if (!(q[i] in known)) { print "UNKNOWN:" q[i]; exit }
                  stack[++sp] = q[i] }
              while (sp > 0) { x = stack[sp--]; if (x in seen) continue; seen[x] = 1
                  m = split(deps[x], b, " "); for (j = 1; j <= m; j++) stack[++sp] = b[j] }
              for (x in seen) printf " %s", x; print " " }' "$0")
    case "$RUNSET" in *" 70 "*) [ "${PMCP_TEST_SCOPE:-all}" = wl ] || { echo "section [70] runs only with PMCP_TEST_SCOPE=wl on a tree of wl_card.sh"; exit 99; } ;; esac
    case "$RUNSET" in UNKNOWN:*) echo "PMCP_TEST_ONLY: no section [${RUNSET#UNKNOWN:}]"; exit 99 ;; esac
    echo "sections:$RUNSET"
fi
# want ID [DEPS...]: run section ID? (DEPS are read by the closure above, not here)
want() { [ -z "$RUNSET" ] && return 0; case "$RUNSET" in *" $1 "*) return 0 ;; esac; return 1; }
REPO=$(cd "$(dirname "$0")/../../.." && pwd)
T=$(cd "$(dirname "$0")" && pwd)   # installer/test (no_printf.inc)
PROJ=$(cd "$T/../.." && pwd)       # this project (any folder name)
export PMCP_PROFILE="${PMCP_PROFILE:-MU1161}"
pf() { python3 -I "$PROJ/scripts/profile.py" get "$PMCP_PROFILE" "$1"; }   # a profile value (lists: one item per line)
# packages of the Java set that this profile does not have (their buttons stay and say "not yet supported"); none on MU1161
HAS_NP=no; case " $(pf packages | tr '\n' ' ')" in *" np "*) HAS_NP=yes ;; esac
UNSUP_PKGS=""
for _p in nai np rg zoom dn sl ui; do case " $(pf packages | tr '\n' ' ')" in *" $_p "*) ;; *) UNSUP_PKGS="$UNSUP_PKGS $_p" ;; esac; done
BKROOT="${PMCP_BACKUP:-$REPO/backup/$(pf backup_dir)}"
BK="$BKROOT/$(pf appimg)"
BKSYS="$BKROOT/$(pf system)"
JXE_SIZE=$(pf lsd_jxe.size)
VTAG=$(pf version_tag)
export PMCP_TEST_GAWK="${PMCP_TEST_GAWK:-$REPO/upstream/tools/gawk-3.1.5/gawk}"
FAILS=0
W=$(mktemp -d /tmp/pmcp-test.XXXX)
export PMCP_TEST_GEMLOG="$W/gem.log"   # the GEM button log outside the unit tree (the tree checks stay exact)
STOCK_LSD=$(pf stock.LSD | sed -n 2p)
# the main layout of main menu 2: release cards map-square-fps40, experimental cards map-square (30 fps, A251)
MAINV=map-square-kf10   # every card since 2026-11-29 (user)
# button names in pmcp.sh's messages (build_sd.py BUTTON_NAMES): one installer on every card since 2026-11-29
B_MAP="1. Install all"; B_AA="1. Install all"; B_FEAT="1. Install all"; B_CONFIRM="2. Confirm"; B_RETRY="3. Try again"
# release cards (user 2026-12-11): no trial, no Confirm (pmcp.sh NO_TRIAL=1). The trial machinery stays for experimental
# cards and is tested on every build: PMCP_TEST_TRIAL=1 (host tests only) runs pmcp.sh as on an experimental card; [71]
# runs the release card's own behaviour without it.
NO_TRIAL=$(sed -n 's/^NO_TRIAL="\([01]\)"$/\1/p' "$SDB/pmcp/pmcp.sh")
[ -n "$NO_TRIAL" ] || { echo "no NO_TRIAL in pmcp.sh"; exit 99; }
B_CONFIRM=$(sed -n 's/^B_MAP=.* B_CONFIRM="\([^"]*\)".*/\1/p' "$SDB/pmcp/pmcp.sh")
B_RETRY=$(sed -n 's/^B_MAP=.* B_RETRY="\([^"]*\)".*/\1/p' "$SDB/pmcp/pmcp.sh")
export PMCP_TEST_TRIAL=1
LSD_JAVA=$(sed -n 's/^LSD_JAVA \([0-9a-f]*\) .*/\1/p' "$SDB/pmcp/pmcp.sh")
jsha() { sed -n "s/^JAR_$1 \([0-9a-f]*\) .*/\1/p" "$SDB/pmcp/pmcp.sh"; }
# A251: this card's JAR content dates (pmcp.sh JAR_DATES "package YYYYMMDDHHMM"); a set id part is <package>-<date>
jdate() { sed -n "/^JAR_DATES='/,/^'/s/^$1 \([0-9]\{12\}\)\$/\1/p" "$SDB/pmcp/pmcp.sh"; }
jid() { echo "$1-$(jdate "$1")"; }
NAI_SHA=$(jsha nai); NP_SHA=$(jsha np)
NAI=$(jid nai); NP=$(jid np); RG=$(jid rg); ZOOM=$(jid zoom); DN=$(jid dn); UI=$(jid ui)
# this card's JAR file names on the unit (A251: pmcp-<package>-<YYYYMMDDHHMM>.jar, NavActiveIgnore.jar for nai)
jf() { sed -n "s#^JAR_$1 [0-9a-f]* [0-9]* jars/##p" "$SDB/pmcp/pmcp.sh"; }
NPF=$(jf np); RGF=$(jf rg); ZOOMF=$(jf zoom); DNF=$(jf dn); SLF=$(jf sl); UIF=$(jf ui)
msha() { sed -n "s/^$1 \([0-9a-f]*\) .*/\1/p" "$SDB/pmcp/pmcp.sh"; }
# 1. Install all's steps (since 2.2.2 the card's package list: PKG lines marked yes, WL's own package left out)
ia_steps() { sed -n "/^PACKAGES='$/,/^'$/p" "$SDB/pmcp/pmcp.sh" | awk '$1=="PKG" && $6=="yes" && $3!="delegated" { s=$8; if ($9!="") s=s" "$9; print s }'; }
# the dio_manager wrapper button 2 installs: pmcp-most's (writes the MOST owner; the only bridge since 2026-12-17)
WR_LIVE=$(msha PMCP_MOST_WRAPPER)
# Make this card's package $1 in the unit's set another JAR of ours (A251: not this card's, whatever it is). Part name $2
# (default $1; another name = a package this card does not have), JAR file $3 (default pmcp-<name>-old.jar), content one
# byte longer and date 199001010000, or with $4=same the same content under the other file name and date. The set's
# ok./trial. markers follow the new set id, so a confirmed set stays confirmed.
old_java() {
    local n=$1 o=${2:-$1} nf=${3:-pmcp-${2:-$1}-old.jar} f line id jars nid njars s8 m
    f=$(jf "$n"); s8=$(jdate "$n")
    line=$(cat "$U/carplaymaps/HMI_BOOT"); id=${line%% *}; jars=${line#* }
    if [ "${4:-}" = same ]; then nid=${id/$n-$s8/$o-199001010001}; else nid=${id/$n-$s8/$o-199001010000}; fi
    njars=" $jars "; njars=${njars/ $f / $nf }; njars=${njars# }; njars=${njars% }
    mv "$U/eso/hmi/lsd/jars/$f" "$U/eso/hmi/lsd/jars/$nf"
    [ "${4:-}" = same ] || printf x >> "$U/eso/hmi/lsd/jars/$nf"
    echo "$nid $njars" > "$U/carplaymaps/HMI_BOOT"
    for m in ok trial; do [ -e "$W/unit/mnt/persist/pmcp/$m.$id" ] && mv "$W/unit/mnt/persist/pmcp/$m.$id" "$W/unit/mnt/persist/pmcp/$m.$nid"; done
    return 0
}
[ -n "$NAI_SHA" ] && [ -n "$NP_SHA" ] || { echo "no JAR hashes in the manifest"; exit 99; }
# simulate the lsd.sh block of the unit tree for one normal boot (or RUN_MODE=$1); prints "boot=USE set=ID jars=LIST"
unit_boot() {
    { echo "BASE_DIR=/X; BOOTCLASSPATH=-Xbootclasspath/a:/ifs/lsd.jxe; RUN_MODE=${1:-}"
      sed -n '/^# >>> pmcp: CarPlay AID mod/,/^# <<< pmcp/p' "$W/unit/mnt/app/eso/hmi/lsd/lsd.sh" \
        | sed -e "s#/mnt/app/carplaymaps#$W/unit/mnt/app/carplaymaps#g" -e "s#/mnt/persist/pmcp#$W/unit/mnt/persist/pmcp#g" \
              -e "s|( .PMCP_DIR/rg/rgi-observer.*) &|:|" -e "s|^ln -Ps .*|:|"
      echo 'echo "boot=$PMCP_USE set=$PMCP_SET jars=$PMCP_JARS"'; } > "$W/unit-boot.sh"
    $SH "$W/unit-boot.sh" 2>&1 | tail -1
}

ok()   { echo "  ok   $*"; }
bad()  { echo "  FAIL $*"; FAILS=$((FAILS+1)); }
# Status, Status details and Flags and settings output only (PMCP_STATUS_OK / PMCP_STATUS_DETAILS_OK / PMCP_FLAGS_OK last, lines wrapped at 48 characters): a pattern may also match the joined output;
# every other output is matched line by line (a ".*" must not reach across lines)
expect_out() { { grep -q -- "$1" "$W/out" || { case "$(tail -1 "$W/out")" in PMCP_STATUS_OK|PMCP_STATUS_DETAILS_OK|PMCP_FLAGS_OK) ;; *) false ;; esac && tr '\n' ' ' < "$W/out" | sed 's/  */ /g' | grep -q -- "$1"; }; } && ok "$2" \
    || { bad "$2 (wanted '$1')"; sed 's/^/       | /' "$W/out" | tail -8; }; }
# one shasum process for the whole tree (same lines as one per file)
# a WL card: WL's installer in the payload (WL_SH) or WL's tree at the card root (joint card, WLCP_CARD_MANIFEST.txt)
WLCARD=""; WLJOINT=""
if [ -f "$SDB/WLCP_CARD_MANIFEST.txt" ]; then WLCARD=joint; WLJOINT=1; elif grep -q '^WL_SH ' "$SDB/pmcp/pmcp.sh" 2>/dev/null; then WLCARD=wlsh; fi
# WL cards (WL_SH or the joint card's wlcp.sh): the fake wlcp.sh (wl_card.sh) logs every call in ramdisk/wl-calls.log; that
# file is the test's record, not a unit file (WL-card difference 1 of 3, named; [70] reads it)
snapshot() { (cd "$1" && find . -type f ! -path './sdlog/*' ! -path './ramdisk/wl-calls.log' -exec shasum -a 256 {} + | sort -k2); }
h() { shasum -a 256 < "$1" | cut -d' ' -f1; }

fresh_unit() {
    rm -rf "$W/unit" "$W/sd"
    mkdir -p "$W/unit/ifs" "$W/unit/ramdisk" "$W/unit/mnt/app/eso/bin/apps" "$W/unit/mnt/app/eso/hmi/lsd/jars" "$W/unit/mnt/app/armle/usr/bin" "$W/unit/mnt/persist/etc" \
        "$W/unit/mnt/app/armle/lib/dll" "$W/unit/mnt/system/etc/mm"
    cp "$BK/armle/lib/dll/ipod-drvr-iap2.so" "$W/unit/mnt/app/armle/lib/dll/"
    cp "$BKSYS/mm/iap2.cfg" "$W/unit/mnt/system/etc/mm/"
    mkdir -p "$W/unit/mnt/system/etc/eso/production" "$W/unit/dev/mlb"
    cp "$BKSYS/eso/production/displaymanager.json" "$W/unit/mnt/system/etc/eso/production/"
    mkfile -n $JXE_SIZE "$W/unit/ifs/lsd.jxe" 2>/dev/null || truncate -s $JXE_SIZE "$W/unit/ifs/lsd.jxe"
    cp "$BK/eso/bin/apps/dio_manager" "$W/unit/mnt/app/eso/bin/apps/dio_manager"
    cp "$BK/eso/bin/apps/gal" "$W/unit/mnt/app/eso/bin/apps/gal"
    mkdir -p "$W/unit/ramdisk"
    cp "$BK/eso/hmi/lsd/lsd.sh" "$W/unit/mnt/app/eso/hmi/lsd/lsd.sh"
    cp "$BK/eso/hmi/lsd/jars/"* "$W/unit/mnt/app/eso/hmi/lsd/jars/"
    echo "factory persist content" > "$W/unit/mnt/persist/etc/ffs3.2ver"
    cp -R "$SDB/pmcp" "$W/sd"
    # the joint experimental card: WL's tree next to pmcp/ (pmcp.sh finds it at its card root, $W/sd/..)
    rm -rf "$W/wlcp"; [ ! -d "$SDB/wlcp" ] || cp -R "$SDB/wlcp" "$W/wlcp"
    awk -v inc="$T/no_printf.inc" '{print} /^unset LD_PRELOAD$/ && !done {while ((getline l < inc) > 0) print l; done=1}' \
        "$W/sd/pmcp.sh" > "$W/sd/pmcp.sh.t" && mv "$W/sd/pmcp.sh.t" "$W/sd/pmcp.sh"
    grep -q '^printf() {' "$W/sd/pmcp.sh" || { echo "no_printf.inc not applied"; exit 99; }
}

# every run of this card's pmcp.sh: a command missing on the unit (no_printf.inc) is recorded, checked once per shell
run() { PMCP_TEST_ROOT="$W/unit" $SH "$W/sd/pmcp.sh" "$@" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "$*"; }
noexec() { grep "cannot execute" "$W/out" | sed "s|^|$1: |" >> "$W/noexec"; }
# Earlier cards are only for the two release update tests ([50] v1.6.0, [55] v1.7.1). They are not in the repo: a build
# from install.sh skips those tests (and says so); release runs set PMCP_REQUIRE_OLD_CARDS=1, which makes a missing earlier
# card a failure. Every other earlier version is made from this card (old_java / old_aa, A188): pmcp.sh recognises earlier
# versions of its own packages and AA sets by name, so no earlier card is needed to test it.
SKIPS=0
card_ok() {
    [ -e "$1" ] && return 0
    if [ "${PMCP_REQUIRE_OLD_CARDS:-0}" = 1 ]; then bad "earlier card $2 missing: $1"
    else echo "  skip earlier card $2 not present ($1): its update test is skipped"; SKIPS=$((SKIPS+1)); fi
    return 1
}
STOCK_GAL=$(pf stock.GAL | sed -n 2p)
gal_start() {
    sed -e "s#/mnt/app/carplaymaps#$W/unit/mnt/app/carplaymaps#g" -e "s#/mnt/persist/pmcp#$W/unit/mnt/persist/pmcp#g" \
        -e "s#/ramdisk/#$W/unit/ramdisk/#g" \
        -e 's#^exec "$REAL" "$@"#echo "real=${REAL\#\#*/} preload=${LD_PRELOAD:-} conf=${GAL_HOOK_CONF:-} player=${GAL_PLAYER_PATH:-}"#' \
        "$W/unit/mnt/app/eso/bin/apps/gal" > "$W/gal-start.sh"
    o=$(env -u LD_PRELOAD $SH "$W/gal-start.sh" 2>&1 | tail -1)
    echo "$(cat "$W/unit/ramdisk/pmcp-aa-last" 2>/dev/null | sed -e 's/^set=[^ ]* //' -e 's/ capture=no$//') $o" | sed "s#$W/unit##g"
}
# the capture settings the wrapper would export for gal (empty = gal-hook.conf decides)
gal_env() {
    sed -e "s#/mnt/app/carplaymaps#$W/unit/mnt/app/carplaymaps#g" -e "s#/mnt/persist/pmcp#$W/unit/mnt/persist/pmcp#g" \
        -e "s#/ramdisk/#$W/unit/ramdisk/#g" \
        -e 's#^exec "$REAL" "$@"#echo "minor=${GAL_DUALSCREEN_AAP_MINOR:-} nav=${GAL_HOOK_NAV_LOG_MAX:-} kb=${GAL_HOOK_LOG_MAX_KB:-}"#' \
        "$W/unit/mnt/app/eso/bin/apps/gal" > "$W/gal-env.sh"
    env -u LD_PRELOAD -u GAL_DUALSCREEN_AAP_MINOR -u GAL_HOOK_NAV_LOG_MAX -u GAL_HOOK_LOG_MAX_KB $SH "$W/gal-env.sh" 2>&1 | tail -1
}
new_start() { rm -rf "$W/unit/ramdisk"; mkdir -p "$W/unit/ramdisk"; }

confirm_now() { mkdir -p "$W/unit/mnt/persist/pmcp"; read s rest < "$U/carplaymaps/HMI_BOOT"; touch "$W/unit/mnt/persist/pmcp/ok.$s"; }
rc_is() { [ "$(cat "$W/rc")" = "$1" ] && ok "exit $1" || { bad "exit $(cat "$W/rc"), wanted $1"; sed 's/^/       | /' "$W/out" | tail -5; }; }
# a scenario on a fresh factory unit; factory = its tree
start_unit() { fresh_unit; factory=$(snapshot "$W/unit"); }
# restore, then the exact factory tree (/ramdisk left out: a simulated start writes there); $1 = the label
restore_exact() {
    run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "$1" || bad "$1: tree differs after restore"
}
# java-update or 4 replaced an earlier card's JAR: OLD file gone, NEW file holds this card's package PKG; $4 = the label
jar_replaced() {
    [ ! -e "$U/eso/hmi/lsd/jars/$1" ] && [ "$(h "$U/eso/hmi/lsd/jars/$2")" = "$(jsha "$3")" ] && ok "$4" \
        || bad "$4: $(ls "$U/eso/hmi/lsd/jars" | grep pmcp | tr '\n' ' ')"
}

# [70] the joint installer (docs 33): a card with a WL bundle (manifest key WL_SH). The card for these tests carries a fake
# wlcp.sh (installer/test/wl_card.sh) that records each call in <unit>/ramdisk/wl-calls.log, fails the action named in
# WL_FAKE_FAIL, and on wl-install / wl-uninstall makes / removes one file in /mnt/app/wlcp/bt.
wl_join_tests() {
    want 70 || return 0   # section [70]
    echo "[70] joint installer: WL's own wlcp.sh from the card's WL bundle (Install all, Status, Remove everything, log-clear)"
    WLC="$W/unit/ramdisk/wl-calls.log"
    case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) EXPC=yes ;; *) EXPC=no ;; esac
    # the joint experimental card (user 2026-12-18): WL's card tree next to pmcp/ (WL_CARD_SH), run like a release card's WL
    JOINT=no; grep -q "^WL_CARD_SH='[0-9a-f]\{64\} [0-9]* wlcp/wlcp.sh'\$" "$SDB/pmcp/pmcp.sh" && JOINT=yes
    WLSH="$W/sd/payload/wlcp/wlcp.sh"; [ $JOINT = no ] || WLSH="$W/wlcp/wlcp.sh"
    export PMCP_TEST_KSH=$(command -v "$SH"); unset WL_FAKE_FAIL   # full path: pmcp.sh sets the unit's PATH
    fails() { if [ -n "$1" ]; then export WL_FAKE_FAIL=$1; else unset WL_FAKE_FAIL; fi; }
    wl_iall() {
        sed -e "s#/bin/ksh \$PMCP#$SH $W/sd/pmcp.sh#" "$W/sd/menu/install-all.sh" > "$W/install-all.sh"
        PMCP_TEST_ROOT="$W/unit" $SH "$W/install-all.sh" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "1 (install-all.sh, wl)"
    }
    calls() { [ -f "$WLC" ] && tr '\n' ' ' < "$WLC"; }
    # experimental card (user 2026-12-14): only the wl JAR from the bundle; WL itself belongs to the WLTEST card
    if [ $JOINT = yes ]; then
        [ $EXPC = yes ] && ok "joint card is an experimental card" || bad "joint card on a release build"
        [ -z "$(msha WL_SH)" ] && [ ! -e "$SDB/pmcp/payload/wlcp" ] && [ -f "$SDB/wlcp/wlcp.sh" ] && [ -f "$SDB/wlcp/payload/bt/wlcpd" ] \
            && [ -f "$SDB/WLCP_CARD_MANIFEST.txt" ] && [ -f "$SDB/WLCP_README.txt" ] && [ ! -e "$SDB/esd/wl" ] \
            && ok "joint card: WL's tree at the card root, no WL_SH" || bad "joint card: WL tree layout"
        _wv=$(head -1 "$SDB/WLCP_CARD_MANIFEST.txt")
        [ "$_wv" = "wlcp-$(jdate wl)" ] && ok "joint card: WL tree version = the wl JAR's bundle version ($_wv)" || bad "joint: tree $_wv, JAR $(jdate wl)"
        (cd "$SDB" && sed 1d WLCP_CARD_MANIFEST.txt | grep -v ' esd/Launcher-sda0.esd$' | while read hh ss rr; do
            [ "$(shasum -a 256 < "$rr" | cut -d' ' -f1) $(wc -c < "$rr" | tr -d ' ')" = "$hh $ss" ] || echo "$rr"; done) > "$W/wlbad"
        [ ! -s "$W/wlbad" ] && ok "joint card: every WL file byte for byte as WLCP_CARD_MANIFEST.txt" || bad "joint: WL files differ: $(cat "$W/wlbad")"
        grep -q 'screen WL =>M.I.B.<=' "$SDB/esd/Launcher-sda0.esd" && ok "joint card: WL screen in the one menu file" || bad "joint: no WL screen"
        _nb=$(sed -n 's/.*"buttons":\[\(.*\)\]}$/\1/p' "$SDB/wlcp/menu/wl-screen.json" | grep -o '"rel":"[^"]*"' | wc -l | tr -d ' ')
        _ne=$(sed -n '/^screen WL /,$p' "$SDB/esd/Launcher-sda0.esd" | grep -c 'value   sys 1 0x0100 "/net/mmx/fs/sda0/wlcp/menu/')
        [ "$_nb" -gt 0 ] && [ "$_nb" = "$_ne" ] && ok "joint card: WL screen has every wl-screen.json button ($_ne)" || bad "joint: $_nb buttons, $_ne in the screen"
        grep -q 'wireless CarPlay' "$SDB/esd/Launcher-sda0.esd" && ok "joint: button 1 names wireless CarPlay" || bad "joint: button 1 label without WL"
    elif [ $EXPC = yes ]; then
        [ -z "$(msha WL_SH)" ] && [ ! -e "$SDB/pmcp/payload/wlcp" ] && ok "exp card: no WL_SH, no WL sub-installer" || bad "exp card carries WL's installer"
        [ -n "$(jsha wl)" ] && [ "$(jdate wl)" = 202612091200 ] && ok "exp card: wl JAR from the bundle, date = bundle version" || bad "wl JAR date $(jdate wl)"
        [ -f "$SDB/pmcp/notice/wl/LICENSE" ] && ok "exp card: WL NOTICE kept (for the wl JAR)" || bad "exp card: WL NOTICE missing"
        grep -q '1\. Install all:.*wireless CarPlay' "$SDB/esd/Launcher-sda0.esd" && bad "exp button 1 names wireless CarPlay" || ok "exp button 1 without wireless CarPlay"
        ls "$W/sd/menu" | grep -q '^wl-' && bad "exp card: WL buttons left" || ok "exp card: no WL buttons"
        fresh_unit; mkdir -p "$W/unit/mnt/app/wlcp/bt"; echo keep > "$W/unit/mnt/app/wlcp/bt/wlcpd"   # WL installed by WLTEST
        factory=$(snapshot "$W/unit")
        wl_iall; rc_is 0
        expect_out "PMCP_INSTALL_ALL_OK" "exp Install all OK"
        grep -q -- "- wl-install" "$W/out" && bad "exp Install all ran a WL step" || ok "exp Install all: no WL step"
        grep -q "java-on wl" "$W/out" && ok "exp Install all: wl JAR step" || bad "exp Install all: no java-on wl"
        grep -q "pmcp-wl-" "$U/carplaymaps/HMI_BOOT" && ok "exp: wl JAR in the loaded set" || bad "exp: wl JAR not in HMI_BOOT"
        run status; rc_is 0
        run log-clear; rc_is 0
        run wl wl-logs-save; rc_is 1; expect_out "UNKNOWN_ACTION_wl" "exp: pmcp.sh wl is gone"
        ls "$W/sd/menu" | grep -q '^wl-dnsmasq' && bad "exp card: dnsmasq button" || ok "exp card: no WL dnsmasq button"
        run wl-dnsmasq-auth-off; rc_is 1; expect_out "UNKNOWN_ACTION_wl-dnsmasq-auth-off" "exp: wl-dnsmasq-auth-off is gone"
        mkdir -p "$W/unit/mnt/persist/wlcp"; echo a > "$W/unit/mnt/persist/wlcp/second-screen.conf"; echo a > "$W/unit/mnt/persist/wlcp/ext-disabled.path"
        wl_iall; rc_is 0; [ -e "$W/unit/mnt/persist/wlcp/second-screen.conf" ] && [ -e "$W/unit/mnt/persist/wlcp/ext-disabled.path" ] && ok "card without WL: Install all leaves the two files" || bad "Install all without WL removed WL's files"
        run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/\|/ext-disabled.path$')" ] && ok "exp Remove everything: the exact factory tree of CarPlay and AA" || bad "exp Remove everything: tree differs"
        [ "$(ls "$W/unit/mnt/persist/wlcp")" = ext-disabled.path ] && ok "card without WL: Remove everything takes the AID map file, a WL that stays keeps the rescue switch" || bad "left with a WL that stays: $(ls "$W/unit/mnt/persist/wlcp")"
        rm -f "$W/unit/mnt/persist/wlcp/ext-disabled.path"
        [ ! -e "$WLC" ] && ok "exp card: wlcp.sh never called (Install all, Status, log-clear, Remove everything)" || bad "calls: $(calls)"
        [ "$(cat "$W/unit/mnt/app/wlcp/bt/wlcpd" 2>/dev/null)" = keep ] && ok "exp card: WL's files untouched" || bad "exp card changed WL's files"
        unset PMCP_TEST_KSH
        return 0
    fi
    [ $JOINT = yes ] || { [ -n "$(msha WL_SH)" ] && [ -f "$SDB/pmcp/payload/wlcp/wlcp.sh" ] && [ -f "$SDB/pmcp/payload/wlcp/payload/bt/wlcpd" ] \
        && ok "card: WL_SH in the manifest, WL's tree in payload/wlcp" || bad "card: WL tree"; }
    [ -f "$SDB/pmcp/notice/wl/LICENSE" ] && ok "card: WL NOTICE in pmcp/notice/wl" || bad "card: WL NOTICE missing"
    grep -q 'wireless CarPlay' "$SDB/esd/Launcher-sda0.esd" && ok "button 1 names wireless CarPlay" || bad "button 1 label without WL"
    [ -n "$(jsha wl)" ] && [ "$(jdate wl)" = 202612091200 ] && ok "wl JAR from the bundle, date = bundle version" || bad "wl JAR date $(jdate wl)"

    start_unit
    wl_iall; rc_is 0
    expect_out "^- wl-install" "Install all: WL step shown"
    expect_out "PMCP_WL_INSTALL_OK" "Install all: WL installed"
    expect_out "PMCP_INSTALL_ALL_OK steps=.* wl=ok" "Install all: OK with wl=ok"
    [ "$(calls)" = "wl-install " ] && ok "factory unit: wlcp.sh called once, wl-install" || bad "calls: $(calls)"
    grep -q '^wl wlcp-[0-9]\{12\} card=' "$U/carplaymaps/INSTALLED" && ok "register: wl with WL's version" || bad "register wl: $(grep '^wl ' "$U/carplaymaps/INSTALLED")"
    [ -f "$W/unit/mnt/app/wlcp/bt/wlcpd" ] && ok "WL files there (by wlcp.sh)" || bad "WL not installed"
    if [ "${PMCP_WL_PART:-all}" != rest ]; then   # PMCP_WL_PART=files | rest: the two halves side by side (same total)
    # the two files the generic WL reads from us (contract 2026-12-23; the text agreed with WL is test/fixtures/second-screen.conf)
    WLP="$W/unit/mnt/persist/wlcp"; WLF="$W/unit/ramdisk/wl-files.log"; _sum=$(cksum < "$T/fixtures/second-screen.conf")
    wl_two() { cmp -s "$WLP/second-screen.conf" "$T/fixtures/second-screen.conf" && [ "$(od -An -c "$WLP/ext-disabled.path" | tr -d ' \n')" = '/mnt/persist/pmcp/DISABLED\n' ]; }
    wl_atcall() { [ "$(tail -1 "$WLF")" = "wl-install $_sum /mnt/persist/pmcp/DISABLED" ]; }
    wl_two && ok "WL's two files byte for byte" || bad "WL files: $(ls "$WLP")"
    wl_atcall && ok "both were there before wl-install ran" || bad "at wl-install: $(cat "$WLF")"
    ls "$WLP" | grep -q pmcp-new && bad "staging copies left" || ok "no staging copies left"
    run status-details; rc_is 0; expect_out "^WL AID map file: ok$" "Status details: AID map file"; expect_out "^WL rescue switch file: ok$" "Status details: switch file"
    # an update from a WL without them; damaged ones; the user's switches stay
    rm -f "$WLP/second-screen.conf" "$WLP/ext-disabled.path"; echo keep > "$WLP/BT_CLIENT_ON"
    run status-details; expect_out "^WL AID map file: missing$" "Status details: missing"
    wl_iall; rc_is 0; wl_two && wl_atcall && [ "$(cat "$WLP/BT_CLIENT_ON")" = keep ] && ok "update from a WL without the files: both written first, switches kept" || bad "update: $(cat "$WLF")"
    printf 'alt_enable = no\r\n' > "$WLP/second-screen.conf"; : > "$WLP/ext-disabled.path"
    run status-details; expect_out "^WL AID map file: not this card's$" "Status details: damaged"
    wl_again() { if [ $JOINT = yes ]; then run pkg-install wl; else wl_iall; fi; }   # release cards have no pkg-install
    wl_again; rc_is 0; wl_two && wl_atcall && ok "WL install again: damaged files replaced first" || bad "WL install again: $(cat "$WLF")"
    # a file that cannot be written (a directory in its place): no WL install, CarPlay stays installed
    for _wn in second-screen.conf ext-disabled.path; do
        rm -f "$WLP/$_wn"; mkdir "$WLP/$_wn"; : > "$WLP/$_wn/x"; rm -f "$WLC"; wl_iall; rc_is 0
        expect_out "PMCP_WL_FAIL=PMCP_COULD_NOT_WRITE_$_wn" "$_wn not writable: says so"
        [ -z "$(calls)" ] && [ -s "$U/carplaymaps/HMI_BOOT" ] && ok "$_wn not writable: wl-install not run, CarPlay installed" || bad "$_wn: calls $(calls)"
        rm -rf "$WLP/$_wn"
    done
    wl_again; rc_is 0; wl_two && ok "both there again" || bad "not written again"
    rm -f "$WLC"; fails wl-uninstall; run restore; rc_is 1; fails ""
    wl_two && ok "WL uninstall failed: its two files stay" || bad "files gone though WL stays"
    # the user's WL switch is the one file that stays: checked, then taken out of the comparison with the factory tree
    run restore; rc_is 0; [ "$(cat "$WLP/BT_CLIENT_ON" 2>/dev/null)" = keep ] && ok "Remove everything: WL's own switch stays" || bad "WL switch gone"
    [ ! -e "$WLP/second-screen.conf" ] && [ ! -e "$WLP/ext-disabled.path" ] && ok "Remove everything: our two files gone" || bad "left: $(ls "$WLP")"
    rm -f "$WLP/BT_CLIENT_ON"; snapshot "$W/unit" | grep -v '/ramdisk/' > "$W/snap"; echo "$factory" | diff - "$W/snap" > "$W/snap.diff" && ok "after it: the exact factory tree" || bad "tree differs: $(head -5 "$W/snap.diff")"
    if [ "${PMCP_WL_PART:-all}" = files ]; then unset PMCP_TEST_KSH; return 0; fi
    start_unit; wl_iall; rc_is 0
    fi
    rm -f "$WLC"
    wl_iall; rc_is 0
    [ "$(calls)" = "wl-install " ] && ok "Install all over an install: the inner restore leaves WL alone, then wl-install" || bad "calls: $(calls)"
    rm -f "$WLC"
    fails wl-install; wl_iall; rc_is 0; fails ""
    expect_out "PMCP_WL_FAIL=FAKE_wl-install" "WL failure shown"
    grep -q '^wl unsure failed=wlcp-' "$U/carplaymaps/INSTALLED" && grep -q '^aa ' "$U/carplaymaps/INSTALLED" \
        && ok "WL failure: register wl unsure, the packages before it recorded" || bad "register after WL failure: $(tr '\n' '|' < "$U/carplaymaps/INSTALLED")"
    expect_out "BUT wireless CarPlay NOT installed" "Install all: CarPlay done, WL not"
    expect_out "^Restart the unit" "trial instructions still shown"
    [ -s "$U/carplaymaps/HMI_BOOT" ] && ok "WL failure: CarPlay set stays installed" || bad "WL failure undid CarPlay"
    rm -f "$WLC"; run status; rc_is 0
    expect_out "^WL: wlcp-[0-9]\{12\} - not running$" "Status: WL's version, not running (no wlcpd pid file)"
    expect_out "^  WL: not running$" "Status: WL not running is a problem line"
    [ ! -e "$WLC" ] && ok "Status does not run wlcp.sh (WL's own status is on WL's screen)" || bad "Status called wlcp.sh: $(calls)"
    mkdir -p "$W/unit/ramdisk/wlcp"; echo 4242 > "$W/unit/ramdisk/wlcp/wlcpd.pid"
    run status; expect_out "^WL: wlcp-[0-9]\{12\} - running$" "Status: WL running (wlcpd pid file)"
    grep -q "^  WL: not running$" "$W/out" && bad "WL running still a problem" || ok "WL running: no WL problem line"
    rm -f "$W/unit/ramdisk/wlcp/wlcpd.pid"
    rm -f "$WLC"; run status-details; rc_is 0
    grep -q "WLCP_STATUS_OK\|wl: WL: on" "$W/out" && bad "Status details passes WL's status through" || ok "Status details: no WL passthrough"
    [ ! -e "$WLC" ] && ok "Status details does not run wlcp.sh" || bad "Status details called wlcp.sh: $(calls)"
    if [ $JOINT = yes ]; then
        # pkg-install wl failing: the register says wl unsure failed=<version>, as Install all does
        fails wl-install; run pkg-install wl; rc_is 1; fails ""
        grep -q '^wl unsure failed=wlcp-' "$U/carplaymaps/INSTALLED" && ok "pkg-install wl failing: register wl unsure failed=" \
            || bad "register after pkg-install wl failure: $(tr '\n' '|' < "$U/carplaymaps/INSTALLED")"
        # Remove everything: a saved factory displaymanager.json that does not verify refuses BEFORE WL goes
        _dmj="$W/unit/mnt/system/etc/eso/production/displaymanager.json"; cp "$_dmj" "$W/dmj.factory"
        cp "$_dmj" "$U/carplaymaps/rollback/displaymanager.json"; printf x >> "$U/carplaymaps/rollback/displaymanager.json"; printf y >> "$_dmj"
        rm -f "$WLC"; run restore; rc_is 1
        expect_out "SAVED_FACTORY_DM_JSON" "Remove everything: bad saved displaymanager.json refused"
        [ -z "$(calls)" ] && ok "bad saved displaymanager.json: refused before wl-uninstall" || bad "calls: $(calls)"
        cp "$W/dmj.factory" "$_dmj"; rm -f "$U/carplaymaps/rollback/displaymanager.json"
    fi
    # 2.2.2: the RC rescue button "WL dnsmasq authoritative off" is gone (WL sets DNSMASQ_AUTH_OFF on every install itself)
    ls "$W/sd/menu" | grep -q '^wl-dnsmasq' && bad "a CP dnsmasq button left" || ok "no CP dnsmasq button (2.2.2)"
    # CP's own menu: no such text. The joint card also carries WL's own screen file (wl-screen.json, its own esd entries
    # with scripts under wlcp/menu/): a WL dnsmasq button there is WL's, legitimate, so only entries outside wlcp/menu/ count.
    _dn=$(awk '/^ *value /{v=$0} /^ *label .*WL dnsmasq authoritative/{ if (v !~ /\/wlcp\/menu\//) print }' "$SDB/esd/"*.esd)
    [ -z "$_dn" ] && ok "menu: no CP WL dnsmasq text" || bad "menu still names the WL dnsmasq button"
    rm -f "$WLC"; run wl-dnsmasq-auth-off; rc_is 1; expect_out "UNKNOWN_ACTION_wl-dnsmasq-auth-off" "pmcp.sh wl-dnsmasq-auth-off is gone"
    [ ! -e "$WLC" ] && ok "wlcp.sh not called for it" || bad "calls: $(calls)"
    mkdir -p "$W/unit/mnt/ota/pmcp/logs"; echo x > "$W/unit/mnt/ota/pmcp/logs/bridge.log"
    rm -f "$WLC"; fails logs-clear; run log-clear; rc_is 1; fails ""
    expect_out "LOG_CLEAR_WL_FAILED_FAKE_logs-clear" "log-clear: WL failure stops"
    [ -f "$W/unit/mnt/ota/pmcp/logs/bridge.log" ] && ok "log-clear: WL failure, CP logs untouched" || bad "CP logs gone after WL failure"
    rm -f "$WLC"; run log-clear; rc_is 0
    [ "$(calls)" = "logs-clear " ] && [ ! -e "$W/unit/mnt/ota/pmcp/logs/bridge.log" ] && ok "log-clear: WL's logs-clear, then CP logs" || bad "log-clear: $(calls)"
    rm -f "$WLC"; fails wl-uninstall; run restore; rc_is 1; fails ""
    expect_out "WL_UNINSTALL_FAILED_FAKE_wl-uninstall" "Remove everything: WL failure stops"
    [ -s "$U/carplaymaps/HMI_BOOT" ] && ok "Remove everything: WL failure, CarPlay untouched" || bad "CarPlay changed after WL failure"
    rm -f "$WLC"
    restore_exact "Remove everything: WL off first, then the exact factory tree"
    [ "$(calls)" = "wl-uninstall " ] && [ ! -e "$W/unit/mnt/app/wlcp/bt/wlcpd" ] && ok "Remove everything: wlcp.sh wl-uninstall" || bad "calls: $(calls)"
    # a unit with WL only (CarPlay map not installed): Remove everything takes WL off and stops there
    start_unit; mkdir -p "$W/unit/mnt/app/wlcp/bt" "$W/unit/mnt/persist/pmcp"; touch "$W/unit/mnt/persist/pmcp/DISABLED"   # after the rescue card
    run restore; rc_is 0
    expect_out "PMCP_RESTORE_OK (wireless CarPlay removed" "WL only: Remove everything OK"
    [ ! -e "$W/unit/mnt/persist/pmcp" ] && ok "WL only: the rescue card's DISABLED goes too" || bad "DISABLED left"
    # a changed wlcp.sh on the card: Install all stops at its payload check, nothing changed
    start_unit; echo "# changed" >> "$WLSH"
    wl_iall; rc_is 0
    expect_out "PMCP_FAIL=" "changed wlcp.sh: Install all refused"
    [ ! -e "$U/carplaymaps" ] && [ ! -e "$WLC" ] && ok "changed wlcp.sh: nothing installed, wlcp.sh never run" || bad "changed wlcp.sh: something ran"
    unset PMCP_TEST_KSH
}

for SH in "$@"; do
    echo "=== shell: $SH"
    rm -f "$W/noexec"
    U="$W/unit/mnt/app"

    if [ "${PMCP_TEST_SCOPE:-all}" = wl ]; then
        wl_join_tests
        continue
    fi
    if [ "${PMCP_TEST_SCOPE:-all}" != speedlimit ]; then
    if want 0; then   # section [0]
    echo "[0] firmware profiles (scripts/profile.py)"
    PP="$PROJ/scripts/profile.py"
    prof() { python3 -I "$PP" "$@" > "$W/pout" 2>&1; echo $? > "$W/prc"; }
    prof_is() { [ "$(cat "$W/prc")" = "$1" ] && ok "$2" || { bad "$2 (exit $(cat "$W/prc"), wanted $1)"; sed 's/^/       | /' "$W/pout" | tail -3; }; }
    prof validate; prof_is 0 "every profile validates"
    grep -qx "ok $PMCP_PROFILE" "$W/pout" && ok "validate lists $PMCP_PROFILE" || bad "validate output: $(cat "$W/pout")"
    prof detect "$(pf train)" "$(pf mu)"; prof_is 0 "detect: train and MU of $PMCP_PROFILE"
    [ "$(cat "$W/pout")" = "$PMCP_PROFILE" ] && ok "detect names $PMCP_PROFILE" || bad "detect printed: $(cat "$W/pout")"
    prof detect MHI2_XX_VWG13_P0000 "$(pf mu)"; prof_is 1 "detect: unknown train is an error"
    grep -q "no single profile" "$W/pout" && ok "unknown train: readable message" || bad "unknown train message: $(cat "$W/pout")"
    prof detect "$(pf train)" 9999; prof_is 1 "detect: known train, unknown MU is an error"
    prof detect MHI2_US_VWG13_P3662 1418; prof_is 1 "detect: MU1418 (no profile yet) is an error"
    prof detect "" ""; prof_is 1 "detect: empty train and MU is an error"
    prof get NOPE train; prof_is 1 "get: unknown profile is an error"
    prof get mu1161 train; prof_is 1 "get: a lower-case id is an error"
    prof get "$PMCP_PROFILE" no.such.key; prof_is 1 "get: unknown key is an error"
    prof pins "$PMCP_PROFILE"; prof_is 0 "pins"
    [ "$(wc -l < "$W/pout" | tr -d ' ')" = 7 ] && [ "$(sed -n 1p "$W/pout" | cut -d' ' -f1)" = "$(pf lsd_jxe.file)" ] && ok "pins: lsd.jxe and the six stock files" || bad "pins: $(cat "$W/pout")"
    # the pinned backup files really are what the profile says (the build and install.sh trust these)
    pins_bad=0
    while read -r rel want; do
        [ "$(h "$BKROOT/$rel")" = "$want" ] || { pins_bad=1; echo "       | backup file differs from its pin: $rel"; }
    done < "$W/pout"
    [ $pins_bad = 0 ] && ok "backup files match the profile pins" || bad "backup files differ from the profile pins"
    # a broken profile is refused: work on a copy of scripts/profile.py and the profile (profile.py reads profiles/ next to it)
    cat > "$W/mut.py" <<'PY'
import json, sys
path, expr = sys.argv[1], sys.argv[2]
d = json.load(open(path))
exec(expr)
json.dump(d, open(path, "w"))
PY
    pt_fresh() {
        rm -rf "$W/pt"; mkdir -p "$W/pt/scripts" "$W/pt/profiles"
        cp "$PP" "$W/pt/scripts/profile.py"; cp -R "$PROJ/profiles/$PMCP_PROFILE" "$W/pt/profiles/"
    }
    pt_mut() { python3 -I "$W/mut.py" "$W/pt/profiles/$PMCP_PROFILE/$1" "$2"; }
    pt_refused() {   # LABEL FILE EXPR: validate must fail on the mutated copy
        pt_fresh; pt_mut "$2" "$3"; python3 -I "$W/pt/scripts/profile.py" validate > "$W/pout" 2>&1; echo $? > "$W/prc"
        [ "$(cat "$W/prc")" != 0 ] && grep -q "^profile: " "$W/pout" && ok "refused: $1" || { bad "not refused: $1 ($(cat "$W/pout" | tail -1))"; }
    }
    pt_fresh; python3 -I "$W/pt/scripts/profile.py" validate > "$W/pout" 2>&1 && ok "control: an unmodified copy validates" || bad "control copy: $(cat "$W/pout")"
    pt_refused "stock hash in capitals" profile.json 'd["stock"]["LSD"][1] = d["stock"]["LSD"][1].upper()'
    pt_refused "stock hash too short" profile.json 'd["stock"]["DIO"][1] = d["stock"]["DIO"][1][:63]'
    pt_refused "stock hash not hex" profile.json 'd["stock"]["GAL"][1] = "z" * 64'
    pt_refused "lsd_jxe hash too short" profile.json 'd["lsd_jxe"]["sha256"] = d["lsd_jxe"]["sha256"][:40]'
    pt_refused "lsd.jar hash wrong" profile.json 'd["lsd_jar_sha256"][0] = "00"'
    pt_refused "empty lsd.jar hash list" profile.json 'd["lsd_jar_sha256"] = []'
    pt_refused "rg driver hash wrong" profile.json 'd["rg_driver_in_sha256"] = "x"'
    pt_refused "size not a number" profile.json 'd["stock"]["LSD"][2] = "16567"'
    pt_refused "size zero" profile.json 'd["lsd_jxe"]["size"] = 0'
    pt_refused "unknown key" profile.json 'd["surprise"] = 1'
    pt_refused "missing key (packages)" profile.json 'del d["packages"]'
    pt_refused "missing key (mu)" profile.json 'del d["mu"]'
    pt_refused "schema 2" profile.json 'd["schema"] = 2'
    pt_refused "id differs from the directory" profile.json 'd["id"] = "MU9999"'
    pt_refused "unknown package" profile.json 'd["packages"].append("zz")'
    pt_refused "package twice" profile.json 'd["packages"].append(d["packages"][0])'
    pt_refused "stock path with .." profile.json 'd["stock"]["LSD"][0] = "../x"'
    pt_refused "absolute stock path" profile.json 'd["stock"]["LSD"][0] = "/x"'
    pt_refused "stock key missing" profile.json 'del d["stock"]["GAL"]'
    pt_refused "lsd.sh state list without stock first" profile.json 'd["lsd_sh_states"] = ["toolbox_nai"]'
    pt_refused "bad version_tag" profile.json 'd["version_tag"] = "MU 1"'
    pt_refused "bad mathsls commit" profile.json 'd["mathsls_commit"] = "abc"'
    # review 2026-11-12: values that reach pmcp.sh or a path must be exactly shaped
    pt_refused "cluster with shell text" profile.json 'd["cluster"] = "791\"; touch /tmp/x; \""'
    pt_refused "version_tag with a final newline" profile.json 'd["version_tag"] += "\n"'
    pt_refused "mu with a final newline" profile.json 'd["mu"] += "\n"'
    pt_refused "appimg absolute" profile.json 'd["appimg"] = "/etc"'
    pt_refused "@system path escaping to /" profile.json 'd["stock"]["IAP2CFG"][0] = "@system//etc/x"'
    pt_refused "backup_dir not MU<mu>" profile.json 'd["backup_dir"] = "MU0000"'
    pt_refused "duplicate jar pin" profile.json 'd["lsd_jar_sha256"].append(d["lsd_jar_sha256"][0])'
    pt_refused "empty package list" profile.json 'd["packages"] = []'
    # A251: no list of earlier cards' files (history.json is gone): the profile alone validates
    [ ! -e "$T/../../profiles/$PMCP_PROFILE/history.json" ] && ok "no history.json (no list of earlier cards' files)" || bad "history.json left"
    ! grep -q 'LSD_KNOWN\|RG_KNOWN\|JAVA_RENAMED\|MOST_KNOWN' "$SDB/pmcp/pmcp.sh" && ok "pmcp.sh has no list of earlier files" || bad "pmcp.sh still lists earlier files"
    pt_fresh; echo '{' > "$W/pt/profiles/$PMCP_PROFILE/profile.json"; python3 -I "$W/pt/scripts/profile.py" validate > "$W/pout" 2>&1; echo $? > "$W/prc"
    prof_is 1 "refused: profile.json is not JSON"
    # two profiles with the same train and MU: detect must not pick one; with a different MU it tells them apart
    pt_fresh; cp -R "$W/pt/profiles/$PMCP_PROFILE" "$W/pt/profiles/MU9999"; python3 -I "$W/mut.py" "$W/pt/profiles/MU9999/profile.json" 'd["id"] = "MU9999"'
    python3 -I "$W/pt/scripts/profile.py" detect "$(pf train)" "$(pf mu)" > "$W/pout" 2>&1; echo $? > "$W/prc"
    prof_is 1 "detect: two profiles with the same train and MU is an error"
    python3 -I "$W/mut.py" "$W/pt/profiles/MU9999/profile.json" 'd["mu"] = "9999"; d["backup_dir"] = "MU9999"'
    python3 -I "$W/pt/scripts/profile.py" detect "$(pf train)" 9999 > "$W/pout" 2>&1; echo $? > "$W/prc"
    prof_is 0 "detect: a profile with another MU is found by its own MU"
    [ "$(cat "$W/pout")" = MU9999 ] && ok "detect names MU9999" || bad "detect printed: $(cat "$W/pout")"
    python3 -I "$W/pt/scripts/profile.py" detect "$(pf train)" "$(pf mu)" > "$W/pout" 2>&1; [ "$(cat "$W/pout")" = "$PMCP_PROFILE" ] && ok "detect still names $PMCP_PROFILE" || bad "detect printed: $(cat "$W/pout")"
    # the card builder refuses an unknown profile before it writes anything
    PMCP_PROFILE=NOPE python3 -I "$PROJ/installer/build_sd.py" "$W/nobuild" > "$W/pout" 2>&1; echo $? > "$W/prc"
    prof_is 1 "build_sd.py: unknown profile refused"
    [ ! -e "$W/nobuild" ] && ok "build_sd.py wrote nothing" || bad "build_sd.py created $W/nobuild"
    rm -rf "$W/pt" "$W/nobuild"
    fi   # [0]

    if want 1; then   # section [1]
    echo "[1] verify on factory unit"
    fresh_unit; before=$(snapshot "$W/unit")
    run verify; rc_is 0; expect_out "PMCP_VERIFY_OK state=STOCK" "state STOCK"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "verify wrote nothing to the unit" || bad "verify changed the unit"
    fi   # [1]

    if want 2 1; then   # section [2], needs 1
    echo "[2] unknown variant refused before any write"
    run install nonsense; rc_is 1; expect_out "PMCP_FAIL=UNKNOWN_VARIANT_nonsense" "unknown variant"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "unit changed"
    fi   # [2]

    if want 2b 2; then   # section [2b], needs 2
    echo "[2b] Java actions: no unlock file needed, but they need stage A"
    run java-on nai; rc_is 1; expect_out "JAVA_NEEDS_STAGE_A_STATE_STOCK" "needs stage A"
    grep -q "STAGE_B_LOCKED" "$W/out" && bad "Java still locked" || ok "no lock without an unlock file"
    run java-on nonsense; rc_is 1; expect_out "UNKNOWN_JAVA_PACKAGE_nonsense" "unknown package"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "unit changed"
    fi   # [2b]

    if want 3 2b; then   # section [3], needs 2b
    echo "[3] install map-clean (stage A: video only)"
    run install map-clean; rc_is 0; expect_out "PMCP_INSTALL_OK stage=A variant=map-clean" "install ok"
    [ "$(h "$U/eso/hmi/lsd/lsd.sh")" = $STOCK_LSD ] && ok "lsd.sh still factory" || bad "lsd.sh changed in stage A"
    [ ! -e "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar" ] && ok "no NAI jar in stage A" || bad "NAI jar in stage A"
    [ "$(h "$U/eso/bin/apps/dio_manager")" = "$WR_LIVE" ] && ok "dio_manager is this card's default wrapper" || bad "dio_manager"
    [ "$(h "$U/carplaymaps/stock_first/dio_manager.real")" = 609e42723ab3e36c7be5ceade81e03672ba4acd251f8eeb8b100e074aaf3c250 ] && ok "factory dio saved" || bad "factory dio copy"
    [ "$(h "$U/carplaymaps/core.so")" = c5f4870427d6d24bf78908497beb27e4e881d64374b58c564e7395d809efe2f4 ] && ok "core.so map-clean" || bad "core.so"
    [ -e "$U/carplaymaps/CLUSTER_AUTO_ENABLE" ] && ok "auto-enable marker" || bad "marker"
    [ "$(h "$U/carplaymaps/FLAGS")" = "$(msha CP_FLAGS)" ] && [ -r "$U/carplaymaps/FLAGS" ] && [ ! -x "$U/carplaymaps/FLAGS" ] \
        && ok "CP flag list carplaymaps/FLAGS, this card's, 644" || bad "carplaymaps/FLAGS $(ls -l "$U/carplaymaps/FLAGS" 2>&1)"
    ls -a "$U" | grep -q '^\.carplaymaps-new' && bad "staging dir left behind" || ok "no staging leftovers"
    run status-details; expect_out "Unit state: VIDEO" "state VIDEO"
    fi   # [3]

    if want 3b 3; then   # section [3b], needs 3
    echo "[3b] java-on nai, confirm, retry"
    run java-on nai; rc_is 0; expect_out "PMCP_JAVA_ON_OK package=nai set=$NAI" "java-on ok"
    [ "$(h "$U/eso/hmi/lsd/lsd.sh")" = "$LSD_JAVA" ] && ok "lsd.sh has the pmcp block" || bad "lsd.sh"
    [ "$(h "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar")" = $NAI_SHA ] && ok "NAI jar" || bad "NAI jar"
    [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$NAI NavActiveIgnore.jar" ] && ok "HMI_BOOT = set id + JARs" || bad "HMI_BOOT: $(cat "$U/carplaymaps/HMI_BOOT")"
    run status-details; expect_out "Unit state: JAVA" "state JAVA"
    run java-on nai; rc_is 1; expect_out "JAVA_PACKAGE_ALREADY_ON_nai" "second java-on refused"
    run java-confirm; rc_is 1; expect_out "NO_TRIAL_BOOT_YET_FOR_SET" "confirm before any boot refused"
    # review 1, finding 2: confirm only during the trial boot of this set
    o=$(unit_boot); [ "$o" = "boot=trial set=$NAI jars=/X/lsd/jars/NavActiveIgnore.jar" ] && ok "boot 1: trial" || bad "boot 1: $o"
    o=$(unit_boot); [ "$o" = "boot=no set=$NAI jars=" ] && ok "boot 2 without confirm: factory" || bad "boot 2: $o"
    run java-confirm; rc_is 1; expect_out "NOT_IN_TRIAL_BOOT_OF_THIS_SET" "confirm on the factory boot after an unconfirmed trial refused"
    o=$(unit_boot); [ "$o" = "boot=no set=$NAI jars=" ] && ok "still factory (nothing confirmed)" || bad "boot 3: $o"
    run java-retry; rc_is 0; [ ! -e "$W/unit/mnt/persist/pmcp/trial.$NAI" ] && ok "retry clears trial" || bad "trial left"
    o=$(unit_boot); [ "$o" = "boot=trial set=$NAI jars=/X/lsd/jars/NavActiveIgnore.jar" ] && ok "after retry: trial again" || bad "retry boot: $o"
    o=$(unit_boot swdl); [ "$o" = "boot=no set= jars=" ] && ok "update mode (RUN_MODE=swdl): block loads nothing" || bad "swdl boot: $o"
    run java-confirm; rc_is 1; expect_out "NOT_IN_TRIAL_BOOT_OF_THIS_SET" "update-mode boot cleared last-boot: no confirm"
    o=$(unit_boot); [ "$o" = "boot=no set=$NAI jars=" ] && ok "trial used up" || bad "boot: $o"
    run java-retry; rc_is 0; o=$(unit_boot); [ "$o" = "boot=trial set=$NAI jars=/X/lsd/jars/NavActiveIgnore.jar" ] && ok "trial again" || bad "boot: $o"
    run java-confirm; rc_is 0; expect_out "PMCP_JAVA_CONFIRM_OK set=$NAI" "confirm during the trial boot"
    [ -e "$W/unit/mnt/persist/pmcp/ok.$NAI" ] && ok "ok marker" || bad "ok marker"
    run java-confirm; rc_is 1; expect_out "SET_ALREADY_CONFIRMED" "second confirm refused"
    o=$(unit_boot); [ "$o" = "boot=yes set=$NAI jars=/X/lsd/jars/NavActiveIgnore.jar" ] && ok "confirmed set loads on every boot" || bad "boot: $o"
    touch "$W/unit/mnt/persist/pmcp/DISABLED"; o=$(unit_boot); [ "$o" = "boot=no set= jars=" ] && ok "DISABLED: factory boot" || bad "DISABLED boot: $o"
    run java-confirm; rc_is 1; expect_out "JAVA_DISABLED_BY_RESCUE_CARD" "confirm refused while DISABLED"
    rm "$W/unit/mnt/persist/pmcp/DISABLED"
    run java-retry; rc_is 0; [ ! -e "$W/unit/mnt/persist/pmcp/trial.$NAI" ] && ok "retry clears trial" || bad "trial left"
    [ -z "$(find "$U" -name '*.pmcp-*')" ] && ok "no .pmcp-* leftovers" || bad "leftovers: $(find "$U" -name '*.pmcp-*')"
    fi   # [3b]

    if want 3c 3b; then   # section [3c], needs 3b
    echo "[3c] java-off nai back to stage A, then on again"
    run java-off nai; rc_is 0; expect_out "PMCP_JAVA_OFF_OK" "java-off ok"
    [ "$(h "$U/eso/hmi/lsd/lsd.sh")" = $STOCK_LSD ] && ok "lsd.sh factory again" || bad "lsd.sh"
    [ ! -e "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar" ] && ok "NAI jar removed" || bad "NAI jar left"
    run status-details; expect_out "Unit state: VIDEO" "back to VIDEO"
    run java-off nai; rc_is 1; expect_out "JAVA_OFF_NEEDS_JAVA_STATE_VIDEO" "java-off on VIDEO refused"
    run java-on nai; rc_is 0
    installed=$(snapshot "$W/unit")
    fi   # [3c]

    if want 3d 3c; then   # section [3d], needs 3c
    echo "[3d] two Java packages: order, set id, removing one keeps the other"
    run java-on np; rc_is 0; expect_out "set=$NAI+$NP" "set id for nai+np"
    [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$NAI+$NP NavActiveIgnore.jar $NPF" ] && ok "HMI_BOOT in catalog order" || bad "HMI_BOOT: $(cat "$U/carplaymaps/HMI_BOOT")"
    # regression (2026-10-21): a helper overwrote the caller's "f", so the np JAR was staged as NavActiveIgnore.jar
    [ "$(h "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar")" = $NAI_SHA ] && [ "$(h "$U/eso/hmi/lsd/jars/$NPF")" = $NP_SHA ] \
        && ok "each JAR under its own name with its own hash" || bad "JAR names/hashes mixed up"
    run java-off nai; rc_is 0
    [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$NP $NPF" ] && [ ! -e "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar" ] && ok "nai off, np stays" || bad "after nai off"
    [ "$(h "$U/eso/hmi/lsd/lsd.sh")" = "$LSD_JAVA" ] && ok "lsd.sh keeps the block while a package is on" || bad "lsd.sh"
    run status-details; expect_out "Unit state: JAVA" "still JAVA"
    run java-on nai; rc_is 0; expect_out "set=$NAI+$NP" "same set id again (catalog order)"
    installed=$(snapshot "$W/unit")
    fi   # [3d]

    if want 3e 3d; then   # section [3e], needs 3d
    echo "[3e] route guidance (package E): system part and Java package"
    run java-on rg; rc_is 1; expect_out "JAVA_RG_NEEDS_RG_SYSTEM_ON" "java rg refused without RG system"
    run rg-system-on; rc_is 0; expect_out "PMCP_RG_SYSTEM_ON_OK" "rg-system-on ok"
    [ "$(h "$U/armle/lib/dll/ipod-drvr-iap2.so")" = 519ea3c5ba08427ea20d62817747af390ac7256bad447da5fcfda388d10b9ed3 ] && ok "patched driver active" || bad "driver"
    [ "$(h "$W/unit/mnt/system/etc/mm/iap2.cfg")" = c61407d9c6cd0d2529afedad0c9a120d5da5a504739e273bbb3dbea1e0b9b491 ] && ok "iap2.cfg with [ident]" || bad "cfg"
    run rg-system-on; rc_is 1; expect_out "RG_SYSTEM_ALREADY_ON" "second rg-system-on refused"
    run java-on rg; rc_is 0; expect_out "set=$NAI+$NP+$RG" "set with rg"
    run rg-system-off; rc_is 1; expect_out "TURN_OFF_JAVA_PACKAGE_RG_FIRST" "rg-system-off refused while JAR rg on"
    run status-details; expect_out "Route guidance system: on" "status shows RG on"
    run java-off rg; rc_is 0
    run rg-system-off; rc_is 0; expect_out "PMCP_RG_SYSTEM_OFF_OK" "rg-system-off ok"
    [ "$(h "$U/armle/lib/dll/ipod-drvr-iap2.so")" = 7149a3e75b1b19e89021841759f420a6eced456b6c697a3dd1f0e436abea0b8c ] && ok "factory driver back" || bad "driver not factory"
    [ "$(h "$W/unit/mnt/system/etc/mm/iap2.cfg")" = 1539c79dd415eddeb59ea215c7a9b0ec4be3632fe066be3aefdff11bd19cdf37 ] && ok "factory cfg back" || bad "cfg not factory"
    run rg-system-on; rc_is 0; run java-on rg; rc_is 0
    fi   # [3e]

    if want 3f 3e; then   # section [3f], needs 3e
    echo "[3f] packages F (zoom) and G (day/night)"
    run java-on zoom; rc_is 0
    run java-on dn; rc_is 0; expect_out "set=$NAI+$NP+$RG+$ZOOM+$DN" "all five packages in catalog order"
    [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$NAI+$NP+$RG+$ZOOM+$DN NavActiveIgnore.jar $NPF $RGF $ZOOMF $DNF" ] && ok "HMI_BOOT with five JARs" || bad "HMI_BOOT: $(cat "$U/carplaymaps/HMI_BOOT")"
    run status-details; expect_out "Unit state: JAVA" "JAVA with five packages (set names parsed from HMI_BOOT)"
    run java-off zoom; rc_is 0; [ ! -e "$U/eso/hmi/lsd/jars/$ZOOMF" ] && ok "zoom off" || bad "zoom jar left"
    run java-on zoom; rc_is 0
    installed=$(snapshot "$W/unit")
    fi   # [3f]

    if want 4 3f; then   # section [4], needs 3f
    echo "[4] second install refused"
    run install card-clean; rc_is 1; expect_out "UNIT_NOT_FACTORY_STATE_JAVA" "refused on JAVA"
    [ "$installed" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "unit changed"
    fi   # [4]

    if want 5 4; then   # section [5], needs 4
    echo "[5] switch to card-clean"
    run switch card-clean; rc_is 0; expect_out "PMCP_SWITCH_OK variant=card-clean" "switch ok"
    run switch card-clean; rc_is 1; expect_out "SWITCH_ALREADY_card-clean" "same map again: already, nothing done"
    [ "$(h "$U/carplaymaps/core.so")" = a4054ff9f1e7175ef9365e9f51990eb4ed3c58121ccfe4a6651e039e362552ac ] && ok "core.so card-clean" || bad "core.so after switch"
    run status-details; expect_out "^CP map layout: card-clean$" "status shows variant"
    fi   # [5]

    if want 6 5; then   # section [6], needs 5
    echo "[6] restore (from JAVA + RG system) returns the exact factory tree, other /mnt/persist data kept"
    run restore; rc_is 0; expect_out "PMCP_RESTORE_OK" "restore ok"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "unit byte-identical to factory" || { bad "unit differs from factory"; diff <(echo "$before") <(snapshot "$W/unit") | head; }
    fi   # [6]

    if want 7 6; then   # section [7], needs 6
    echo "[7] restore again refused, nothing changes"
    if [ -n "$WLCARD" ]; then
        # WL-card difference 2 of 3: Remove everything takes WL off first (wlcp.sh wl-uninstall), then STOCK = done
        run restore; rc_is 0; expect_out "PMCP_RESTORE_OK (wireless CarPlay removed; the CarPlay map and Android Auto were not installed)" "WL card: restore on STOCK takes WL off, CarPlay untouched"
    else
        run restore; rc_is 1; expect_out "RESTORE_NEEDS_PMCP_INSTALL_STATE_STOCK" "refused on STOCK"
    fi
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "unit changed"
    fi   # [7]

    if want 8; then   # section [8]
    echo "[8] corrupted payload byte: refused before any write"
    fresh_unit; before=$(snapshot "$W/unit")
    printf 'X' | dd of="$W/sd/payload/common/libCarPlayPairingCore.so" bs=1 seek=4096 conv=notrunc 2>/dev/null
    run install map-clean; rc_is 1; expect_out "HASH_MISMATCH_PAIR_CORE" "corruption detected"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "unit changed"
    fi   # [8]

    if want 9; then   # section [9]
    echo "[9] corrupted gawk self test: refused"
    fresh_unit
    printf 'Y' | dd of="$W/sd/bin/selftest.bin" bs=1 seek=10 conv=notrunc 2>/dev/null
    run verify; rc_is 1; expect_out "HASH_MISMATCH_SELFTEST" "self test catches it"
    fi   # [9]

    if want 9b; then   # section [9b]
    echo "[9b] GEM runs us with a UTF-8 locale (unit 2026-10-23): pmcp.sh forces C, hashes still right"
    fresh_unit
    LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 LC_CTYPE=en_US.UTF-8 run verify; rc_is 0; expect_out "PMCP_VERIFY_OK state=STOCK" "verify ok under UTF-8"
    o=$(LC_ALL=en_US.UTF-8 "$PMCP_TEST_GAWK" -f "$W/sd/bin/sha256.awk" "$W/sd/bin/selftest.bin" 2>/dev/null)
    [ -z "$o" ] && ok "sha256.awk prints no hash when its byte table is broken" || bad "sha256.awk printed '$o' under UTF-8"
    fi   # [9b]

    if want 9c; then   # section [9c]
    echo "[9c] log not writable (SD read-only in GEM, no gem.log): warning only, actions still run"
    fresh_unit; echo x > "$W/unit/sdlog"
    PMCP_TEST_GEMLOG="$W/unit/sdlog/gem.log" run install map-clean; rc_is 0; expect_out "PMCP_WARN=NO_LOG_WRITABLE" "install warns"; expect_out "PMCP_INSTALL_OK" "install still runs"
    fresh_unit; echo x > "$W/unit/sdlog"
    PMCP_TEST_GEMLOG="$W/unit/sdlog/gem.log" run verify; rc_is 0; expect_out "PMCP_WARN=NO_LOG_WRITABLE" "verify warns"; expect_out "PMCP_VERIFY_OK" "verify still runs"
    fresh_unit; echo x > "$W/unit/sdlog"
    run verify; rc_is 0; ! grep -q "PMCP_WARN" "$W/out" && ok "SD read-only but gem.log writable: no warning" || bad "warned with gem.log"
    rm -f "$W/unit/sdlog"
    fi   # [9c]

    if want 10; then   # section [10]
    echo "[10] not $PMCP_PROFILE (lsd.jxe size)"
    BADSIZE=$((JXE_SIZE + 10232))
    fresh_unit; rm "$W/unit/ifs/lsd.jxe"; truncate -s $BADSIZE "$W/unit/ifs/lsd.jxe"
    run install map-clean; rc_is 1; expect_out "NOT_${PMCP_PROFILE}_LSD_JXE_SIZE_$BADSIZE" "size gate"
    fi   # [10]

    if want 11; then   # section [11]
    echo "[11] modified factory lsd.sh: refused"
    fresh_unit; echo "# local edit" >> "$W/unit/mnt/app/eso/hmi/lsd/lsd.sh"; before=$(snapshot "$W/unit")
    run install map-clean; rc_is 1; expect_out "UNIT_NOT_FACTORY_STATE_UNKNOWN" "unknown state"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "unit changed"
    fi   # [11]

    if want 12; then   # section [12]
    echo "[12] another mod present (generic CarPlayNavigationPatch.jar): refused"
    fresh_unit; echo x > "$W/unit/mnt/app/eso/hmi/lsd/jars/CarPlayNavigationPatch.jar"; before=$(snapshot "$W/unit")
    run install map-clean; rc_is 1; expect_out "UNIT_NOT_FACTORY_STATE_UNKNOWN" "other mod detected"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "unit changed"
    fi   # [12]

    if want 13; then   # section [13]
    echo "[13] interrupted state (dio back to factory by hand): PARTIAL, restore completes"
    fresh_unit; factory=$(snapshot "$W/unit")
    run install map-clean; rc_is 0; run java-on nai; rc_is 0
    cp "$BK/eso/bin/apps/dio_manager" "$W/unit/mnt/app/eso/bin/apps/dio_manager"
    run status-details; expect_out "Unit state: PARTIAL" "PARTIAL detected"
    run install map-clean; rc_is 1; expect_out "UNIT_NOT_FACTORY_STATE_PARTIAL" "install refused on PARTIAL"
    run restore; rc_is 0; expect_out "PMCP_RESTORE_OK" "restore from PARTIAL"
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "factory tree after PARTIAL restore" || bad "tree differs"
    fi   # [13]

    if want 13a; then   # section [13a]
    echo "[13a] rescue-card result (factory lsd.sh, JAR gone, DISABLED): VIDEO, java-on again works, restore completes"
    fresh_unit; factory=$(snapshot "$W/unit")
    run install map-clean-l40; rc_is 0; run java-on nai; rc_is 0
    cp "$BK/eso/hmi/lsd/lsd.sh" "$U/eso/hmi/lsd/lsd.sh"; rm "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar"
    mkdir -p "$W/unit/mnt/persist/pmcp"; touch "$W/unit/mnt/persist/pmcp/DISABLED"
    run status-details; expect_out "Unit state: VIDEO" "VIDEO after rescue (video still installed)"
    run java-on nai; rc_is 0; [ ! -e "$W/unit/mnt/persist/pmcp/DISABLED" ] && ok "java-on clears DISABLED" || bad "DISABLED left"
    run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "factory tree after rescue + restore" || bad "tree differs"
    fi   # [13a]

    if want 13b; then   # section [13b]
    echo "[13b] interrupted staging leftovers are cleaned on the next install"
    fresh_unit
    mkdir -p "$W/unit/mnt/app/.carplaymaps-new-999/stock_first"; echo junk > "$W/unit/mnt/app/eso/bin/apps/dio_manager.pmcp-new"
    mkdir -p "$W/unit/mnt/app/.carplaymaps-old-998"; mkdir -p "$W/unit/mnt/persist/pmcp"; touch "$W/unit/mnt/persist/pmcp/ok.$NAI"
    run install map-clean; rc_is 0; expect_out "removing leftover" "leftovers removed"
    [ -z "$(find "$W/unit/mnt/app" -name '.carplaymaps-new-*' -o -name '.carplaymaps-old-*' -o -name '*.pmcp-*')" ] && ok "no leftovers" || bad "leftovers remain"
    [ ! -e "$W/unit/mnt/persist/pmcp" ] && ok "old ok/trial markers removed by install" || bad "old markers kept"
    fi   # [13b]

    if want 13d; then   # section [13d]
    echo "[13d] restore interrupted after carplaymaps was moved away: tool still works"
    fresh_unit; factory=$(snapshot "$W/unit")
    run install map-clean; rc_is 0
    mv "$U/carplaymaps" "$U/.carplaymaps-old-777"; cp "$BK/eso/bin/apps/dio_manager" "$U/eso/bin/apps/dio_manager"
    run status-details; expect_out "Unit state: STOCK" "STOCK with only a leftover dir"
    run install map-clean; rc_is 0; run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit")" ] && [ -z "$(ls -a "$U" | grep carplaymaps)" ] && ok "factory tree, leftover gone" || bad "tree differs"
    fi   # [13d]

    if want 13e; then   # section [13e]
    echo "[13e] verify with an unwritable log dir still checks the payload"
    fresh_unit
    printf 'X' | dd of="$W/sd/payload/common/libCarPlayPairingCore.so" bs=1 seek=4096 conv=notrunc 2>/dev/null
    mkdir -p "$W/unit/sdlog"; chmod 500 "$W/unit/sdlog"
    run verify; rc_is 1; expect_out "HASH_MISMATCH_PAIR_CORE" "corruption found without a log dir"
    grep -q "can't create\|cannot create\|Permission denied" "$W/out" && bad "log redirect errors on screen" || ok "no log redirect noise"
    chmod 700 "$W/unit/sdlog"
    fi   # [13e]

    if want 13c; then   # section [13c]
    echo "[13c] JAR with a wrong hash in the unit: not JAVA, restore still works"
    fresh_unit; factory=$(snapshot "$W/unit")
    run install map-clean; rc_is 0; run java-on nai; rc_is 0
    printf 'Z' | dd of="$U/eso/hmi/lsd/jars/NavActiveIgnore.jar" bs=1 seek=100 conv=notrunc 2>/dev/null
    run status-details; expect_out "Unit state: PARTIAL" "tampered JAR detected"
    run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "factory tree" || bad "tree differs"
    fi   # [13c]

    if want 14; then   # section [14]
    echo "[14] GEM menu: buttons and menu file"
    for m in "$SDB"/pmcp/menu/*.sh; do
        $SH -n "$m" 2>/dev/null || bad "syntax $(basename "$m")"
        if [ "$(basename "$m")" = rglast.sh ]; then
            grep -q '^/bin/ksh /net/mmx/fs/sda0/pmcp/bin/rglast.sh$' "$m" && ! grep -q 'pmcp.sh' "$m" && ok "rglast button runs bin/rglast.sh only" || bad "rglast button"
            continue
        fi
        if [ "$(basename "$m")" = navdiag.sh ]; then
            grep -q '^/bin/ksh /net/mmx/fs/sda0/pmcp/bin/navdiag.sh$' "$m" && ! grep -q 'pmcp.sh' "$m" && ok "navdiag button runs bin/navdiag.sh only" || bad "navdiag button"
            continue
        fi
        if [ "$(basename "$m")" = timeline.sh ]; then
            grep -q '^/bin/ksh /net/mmx/fs/sda0/pmcp/bin/timeline.sh$' "$m" && ! grep -q 'pmcp.sh' "$m" && ok "timeline button runs bin/timeline.sh only" || bad "timeline button"
            continue
        fi
        if [ "$(basename "$m")" = diag.sh ]; then
            grep -q '^/bin/ksh /net/mmx/fs/sda0/pmcp/bin/diag.sh$' "$m" && ! grep -q 'pmcp.sh' "$m" && ok "diag button runs bin/diag.sh only" || bad "diag button"
            continue
        fi
        if [ "$(basename "$m")" = reinstall.sh ]; then
            grep -q "^PLAN=\`/bin/ksh \$PMCP reinstall-plan $MAINV 2>&1\`\$" "$m" && grep -q '^OUT=`/bin/ksh $PMCP restore 2>&1`$' "$m" \
                && grep -q '^PMCP=/net/mmx/fs/sda0/pmcp/pmcp.sh$' "$m" && ok "button 10: plan (read-only), restore, then the plan" || bad "reinstall button"
            continue
        fi
        if [ "$(basename "$m")" = install-all.sh ]; then
            _wls=""; [ -n "$(jsha wl)" ] && _wls="java-on wl|"
            steps=$(ia_steps | tr '\n' '|')
            [ "$steps" = "map-install $MAINV|rg-system-on|java-on nai|java-on np|java-on rg|java-on zoom|java-on dn|java-on ui|${_wls}aa-install|" ] \
                && grep -q '^/bin/ksh $PMCP install-all 2>&1 | while read L; do$' "$m" && grep -q '^PMCP=/net/mmx/fs/sda0/pmcp/pmcp.sh$' "$m" \
                && ok "button 1 Install all: one pmcp.sh run; steps map $MAINV, RG system, nai np rg zoom dn ui${_wls:+ wl}, Android Auto (sl optional)" || bad "install-all: $steps"
            continue
        fi
        if [ "$(basename "$m")" = features-on.sh ]; then
            acts=$(sed -n 's/^for A in \(.*\); do$/\1/p' "$m")
            [ "$acts" = "features-reset_ rg-update_ java-update_ rg-system-on_ java-on_nai java-on_np java-on_rg java-on_zoom java-on_dn java-on_ui" ] && grep -q '^PMCP=/net/mmx/fs/sda0/pmcp/pmcp.sh$' "$m" \
                && ok "button 4: reset of unsupported files, updates, RG system, then nai np rg zoom dn ui (map and AA stay)" || bad "features-on actions: $acts"
            continue
        fi
        args=$(sed -n 's#^/bin/ksh /net/mmx/fs/sda0/pmcp/pmcp.sh ##p' "$m")
        case "$args" in
            verify|status|status-details|takeover-check|restore|confirm|retry|aa-install|cp-log-save|log-clear|"map-install $MAINV"|java-retry|java-confirm|java-update|aa-remove|aa-on|aa-confirm|aa-retry|aa-status|aa-log-save|rg-system-on|rg-system-off|rg-update|speedlimit-status|"speedlimit-mode turnto"|"speedlimit-mode street"|"speedlimit-mode off"|"install "*|"switch "*|"java-on "*|"java-off "*) ;;
            # Bridge status (read-only) on every card with pmcp-most; the teardown shim off/on on every card with the shim
            # (F4, user 2026-12-17: release cards too)
            bridge-status)
                [ -e "$SDB/pmcp/payload/pmcp-most/altscreen-most-bridge" ] || bad "Bridge button without the pmcp-most payload: $args" ;;
            "teardown off"|"teardown on")
                [ -e "$SDB/pmcp/payload/pmcp-most/pmcp-teardown.so" ] || bad "Teardown button without the shim: $args" ;;
            "aa-capture 60"|"aa-capture off"|"aa-regrant on"|"aa-regrant off"|"aa-keepalive on"|"aa-keepalive off"|dm-diag|"dm-path pmcp"|"dm-path factory"|"dm-link drop"|"dm-link make"|flags)
                case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) ;; *) bad "experimental button on a release card: $args" ;; esac ;;
            *) bad "unexpected button command in $(basename "$m"): $args" ;;
        esac
        set -- $args
        case "$1" in
            install|switch) grep -q "^CORE_$2 " <(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh") || bad "variant $2 of $(basename "$m") not in manifest" ;;
            # a package the profile does not have yet keeps its button (it answers "not yet supported")
            java-on|java-off) case " $UNSUP_PKGS " in *" $2 "*) ;; *)
                grep -q "^JAR_$2 " <(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh") || bad "package $2 of $(basename "$m") not in manifest" ;; esac ;;
        esac
    done
    # build-time template blocks (NOAA / UNSUP) are fully resolved: no marker or placeholder left in pmcp.sh
    ! grep -q '#@@\|UNSUP_PKGS\|NOT_YET_SUPPORTED' "$SDB/pmcp/pmcp.sh" || [ -n "$UNSUP_PKGS" ] && ok "pmcp.sh: no template block marker left" || bad "pmcp.sh: template block marker or unsupported-package text in a full-set profile"
    # strict parse, as the unit's ksh reads it: bash 3.2 --posix fails where the unit does (an apostrophe in
    # "${x:-word}" opens a quote there; ksh93 and mksh accept it). Card 5606b961: every button died at pmcp.sh[1844].
    if [ -x /bin/bash ]; then
        _sp=0; for m in "$SDB"/pmcp/pmcp.sh "$SDB"/pmcp/bin/*.sh "$SDB"/pmcp/menu/*.sh; do
            [ -f "$m" ] || continue
            /bin/bash --posix -n "$m" 2>/dev/null || { bad "strict parse (unit ksh): $(basename "$m")"; _sp=1; }
        done
        [ $_sp = 0 ] && ok "strict parse (bash --posix, as the unit's ksh): pmcp.sh, bin, menu"
    fi
    nmenu=$(ls "$SDB"/pmcp/menu/*.sh | wc -l | tr -d ' ')
    nref=$(grep -c '/net/mmx/fs/sda0/pmcp/menu/' "$SDB/esd/Launcher-sda0.esd")
    [ "$nmenu" -gt 20 ] && [ "$nmenu" = "$nref" ] && ok "menu scripts: $nmenu, menu entries: $nref" || bad "menu scripts $nmenu vs entries $nref"
    main=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen   =>M.I.B.<= main/,/^screen pmcp_advanced/p' | grep -o 'menu/[a-z0-9-]*\.sh' | tr '\n' ' ')
    labels=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen   =>M.I.B.<= main/,/^screen pmcp_advanced/p' | awk '/^script/{s=1;next} s&&/^    label/{print substr($0,14,1);s=0}' | tr -d '\n')
    case x in
    *)
    # every card since 2026-11-29 (user): one installer
    if [ "$NO_TRIAL" = 1 ]; then   # release card (user 2026-12-11): no Confirm, no Try again
        [ "$main" = "menu/install-all.sh menu/status.sh menu/restore.sh menu/log-clear.sh " ] \
            && ok "release main screen: 1 install all, 2 status, 3 remove, 4 delete saved logs (no confirm, no try again)" || bad "release main screen: $main"
        [ "$labels" = 1234 ] && ok "release main screen buttons numbered 1-4" || bad "release main numbering: $labels"
        [ ! -e "$SDB/pmcp/menu/confirm.sh" ] && [ ! -e "$SDB/pmcp/menu/retry.sh" ] && [ ! -e "$SDB/pmcp/menu/aa-confirm.sh" ] && [ ! -e "$SDB/pmcp/menu/aa-retry.sh" ] \
            && ok "release card: no confirm/retry scripts" || bad "release card still has confirm/retry scripts"
        ! grep -qi 'trial\|Confirm' <(sed -n '/^screen   =>M.I.B.<= main/,/^screen diagnostics/p' "$SDB/esd/Launcher-sda0.esd") \
            && ok "release main screen: no trial or Confirm text" || bad "release main screen mentions trial/Confirm"
    else
        [ "$main" = "menu/install-all.sh menu/confirm.sh menu/retry.sh menu/status.sh menu/restore.sh menu/log-clear.sh " ] \
            && ok "main screen: 1 install all, 2 confirm, 3 try again, 4 status, 5 remove, 6 delete saved logs" || bad "main screen: $main"
        [ "$labels" = 123456 ] && ok "main screen buttons numbered 1-6" || bad "main numbering: $labels"
    fi
    _b1wl=""; [ -n "$WLCARD" ] && _b1wl=", wireless CarPlay"   # a card with WL's installer (release + WL bundle, or joint)
    grep -q "\"1. Install all: CarPlay map, route guidance, extras, Android Auto$_b1wl (factory first, then everything fresh; reboot after)\"" "$SDB/esd/Launcher-sda0.esd" \
        && ok "release button 1 label" || bad "release button 1 label"
    for _m in map-install aa-install features-on reinstall; do [ ! -e "$SDB/pmcp/menu/$_m.sh" ] || bad "release card still has $_m.sh"; done
    grep -v '^ *#' "$SDB/pmcp/pmcp.sh" | grep -q -E '2\. Install CarPlay|4\. Install additional|8\. Remove everything|5\. Confirm' && bad "release pmcp.sh names buttons of the experimental menu" || ok "release pmcp.sh messages name the release buttons" ;;
    esac
    scr=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen   =>M.I.B.<= main/,$p' | grep '^screen' | tr '\n' '|')
    _xs=""; case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) _xs="screen experimental pmcp_advanced|" ;; esac
    # WL-card difference 3 of 3: the joint card's WL screen (rendered from wlcp/menu/wl-screen.json) last
    [ -n "$WLJOINT" ] && _xs="${_xs}screen WL =>M.I.B.<=|"
    [ "$scr" = "screen   =>M.I.B.<= main|screen pmcp_advanced =>M.I.B.<=|screen diagnostics pmcp_advanced|screen features pmcp_advanced|screen aa_advanced pmcp_advanced|$_xs" ] \
        && ok "screens: =>M.I.B.<= (our main buttons) > pmcp_advanced > diagnostics / features / aa_advanced${_xs:+ / experimental}" || bad "screens: $scr"
    adv=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen pmcp_advanced/,/^screen diagnostics/p' | sed -n 's/^    label   "\([0-9]\)\. \([a-z_]*\):.*/\1 \2/p' | tr '\n' '|')
    case "$adv" in "1 diagnostics|2 features|3 aa_advanced|"|"1 diagnostics|2 features|3 aa_advanced|4 experimental|") ok "pmcp_advanced: one line per screen, in screen order" ;; *) bad "pmcp_advanced lines: $adv" ;; esac
    feat=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen diagnostics/,/^screen features/p' | grep -o 'menu/[a-z0-9-]*\.sh' | tr '\n' ' ')
    # experimental cards (user 2026-12-20): Flags and settings right after Status details; release cards: none
    _fl14=""; case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) _fl14="menu/flags.sh " ;; esac
    case "$feat" in "menu/status-details.sh ${_fl14}menu/diag.sh menu/timeline.sh menu/rglast.sh menu/navdiag.sh menu/cp-log-save.sh "*) ok "diagnostics: Status details first${_fl14:+, Flags and settings}, then diagnostics and the CarPlay log" ;; *) bad "diagnostics: $feat" ;; esac
    if [ -n "$_fl14" ]; then
        grep -q '^    label   "Flags and settings (read-only): every feature flag and config value on the unit"$' <(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd") \
            && grep -q '^/bin/ksh /net/mmx/fs/sda0/pmcp/pmcp.sh flags$' "$SDB/pmcp/menu/flags.sh" && grep -q '^    flags)  *do_flags ;;$' "$SDB/pmcp/pmcp.sh" \
            && ok "exp diagnostics: Flags and settings (read-only) runs pmcp.sh flags" || bad "exp Flags and settings button"
    else
        [ ! -e "$SDB/pmcp/menu/flags.sh" ] && ! grep -q 'Flags and settings' "$SDB/esd/Launcher-sda0.esd" && ! grep -q 'do_flags\|PMCP_FLAGS_OK' "$SDB/pmcp/pmcp.sh" \
            && ok "release card: no Flags and settings button, no flags action" || bad "release card has the Flags and settings button or action"
    fi
    case "$feat" in *"menu/takeover-check.sh menu/verify.sh "*) ok "diagnostics: Check another mod (every card), before Check card and unit" ;; *) bad "diagnostics: no takeover-check: $feat" ;; esac
    grep -q '^    label   "Check another mod (read-only): what 1. Install all would take over"$' <(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd") \
        && grep -q '^/bin/ksh /net/mmx/fs/sda0/pmcp/pmcp.sh takeover-check$' "$SDB/pmcp/menu/takeover-check.sh" && grep -q '^    takeover-check) do_takeover_check ;;$' "$SDB/pmcp/pmcp.sh" \
        && ok "Check another mod (read-only) runs pmcp.sh takeover-check" || bad "Check another mod button"
    grep -q '^    label   "Status details (read-only)"$' <(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd") && grep -q '^/bin/ksh /net/mmx/fs/sda0/pmcp/pmcp.sh status-details$' "$SDB/pmcp/menu/status-details.sh" \
        && ok "diagnostics: Status details (read-only) runs pmcp.sh status-details (every card)" || bad "Status details button"
    case "$feat" in *java-*|*rg-system*|*rg-update*) bad "diagnostics still has on/off or update buttons: $feat" ;; *) ok "diagnostics: no on/off, no update buttons" ;; esac
    if [ -e "$SDB/pmcp/payload/pmcp-most/altscreen-most-bridge" ]; then
        _td=""; [ -e "$SDB/pmcp/payload/pmcp-most/pmcp-teardown.so" ] && _td="menu/teardown-off.sh menu/teardown-on.sh "
        case "$feat" in *"menu/verify.sh menu/bridge-status.sh $_td") ok "diagnostics: Bridge status${_td:+, then Teardown shim off/on} last (no Bridge switch)" ;; *) bad "diagnostics: not Bridge status${_td:+ + teardown} at the end: $feat" ;; esac
        case "$feat" in *bridge-pmcp-most*|*bridge-mathsls*) bad "diagnostics: a Bridge switch left: $feat" ;; esac
        grep -q '"Teardown shim: on (default; from the next unit start)"' "$SDB/esd/Launcher-sda0.esd" || [ -z "$_td" ] && ok "Teardown labels" || bad "Teardown labels"
    else
        case "$feat" in *bridge-*) bad "Bridge buttons without the pmcp-most payload: $feat" ;; *) ok "diagnostics: no Bridge buttons (no pmcp-most on this profile)" ;; esac
    fi
    onoff=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen features/,/^screen aa_advanced/p' | grep -o 'menu/[a-z0-9-]*\.sh' | tr '\n' ' ')
    # experimental cards: the WL package wl after ui (A220)
    _wl=""; [ -n "$(jsha wl)" ] && _wl="menu/java-on-wl.sh "; _wlo=""; [ -n "$_wl" ] && _wlo="menu/java-off-wl.sh "
    case "$onoff" in "menu/rg-system-on.sh menu/rg-system-off.sh menu/java-on-nai.sh "*"menu/java-on-sl.sh menu/java-on-ui.sh ${_wl}menu/java-off-nai.sh "*"menu/java-off-sl.sh menu/java-off-ui.sh ${_wlo}"|"menu/java-on-nai.sh "*"menu/java-off-ui.sh ${_wlo}") ok "features: RG system on/off, then every package on, then off (ui${_wl:+, then wl} last)" ;; *) bad "features: $onoff" ;; esac
    for _m in rg-update java-update; do
        [ ! -e "$SDB/pmcp/menu/$_m.sh" ] && ! grep -q "menu/$_m.sh" "$SDB/esd/Launcher-sda0.esd" && ok "no GEM button $_m (main 4 and 10 do it)" || bad "GEM button $_m still there"
    done
    ! grep -q '"0\. \|below 9\|Android Auto 0\.1\|map layouts' "$SDB/esd/Launcher-sda0.esd" && ok "menu texts: no 0., below 9, AA 0.1, map layouts" || bad "outdated menu text left"
    for _m in speedlimit-on speedlimit-cpi speedlimit-off; do
        [ ! -e "$SDB/pmcp/menu/$_m.sh" ] && ! grep -q "menu/$_m.sh" "$SDB/esd/Launcher-sda0.esd" && ok "no GEM button $_m (mode set on the page)" \
            || bad "GEM speed-limit mode button $_m still there"
    done
    ls "$SDB"/pmcp/menu/install-*.sh "$SDB"/pmcp/menu/switch-*.sh > /dev/null 2>&1 && bad "map layout buttons left" || ok "no map layout buttons (layouts stay on the card for 2 and 10)"
    # A251 (user): our menu only; the =>M.I.B.<= screen under GEM main holds our buttons, no M.I.B. screen or script is left
    [ "$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | grep -c '^screen')" = "$(echo "$scr" | tr '|' '\n' | grep -c '^screen')" ] \
        && ! grep -q 'patch_unit_aio\|esd/scripts/\|add_FecContainer\|carplay_activation\|eu_conversion\|SWDL' "$SDB/esd/Launcher-sda0.esd" \
        && grep -q '/net/mmx/fs/sda0/pmcp/menu/' "$SDB/esd/Launcher-sda0.esd" && ok "GEM menu: our screens only, no M.I.B. functions" || bad "GEM menu still has M.I.B. screens"
    for ref in $(grep -o '/net/mmx/fs/sda0/pmcp/menu/[a-z0-9-]*\.sh' "$SDB/esd/Launcher-sda0.esd"); do
        [ -f "$SDB/pmcp/menu/${ref##*/}" ] || bad "menu points to missing ${ref##*/}"
    done
    v=$(sed -n 's/^PMCP_VERSION="\(.*\)"$/\1/p' "$SDB/pmcp/pmcp.sh")
    D12='[2-9][0-9][0-9][0-9][01][0-9][0-3][0-9][0-2][0-9][0-5][0-9]'   # A251: build time YYYYMMDDHHMM
    case "$v" in pmcp-2.2.2-$VTAG-$D12) ok "version carries the build time: $v" ;;
        pmcp-2.2.2-exp-$VTAG-$D12) ok "experimental version carries the build time: $v" ;;
        *) bad "version $v" ;; esac
    aa=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen aa_advanced/,$p' | sed '/^screen experimental/,$d' | grep -o 'menu/[a-z0-9-]*\.sh' | tr '\n' ' ')
    case "$v" in
    *-exp-*)
        [ "$aa" = "menu/aa-confirm.sh menu/aa-retry.sh menu/aa-status.sh menu/aa-log-save.sh menu/aa-remove.sh " ] \
            && ok "aa_advanced (experimental card): the release entries only" || bad "aa_advanced: $aa"
        # A199 (user 2026-11-15): VW encoder and AA test buttons live on their own screen experimental (no most-sup and
        # no teardown here since 2026-12-17: one MOST supervisor; the teardown buttons are on diagnostics)
        # A/B keyframe buttons (exp only, 59aa8cd): first on the experimental screen
        _kf=""; [ -f "$SDB/pmcp/menu/map-kf5.sh" ] && _kf="menu/map-kf10.sh menu/map-kf5.sh menu/map-kf30.sh "
        xp=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen experimental/,$p' | sed '/^screen WL /,$d' | grep -o 'menu/[a-z0-9-]*\.sh' | tr '\n' ' ')
        [ "$xp" = "${_kf}menu/dm-diag.sh menu/dm-path-pmcp.sh menu/dm-path-factory.sh menu/dm-link-drop.sh menu/dm-link-make.sh menu/aa-capture-60.sh menu/aa-capture-off.sh menu/aa-regrant-on.sh menu/aa-regrant-off.sh menu/aa-keepalive-on.sh menu/aa-keepalive-off.sh " ] \
            && ok "experimental:${_kf:+ keyframe A/B 5/10/30,} VW encoder path/link/diag, AA record on/off, AA cluster re-grant on/off" || bad "experimental: $xp"
        sed '/^screen experimental/,$d' "$SDB/esd/Launcher-sda0.esd" | grep -q 'menu/dm-\|menu/aa-capture-\|menu/aa-regrant-\|menu/aa-keepalive-\|rg-aa' && bad "experimental buttons outside the experimental screen" || ok "experimental buttons only on the experimental screen"
        grep -qi 'rg-aa' <(sed -n '/^screen   =>M.I.B.<= main/,$p' "$SDB/esd/Launcher-sda0.esd") && bad "menu still says rg-aa" || ok "menu: no rg-aa" ;;
    *)
        [ "$aa" = "menu/aa-status.sh menu/aa-log-save.sh menu/aa-remove.sh " ] \
            && ok "aa_advanced (release card): status, log save, remove (no output choice, no confirm, no retry, no AA install)" || bad "aa_advanced: $aa"
        grep -qi 'experimental\|rg-aa' <(sed -n '/^screen   =>M.I.B.<= main/,$p' "$SDB/esd/Launcher-sda0.esd") && bad "menu still says experimental or rg-aa" || ok "menu: no 'experimental', no rg-aa"
        grep -q '^AAX_' <(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh") && bad "release card carries AAX_ keys" || ok "release card: no experimental AA set" ;;
    esac
    grep -q 'pmcp_CarPlay_AID\|pmcp_android_auto\|pmcp_packages\|pmcp_other_layouts\|pmcp_switch_layout\|features_advanced\|rg_features' "$SDB/esd/Launcher-sda0.esd" && bad "old screen names left" || ok "no old screen names"
    grep -q '"java-on rg-aa\|java-on-rg-aa' "$SDB/esd/Launcher-sda0.esd" "$SDB"/pmcp/menu/*.sh && bad "rg-aa button left" || ok "no rg-aa package button"
    grep -q "$v" "$SDB/esd/Launcher-sda0.esd" && [ "$(head -1 "$SDB/BUILD-MANIFEST.txt")" = "$v" ] && ok "same id in GEM and BUILD-MANIFEST" || bad "version id mismatch"
    fi   # [14]

    if want 15; then   # section [15]
    echo "[15] lsd.sh trial boot block, executed over simulated boots"
    B="$W/boot"; rm -rf "$B"; mkdir -p "$B/app/carplaymaps" "$B/persist"
    sed -n '/^# >>> pmcp: CarPlay AID mod/,/^# <<< pmcp/p' "$SDB/pmcp/payload/lsd/lsd.sh" > "$B/pre.sh"
    [ "$(grep -c '' "$B/pre.sh")" -gt 10 ] && ok "block extracted" || bad "block not found"
    [ "$(grep -c '>>> pmcp' "$SDB/pmcp/payload/lsd/lsd.sh")" = 1 ] && ok "exactly one pmcp block (no watcher after J9)" || bad "pmcp block count"
    diff <(cat "$BK/eso/hmi/lsd/lsd.sh") <(sed '/^# >>> pmcp: CarPlay AID mod/,/^# <<< pmcp/d' "$SDB/pmcp/payload/lsd/lsd.sh") >/dev/null \
        && ok "patched lsd.sh = factory + the block only" || bad "lsd.sh differs outside the block"
    # boot [RUN_MODE] -> prints BOOTCLASSPATH
    boot() {
        { echo "BASE_DIR=/ramdisk/hmi; BOOTCLASSPATH=-Xbootclasspath/a:/ifs/lsd.jxe; RUN_MODE=${1:-}"
          sed -e "s#/mnt/app/carplaymaps#$B/app/carplaymaps#g" -e "s#/mnt/persist/pmcp#$B/persist/pmcp#g" "$B/pre.sh"
          echo 'echo "BCP=$BOOTCLASSPATH"; wait'
        } > "$B/run.sh"
        $SH "$B/run.sh" 2>&1
    }
    echo "nai-823adeb0 NavActiveIgnore.jar" > "$B/app/carplaymaps/HMI_BOOT"
    o=$(boot); case "$o" in *"/p:/ramdisk/hmi/lsd/jars/NavActiveIgnore.jar"*) ok "boot 1 (trial) loads the JAR" ;; *) bad "boot 1: $o" ;; esac
    [ "$(cat "$B/persist/pmcp/last-boot")" = "set=nai-823adeb0 use=trial" ] && ok "last-boot says trial" || bad "last-boot: $(cat "$B/persist/pmcp/last-boot")"
    [ ! -e "$B/persist/pmcp/ok.nai-823adeb0" ] && ok "no automatic ok" || bad "ok written without the user"
    o=$(boot); case "$o" in *"/p:"*) bad "unconfirmed trial loaded again: $o" ;; *) ok "boot 2 without confirm is factory" ;; esac
    [ "$(cat "$B/persist/pmcp/last-boot")" = "set=nai-823adeb0 use=no" ] && ok "last-boot says no" || bad "last-boot: $(cat "$B/persist/pmcp/last-boot")"
    touch "$B/persist/pmcp/ok.nai-823adeb0"
    o=$(boot); case "$o" in *NavActiveIgnore*) ok "confirmed set loads" ;; *) bad "confirmed: $o" ;; esac
    o=$(boot swdl); case "$o" in *"/p:"*) bad "update mode loaded JARs: $o" ;; *) ok "RUN_MODE=swdl: factory boot even with ok" ;; esac
    [ ! -e "$B/persist/pmcp/last-boot" ] && ok "update mode removes last-boot" || bad "last-boot left in update mode"
    echo "nai-823adeb0+np-11111111 NavActiveIgnore.jar pmcp-np.jar" > "$B/app/carplaymaps/HMI_BOOT"
    o=$(boot); case "$o" in *"NavActiveIgnore.jar:/ramdisk/hmi/lsd/jars/pmcp-np.jar"*) ok "new set: trial loads both JARs" ;; *) bad "new set trial: $o" ;; esac
    o=$(boot); case "$o" in *"/p:"*) bad "unconfirmed trial loaded again: $o" ;; *) ok "next boot after the unconfirmed trial is factory" ;; esac
    touch "$B/persist/pmcp/DISABLED"; rm -f "$B/persist/pmcp/trial."*
    o=$(boot); case "$o" in *"/p:"*) bad "DISABLED ignored: $o" ;; *) ok "DISABLED (rescue card) gives a factory boot" ;; esac
    [ ! -e "$B/persist/pmcp/last-boot" ] && ok "DISABLED: no last-boot (nothing to confirm)" || bad "last-boot while DISABLED"
    rm -rf "$B/persist/pmcp"; chmod 500 "$B/persist"
    o=$(boot); case "$o" in *"/p:"*) bad "unwritable persist still loaded JARs: $o" ;; *) ok "unwritable /mnt/persist gives a factory boot" ;; esac
    chmod 700 "$B/persist"
    echo "nai-823adeb0" > "$B/app/carplaymaps/HMI_BOOT"
    o=$(boot); case "$o" in *"/p:"*) bad "id without JARs loaded: $o" ;; *) ok "HMI_BOOT without JARs gives a factory boot" ;; esac
    rm -f "$B/app/carplaymaps/HMI_BOOT"
    o=$(boot); case "$o" in *"/p:"*) bad "no HMI_BOOT still loaded: $o" ;; *) ok "no HMI_BOOT gives a factory boot" ;; esac
    fi   # [15]
    if want 15b 15; then   # section [15b], needs 15
    echo "[15b] reader start: only with SYSTEM_ON and a loading Java set"
    echo "rg-11111111 pmcp-rg.jar" > "$B/app/carplaymaps/HMI_BOOT"; rm -rf "$B/persist/pmcp"
    mkdir -p "$B/app/carplaymaps/rg"; printf '#!/bin/sh\necho "$@" > %s/reader-started\n' "$B" > "$B/app/carplaymaps/rg/rgi-observer"; chmod 755 "$B/app/carplaymaps/rg/rgi-observer"
    rm -f "$B/reader-started"; boot >/dev/null; sleep 1
    [ ! -e "$B/reader-started" ] && ok "no SYSTEM_ON: reader not started" || bad "reader started without SYSTEM_ON"
    touch "$B/app/carplaymaps/rg/SYSTEM_ON"; rm -rf "$B/persist/pmcp"
    boot >/dev/null; sleep 1
    grep -q "start-live /dev/ipod0/rgi-events /ramdisk/carplay-route-guidance" "$B/reader-started" 2>/dev/null && ok "SYSTEM_ON + trial set: reader started with Tomasz's arguments" || bad "reader not started"
    rm -f "$B/reader-started"; touch "$B/persist/pmcp/DISABLED"; boot >/dev/null; sleep 1
    [ ! -e "$B/reader-started" ] && ok "DISABLED: reader not started" || bad "reader started while DISABLED"
    rm -f "$B/persist/pmcp/DISABLED"
    fi   # [15b]

    if want 16; then   # section [16]
    echo "[16] rescue card script (pmcp-rescue.sh) against the fake unit"
    # update mode runs the rescue and log card scripts on RCC, which has no sync (car 2026-11-16): every flush goes through
    # flush(), which runs sync on MMX first (on -f mmx); the host runs below only reach its local fallback
    _us=0
    for _uf in "$PROJ/installer/rescue/pmcp-rescue.sh" "$PROJ/installer/logcard/pmcp-logs.sh"; do
        grep -q '^    if \[ -z "${PMCP_[A-Z]*_TEST_ROOT:-}" \]; then on -f mmx sync >/dev/null 2>&1 && return 0; fi$' "$_uf" || { bad "flush() without on -f mmx sync: $(basename "$_uf")"; _us=1; }
        _ub=$(grep -n 'sync' "$_uf" | grep -v '^[0-9]*: *#' | grep -v 'on -f mmx sync >/dev/null 2>&1 && return 0' \
            | grep -v '^[0-9]*:    sync >/dev/null 2>&1$' | grep -v 'for t in .* sync ')
        [ -z "$_ub" ] || { bad "bare sync in $(basename "$_uf"): $_ub"; _us=1; }
    done
    [ $_us = 0 ] && ok "update-mode scripts (rescue, log card): sync only through flush(), on MMX first (RCC has no sync)"
    RS="${PMCP_RESCUE_SD:-$SDB/../sd-rescue-v3}/pmcp-rescue/pmcp-rescue.sh"
    rescue() { # rescue -> runs the rescue as stuff.sh would, then the log step; medium = $W/med
        rm -rf "$W/rr" "$W/med"; mkdir -p "$W/rr/net/rcc/dev/shmem" "$W/med"; ln -s "$W/unit" "$W/rr/net/mmx"
        PMCP_RESCUE_TEST_ROOT="$W/rr" PMCP_RESCUE_TEST_SLEEP=0 $SH "$RS" HW "$W/med" >/dev/null 2>&1
        PMCP_RESCUE_TEST_ROOT="$W/rr" $SH "$RS" --save-log "$W/med" >/dev/null 2>&1
    }
    fresh_unit; factory=$(snapshot "$W/unit")
    rescue
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "healthy factory unit: nothing changed" || bad "rescue changed a factory unit"
    mkdir -p "$W/unit/mnt/app/wlcp/bt"; rescue; [ -e "$W/unit/mnt/persist/pmcp/DISABLED" ] && ok "only WL on the unit: DISABLED written (WL stays off)" || bad "only WL: no DISABLED"
    [ "$(cat "$W/unit/mnt/persist/wlcp/ext-disabled.path")" = /mnt/persist/pmcp/DISABLED ] && ok "  ... and WL is told where it is" || bad "no switch path for WL"
    rm -rf "$W/unit/mnt/persist/pmcp"; : > "$W/unit/mnt/persist/pmcp"; rm -f "$W/med/PMCP_RESCUE_LOG.txt"; rescue
    grep -q "RESULT=UNSURE" "$W/med/PMCP_RESCUE_LOG.txt" && ok "DISABLED cannot be written: RESULT=UNSURE, not OK" || bad "no DISABLED reported OK"
    rm -rf "$W/unit/mnt/app/wlcp" "$W/unit/mnt/persist/wlcp" "$W/unit/mnt/persist/pmcp"; rm -f "$W/med/PMCP_RESCUE_LOG.txt"; rescue
    grep -q "RESULT=OK" "$W/med/PMCP_RESCUE_LOG.txt" && tail -1 "$W/med/PMCP_RESCUE_LOG.txt" | grep -q "PMCP RESCUE end" \
        && ok "log on the card: RESULT=OK ... end" || bad "log missing or incomplete"
    [ -z "$(ls "$W/rr/net/rcc/dev/shmem")" ] && ok "RAM log moved and cleared" || bad "RAM log left"

    fresh_unit; run install map-clean; rc_is 0; run java-on nai; rc_is 0
    rescue
    [ "$(h "$U/eso/hmi/lsd/lsd.sh")" = $STOCK_LSD ] && ok "JAVA unit: factory lsd.sh back" || bad "lsd.sh not restored"
    [ ! -e "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar" ] && ok "JAR removed" || bad "JAR left"
    [ -e "$W/unit/mnt/persist/pmcp/DISABLED" ] && ok "DISABLED written" || bad "no DISABLED"
    [ -e "$U/carplaymaps/core.so" ] && [ "$(h "$U/eso/bin/apps/dio_manager")" = "$WR_LIVE" ] \
        && ok "video part left in place" || bad "video part touched"
    grep -q "RESULT=OK" "$W/med/PMCP_RESCUE_LOG.txt" && ok "RESULT=OK" || bad "no RESULT=OK"
    run restore; rc_is 0; expect_out "PMCP_RESTORE_OK" "GEM restore after rescue"

    fresh_unit; run install map-clean; rc_is 0; run java-on nai; rc_is 0
    rm "$U/carplaymaps/rollback/lsd.sh"
    rescue
    [ ! -e "$U/eso/hmi/lsd/jars/NavActiveIgnore.jar" ] && [ -e "$W/unit/mnt/persist/pmcp/DISABLED" ] && ok "no factory copy: JAR removed + DISABLED" || bad "fallback failed"
    grep -q "RESULT=UNSURE" "$W/med/PMCP_RESCUE_LOG.txt" && ok "honest RESULT=UNSURE when lsd.sh still has our block" || bad "should be NIEPEWNY"

    fresh_unit; run install map-clean; rc_is 0; run rg-system-on; rc_is 0; run java-on rg; rc_is 0
    mkdir -p "$W/unit/mnt/persist/pmcp"; echo "set=$RG use=trial" > "$W/unit/mnt/persist/pmcp/last-boot"
    echo turnto > "$W/unit/mnt/persist/pmcp/native-speedlimit-mode"
    rescue
    [ ! -e "$W/unit/mnt/persist/pmcp/native-speedlimit-mode" ] && ok "speed-limit mode removed (not back after Try again)" || bad "speed-limit mode left"
    [ "$(h "$U/armle/lib/dll/ipod-drvr-iap2.so")" = 7149a3e75b1b19e89021841759f420a6eced456b6c697a3dd1f0e436abea0b8c ] && ok "RG: factory iAP2 driver back" || bad "driver not restored"
    [ "$(h "$W/unit/mnt/system/etc/mm/iap2.cfg")" = 1539c79dd415eddeb59ea215c7a9b0ec4be3632fe066be3aefdff11bd19cdf37 ] && ok "RG: factory iap2.cfg back" || bad "cfg not restored"
    [ ! -e "$U/carplaymaps/rg/SYSTEM_ON" ] && [ ! -e "$W/unit/mnt/persist/pmcp/last-boot" ] && ok "SYSTEM_ON and last-boot removed" || bad "SYSTEM_ON/last-boot left"
    grep -q "RESULT=OK" "$W/med/PMCP_RESCUE_LOG.txt" && ok "RESULT=OK" || bad "no RESULT=OK"
    run java-confirm; rc_is 1; expect_out "JAVA_NEEDS\|JAVA_CONFIRM_NEEDS_JAVA_STATE\|NOT_IN_TRIAL\|DISABLED" "no confirm after a rescue"
    run restore; rc_is 0; expect_out "PMCP_RESTORE_OK" "GEM restore after an RG rescue"

    fresh_unit; run install map-clean; rc_is 0; run java-on nai; rc_is 0
    rm "$U/eso/hmi/lsd/lsd.sh"; rm "$U/carplaymaps/rollback/lsd.sh"
    rescue
    grep -q "RESULT=UNSURE" "$W/med/PMCP_RESCUE_LOG.txt" && ok "lsd.sh missing: RESULT=UNSURE, not OK" || bad "missing lsd.sh reported OK"

    # experimental dm-path pmcp (A218): displaymanager.json on our link; the rescue card puts the factory file back by size
    fresh_unit; run install map-clean; rc_is 0; run java-on nai; rc_is 0
    DMJR="$W/unit/mnt/system/etc/eso/production/displaymanager.json"; DMJS=$(h "$DMJR")
    cp "$DMJR" "$U/carplaymaps/rollback/displaymanager.json"
    sed 's#"device" : "/dev/mlb/isoTX2",#"device" : "/dev/pmcp-isoTX2",#' "$DMJR" > "$W/dmj"; cat "$W/dmj" > "$DMJR"
    rescue
    [ "$(h "$DMJR")" = "$DMJS" ] && ok "dm-path pmcp: factory displaymanager.json back" || bad "displaymanager.json not restored"
    grep -q "RESULT=OK" "$W/med/PMCP_RESCUE_LOG.txt" && ok "RESULT=OK" || bad "no RESULT=OK after the json"
    fresh_unit; run install map-clean; rc_is 0; run java-on nai; rc_is 0
    sed 's#"device" : "/dev/mlb/isoTX2",#"device" : "/dev/pmcp-isoTX2",#' "$DMJR" > "$W/dmj"; cat "$W/dmj" > "$DMJR"
    rescue
    grep -q "RESULT=UNSURE" "$W/med/PMCP_RESCUE_LOG.txt" && ok "our json without the factory copy: RESULT=UNSURE" || bad "json without copy reported OK"
    fi   # [16]

    if want 17 16; then   # section [17], needs 16
    echo "[17] main screen 4: install additional features (the real menu script, one set, one trial)"
    # feat: main menu 4 (the real menu script); allon: what the old button 3 did, now 2 then 4 (map, then features)
    iall() {
        sed -e "s#/bin/ksh \$PMCP#$SH $W/sd/pmcp.sh#" "$W/sd/menu/install-all.sh" > "$W/install-all.sh"
        PMCP_TEST_ROOT="$W/unit" $SH "$W/install-all.sh" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "1 (install-all.sh)"
    }
    feat() {
        # release cards (v2.0.0) have no button 4: the experimental card's script (fixtures) drives the same pmcp.sh steps
        _f="$W/sd/menu/features-on.sh"; [ -f "$_f" ] || _f="$T/fixtures/features-on.sh"
        sed -e "s#/bin/ksh \$PMCP#$SH $W/sd/pmcp.sh#" "$_f" > "$W/features-on.sh"
        PMCP_TEST_ROOT="$W/unit" $SH "$W/features-on.sh" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "4 (features-on.sh)"
    }
    allon() {
        PMCP_TEST_ROOT="$W/unit" $SH "$W/sd/pmcp.sh" map-install map-square-fps40 > "$W/out2" 2>&1; _rc2=$?
        grep "cannot execute" "$W/out2" | sed "s/^/map-install: /" >> "$W/noexec"
        feat; cat "$W/out2" "$W/out" > "$W/out3"; mv "$W/out3" "$W/out"
        [ $_rc2 = 0 ] || echo $_rc2 > "$W/rc"
    }
    fresh_unit; factory=$(snapshot "$W/unit")
    feat; rc_is 0; expect_out "PMCP_FAIL=FEATURES_STOPPED_AT_features-reset_" "4 without the map (2): stops at the first step"
    expect_out "2. Install CarPlay first" "4 without the map: says press 2"
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "without the map: unit unchanged" || bad "features without stage A changed the unit"
    run map-install map-square-fps40; rc_is 0; expect_out "PMCP_INSTALL_OK stage=A variant=map-square-fps40" "2 on a factory unit installs the map"
    run map-install map-square-fps40; rc_is 0; expect_out "already installed: variant map-square-fps40, nothing changed" "2 again: already installed"
    allon; rc_is 0; expect_out "PMCP_FEATURES_ON_OK" "all features on"; expect_out "PMCP_RG_SYSTEM_ON_OK" "RG system on"
    ALL="$NAI+$NP+$RG+$ZOOM+$DN+$UI"
    [ "$(cut -d' ' -f1 "$U/carplaymaps/HMI_BOOT")" = "$ALL" ] && ok "one set with all six packages (with ui)" || bad "set: $(cat "$U/carplaymaps/HMI_BOOT")"
    [ -e "$U/carplaymaps/rg/SYSTEM_ON" ] && ok "RG system marker" || bad "no SYSTEM_ON"
    o=$(unit_boot); case "$o" in "boot=trial set=$ALL jars="*"$RGF"*"$DNF:/X/lsd/jars/$UIF") ok "next start: one trial with all JARs" ;; *) bad "boot: $o" ;; esac
    run java-confirm; rc_is 0; expect_out "PMCP_JAVA_CONFIRM_OK set=$ALL" "one confirm for everything"
    allon; expect_out "everything was already on, nothing changed" "second press: nothing to do"
    grep -q "^ *PMCP_FAIL=" "$W/out" && bad "second press prints PMCP_FAIL for skipped steps (A222)" || ok "second press: no PMCP_FAIL line for skipped steps"
    expect_out "(nothing to do, skipped)" "second press: skipped steps say so"
    run restore; rc_is 0; run verify; expect_out "PMCP_VERIFY_OK state=STOCK" "remove everything: factory state"
    [ "$(h "$W/unit/mnt/system/etc/mm/iap2.cfg")" = 1539c79dd415eddeb59ea215c7a9b0ec4be3632fe066be3aefdff11bd19cdf37 ] && ok "factory iap2.cfg back" || bad "cfg after restore"
    fi   # [17]

    if want 20 17; then   # section [20], needs 17
    echo "[20] start timeline button (fake pidin/sloginfo; real script, host awk)"
    mkdir -p "$W/tl/bin"
    cat > "$W/tl/bin/pidin" <<'PEOF'
#!/bin/sh
case "$1" in
info) echo "CPU:ARM Release:6.5.0  FreeMem:200MB/1024MB BootTime:Oct 29 07:59:58 2026" ;;
times) echo "     pid name                       start time        utime        stime"
  if [ -n "$TL_NOSEC" ]; then echo "       1 procnto                    Oct 29 07:59   1s 2s"; echo "  401433 dio_manager                Oct 29 08:00   1s 2s"
  else echo "       1 procnto                    Oct 29 07:59:58      1s     2s"
       echo "   12300 smartphone_integrator      Oct 29 08:00:11      1s     2s"
       echo "  401433 dio_manager                Oct 29 08:00:23      1s     2s"
       echo "  401990 carplay-cluster-supervisor Oct 29 08:00:24      1s     2s"
       echo "  455000 navigation                 Oct 29 08:00:57      1s     2s"
       echo "  455111 unrelated-proc             Oct 29 08:01:00      1s     2s"; fi ;;
esac
PEOF
    printf '#!/bin/sh\necho "Oct 29 08:01:02  5 14 0 navi: map ready"\n' > "$W/tl/bin/sloginfo"
    chmod 755 "$W/tl/bin/pidin" "$W/tl/bin/sloginfo"
    sed -e "s#^export PATH=.*#export PATH=$W/tl/bin:/bin:/usr/bin#" -e "s#^AWK=.*#AWK=$PMCP_TEST_GAWK#" "$SDB/pmcp/bin/timeline.sh" > "$W/tl/t.sh"
    $SH "$W/tl/t.sh" > "$W/out" 2>&1
    mkdir -p "$W/tl/rd"
    echo "t_us=21437000 event=oem-most-release value1=0 value2=0" > "$W/tl/rd/carplay-cluster-supervisor.log"
    echo "launch=carplay-maps-video-only" > "$W/tl/rd/carplaymaps-launcher.log"
    PMCP_RAMDISK="$W/tl/rd" $SH "$W/tl/t.sh" > "$W/out" 2>&1
    expect_out "PMCP_TIMELINE_DONE" "timeline runs to the end"
    expect_out "^   21.4  event=oem-most-release" "supervisor event in seconds since unit start"
    expect_out "launch=carplay-maps-video-only" "launcher log shown"
    expect_out "^   25  401433 dio_manager" "dio_manager at +25 s"
    expect_out "^   59  455000 navigation" "navigation at +59 s"
    grep -q unrelated "$W/out" && bad "unrelated process listed" || ok "only the relevant processes"
    expect_out "navi: map ready" "system log line"
    TL_NOSEC=1 $SH "$W/tl/t.sh" > "$W/out" 2>&1
    expect_out "no start time with seconds; raw lines" "no seconds: raw lines instead of wrong numbers"
    fi   # [20]

    if want 21 20; then   # section [21], needs 20
    echo "[21] RG last maneuver button (synthetic mailbox: route, U-turn without junction, right turn, U-turn by angle, lanes)"
    mkdir -p "$W/rgm"; rm -f "$W/rgm/adapter-status.txt" "$W/rgm/guidance-evidence.txt"   # left by the previous shell's pass
    echo "52474d31010000005f0100000900000001000000000000000000000000000000524749310100000040810000000000000700000005000000050000000000000000000000000000000000000000000000000000000000000000000000000000000100000001521300070000000000000000060000000100050001010008000d000300040200000002522300070000000000000000060000000100060001000300050003040005000800000d000447c582c3b3776e6100030000000252210007000000000000000006000000010006000100040005000302000500080000050009000006000b005a0400000002521c000700000000000000000600000001000600010005000500030400050009000006000bff560500000004523c000700000000000000000600000001000600010005001500020006000000000005000100000600020000001b0002000600000001000500010200060002ff4c00060003ff4c" | xxd -r -p > "$W/rgm/latest.bin"
    echo "RG status=live polls=1" > "$W/rgm/status.txt"
    sed -e "s#^AWK=.*#AWK=$PMCP_TEST_GAWK#" "$SDB/pmcp/bin/rglast.sh" > "$W/rgm/t.sh"
    PMCP_RG_MAILBOX="$W/rgm" $SH "$W/rgm/t.sh" > "$W/out" 2>&1
    expect_out "PMCP_RGLAST_DONE" "rglast runs to the end"
    expect_out "route state=1 next maneuver idx=3" "route message: state and next maneuver"
    expect_out "idx=3 type=4 side=0 junction=- angle=- -> arrow 0 0 (junction missing" "U-turn without junction: no arrow (shown why)"
    expect_out "idx=4 type=2 side=0 junction=0 angle=90 -> arrow 13 turn" "right turn: arrow"
    expect_out "idx=5 type=4 side=- junction=0 angle=-170 -> arrow 25 64" "U-turn by signed angle"
    expect_out "lanes idx=5 \[pos=0 st=0 a=0/0|0\] \[pos=1 st=2 a=-180/128|114 hl=-180/128|114\]" "lanes: positions, status, angle -> direction byte"
    expect_out "no $W/rgm/guidance-evidence.txt" "no evidence file: says so"
    # rg's own files (v1.4.3): output state and the quiet-route evidence are shown as they are
    echo "RG build=pmcp-mu1161-rg-lanes-asfm-2 mode=2" > "$W/rgm/adapter-status.txt"
    printf 'format=1 hold_ms=180000 route=3 quiet=12\nsources=Maps:3 current=Maps changes=0\n' > "$W/rgm/guidance-evidence.txt"
    PMCP_RG_MAILBOX="$W/rgm" $SH "$W/rgm/t.sh" > "$W/out" 2>&1
    expect_out "^--- adapter-status.txt" "adapter status shown"; expect_out "asfm-2 mode=2" "adapter status content"
    expect_out "^--- guidance-evidence.txt" "evidence shown"; expect_out "current=Maps changes=0" "evidence content"
    # a 32-byte STALE record (no snapshot) while rg holds the route
    echo "52474d3101000000200000000a00000003000000881300000100000000000000" | xxd -r -p > "$W/rgm/latest.bin"
    PMCP_RG_MAILBOX="$W/rgm" $SH "$W/rgm/t.sh" > "$W/out" 2>&1
    expect_out "mailbox: record 10 kind 3 (stale: no new phone message for 5 s; rg holds the route up to 180 s), no snapshot" "STALE record explained, not unknown format"
    expect_out "PMCP_RGLAST_DONE" "rglast runs to the end on a STALE record"
    PMCP_RG_MAILBOX="$W/none" $SH "$W/rgm/t.sh" > "$W/out" 2>&1
    expect_out "no $W/none/latest.bin" "no mailbox: says so"
    fi   # [21]

    if want 19 17; then   # section [19], needs 17
    echo "[19] JARs of ours that are not this card's, AA set of other versions (A251: no list, anything not this card's is replaced)"
    U="$W/unit/mnt/app"; P="$W/unit/mnt/persist/pmcp"
    start_unit
    run map-install map-square-fps40; rc_is 0; run rg-system-on; rc_is 0
    for p in nai np rg sl ui; do run java-on $p; rc_is 0; done
    new_start; unit_boot > /dev/null; run java-confirm; rc_is 0; run speedlimit-mode turnto; rc_is 0
    # np and rg with other content and dates, ui with this card's content under another file name and date
    old_java np; old_java rg; old_java ui ui pmcp-ui2.jar same
    run status-details; expect_out "Unit state: JAVA" "JARs not this card's: JAVA"
    expect_out "Java packages not this card's: np rg ui" "np, rg and ui reported as not this card's"
    o=$(unit_boot); case "$o" in "boot=yes "*pmcp-np-old.jar*pmcp-rg-old.jar*pmcp-ui2.jar) ok "the confirmed set still loads" ;; *) bad "boot: $o" ;; esac
    # interrupted before the HMI_BOOT switch (a new JAR already there): the old confirmed set loads, java-update finishes
    cp "$W/sd/payload/jars/$NPF" "$U/eso/hmi/lsd/jars/$NPF"
    run status-details; expect_out "Unit state: JAVA" "new JAR before the switch: JAVA"; expect_out "Java packages not this card's: np" "old np still reported"
    run java-update; rc_is 0; expect_out "PMCP_JAVA_UPDATE_OK set=$NAI+$NP+$RG+$(jid sl)+$UI" "java-update: this card's np, rg and ui"
    jar_replaced pmcp-np-old.jar "$NPF" np "old np gone, this card's np in place"
    jar_replaced pmcp-rg-old.jar "$RGF" rg "other rg -> this card's rg"
    jar_replaced pmcp-ui2.jar "$UIF" ui "ui under another file name -> this card's name"
    [ "$(cat "$P/native-speedlimit-mode" 2>/dev/null)" = turnto ] && ok "speed-limit mode kept" || bad "speed-limit mode lost"
    o=$(unit_boot); case "$o" in "boot=trial "*"$NPF"*"$RGF"*"$SLF"*"$UIF") ok "java-update: one trial start" ;; *) bad "boot: $o" ;; esac
    run java-update; rc_is 1; expect_out "JAVA_UPDATE_ALREADY_CURRENT" "second java-update: already current"
    # interrupted after the HMI_BOOT switch (old JAR still there): JAVA, trial confirmable, java-update removes the JAR
    echo "old" > "$U/eso/hmi/lsd/jars/pmcp-rg.jar"
    run status-details; expect_out "Unit state: JAVA" "unused old JAR: still JAVA"; expect_out "Unused JAR files (not loaded): pmcp-rg.jar" "unused JAR reported"
    case " $(cat "$U/carplaymaps/HMI_BOOT") " in *" pmcp-rg.jar "*) bad "unused JAR in HMI_BOOT" ;; *) ok "unused JAR not in the boot list" ;; esac
    run java-confirm; rc_is 0; expect_out "PMCP_JAVA_CONFIRM_OK" "trial set confirmable with an unused JAR"
    run java-update; rc_is 0; expect_out "unused JARs of an interrupted update removed" "java-update removes the unused JAR"
    [ ! -e "$U/eso/hmi/lsd/jars/pmcp-rg.jar" ] && ok "unused JAR gone" || bad "unused JAR left"
    run rg-system-off; rc_is 1; expect_out "TURN_OFF_JAVA_PACKAGE_RG_FIRST" "RG system stays while rg is on"
    # button 4 does the same: another np -> java-update in place (no reset), sl and its mode stay
    old_java np
    feat; rc_is 0; expect_out "PMCP_JAVA_UPDATE_OK" "4 runs java-update"; expect_out "PMCP_FEATURES_ON_OK" "4 done"
    grep -q "PMCP_FEATURES_RESET_OK" "$W/out" && bad "4 reset the Java set (sl would be lost)" || ok "4 did not reset the Java set"
    jar_replaced pmcp-np-old.jar "$NPF" np "4: old np gone, this card's np in place"
    [ "$(cat "$P/native-speedlimit-mode" 2>/dev/null)" = turnto ] && ok "4: speed-limit mode kept" || bad "4: speed-limit mode lost"
    restore_exact "restore after earlier versions: exact factory tree"
    # not a package of this card / not ours / damaged: the set is mixed (PARTIAL) and 4 resets it with the verified factory
    # files, then installs this card's set (A251: a package name this card does not have, e.g. an old rg variant, too)
    for bad_case in samename otherfile unknownpkg foreignfile damaged; do
        fresh_unit; run map-install map-square-fps40; rc_is 0; run java-on nai; rc_is 0; run java-on np; rc_is 0; confirm_now
        case $bad_case in
            samename) old_java np np "$NPF" ;;                       # other content under this card's file name: no safe swap
            otherfile) old_java np np "$ZOOMF" ;;                     # under another package's file name of this card
            unknownpkg) old_java np rgluasfm ;;                      # a name this card does not have (an old rg variant)
            foreignfile) old_java np np NowPlaying.jar ;;            # a JAR outside our name space
            damaged) printf x >> "$U/eso/hmi/lsd/jars/$NPF" ;;       # this card's np, damaged
        esac
        run status-details; expect_out "Unit state: PARTIAL" "$bad_case: PARTIAL"
        run java-update; rc_is 1
        feat; rc_is 0; expect_out "PMCP_FEATURES_RESET_OK" "$bad_case: 4 resets the Java part"; expect_out "PMCP_FEATURES_ON_OK" "$bad_case: 4 installs this card's set"
        case $bad_case in foreignfile) [ -e "$U/eso/hmi/lsd/jars/NowPlaying.jar" ] && ok "$bad_case: a JAR outside our name space is left alone" || bad "$bad_case: foreign JAR removed" ;; esac
        rm -f "$U/eso/hmi/lsd/jars/NowPlaying.jar"
        run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "$bad_case: restore exact" || bad "$bad_case: tree after restore"
    done
    # a stray pmcp-*.jar without carplaymaps (the factory lsd.sh never loads it) does not block a factory unit
    fresh_unit; echo stray > "$U/eso/hmi/lsd/jars/pmcp-stray.jar"
    run verify; rc_is 0; expect_out "PMCP_VERIFY_OK state=STOCK" "stray pmcp-*.jar without carplaymaps: still STOCK"
    run install map-clean; rc_is 0; expect_out "PMCP_INSTALL_OK" "install works next to it"
    [ ! -e "$U/eso/hmi/lsd/jars/pmcp-stray.jar" ] && ok "install removes the leftover JAR of ours" || bad "stray JAR left by install"
    run restore; rc_is 0; run verify; expect_out "PMCP_VERIFY_OK state=STOCK" "restore: factory again"
    for gone in rglu rgluasfm rgl dn2 kf kf4 rg-aa; do
        run install map-clean > /dev/null; run java-on $gone; rc_is 1; expect_out "UNKNOWN_JAVA_PACKAGE_$gone" "$gone is not a package of this card"
        run restore > /dev/null
    done
    # Android Auto: aa-remove refuses without a verified factory gal copy and changes nothing; it cleans gal.pmcp-restore
    fresh_unit; run map-install map-clean; rc_is 0; run aa-install; rc_is 0
    cp "$U/carplaymaps/aa/gal.real" "$W/galreal"; printf x >> "$U/carplaymaps/aa/gal.real"; tampered=$(snapshot "$W/unit")
    run status-details; expect_out "Unit state: PARTIAL" "tampered factory gal copy: PARTIAL"
    run aa-remove; rc_is 1; expect_out "AA_REMOVE_FACTORY_GAL_COPY_NOT_VERIFIED" "aa-remove: factory gal copy must verify"
    run restore; rc_is 1; [ "$tampered" = "$(snapshot "$W/unit")" ] && ok "bad gal copy: aa-remove and restore change nothing" || bad "changed with a bad gal copy"
    cp "$W/galreal" "$U/carplaymaps/aa/gal.real"
    run aa-remove; rc_is 0; expect_out "PMCP_AA_REMOVE_OK" "aa-remove ok"
    [ "$(h "$U/eso/bin/apps/gal")" = $STOCK_GAL ] && [ ! -e "$U/carplaymaps/aa" ] \
        && ! ls "$P" | grep -q "^aa-" && ok "factory gal back, AA files and markers gone" || bad "after aa-remove"
    run aa-remove; rc_is 1; expect_out "AA_REMOVE_ALREADY_NOT_INSTALLED" "second aa-remove: nothing to do"
    cp "$U/eso/bin/apps/gal" "$U/eso/bin/apps/gal.pmcp-restore"
    run status-details; expect_out "Unit state: PARTIAL" "leftover gal.pmcp-restore of an interrupted AA off: PARTIAL"
    run aa-remove; rc_is 0; [ ! -e "$U/eso/bin/apps/gal.pmcp-restore" ] && ok "aa-remove cleans gal.pmcp-restore" || bad "gal.pmcp-restore left"
    # AA on a carplaymaps that is not a pmcp install (factory lsd.sh copy broken): aa-remove/restore write nothing
    run aa-install; rc_is 0; printf x >> "$U/carplaymaps/rollback/lsd.sh"; broken=$(snapshot "$W/unit")
    run aa-remove; rc_is 1; expect_out "AA_REMOVE_NOT_A_PMCP_INSTALL" "aa-remove refuses a non-pmcp carplaymaps"
    run restore; rc_is 1; [ "$broken" = "$(snapshot "$W/unit")" ] && ok "nothing written on a non-pmcp carplaymaps" || bad "wrote on a non-pmcp carplaymaps"
    fresh_unit
    fi   # [19]

    fi
    if want 22; then   # section [22]
    echo "[22] optional native speed-limit reader: confirmed opt-in, persistent mode, disable and removal"
    fresh_unit
    SLP="$W/unit/mnt/persist/pmcp"; SLM="$SLP/native-speedlimit-mode"
    SLL="$W/unit/ramdisk/pmcp-speedlimit.lock"
    before=$(snapshot "$W/unit")
    run speedlimit-status; rc_is 0; expect_out "Saved native speed-limit mode: off (default)" "absent mode defaults off"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "reader status is read-only" || bad "reader status changed files"
    run speedlimit-mode off; rc_is 0
    [ ! -e "$SLP" ] && ok "disable on factory unit creates no configuration" || bad "disable created persist files"
    mkdir -p "$SLP"
    printf street > "$SLM"
    run speedlimit-status; rc_is 0; expect_out "mode: invalid (reader output is off)" "mode without final LF reported invalid"
    printf 'street\n\n' > "$SLM"
    run speedlimit-status; rc_is 0; expect_out "mode: invalid (reader output is off)" "mode with an extra LF reported invalid"
    printf 'street\n' > "$SLM"
    run speedlimit-status; rc_is 0; expect_out "mode: street" "exact current-road mode reported valid"
    printf 'turnto\n' > "$SLM"
    run speedlimit-status; rc_is 0; expect_out "mode: turnto" "exact next-road mode reported valid"
    printf 'off\n' > "$SLM"
    run speedlimit-status; rc_is 0; expect_out "mode: off" "exact disabled mode reported valid"
    run speedlimit-mode unknown; rc_is 1; expect_out "UNKNOWN_SPEEDLIMIT_MODE" "unknown mode refused"
    run speedlimit-mode turnto; rc_is 1; expect_out "SPEEDLIMIT_NEEDS_JAVA_STATE_STOCK" "enable needs Java install"
    run install map-square; rc_is 0; run java-on nai; rc_is 0; run rg-system-on; rc_is 0; run java-on rg; rc_is 0
    run speedlimit-mode turnto; rc_is 1; expect_out "SPEEDLIMIT_PACKAGE_NOT_INSTALLED" "enable needs sl package"
    mkdir -p "$SLP"; echo turnto > "$SLM"
    run java-on sl; rc_is 0; expect_out "PMCP_JAVA_ON_OK package=sl" "install optional reader"
    [ ! -e "$SLM" ] && ok "install clears stale mode to off" || bad "reader installed with stale active mode"
    read slset sljars < "$U/carplaymaps/HMI_BOOT"
    slboot=$(cat "$U/carplaymaps/HMI_BOOT")
    run speedlimit-mode turnto; rc_is 1; expect_out "SPEEDLIMIT_CONFIRM_JAVA_SET_FIRST" "enable before trial refused"
    unit_boot > /dev/null
    run speedlimit-mode turnto; rc_is 1; expect_out "SPEEDLIMIT_CONFIRM_JAVA_SET_FIRST" "unconfirmed running trial refused"
    run java-confirm; rc_is 0
    run speedlimit-mode turnto; rc_is 0; expect_out "PMCP_SPEEDLIMIT_MODE_OK mode=turnto" "confirmed running trial can enable"
    [ "$(cat "$SLM")" = turnto ] && [ "$slboot" = "$(cat "$U/carplaymaps/HMI_BOOT")" ] \
        && ok "mode saved without changing Java set" || bad "mode or Java set changed incorrectly"
    unit_boot > /dev/null
    [ "$(cat "$SLM")" = turnto ] && ok "mode survives a confirmed boot" || bad "mode lost at reboot"
    run speedlimit-mode street; rc_is 0
    [ "$(cat "$SLM")" = street ] && ok "CLI can select current-road text" || bad "street mode not saved"
    echo "set=$slset use=no" > "$SLP/last-boot"
    run speedlimit-mode turnto; rc_is 1; expect_out "SPEEDLIMIT_NOT_RUNNING_THIS_SET" "fallback cannot enable despite old ok marker"
    [ "$(cat "$SLM")" = street ] && ok "failed enable preserves saved mode" || bad "failed enable changed mode"
    echo "set=other use=yes" > "$SLP/last-boot"
    run speedlimit-mode turnto; rc_is 1; expect_out "SPEEDLIMIT_NOT_RUNNING_THIS_SET" "stale other-set boot cannot enable"
    echo "set=$slset use=yes" > "$SLP/last-boot"
    touch "$SLP/DISABLED"
    run speedlimit-mode turnto; rc_is 1; expect_out "JAVA_DISABLED_BY_RESCUE_CARD" "rescue-disabled set cannot enable"
    # Disable must still work when the card, firmware and running-set checks all fail.
    echo corrupt > "$W/sd/bin/selftest.bin"
    truncate -s 1 "$W/unit/ifs/lsd.jxe"
    run speedlimit-mode off; rc_is 0; expect_out "PMCP_SPEEDLIMIT_MODE_OK mode=off" "disable bypasses card and firmware checks"
    [ "$(cat "$SLM")" = off ] && ok "fallback disable is persistent" || bad "fallback disable failed"
    printf 'PMCP_NATIVE_SPEEDLIMIT\nvalue=70\n' > "$W/unit/ramdisk/pmcp-speedlimit.state"
    before=$(snapshot "$W/unit")
    run speedlimit-status; rc_is 0; expect_out "value=70" "status shows reader snapshot even during fallback"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "snapshot viewing is read-only" || bad "snapshot viewer changed files"
    cp "$SDB/pmcp/bin/selftest.bin" "$W/sd/bin/selftest.bin"
    truncate -s $JXE_SIZE "$W/unit/ifs/lsd.jxe"
    rm -f "$SLP/DISABLED"
    run speedlimit-mode turnto; rc_is 0
    mkdir "$SLL"; echo owner > "$SLL/owner"
    run speedlimit-mode off; rc_is 1; expect_out "SPEEDLIMIT_LOCK_BUSY" "competing mode action refused"
    [ "$(cat "$SLM")" = turnto ] && [ "$(cat "$SLL/owner")" = owner ] && ok "loser preserves owner's lock and mode" || bad "loser changed lock or mode"
    run java-off sl; rc_is 1; expect_out "SPEEDLIMIT_LOCK_BUSY" "Java removal shares the mode lock"
    rm -rf "$SLL"
    run java-off nai; rc_is 0
    [ "$(cat "$SLM")" = turnto ] && ok "removing another package preserves the mode" || bad "unrelated removal cleared mode"
    run java-off sl; rc_is 0
    [ ! -e "$SLM" ] && [ ! -e "$U/eso/hmi/lsd/jars/$SLF" ] && ok "reader removal clears configuration and jar" || bad "reader removal left state"
    run speedlimit-mode off; rc_is 0
    run java-on sl; rc_is 0; unit_boot > /dev/null; run java-confirm; rc_is 0
    run speedlimit-mode turnto; rc_is 0
    o=$(unit_boot); case "$o" in "boot=yes "*"$RGF"*"$SLF") ok "rg and sl load together" ;; *) bad "boot: $o" ;; esac
    # without rg nothing writes TurnToInfo text: turnto is refused, the CurrentPositionInfo trial (street) is not
    run java-off rg; rc_is 0; unit_boot > /dev/null; run java-confirm; rc_is 0
    [ ! -e "$SLM" ] && ok "removing rg resets turnto to off" || bad "turnto kept without rg"
    run speedlimit-mode turnto; rc_is 1; expect_out "SPEEDLIMIT_TURNTO_NEEDS_RG_PACKAGE" "turnto needs rg"
    run speedlimit-mode street; rc_is 0; expect_out "PMCP_SPEEDLIMIT_MODE_OK mode=street" "CurrentPositionInfo trial without rg"
    # a lock left by a killed script blocks only mode and package changes, never Confirm, Try again or Remove everything
    mkdir "$SLL"
    run java-retry; rc_is 0; run java-confirm; rc_is 1; expect_out "SET_ALREADY_CONFIRMED" "confirm runs past a stale lock (set confirmed already)"
    expect_out_not() { grep -q "$1" "$W/out" && bad "$2" || ok "$2"; }
    expect_out_not "SPEEDLIMIT_LOCK_BUSY" "java-confirm does not wait for the lock"
    LOCKPKG=np; [ $HAS_NP = yes ] || LOCKPKG=dn
    run java-on $LOCKPKG; rc_is 1; expect_out "SPEEDLIMIT_LOCK_BUSY" "package change waits for the lock"
    run restore; rc_is 0; expect_out "PMCP_RESTORE_OK" "restore runs past a stale lock"
    [ ! -e "$SLP" ] && ok "full restore clears the mode" || bad "full restore left the mode"
    rm -rf "$SLL"
    fi   # [22]

    if want 27; then   # section [27]
    echo "[27] Android Auto (its own screen, mode gamma): gal wrapper, trial start, confirm, rg arrows, removal"
    AAH=/mnt/app/carplaymaps/aa; AAD="$U/carplaymaps/aa"
    HOOKED="use=trial real=gal.real preload=$AAH/libgal_hook.so conf=$AAH/gal-hook.conf player=$AAH/aa-most-feeder"
    fresh_unit; factory=$(snapshot "$W/unit")
    run aa-on; rc_is 1; expect_out "AA_NEEDS_STAGE_A_STATE_STOCK" "AA needs stage A"
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "unit unchanged" || bad "aa-on on a factory unit changed it"
    run install map-square-fps40; rc_is 0
    run status-details; expect_out "Android Auto: off" "status: AA off"
    run aa-on most; rc_is 1; expect_out "AA_MODE_UNKNOWN_most" "only gamma on this card"
    run aa-on; rc_is 0; expect_out "PMCP_AA_ON_OK mode=gamma" "aa-on: gamma"; expect_out "VW arrows from Google Maps need rg: main menu, $B_FEAT." "without rg: says rg (button 3) gives the arrows"
    [ "$(h "$AAD/gal.real")" = $STOCK_GAL ] && ok "factory gal copied" || bad "gal.real"
    [ "$(h "$U/eso/bin/apps/gal")" != $STOCK_GAL ] && head -1 "$U/eso/bin/apps/gal" | grep -q '^#!/bin/sh' && ok "gal is the wrapper" || bad "gal not replaced"
    grep -q '^GAL_PMCP_RG=1$' "$AAD/gal-hook.conf" && grep -q '^GAL_DUALSCREEN_AAP_MINOR=7$' "$AAD/gal-hook.conf" && ok "hook settings: 1.7 + rg feed" || bad "gal-hook.conf"
    grep -q '^PMCP_AA_MODE=most$' "$AAD/feeder.conf" && grep -q '^PMCP_AA_SYNC_HOLD_MS=1500$' "$AAD/feeder.conf" \
        && ! grep -q 'PACE\|KF_\|PMCP_AA_OUTPUT\|RATE_KBPS\|BURST' "$AAD/feeder.conf" \
        && ok "feeder settings (v24): MOST, start sync 1.5 s, no pacing/KF/output keys" || bad "feeder.conf"
    [ -x "$AAD/aa-most-feeder" ] && [ -x "$AAD/gal.real" ] && [ ! -e "$U/carplaymaps/.aa-new" ] && ok "executables, no staging leftovers" || bad "aa files"
    case "$(cat "$AAD/AA_BOOT")" in gamma-7e1c0eba-*-716516eb) ok "set id gamma-hook-feeder-conf" ;; *) bad "AA_BOOT $(cat "$AAD/AA_BOOT")" ;; esac
    [ "$(h "$AAD/FLAGS")" = "$(msha AA_FLAGS)" ] && [ "$(msha AA_FLAGS)" = "$(h "$PROJ/aa/unit/FLAGS")" ] && [ ! -x "$AAD/FLAGS" ] \
        && ok "AA flag list aa/FLAGS (aa/unit/FLAGS, 644)" || bad "aa/FLAGS"
    run status-details; expect_out "Unit state: VIDEO" "still VIDEO with AA"; expect_out "Android Auto: on mode=gamma" "status: AA on"
    run aa-on; rc_is 1; expect_out "AA_ALREADY_ON" "second aa-on refused"
    run aa-confirm; rc_is 1; expect_out "AA_NO_TRIAL_YET" "confirm before any AA connection refused"
    new_start
    o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "1st AA connection: trial with the hook" || bad "gal 1: $o"
    o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "reconnect in the same start: still the trial" || bad "gal 2: $o"
    new_start
    o=$(gal_start); [ "$o" = "use=no real=gal.real preload= conf= player=" ] && ok "next start without confirm: factory gal" || bad "gal 3: $o"
    run aa-confirm; rc_is 1; expect_out "AA_NOT_IN_THE_TRIAL_START" "confirm outside the trial start refused"
    run aa-retry; rc_is 0; new_start
    o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "after retry: trial again" || bad "gal 4: $o"
    run aa-status; rc_is 0; expect_out "TRIAL in this start" "status shows the trial"; expect_out "No stream analysis yet" "no analysis yet"
    printf 'PMCP AA FEEDER 202611282223 (v21) mode=most time=12s\npacing: 2000 kbit/s burst 64 KB late=3\n' > "$W/unit/ramdisk/pmcp-aa-feeder.txt"
    printf 'RG AA: messages 0x8003=1 0x8006=3 0x8007=9 guiding=yes\nmaneuvers: known=3 unknown=0\n' > "$W/unit/ramdisk/pmcp-aa-rg.txt"
    run aa-status; expect_out "  pacing: 2000 kbit/s" "status shows the feeder summary"; expect_out "  maneuvers: known=3 unknown=0" "status shows the manoeuvre feed"
    run aa-confirm; rc_is 0; expect_out "PMCP_AA_CONFIRM_OK set=gamma-" "confirm in the trial start"
    run aa-confirm; rc_is 1; expect_out "AA_ALREADY_CONFIRMED" "second confirm refused"
    new_start
    o=$(gal_start); [ "$o" = "${HOOKED/use=trial/use=yes}" ] && ok "confirmed: hook on every start" || bad "gal 5: $o"
    touch "$W/unit/mnt/persist/pmcp/DISABLED"
    o=$(gal_start); [ "$o" = "use=no real=gal.real preload= conf= player=" ] && ok "rescue card DISABLED: factory gal" || bad "gal 6: $o"
    rm "$W/unit/mnt/persist/pmcp/DISABLED"
    # rg carries the Android Auto arrows (since v1.5.0): no separate package; rg needs the RG system as before
    run java-on rg-aa; rc_is 1; expect_out "UNKNOWN_JAVA_PACKAGE_rg-aa" "rg-aa is not a package of this card"
    run java-on rg; rc_is 1; expect_out "JAVA_RG_NEEDS_RG_SYSTEM_ON_off" "rg needs the RG system"
    run rg-system-on; rc_is 0; run java-on nai; rc_is 0; run java-on rg; rc_is 0; confirm_now
    [ "$(cut -d' ' -f1 "$U/carplaymaps/HMI_BOOT")" = "$NAI+$RG" ] && [ "$(h "$U/eso/hmi/lsd/jars/$RGF")" = "$(jsha rg)" ] \
        && ok "AA on + rg: set nai rg, its JAR" || bad "set: $(cat "$U/carplaymaps/HMI_BOOT")"
    [ "$(h "$AAD/gal.real")" = $STOCK_GAL ] && case "$(cat "$AAD/AA_BOOT")" in gamma-*) true ;; *) false ;; esac && ok "java-on rg leaves AA as it is" || bad "AA after java-on rg"
    run rg-system-off; rc_is 1; expect_out "TURN_OFF_JAVA_PACKAGE" "RG system stays while rg is on"
    run aa-status; rc_is 0; run status-details; expect_out "Unit state: JAVA" "Java + AA: JAVA"
    run aa-remove; rc_is 0; expect_out "PMCP_AA_REMOVE_OK" "aa-remove"
    [ "$(h "$U/eso/bin/apps/gal")" = $STOCK_GAL ] && [ ! -e "$AAD" ] && ok "factory gal, aa/ removed" || bad "aa-remove left files"
    ls "$W/unit/mnt/persist/pmcp" | grep -q '^aa-' && bad "AA markers left" || ok "AA markers removed"
    run status-details; expect_out "Unit state: JAVA" "Java untouched by aa-remove"
    run aa-on; rc_is 0; expect_out "is a TRIAL" "after aa-remove the same set starts with a new trial (markers were removed)"
    grep -q "need rg" "$W/out" && bad "aa-on asks for rg although rg is on" || ok "rg on: aa-on does not ask for an arrows package"
    new_start; o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "aa-on after aa-remove: trial" || bad "gal after re-install: $o"
    cp "$AAD/gal.real" "$U/eso/bin/apps/gal"
    run status-details; expect_out "Unit state: PARTIAL" "interrupted AA (aa/ without the wrapper): PARTIAL"
    run aa-remove; rc_is 0; run status-details; expect_out "Unit state: JAVA" "aa-remove repairs it"
    # earlier AA sets (A188: any version of ours, no list): our wrapper, the verified factory gal copy and a well-formed
    # AA_BOOT = old, whatever the four set files hold; aa-on brings them up to date. A malformed AA_BOOT = PARTIAL.
    run aa-on; rc_is 0
    printf x >> "$AAD/libgal_hook.so"; printf '# older\n' >> "$AAD/feeder.conf"; echo "gamma-0a1b2c3d-5d2a0a02-716516eb" > "$AAD/AA_BOOT"
    run status-details; expect_out "Unit state: JAVA" "an earlier AA set: not PARTIAL"; expect_out "Android Auto: old mode=gamma" "status: old gamma"
    run aa-status; expect_out "Android Auto on brings them up to date" "aa-status says what to do"
    run aa-confirm; rc_is 1; expect_out "AA_CONFIRM_NEEDS_AA_ON_old" "no confirm on an earlier AA set"
    run aa-on; rc_is 0; [ "$(h "$AAD/libgal_hook.so")" = "$(msha AA_HOOK)" ] && [ "$(h "$AAD/feeder.conf")" = "$(msha AA_MODE)" ] \
        && ok "earlier set -> this card's hook and feeder settings" || bad "earlier AA set not updated"
    # this card's set id with other feeder settings (as card 030b7df2 had): old, aa-on replaces them (a new trial)
    printf '# other\n' >> "$AAD/feeder.conf"
    run status-details; expect_out "Android Auto: old mode=gamma" "this card's set id, other feeder settings: old"
    run aa-on; rc_is 0; [ "$(h "$AAD/feeder.conf")" = "$(msha AA_MODE)" ] && ok "feeder settings replaced" || bad "feeder.conf not replaced"
    # an earlier card's other mode (AA 3, sync17)
    printf x >> "$AAD/libgal_hook.so"; echo "sync17-dd72104b-27b32b35-99288ee3" > "$AAD/AA_BOOT"
    run status-details; expect_out "Android Auto: old mode=sync17" "earlier card's AA 3 (1.7): old"
    run aa-on; rc_is 0; expect_out "PMCP_AA_ON_OK mode=gamma" "AA 3 (1.7) -> gamma"
    grep -q '^GAL_PMCP_RG=1$' "$AAD/gal-hook.conf" && [ "$(h "$AAD/libgal_hook.so")" = "$(msha AA_HOOK)" ] && ok "gamma hook and settings" || bad "after sync17 -> gamma"
    # a malformed AA_BOOT is not updated in place: PARTIAL, aa-on refused, 3 removes the set first
    echo "gamma-x" > "$AAD/AA_BOOT"
    run status-details; expect_out "Unit state: PARTIAL" "malformed AA_BOOT: PARTIAL"
    run aa-on; rc_is 1; expect_out "AA_NEEDS_STAGE_A_STATE_PARTIAL" "malformed AA_BOOT: aa-on refused"
    run aa-install; rc_is 0; expect_out "removing them first" "3 removes it first"; expect_out "PMCP_AA_ON_OK mode=gamma" "3 installs this card's set"
    run restore; rc_is 0; run verify; expect_out "PMCP_VERIFY_OK state=STOCK" "restore with AA on: factory state"
    [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: every file as at the start" || bad "restore: unit differs from factory"
    fi   # [27]

    if want 28; then   # section [28]
    echo "[28] AA saved logs and the log card"
    P="$W/unit/mnt/persist/pmcp"; RD="$W/unit/ramdisk"; AL="$W/unit/mnt/ota/pmcp/logs/aa"; mkdir -p "$AL"   # AA v22 logs
    LC="$(cd "$(dirname "$0")/.." && pwd)/logcard/pmcp-logs.sh"
    logcard() { # the log card script as stuff.sh runs it at the end; medium = $W/med3
        rm -rf "$W/lr"; mkdir -p "$W/lr/net" "$W/med3"; ln -s "$W/unit" "$W/lr/net/mmx"
        PMCP_LOGCARD_TEST_ROOT="$W/lr" $SH "$LC" "$W/med3" >/dev/null 2>&1
    }
    navlog() { # a hook log with N 0x8006 and M 0x8007 lines
        mkdir -p "$AL"; : > "$AL/gal-hook.log"
        i=0; while [ $i -lt $1 ]; do echo "t event=aap.nav_msg channel=12 msg_id=0x8006 bytes=40 n=$((i+1)) hex=80060a26" >> "$AL/gal-hook.log"; i=$((i+1)); done
        i=0; while [ $i -lt $2 ]; do echo "t event=aap.nav_msg channel=12 msg_id=0x8007 bytes=20 n=$((i+1)) hex=80070a0e" >> "$AL/gal-hook.log"; i=$((i+1)); done
    }
    fresh_unit; run install map-square-fps40; rc_is 0; run aa-on; rc_is 0
    new_start
    run aa-log-save; rc_is 1; expect_out "AA_LOG_EMPTY" "nothing to save without a hook log"
    navlog 3 2; echo "set=x use=yes" > "$RD/pmcp-aa-last"
    before=$(snapshot "$W/unit" | grep -v /logs/)
    run aa-log-save; rc_is 0; expect_out "PMCP_AA_LOG_SAVED file=logs/aa-log-1.txt" "log saved"
    expect_out "nav_0x8006=3 nav_0x8007=2" "counts in the save result"
    L1="$U/carplaymaps/logs/aa-log-1.txt"
    grep -q "msg_id=0x8007 bytes=20 n=2" "$L1" && grep -q "^set=x use=yes$" "$L1" && [ "$(tail -1 "$L1")" = "--- end" ] \
        && ok "saved file: hook log, gal start line, complete" || bad "saved file content"
    [ ! -e "$L1.pmcp-new" ] && ok "no temp file left" || bad "temp file left"
    ! grep -q "^--- logs/aa/feeder-" "$L1" && ok "no earlier feeder status: no feeder-N section" || bad "feeder-N section without a file"
    echo "PMCP AA FEEDER v13 prev1" > "$AL/feeder-1.txt"; echo "PMCP AA FEEDER v13 prev3" > "$AL/feeder-3.txt"
    run aa-log-save; rc_is 0; L2="$U/carplaymaps/logs/aa-log-2.txt"
    grep -q "^--- logs/aa/feeder-1.txt$" "$L2" && grep -q "^PMCP AA FEEDER v13 prev3$" "$L2" && ! grep -q "feeder-2" "$L2" \
        && [ "$(tail -1 "$L2")" = "--- end" ] && ok "feeder v13: earlier sessions' status in the log" || bad "prev status missing in the log"
    rm -f "$AL"/feeder-*.txt
    # the Java logs in the log root (2026-11-29): rg's AID view and np's AA track events, older part first
    echo "kv old 2" > "$AL/../pmcp-kombi-view.log.1"; echo "kv new 2" > "$AL/../pmcp-kombi-view.log"
    echo "t_ms=1 aa_fill title_shown 1" > "$AL/../pmcp-aa-np.log"; echo "np in ramdisk" > "$RD/pmcp-aa-np.log"
    run aa-log-save; rc_is 0; L2J="$U/carplaymaps/logs/aa-log-3.txt"
    [ "$(sed -n '/^--- logs\/pmcp-kombi-view.log.1$/,/^--- logs\/pmcp-kombi-view.log$/p' "$L2J" | sed -n 2p)" = "kv old 2" ] \
        && [ "$(sed -n '/^--- logs\/pmcp-kombi-view.log$/,/^--- logs\/pmcp-aa-np.log$/p' "$L2J" | sed -n 2p)" = "kv new 2" ] \
        && [ "$(sed -n '/^--- logs\/pmcp-aa-np.log$/,$p' "$L2J" | sed -n 2p)" = "t_ms=1 aa_fill title_shown 1" ] \
        && ! grep -q "^np in ramdisk$" "$L2J" && ! grep -q "^--- logs/pmcp-aa-np.log.1$" "$L2J" \
        && ok "AA log: Java logs from /mnt/ota/pmcp/logs (AID view, AA track events), none from /ramdisk" || bad "AA log: Java logs"
    rm -f "$AL"/../pmcp-kombi-view.log* "$AL/../pmcp-aa-np.log" "$RD/pmcp-aa-np.log" "$L2J"
    [ "$before" = "$(snapshot "$W/unit" | grep -v /logs/)" ] && ok "log save wrote only carplaymaps/logs" || bad "log save changed other files"
    run aa-status; expect_out "Navigation messages logged in this start: 0x8006=3 0x8007=2" "status counts"
    expect_out "Saved AA logs (for the log card): aa-log-1.txt" "status lists saved logs"
    for n in 3 4 5; do run aa-log-save; done
    rc_is 0; [ -e "$U/carplaymaps/logs/aa-log-5.txt" ] && ok "five logs kept" || bad "fifth log missing"
    run aa-log-save; rc_is 1; expect_out "AA_LOGS_FULL_5" "sixth refused (nothing deleted)"
    run status-details; expect_out "Unit state: VIDEO" "saved logs do not change the unit state"
    before=$(snapshot "$W/unit")
    rm -rf "$W/med3"; logcard
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "log card: unit unchanged (read-only)" || bad "log card changed the unit"
    [ "$(ls "$W/med3/PMCP_LOGS" | grep -c '^aa-log-[1-5].txt$')" = 5 ] && cmp -s "$L1" "$W/med3/PMCP_LOGS/aa-log-1.txt" \
        && ok "log card: five logs copied, identical" || bad "log card copies: $(ls "$W/med3/PMCP_LOGS" | tr '\n' ' ')"
    tail -2 "$W/med3/PMCP_LOGS/PMCP_LOGS_RESULT.txt" | head -1 | grep -q "^RESULT=OK copied=5 aa_logs=5 cp_logs=0 dm_diag=0 tree_files=[0-9]* si_dumps=0$" && ok "log card: RESULT=OK" || bad "log card result: $(tail -2 "$W/med3/PMCP_LOGS/PMCP_LOGS_RESULT.txt")"
    : > "$U/carplaymaps/logs/._aa-log-1.txt"; mkdir -p "$U/carplaymaps/logs/odd"; : > "$U/carplaymaps/logs/odd/x"
    mkdir -p "$P"; : > "$U/carplaymaps/logs/aa-log-9.txt.pmcp-new"; echo "boot set=x" >> "$P/boot.log"; echo "boot set=old" > "$P/boot.log.1"
    : > "$P/aa-stream.h264"; : > "$P/aa-stream.h264.idx"; : > "$P/wifi-test.log"; : > "$P/wifi-test.log.1"
    axnew=""; [ -e "$P/aa-extra.conf" ] || { axnew=1; echo "PMCP_AA_KEEPALIVE_MS=1000" > "$P/aa-extra.conf"; }
    : > "$P/aa-extra.conf.pmcp-new"; ax=$(h "$P/aa-extra.conf")
    run log-clear; rc_is 0; [ ! -e "$U/carplaymaps/logs" ] && ok "logs deleted (also unknown files and a subdirectory)" || bad "logs left"
    [ ! -e "$P/boot.log" ] && [ ! -e "$P/boot.log.1" ] && [ ! -e "$P/aa-stream.h264" ] && [ ! -e "$P/aa-stream.h264.idx" ] && [ ! -e "$P/wifi-test.log" ] && [ ! -e "$P/wifi-test.log.1" ] && ok "boot log, phone video and Wi-Fi test log deleted" || bad "left: $(ls "$P")"
    [ ! -e "$P/aa-extra.conf.pmcp-new" ] && [ "$(h "$P/aa-extra.conf")" = "$ax" ] && ok "log-clear: half-written AA switch file deleted, the AA switches kept" || bad "aa-extra.conf after log-clear"
    [ -n "$axnew" ] && rm -f "$P/aa-extra.conf"
    run aa-log-clear; rc_is 0; expect_out "PMCP_LOG_CLEAR_OK (nothing saved, nothing to delete)" "second press (older name aa-log-clear): OK, nothing to delete"
    mv "$U/carplaymaps/PMCP_VERSION" "$W/pv.keep"; mkdir -p "$U/carplaymaps/logs"; echo other > "$U/carplaymaps/logs/other-mod.log"
    run log-clear; rc_is 1; expect_out "LOG_CLEAR_CARPLAYMAPS_IS_NOT_A_PMCP_INSTALL_NOTHING_CHANGED" "carplaymaps not ours: refused"
    [ -e "$U/carplaymaps/logs/other-mod.log" ] && ok "another mod's logs/ left alone" || bad "another mod's logs deleted"
    rm -rf "$U/carplaymaps/logs"; mv "$W/pv.keep" "$U/carplaymaps/PMCP_VERSION"
    # A152: the GEM button log on the unit ($PERSIST/gem.log; the SD card is read-only in GEM)
    rung() { PMCP_TEST_GEMLOG= PMCP_TEST_ROOT="$W/unit" $SH "$W/sd/pmcp.sh" "$@" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "$*"; }
    mkdir -p "$P"; rm -f "$P"/gem.log*; rung aa-status; rc_is 0
    head -1 "$P/gem.log" | grep -q "^=== .* aa-status " && grep -q "^Unit state: VIDEO$" "$P/gem.log" && ok "gem.log: header and the button's output" || bad "gem.log: $(head -3 "$P/gem.log")"
    rm -f "$AL/gal-hook.log"; rung aa-log-save; rc_is 1; grep -q "^PMCP_FAIL=AA_LOG_EMPTY" "$P/gem.log" && ok "gem.log: a FAIL is logged" || bad "gem.log without the FAIL"
    i=0; while [ $i -lt 120 ]; do rung aa-status; i=$((i + 1)); done
    s0=$(ls -ln "$P/gem.log" | awk '{print $5}'); s1=$(ls -ln "$P/gem.log.1" 2>/dev/null | awk '{print $5}')
    [ -n "$s1" ] && [ "$s0" -le 40000 ] && [ "$s1" -le 40000 ] && ok "gem.log bounded: $s0 + $s1 B" || bad "gem.log sizes $s0 / $s1"
    rung log-clear; rc_is 0; [ ! -e "$P/gem.log.1" ] && [ "$(grep -c '^===' "$P/gem.log")" = 1 ] && grep -q "log-clear" "$P/gem.log" \
        && ok "log-clear: gem.log starts again with this press" || bad "gem.log after clear: $(head -2 "$P/gem.log")"
    # boot.log (lsd.sh appends a line each start, never trimmed there): every button bounds it at ~2 x 16 KB
    _i=0; while [ $_i -lt 300 ]; do echo "boot set=nai-12345678+np-12345678 use=yes jars=/mnt/app/carplaymaps/lsd/jars/pmcp-nai.jar:x"; _i=$((_i+1)); done > "$P/boot.log"
    echo "boot set=newest" >> "$P/boot.log"; rm -f "$P/boot.log.1"; rung aa-status; rc_is 0
    [ ! -e "$P/boot.log" ] && tail -1 "$P/boot.log.1" | grep -q "^boot set=newest$" && ok "boot.log over 16 KB moved to boot.log.1" || bad "boot.log rotation: $(ls -ln "$P" | grep boot)"
    echo "boot set=after" > "$P/boot.log"; rung aa-status; rc_is 0; [ -s "$P/boot.log" ] && [ -s "$P/boot.log.1" ] && ok "small boot.log kept" || bad "small boot.log moved"
    echo "older" > "$P/gem.log.1"; rm -rf "$W/med3"; logcard
    cmp -s "$P/boot.log.1" "$W/med3/PMCP_LOGS/pmcp-boot-log-1.txt" && cmp -s "$P/boot.log" "$W/med3/PMCP_LOGS/pmcp-boot-log.txt" \
        && ok "log card: boot.log and boot.log.1 copied" || bad "log card boot.log: $(ls "$W/med3/PMCP_LOGS" | tr '\n' ' ')"
    cmp -s "$P/gem.log" "$W/med3/PMCP_LOGS/pmcp-gem-log.txt" && cmp -s "$P/gem.log.1" "$W/med3/PMCP_LOGS/pmcp-gem-log-1.txt" \
        && ok "log card: gem.log and gem.log.1 copied" || bad "log card gem.log: $(ls "$W/med3/PMCP_LOGS" | tr '\n' ' ')"
    echo "=== wifi-test run 2" > "$P/wifi-test.log"; echo "=== wifi-test run 1" > "$P/wifi-test.log.1"; rm -rf "$W/med3"; logcard
    cmp -s "$P/wifi-test.log" "$W/med3/PMCP_LOGS/pmcp-wifi-test.txt" && cmp -s "$P/wifi-test.log.1" "$W/med3/PMCP_LOGS/pmcp-wifi-test.1.txt" \
        && ok "log card: wifi-test.log and wifi-test.log.1 copied" || bad "log card wifi-test: $(ls "$W/med3/PMCP_LOGS" | tr '\n' ' ')"
    rm -f "$P"/wifi-test.log*
    rm -rf "$W/u2"; mkdir -p "$W/u2"; PMCP_TEST_GEMLOG= PMCP_TEST_ROOT="$W/u2" $SH "$W/sd/pmcp.sh" status > /dev/null 2>&1
    [ ! -e "$W/u2/mnt/persist/pmcp" ] && ok "gem.log: no persist dir made on an untouched unit" || bad "persist made by status"
    rm -rf "$W/u2"; rm -f "$P"/gem.log* "$P"/boot.log*
    rm -rf "$W/med3"; logcard
    grep -q "^RESULT=NO_LOGS" "$W/med3/PMCP_LOGS/PMCP_LOGS_RESULT.txt" && ok "log card without logs: RESULT=NO_LOGS" || bad "empty log card result"
    # one log card for CP, AA and WL (2026-12-12): whole log directories, the newest SI dumps, WL's allow-list only
    echo "  - one log card for CP, AA and WL"
    UL="$W/unit"; mkdir -p "$UL/mnt/ota/pmcp/logs/aa" "$UL/mnt/ota/system/logs" "$UL/mnt/ota/wlcp/logs" "$UL/mnt/app/wlcp/logs" \
        "$UL/mnt/app/wlcp/bt" "$UL/mnt/app/wlcp/pairing" "$UL/mnt/app/wlcp/wldrv" "$UL/mnt/persist/wlcp/pairing" \
        "$UL/mnt/persist/wlcp/identity" "$UL/ramdisk/wlcp/run" "$UL/ramdisk/wlcp/hmi"
    echo "sup line" > "$UL/mnt/ota/pmcp/logs/sup.log"; echo "dio exit" > "$UL/mnt/ota/pmcp/logs/dio-exit.log"
    echo "hook" > "$UL/mnt/ota/pmcp/logs/aa/gal-hook.log"
    i=1; while [ $i -le 12 ]; do echo "dump $i" > "$UL/mnt/ota/system/logs/smartphone_integrator_error_$i.tar.gz"
        touch -t 2026121200$(printf %02d $i) "$UL/mnt/ota/system/logs/smartphone_integrator_error_$i.tar.gz"; i=$((i + 1)); done
    echo "other factory" > "$UL/mnt/ota/system/logs/other.log"
    echo "wlcpd" > "$UL/mnt/ota/wlcp/logs/wlcpd.log"; echo "air" > "$UL/mnt/ota/wlcp/logs/airplayd.log.1"
    echo "bt1" > "$UL/mnt/app/wlcp/logs/bt-1.txt"; echo "half" > "$UL/mnt/app/wlcp/logs/bt-2.txt.wlcp-new"
    echo "inst" > "$UL/mnt/app/wlcp/bt/INSTALLED"; echo "SECRET-conf" > "$UL/mnt/app/wlcp/wlcpd.conf"
    echo "SECRET-pk" > "$UL/mnt/app/wlcp/pairing/pk.hex"; echo "SECRET-drv" > "$UL/mnt/app/wlcp/wldrv/drv"
    for f in gem.log gem.log.1 wifi-test.log wifi-test.log.1 wifi-test.count probe.log probe.log.1 settings; do echo "wl $f" > "$UL/mnt/persist/wlcp/$f"; done
    : > "$UL/mnt/persist/wlcp/ENABLED"; echo "SECRET-addr" > "$UL/mnt/persist/wlcp/bt-local-addr"
    echo "SECRET-phones" > "$UL/mnt/persist/wlcp/phones"; echo "SECRET-peers" > "$UL/mnt/persist/wlcp/pairing/peers"
    echo "SECRET-id" > "$UL/mnt/persist/wlcp/identity/device_id"
    for f in wlcpd.log guard.log.1 x.log.old status receiver-state wlcp-guard.err bt-count wlcpd.pid wlcpd.started wlcpd.hb fw-watch.count; do
        echo "rd $f" > "$UL/ramdisk/wlcp/$f"; done
    echo "state" > "$UL/ramdisk/wlcp/hmi/state"; echo "SECRET-session" > "$UL/ramdisk/wlcp/hmi/session"
    echo "SECRET-run" > "$UL/ramdisk/wlcp/run/airplayd.conf"; echo "SECRET-rg" > "$UL/ramdisk/wlcp/rg-sample.txt"
    echo "SECRET-peer" > "$UL/ramdisk/wlcp/peer-seen"
    before=$(snapshot "$W/unit"); rm -rf "$W/med3"; logcard; M3="$W/med3/PMCP_LOGS"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "joint log card: unit unchanged (read-only)" || bad "joint log card changed the unit"
    cmp -s "$UL/mnt/ota/pmcp/logs/dio-exit.log" "$M3/ota-pmcp-logs/dio-exit.log" && cmp -s "$UL/mnt/ota/pmcp/logs/aa/gal-hook.log" "$M3/ota-pmcp-logs/aa/gal-hook.log" \
        && ok "joint log card: CP and AA log root copied with its subdirectory" || bad "ota-pmcp-logs: $(ls -R "$M3/ota-pmcp-logs" 2>&1 | tr '\n' ' ')"
    [ "$(ls "$M3/si-dumps" | grep -c '^smartphone_integrator_error_')" = 10 ] && [ -e "$M3/si-dumps/smartphone_integrator_error_12.tar.gz" ] \
        && [ -e "$M3/si-dumps/smartphone_integrator_error_3.tar.gz" ] && [ ! -e "$M3/si-dumps/smartphone_integrator_error_2.tar.gz" ] \
        && [ ! -e "$M3/si-dumps/other.log" ] && grep -q "other.log" "$M3/PMCP_LOGS_RESULT.txt" \
        && ok "joint log card: the newest 10 SI dumps, the factory list in the result" || bad "si-dumps: $(ls "$M3/si-dumps" | tr '\n' ' ')"
    [ -e "$M3/ota-wlcp-logs/wlcpd.log" ] && [ -e "$M3/ota-wlcp-logs/airplayd.log.1" ] && [ -e "$M3/app-wlcp-logs/bt-1.txt" ] \
        && [ ! -e "$M3/app-wlcp-logs/bt-2.txt.wlcp-new" ] && [ -e "$M3/app-wlcp-bt/INSTALLED" ] && [ -e "$M3/ramdisk-wlcp-hmi/state" ] \
        && [ "$(ls "$M3/persist-wlcp" | wc -l | tr -d ' ')" = 8 ] && [ "$(ls "$M3/ramdisk-wlcp" | wc -l | tr -d ' ')" = 11 ] \
        && ok "joint log card: WL logs and state files from its list" || bad "WL copies: $(ls -R "$M3" | tr '\n' ' ')"
    grep -rq "SECRET" "$M3" && bad "joint log card: a WL secret or personal file was copied: $(grep -rl SECRET "$M3")" \
        || ok "joint log card: no WL keys, identity, run configs, phone lists or route samples on the card"
    grep -q "^--- /mnt/persist/wlcp/identity (names only)" "$M3/wlcp-names.txt" && grep -q "device_id" "$M3/wlcp-names.txt" \
        && grep -q "pk.hex" "$M3/wlcp-names.txt" -e "ENABLED" && ok "joint log card: names of the WL directories" || bad "wlcp-names: $(cat "$M3/wlcp-names.txt")"
    tail -2 "$M3/PMCP_LOGS_RESULT.txt" | head -1 | grep -q "^RESULT=OK .* si_dumps=10$" && ok "joint log card: RESULT=OK" || bad "result: $(tail -2 "$M3/PMCP_LOGS_RESULT.txt")"
    logcard; [ -d "$W/med3/PMCP_LOGS/ota-pmcp-logs-2" ] && [ -d "$W/med3/PMCP_LOGS/si-dumps-2" ] && cmp -s "$M3/ota-pmcp-logs/sup.log" "$UL/mnt/ota/pmcp/logs/sup.log" \
        && ok "joint log card: a second run goes into new directories, the first copy kept" || bad "second run: $(ls "$M3" | tr '\n' ' ')"
    rm -rf "$UL/mnt/ota/system" "$UL/mnt/ota/wlcp" "$UL/mnt/app/wlcp" "$UL/mnt/persist/wlcp" "$UL/ramdisk/wlcp" \
        "$UL/mnt/ota/pmcp/logs/sup.log" "$UL/mnt/ota/pmcp/logs/dio-exit.log" "$UL/mnt/ota/pmcp/logs/aa/gal-hook.log"
    navlog 1 1; run aa-log-save; rc_is 0
    run aa-remove; rc_is 0; run status-details; expect_out "Unit state: VIDEO" "saved logs left by aa-remove do not matter"
    run restore; rc_is 0; run verify; expect_out "PMCP_VERIFY_OK state=STOCK" "restore with saved logs: factory state"
    [ ! -e "$U/carplaymaps" ] && ok "restore removed saved logs with carplaymaps" || bad "carplaymaps left"
    fi   # [28]

    if want 32; then   # section [32]
    echo "[32] main menu 3: Install Android Auto (stable); an AA set this card does not support is removed first"
    fresh_unit; factory=$(snapshot "$W/unit")
    run aa-install; rc_is 1; expect_out "AA_INSTALL_NEEDS_CARPLAY_FIRST_PRESS_2" "3 on a factory unit: press 2 first"
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "3 without the map: unit unchanged" || bad "3 changed a factory unit"
    run map-install map-square-fps40; rc_is 0
    run aa-install; rc_is 0; expect_out "PMCP_AA_ON_OK mode=gamma" "3 installs this card's Android Auto"
    expect_out "need rg: main menu, $B_FEAT" "without rg: points at 4"
    expect_out "press $B_CONFIRM" "points at 5. Confirm"
    S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    before=$(snapshot "$W/unit")
    run aa-install; rc_is 0; expect_out "PMCP_AA_INSTALL_OK (already installed" "3 again: already installed, OK"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "3 again: nothing changed" || bad "3 again changed the unit"
    # files of ours that are not a set (malformed AA_BOOT; an earlier card's whole set is "old" since A188, [27]):
    # unknown, 3 removes them first, CarPlay stays
    printf 'X' >> "$U/carplaymaps/aa/aa-most-feeder"; echo "gamma-zz" > "$U/carplaymaps/aa/AA_BOOT"
    mkdir -p "$W/unit/mnt/persist/pmcp"; touch "$W/unit/mnt/persist/pmcp/aa-ok.gamma-11111111-22222222-33333333"
    cpfiles=$(snapshot "$W/unit" | grep -v '/carplaymaps/aa/\|/apps/gal$\|/persist/pmcp/aa-\|/ramdisk/')
    run status-details; expect_out "Android Auto: unknown" "other set: unknown"; expect_out "$B_AA replaces them" "status points at 3"
    run aa-install; rc_is 0; expect_out "removing them first" "3 removes the unsupported set first"
    expect_out "PMCP_AA_ON_OK mode=gamma set=$S" "then installs this card's set"
    [ "$(h "$U/carplaymaps/aa/aa-most-feeder")" = "$(sed -n 's/^AA_FEEDER \([0-9a-f]*\) .*/\1/p' "$SDB/pmcp/pmcp.sh")" ] && ok "this card's feeder" || bad "feeder after 3"
    [ ! -e "$W/unit/mnt/persist/pmcp/aa-ok.gamma-11111111-22222222-33333333" ] && ok "the old set's confirmation removed" || bad "old aa-ok left"
    expect_out "That first Android Auto session in this start is a TRIAL" "the stable set gets a trial"
    [ "$cpfiles" = "$(snapshot "$W/unit" | grep -v '/carplaymaps/aa/\|/apps/gal$\|/persist/pmcp/aa-\|/ramdisk/')" ] && ok "CarPlay files untouched" || bad "3 changed CarPlay files"
    run status-details; expect_out "Android Auto: on mode=gamma" "status: on"
    # fail-closed: unsupported set and no factory gal copy with the factory hash -> nothing written
    cp "$U/carplaymaps/aa/gal.real" "$W/galreal"
    printf 'X' >> "$U/carplaymaps/aa/aa-most-feeder"; printf 'Y' >> "$U/carplaymaps/aa/gal.real"
    before=$(snapshot "$W/unit")
    run aa-install; rc_is 1; expect_out "AA_REMOVE_FACTORY_GAL_COPY_NOT_VERIFIED" "no verified factory gal copy: stops"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "fail-closed: nothing changed" || bad "3 changed the unit without a factory gal copy"
    cp "$W/galreal" "$U/carplaymaps/aa/gal.real"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [32]

    if want 33 17; then   # section [33], needs 17
    echo "[33] main menu 5 and 6: one Confirm and one Try again for the CarPlay features and Android Auto"
    fresh_unit; factory=$(snapshot "$W/unit")
    run confirm; rc_is 1; expect_out "CONFIRM_NOTHING_INSTALLED_THAT_HAS_A_TRIAL" "factory unit: nothing to confirm"
    run retry; rc_is 1; expect_out "RETRY_NOTHING_INSTALLED_THAT_HAS_A_TRIAL" "factory unit: nothing to try again"
    run map-install map-square-fps40; rc_is 0; feat; rc_is 0; run aa-install; rc_is 0; S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    # user 2026-12-11: Confirm needs no trial start and no phone connection first
    run confirm; rc_is 0; expect_out "PMCP_JAVA_CONFIRM_OK set=$ALL" "before the restart: Confirm keeps the Java set"
    expect_out "PMCP_AA_CONFIRM_OK set=$S" "before any phone: Confirm keeps the AA set"; expect_out "PMCP_CONFIRM_OK confirmed=2" "both confirmed"
    [ -e "$W/unit/mnt/persist/pmcp/aa-ok.$S" ] && [ -e "$W/unit/mnt/persist/pmcp/ok.$ALL" ] && ok "both confirmation markers" || bad "markers: $(ls "$W/unit/mnt/persist/pmcp")"
    new_start; o=$(unit_boot); case "$o" in "boot=yes set=$ALL "*) ok "first start after Confirm: the set, no trial" ;; *) bad "boot: $o" ;; esac
    o=$(gal_start); case "$o" in "use=yes "*) ok "first AA connection after Confirm: confirmed set" ;; *) bad "AA: $o" ;; esac
    run confirm; rc_is 1; expect_out "CarPlay features (set $ALL): already confirmed" "Java: already confirmed"
    run confirm; rc_is 1; expect_out "CONFIRM_NOTHING_IN_ITS_TRIAL_NOW" "third press: nothing left to confirm"
    run retry; rc_is 1; expect_out "RETRY_EVERYTHING_ALREADY_CONFIRMED" "6 with everything confirmed: nothing to do"
    new_start; o=$(unit_boot); case "$o" in "boot=yes set=$ALL "*) ok "next start: the confirmed set" ;; *) bad "boot: $o" ;; esac
    o=$(gal_start); case "$o" in "use=yes "*) ok "next AA connection: confirmed" ;; *) bad "AA: $o" ;; esac
    run restore; rc_is 0
    # both trials in the same start, confirmed with one press; a missed trial: 6, restart, 5
    fresh_unit; run map-install map-square-fps40; feat; run aa-install; S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    new_start; unit_boot >/dev/null; gal_start >/dev/null
    run confirm; rc_is 0; expect_out "PMCP_CONFIRM_OK confirmed=2" "one press confirms both"
    run restore; rc_is 0
    fresh_unit; run map-install map-square-fps40; feat; run aa-install; S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    new_start; unit_boot >/dev/null; gal_start >/dev/null
    new_start; o=$(unit_boot); case "$o" in "boot=no "*) ok "trial missed: factory start" ;; *) bad "boot: $o" ;; esac
    o=$(gal_start); case "$o" in "use=no "*) ok "trial missed: factory AA" ;; *) bad "AA: $o" ;; esac
    run retry; rc_is 0; expect_out "PMCP_JAVA_RETRY_OK set=$ALL" "6: new Java trial"; expect_out "PMCP_AA_RETRY_OK set=$S" "6: new AA trial"
    new_start; o=$(unit_boot); case "$o" in "boot=trial "*) ok "after 6: Java trial again" ;; *) bad "boot: $o" ;; esac
    o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "after 6: AA trial again" || bad "AA: $o"
    run confirm; rc_is 0; expect_out "PMCP_CONFIRM_OK confirmed=2" "then 5 confirms both"
    # a missed trial needs no 6 any more: Confirm outside the trial start keeps both, the next start loads them
    fresh_unit; run map-install map-square-fps40; feat; run aa-install; S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    new_start; unit_boot >/dev/null; gal_start >/dev/null
    new_start; o=$(unit_boot); case "$o" in "boot=no "*) ok "trial missed: factory start" ;; *) bad "boot: $o" ;; esac
    run confirm; rc_is 0; expect_out "PMCP_CONFIRM_OK confirmed=2" "5 outside the trial confirms both"
    new_start; o=$(unit_boot); case "$o" in "boot=yes set=$ALL "*) ok "after 5: the set loads" ;; *) bad "boot: $o" ;; esac
    o=$(gal_start); case "$o" in "use=yes "*) ok "after 5: AA set" ;; *) bad "AA: $o" ;; esac
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [33]

    if want 34 16 17; then   # section [34], needs 16 17
    echo "[34] main menu 4: Java or route guidance files this card does not support are replaced"
    fresh_unit; factory=$(snapshot "$W/unit")
    run map-install map-square-fps40; feat; rc_is 0; confirm_now
    # a Java set this card does not know (as a card with a package unknown here leaves it, e.g. a newer card)
    echo X > "$U/eso/hmi/lsd/jars/pmcp-zz.jar"
    read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s+zz-0479f0fa $jars pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT"
    run status-details; expect_out "Unit state: PARTIAL" "unknown package: PARTIAL"; expect_out "$B_FEAT replaces them" "status points at 4"
    run java-on sl; rc_is 1; expect_out "JAVA_NEEDS_STAGE_A_STATE_PARTIAL" "single package refused while the set is unknown"
    feat; rc_is 0; expect_out "PMCP_FEATURES_RESET_OK" "4 resets the unknown Java set"; expect_out "PMCP_FEATURES_ON_OK" "4 installs this card's set"
    [ ! -e "$U/eso/hmi/lsd/jars/pmcp-zz.jar" ] && ok "the unknown pmcp-zz.jar removed" || bad "pmcp-zz.jar left"
    [ "$(cut -d' ' -f1 "$U/carplaymaps/HMI_BOOT")" = "$ALL" ] && ok "this card's set" || bad "set: $(cat "$U/carplaymaps/HMI_BOOT")"
    run status-details; expect_out "Unit state: JAVA" "JAVA again"
    # a file listed by the unknown set outside the pmcp-*.jar names is never removed
    echo X > "$U/eso/hmi/lsd/jars/other.jar"; read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s+x-12345678 $jars other.jar ../lsd.sh" > "$U/carplaymaps/HMI_BOOT"
    feat; rc_is 0; expect_out "PMCP_FEATURES_RESET_OK" "4 resets it"
    [ -e "$U/eso/hmi/lsd/jars/other.jar" ] && [ -e "$U/eso/hmi/lsd/lsd.sh" ] && ok "only our JAR names removed (other.jar, ../lsd.sh stay)" || bad "a foreign file was removed"
    rm -f "$U/eso/hmi/lsd/jars/other.jar"
    # the rescue card's state, then 4
    rescue
    feat; rc_is 0; expect_out "PMCP_FEATURES_ON_OK" "4 after the rescue card"
    [ ! -e "$W/unit/mnt/persist/pmcp/DISABLED" ] && ok "DISABLED removed" || bad "DISABLED left"
    run status-details; expect_out "Unit state: JAVA" "after the rescue card + 4: JAVA"; expect_out "Route guidance system: on" "RG on"
    # A251: a reader, driver or iap2.cfg that is not this card's (whatever it is), factory copies verified: 4 overwrites it
    # in place (rg-update), nothing is reset and the Java set stays
    for rgx in reader driver cfg; do
        case $rgx in
            reader) printf 'Z' >> "$U/carplaymaps/rg/rgi-observer" ;;
            driver) printf 'Z' >> "$U/armle/lib/dll/ipod-drvr-iap2.so" ;;
            cfg) printf 'Z' >> "$W/unit/mnt/system/etc/mm/iap2.cfg" ;;
        esac
        HB=$(cat "$U/carplaymaps/HMI_BOOT")
        run status-details; expect_out "Route guidance system: old" "$rgx not this card's: RG old"
        expect_out "driver, iap2.cfg or reader not this card's" "$rgx: status says 4 replaces it"
        feat; rc_is 0; expect_out "PMCP_RG_UPDATE_OK" "$rgx: 4 overwrites it (rg-update)"
        grep -q "PMCP_FEATURES_RESET_OK" "$W/out" && bad "$rgx: 4 reset the route guidance system" || ok "$rgx: no reset"
        [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$HB" ] && ok "$rgx: Java set kept" || bad "$rgx: Java set changed"
        run status-details; expect_out "Route guidance system: on" "$rgx: RG on again"
    done
    [ "$(h "$U/carplaymaps/rg/rgi-observer")" = "$(sed -n 's/^RG_READER \([0-9a-f]*\) .*/\1/p' "$SDB/pmcp/pmcp.sh")" ] && ok "this card's reader" || bad "reader"
    [ "$(h "$W/unit/mnt/system/etc/mm/iap2.cfg")" = "$(sed -n 's/^RG_CFG \([0-9a-f]*\) .*/\1/p' "$SDB/pmcp/pmcp.sh")" ] && ok "this card's iap2.cfg" || bad "iap2.cfg"
    # fail-closed: unknown driver without a factory copy -> nothing changed
    printf 'Z' >> "$U/armle/lib/dll/ipod-drvr-iap2.so"; mv "$U/carplaymaps/rollback/ipod-drvr-iap2.so" "$W/drv"
    before=$(snapshot "$W/unit")
    feat; expect_out "FEATURES_RESET_FACTORY_IAP2_DRIVER_COPY_NOT_VERIFIED_NOTHING_CHANGED" "no factory driver copy: stops"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "fail-closed: nothing changed" || bad "4 changed the unit without a factory driver copy"
    mv "$W/drv" "$U/carplaymaps/rollback/ipod-drvr-iap2.so"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [34]

    if want 35 17; then   # section [35], needs 17
    echo "[35] main menu 2: the main layout, and map files that are not this card's overwritten (A251: no restore)"
    fresh_unit; factory=$(snapshot "$W/unit")
    rm -f "$W/stop_runtime.calls"
    run map-install map-square-fps40; run switch map-clean; rc_is 0
    # A251: a layout switch stops nothing (killing the pairing helper dropped the CarPlay session in the car)
    [ ! -e "$W/stop_runtime.calls" ] && ok "switch: no CarPlay helper stopped" || bad "switch stopped the CarPlay helpers: $(cat "$W/stop_runtime.calls")"
    run map-install map-square-fps40; rc_is 0; expect_out "PMCP_SWITCH_OK variant=map-square-fps40" "2 brings the main layout back"
    # an earlier card's install without a flag list, or with another one: 2 puts this card's (also when nothing else changes)
    rm -f "$U/carplaymaps/FLAGS"; run map-install map-square-fps40; rc_is 0
    expect_out "already installed" "2 without FLAGS: map already installed"; expect_out "overwritten: FLAGS" "2 writes the flag list"
    echo "FLAGS 1" > "$U/carplaymaps/FLAGS"; run map-install map-square-fps40; rc_is 0
    [ "$(h "$U/carplaymaps/FLAGS")" = "$(msha CP_FLAGS)" ] && [ -z "$(find "$U/carplaymaps" -name 'FLAGS.pmcp-new')" ] \
        && ok "2: another flag list replaced by this card's, no staging leftover" || bad "2: carplaymaps/FLAGS"
    run map-install map-square-fps40; rc_is 0; grep -q "overwritten: FLAGS" "$W/out" && bad "2 rewrote an intact flag list" || ok "2: intact flag list untouched"
    feat; run aa-install; rc_is 0
    echo junk > "$U/eso/bin/apps/dio_manager"
    run status-details; expect_out "Unit state: PARTIAL" "changed dio_manager: PARTIAL"; expect_out "$B_MAP repairs it" "status points at 2"
    feat; expect_out "PMCP_FAIL=FEATURES_STOPPED_AT_features-reset_" "4 stops"; expect_out "2. Install CarPlay first" "4 says press 2"
    run aa-install; rc_is 0; expect_out "PMCP_AA_INSTALL_OK (already installed" "3: Android Auto itself is fine (already installed)"
    HB=$(cat "$U/carplaymaps/HMI_BOOT")
    run map-install map-square-fps40; rc_is 0
    grep -q "removing everything first\|PMCP_RESTORE_OK" "$W/out" && bad "2 restored for a foreign map file" || ok "2: no restore"
    expect_out "PMCP_MAP_INSTALL_OK (map files overwritten with this card's; variant map-square-fps40)" "2 overwrites the foreign file"
    run status-details; expect_out "Unit state: JAVA" "JAVA again"; expect_out "Android Auto: on" "AA kept"
    [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$HB" ] && ok "Java set kept" || bad "Java set changed by 2"
    echo junk > "$U/carplaymaps/libcarplay-security-bridge.so"; echo junk > "$U/carplaymaps/core.so"
    run map-install map-square-fps40; rc_is 0; expect_out "overwritten: libcarplay-security-bridge.so" "foreign library overwritten"
    expect_out "overwritten: core.so" "foreign layout overwritten"
    run status-details; expect_out "Unit state: JAVA" "still JAVA"; expect_out "Android Auto: on" "AA still on"
    rm -f "$W/stop_runtime.calls"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    [ ! -e "$W/stop_runtime.calls" ] && ok "restore: no CarPlay helper stopped (they run until the restart)" || bad "restore stopped the CarPlay helpers"
    # another mod's carplaymaps (no pmcp version file): nothing written
    mkdir -p "$U/carplaymaps"; echo x > "$U/carplaymaps/other"; before=$(snapshot "$W/unit")
    run map-install map-square-fps40; rc_is 1; expect_out "MAP_INSTALL_NOT_A_PMCP_INSTALL_NOTHING_CHANGED" "another mod: stops"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "another mod: nothing changed" || bad "2 changed another mod's files"
    rm -rf "$U/carplaymaps"
    fi   # [35]

    if want 35b; then   # section [35b]
    echo "[35b] A251 fail-closed: a foreign map file, but the factory lsd.sh copy does not verify: 2 changes nothing"
    start_unit; run map-install map-square-fps40; rc_is 0; run java-on nai; rc_is 0
    echo junk > "$U/carplaymaps/libcarplay-security-bridge.so"; cp "$U/carplaymaps/rollback/lsd.sh" "$W/lsdcopy"
    printf x >> "$U/carplaymaps/rollback/lsd.sh"; before=$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')
    run map-install map-square-fps40; rc_is 1
    grep -q "PMCP_MAP_INSTALL_OK\|overwritten:" "$W/out" && bad "2 overwrote without a verified factory copy" || ok "2 refused"
    [ "$before" = "$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')" ] && ok "fail-closed: nothing changed" || bad "2 changed files without a verified factory copy"
    cp "$W/lsdcopy" "$U/carplaymaps/rollback/lsd.sh"
    run map-install map-square-fps40; rc_is 0; expect_out "overwritten: libcarplay-security-bridge.so" "with the copy back: 2 overwrites it"
    restore_exact "restore after [35b]: exact factory tree"
    fi   # [35b]

    if want 36 28; then   # section [36], needs 28
    echo "[36] CarPlay log (diagnostics): saved for the log card (with pmcp-most's logs), deleted with the AA logs"
    fresh_unit; factory=$(snapshot "$W/unit")
    run cp-log-save; rc_is 1; expect_out "CP_LOG_NEEDS_PMCP_STATE_STOCK" "factory unit: no log"
    run map-install map-square-fps40; new_start
    before=$(snapshot "$W/unit" | grep -v /logs/)
    run cp-log-save; rc_is 0; expect_out "PMCP_CP_LOG_SAVED file=logs/cp-log-1.txt" "log saved"; expect_out "supervisor_log=no" "no supervisor log yet"
    # our supervisor's and bridge's logs in the log root (mathsls's /ramdisk logs are gone with its bridge, 2026-12-17)
    mkdir -p "$W/unit/mnt/ota/pmcp/logs"; echo "supervisor line 1" > "$W/unit/mnt/ota/pmcp/logs/sup.log"
    { echo "bridge: MOST write failed: Not enough memory"; i=2; while [ $i -le 2050 ]; do echo "bridge line $i"; i=$((i+1)); done; } \
        > "$W/unit/mnt/ota/pmcp/logs/bridge.log"
    run cp-log-save; rc_is 0; expect_out "cp-log-2.txt" "second log"; expect_out "supervisor_log=yes" "with the supervisor log"
    L2="$U/carplaymaps/logs/cp-log-2.txt"
    grep -q "^bridge: MOST write failed: Not enough memory$" "$L2" && grep -q "^bridge line 2000$" "$L2" && ! grep -q "^bridge line 2001$" "$L2" \
        && grep -q "^--- logs/bridge.log (first 2000 lines)" "$L2" && ok "log content: pmcp-most's bridge log, first 2000 lines" || bad "cp log: bridge.log"
    grep -q "carplaymaps-diagnostics\|carplay-cluster-supervisor.log" "$L2" && bad "cp log: a section of mathsls's logs" || ok "cp log: no mathsls log sections"
    grep -q "^supervisor line 1$" "$L2" && grep -q "^--- state: VIDEO" "$L2" && [ "$(tail -1 "$L2")" = "--- end" ] && ok "log content: state, supervisor log, complete" || bad "cp log content"
    ! grep -q "^--- logs/pmcp-kombi-view.log" "$L2" && ! grep -q "^--- logs/pmcp-ui.log" "$L2" && ok "log content: no AID view or ui section without those logs" || bad "cp log: empty view/ui section"
    JL="$W/unit/mnt/ota/pmcp/logs"; mkdir -p "$JL"   # the Java logs (2026-11-29: log root, no longer /ramdisk)
    echo "kv old 1" > "$JL/pmcp-kombi-view.log.1"; echo "kv new 1" > "$JL/pmcp-kombi-view.log"
    echo "ui old 1" > "$JL/pmcp-ui.log.1"; echo "PAGE_ATTACHED ui new 1" > "$JL/pmcp-ui.log"
    echo "rg old 1" > "$JL/pmcp-rg.log.1"; echo "mode=2 src=wired guiding=1 rg new 1" > "$JL/pmcp-rg.log"   # 2.2: rg's change log
    echo "kv in ramdisk" > "$W/unit/ramdisk/pmcp-kombi-view.log"
    run cp-log-save; rc_is 0; expect_out "cp-log-3.txt" "third log"
    L3="$U/carplaymaps/logs/cp-log-3.txt"
    sed -n '/^--- logs\/pmcp-kombi-view.log.1$/,/^--- logs\/pmcp-kombi-view.log$/p' "$L3" | grep -q '^kv old 1$' && sed -n '/^--- logs\/pmcp-kombi-view.log$/,/^--- end$/p' "$L3" | grep -q '^kv new 1$' \
        && ok "log content: the AID view log from /mnt/ota/pmcp/logs, older part first" || bad "cp log: AID view log"
    sed -n '/^--- logs\/pmcp-ui.log.1$/,/^--- logs\/pmcp-ui.log$/p' "$L3" | grep -q '^ui old 1$' && sed -n '/^--- logs\/pmcp-ui.log$/,/^--- end$/p' "$L3" | grep -q '^PAGE_ATTACHED ui new 1$' \
        && ok "log content: the settings page log (pmcp-ui.log), older part first" || bad "cp log: ui log"
    sed -n '/^--- logs\/pmcp-rg.log.1$/,/^--- logs\/pmcp-rg.log$/p' "$L3" | grep -q '^rg old 1$' && sed -n '/^--- logs\/pmcp-rg.log$/,/^--- logs\/pmcp-ui.log.1$/p' "$L3" | grep -q '^mode=2 src=wired guiding=1 rg new 1$' \
        && ok "log content: rg's change log (pmcp-rg.log), older part first" || bad "cp log: rg change log"
    ! grep -q "^kv in ramdisk$" "$L3" && ok "log content: no Java log read from /ramdisk any more" || bad "cp log: read /ramdisk/pmcp-kombi-view.log"
    rm -f "$JL"/pmcp-kombi-view.log* "$JL"/pmcp-ui.log* "$JL"/pmcp-rg.log* "$W/unit/ramdisk/pmcp-kombi-view.log"
    [ "$before" = "$(snapshot "$W/unit" | grep -v /logs/ | grep -v /ramdisk/)" ] && ok "log save wrote only carplaymaps/logs" || bad "cp log save changed other files"
    for n in 4 5; do run cp-log-save; done; run cp-log-save; rc_is 1; expect_out "CP_LOGS_FULL_5" "sixth refused"
    rm -rf "$W/med3"; logcard
    [ "$(ls "$W/med3/PMCP_LOGS" | grep -c '^cp-log-[1-5].txt$')" = 5 ] && cmp -s "$L2" "$W/med3/PMCP_LOGS/cp-log-2.txt" && ok "log card: CarPlay logs copied" || bad "log card: $(ls "$W/med3/PMCP_LOGS" | tr '\n' ' ')"
    grep -q "^RESULT=OK copied=5 aa_logs=0 cp_logs=5 dm_diag=0 tree_files=[0-9]* si_dumps=0$" "$W/med3/PMCP_LOGS/PMCP_LOGS_RESULT.txt" && ok "log card: RESULT=OK with cp_logs=5" || bad "log card result"
    run log-clear; rc_is 0; [ ! -e "$U/carplaymaps/logs" ] && ok "main menu 9 removes the CarPlay logs" || bad "cp logs left"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [36]
    if want 37 17; then   # section [37], needs 17
    echo "[37] main menu 3 and 4 with unsupported Android Auto AND unsupported Java files at once (no dead end)"
    fresh_unit; factory=$(snapshot "$W/unit")
    run map-install map-square-fps40; feat; run aa-install; confirm_now; S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    printf 'X' >> "$U/carplaymaps/aa/aa-most-feeder"; echo "gamma-zz" > "$U/carplaymaps/aa/AA_BOOT"
    # AA 1.0: a set naming a JAR that is not there is not "plainly ours" (java_part_tolerable), so 3 still says 4 first
    read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s+zz-0479f0fa $jars pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT"
    run status-details; expect_out "$B_FEAT replaces them; Android Auto files too: then $B_AA" "status: 4, then 3"
    before=$(snapshot "$W/unit")
    run aa-install; rc_is 1; expect_out "AA_INSTALL_NEEDS_THE_FEATURES_REPAIRED_FIRST_PRESS_4_THEN_3" "3 first: says 4, then 3"
    [ "$before" = "$(snapshot "$W/unit")" ] && ok "3: nothing changed" || bad "3 changed the unit"
    feat; expect_out "PMCP_FEATURES_RESET_OK" "4 resets the Java set although AA is unsupported"
    expect_out "PMCP_FAIL=FEATURES_STOPPED_AT_java-update_" "then stops before installing"; expect_out "3. Install Android Auto" "and says 3"
    [ ! -e "$U/carplaymaps/HMI_BOOT" ] && ok "unknown set removed" || bad "HMI_BOOT left"
    run aa-install; rc_is 0; expect_out "PMCP_AA_ON_OK mode=gamma set=$S" "3 now replaces Android Auto"
    feat; expect_out "PMCP_FEATURES_ON_OK" "4 again: this card's features"; run status-details; expect_out "Unit state: JAVA" "JAVA"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    # AA 1.0: the same with a plainly ours unknown package (its JAR there): 3 first works and leaves Java as it is
    fresh_unit; factory=$(snapshot "$W/unit")
    run map-install map-square-fps40; feat; run aa-install; confirm_now
    printf 'X' >> "$U/carplaymaps/aa/aa-most-feeder"; echo "gamma-zz" > "$U/carplaymaps/aa/AA_BOOT"
    echo X > "$U/eso/hmi/lsd/jars/pmcp-zz.jar"; read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s+zz-0479f0fa $jars pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT"
    j0=$(snapshot "$W/unit" | grep '/eso/hmi/lsd/\|/carplaymaps/HMI_BOOT')
    run aa-install; rc_is 0; expect_out "left as it is" "3 first: Java left"; expect_out "removing them first" "unknown AA removed"
    expect_out "PMCP_AA_ON_OK mode=gamma set=$S" "then this card's AA"
    [ "$j0" = "$(snapshot "$W/unit" | grep '/eso/hmi/lsd/\|/carplaymaps/HMI_BOOT')" ] && ok "Java part untouched by 3" || bad "3 changed Java"
    feat; expect_out "PMCP_FEATURES_ON_OK" "then 4: this card's features"; run status-details; expect_out "Unit state: JAVA" "JAVA"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [37]

    if want 38 17 27; then   # section [38], needs 17 and 27 (HOOKED)
    echo "[38] after the rescue card: 5 refuses, 6 gives both a new trial (also confirmed sets)"
    fresh_unit; factory=$(snapshot "$W/unit")
    run map-install map-square-fps40; feat; run aa-install; S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    new_start; unit_boot >/dev/null; gal_start >/dev/null; run confirm; expect_out "PMCP_CONFIRM_OK confirmed=2" "both confirmed"
    touch "$W/unit/mnt/persist/pmcp/DISABLED"
    run confirm; rc_is 1; expect_out "switched off by the rescue card ($B_RETRY" "5: switched off by the rescue card"
    run retry; rc_is 0; expect_out "PMCP_JAVA_RETRY_OK" "6: Java"; expect_out "PMCP_AA_RETRY_OK" "6: AA"; expect_out "rescue card switch-off removed" "DISABLED removed"
    [ ! -e "$W/unit/mnt/persist/pmcp/DISABLED" ] && [ ! -e "$W/unit/mnt/persist/pmcp/ok.$ALL" ] && [ ! -e "$W/unit/mnt/persist/pmcp/aa-ok.$S" ] \
        && ok "no confirmation left: both start with a trial" || bad "markers: $(ls "$W/unit/mnt/persist/pmcp")"
    new_start; o=$(unit_boot); case "$o" in "boot=trial "*) ok "next start: Java trial" ;; *) bad "boot: $o" ;; esac
    o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "next AA connection: trial" || bad "AA: $o"
    # outside the AA trial start only: the AA-side message
    run confirm; expect_out "PMCP_CONFIRM_OK confirmed=2" "confirmed again"
    rm -f "$W/unit/mnt/persist/pmcp/aa-ok.$S"; new_start
    run confirm; rc_is 0; expect_out "PMCP_AA_CONFIRM_OK set=$S" "AA outside its trial start: confirmed (no trial needed)"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [38]

    if want 39 17 28; then   # section [39], needs 17 28
    echo "[39] PARTIAL with intact map files: layout switch allowed; CarPlay log in PARTIAL; log card with both kinds"
    fresh_unit; factory=$(snapshot "$W/unit")
    run map-install map-square-fps40; feat
    echo X > "$U/eso/hmi/lsd/jars/pmcp-zz.jar"; read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s+zz-0479f0fa $jars pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT"
    run switch map-clean; rc_is 0; expect_out "PMCP_SWITCH_OK variant=map-clean" "switch in PARTIAL (map files intact)"
    new_start; run cp-log-save; rc_is 0; grep -q "^--- state: PARTIAL" "$U/carplaymaps/logs/cp-log-1.txt" && ok "CarPlay log in PARTIAL: state recorded" || bad "cp log in PARTIAL"
    mkdir -p "$W/unit/mnt/ota/pmcp/logs/aa"; echo "x event=aap.nav_msg msg_id=0x8006 bytes=1" > "$W/unit/mnt/ota/pmcp/logs/aa/gal-hook.log"
    run aa-log-save; rc_is 0
    rm -rf "$W/med3"; logcard
    grep -q "^RESULT=OK copied=2 aa_logs=1 cp_logs=1 dm_diag=0 tree_files=[0-9]* si_dumps=0$" "$W/med3/PMCP_LOGS/PMCP_LOGS_RESULT.txt" && ok "log card: one AA and one CarPlay log" || bad "log card: $(tail -2 "$W/med3/PMCP_LOGS/PMCP_LOGS_RESULT.txt")"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [39]

    if want 40 17 22; then   # section [40], needs 17 22 (SLL/SLM)
    echo "[40] package ui (AID navigation configuration page, Save of trial starts): own JAR, in main 4, java-off and restore exact, shares the mode file"
    UI=$(jid ui)
    ia_steps | grep -q '^java-on ui$' && ok "Install all installs ui (Save on the page)" || bad "Install all leaves ui out"
    tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen features/,/^screen aa_advanced/p' > "$W/feat.esd"
    grep -q '"On ui: AID navigation configuration in App-Connect settings, saves trial starts without the card"' "$W/feat.esd" \
        && grep -q '"Off ui: AID navigation configuration in App-Connect settings, saves trial starts without the card"' "$W/feat.esd" \
        && ok "features: On ui / Off ui" || bad "GEM ui buttons missing in features"
    fresh_unit; factory=$(snapshot "$W/unit")
    run install map-square-fps40; rc_is 0; run java-on nai; rc_is 0; unit_boot > /dev/null; run java-confirm; rc_is 0
    jars_before=$(cd "$U/eso/hmi/lsd/jars" && ls); boot_before=$(cat "$U/carplaymaps/HMI_BOOT")
    run java-on ui; rc_is 0; expect_out "PMCP_JAVA_ON_OK package=ui set=$NAI+$UI" "ui on, set nai+ui"
    [ "$(h "$U/eso/hmi/lsd/jars/$UIF")" = "$(jsha ui)" ] && ok "ui JAR in place" || bad "ui JAR"
    o=$(unit_boot); [ "$o" = "boot=trial set=$NAI+$UI jars=/X/lsd/jars/NavActiveIgnore.jar:/X/lsd/jars/$UIF" ] \
        && ok "next start: one trial loading the ui JAR" || bad "boot: $o"
    o=$(unit_boot); [ "$o" = "boot=no set=$NAI+$UI jars=" ] && ok "without Confirm: the next start is factory" || bad "boot: $o"
    run java-retry; rc_is 0; unit_boot > /dev/null; run java-confirm; rc_is 0
    run java-off ui; rc_is 0; expect_out "PMCP_JAVA_OFF_OK package=ui" "ui off"
    [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$boot_before" ] && [ "$(cd "$U/eso/hmi/lsd/jars" && ls)" = "$jars_before" ] \
        && ok "ui off: the set and the jars folder as before" || bad "after ui off: $(cat "$U/carplaymaps/HMI_BOOT")"
    o=$(unit_boot); [ "$o" = "boot=yes set=${boot_before%% *} jars=/X/lsd/jars/NavActiveIgnore.jar" ] \
        && ok "ui off: the confirmed earlier set loads" || bad "boot: $o"
    run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore after ui: exact factory tree" || bad "restore after ui left changes"
    # main 4 on a set with ui: this card knows ui, so features-reset keeps it and the set grows by the features
    fresh_unit; factory=$(snapshot "$W/unit")
    run map-install map-square-fps40; rc_is 0; run java-on ui; rc_is 0
    feat; rc_is 0; expect_out "PMCP_FEATURES_ON_OK" "main 4 with ui on"
    [ "$(h "$U/eso/hmi/lsd/jars/$UIF")" = "$(jsha ui)" ] && case "$(cut -d' ' -f1 "$U/carplaymaps/HMI_BOOT")" in *"+$UI"|*"+$UI+"*) true ;; *) false ;; esac \
        && ok "main 4 keeps ui in the set" || bad "after main 4: $(cat "$U/carplaymaps/HMI_BOOT")"
    run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    # ui as the only package: java-off ui gives the factory lsd.sh
    fresh_unit; factory=$(snapshot "$W/unit")
    run install map-square-fps40; rc_is 0; run java-on ui; rc_is 0
    run java-off ui; rc_is 0; run verify; expect_out "PMCP_VERIFY_OK state=VIDEO" "ui as the only package: off gives stage A"
    [ "$(h "$U/eso/hmi/lsd/lsd.sh")" = "$STOCK_LSD" ] && ok "factory lsd.sh back" || bad "lsd.sh after ui off"
    run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    # with rg and sl: the page writes the mode sl owns; ui off keeps it, sl off clears it
    fresh_unit; factory=$(snapshot "$W/unit")
    run install map-square-fps40; rc_is 0; run rg-system-on; rc_is 0; run java-on rg; rc_is 0; run java-on sl; rc_is 0
    run java-on ui; rc_is 0
    o=$(unit_boot); case "$o" in "boot=trial "*"$RGF:/X/lsd/jars/$SLF:/X/lsd/jars/$UIF") ok "rg, sl and ui load together" ;; *) bad "boot: $o" ;; esac
    run java-confirm; rc_is 0
    run speedlimit-mode turnto; rc_is 0
    run java-off ui; rc_is 0
    [ "$(cat "$SLM" 2>/dev/null)" = turnto ] && ok "ui off keeps the mode (it belongs to sl)" || bad "ui off changed the mode"
    run java-on ui; rc_is 0; mkdir "$SLL"
    run java-off ui; rc_is 1; expect_out "SPEEDLIMIT_LOCK_BUSY" "ui on/off shares the mode lock (like every package change)"
    rm -rf "$SLL"
    run java-off sl; rc_is 0
    [ ! -e "$SLM" ] && ok "sl off clears the mode, ui stays" || bad "mode left after sl off"
    # issue #12: the page's road-name switch (ROAD_NAME_NEXT): log-clear keeps it, restore removes it with /mnt/persist/pmcp
    printf 'next\n' > "$W/unit/mnt/persist/pmcp/ROAD_NAME_NEXT"
    run log-clear; rc_is 0
    [ -f "$W/unit/mnt/persist/pmcp/ROAD_NAME_NEXT" ] && ok "log-clear keeps the road-name switch" || bad "log-clear removed ROAD_NAME_NEXT"
    run restore; rc_is 0
    [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore after rg+sl+ui: exact factory tree" || bad "tree after restore"
    P="$W/unit/mnt/persist/pmcp"; RDK="$W/unit/ramdisk"; SF=$(sed -n 's/^AA_FEEDER \([0-9a-f]*\) .*/\1/p' "$SDB/pmcp/pmcp.sh")
    case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) EXPCARD=yes ;; *) EXPCARD=no ;; esac
    HOOKEDY=$(echo "$HOOKED" | sed 's/^use=trial/use=yes/')
    # set files, AA_BOOT and the AA markers (what a trial protects): the output switch must not change any of them
    aaf() { (cd "$U/carplaymaps/aa" && for f in *; do echo "$f $(h "$f")"; done); ls "$P" 2>/dev/null | grep '^aa-ok\.\|^aa-trial\.'; ls "$RDK" 2>/dev/null | grep '^pmcp-aa-trial\.'; }
    fi   # [40]
    if want 45 17 40; then   # section [45], needs 17 40
    echo "[45] AA 1.0: main menu 3 installs the direct set; the AA switches change no set file, no AA_BOOT, no marker (no trial)"
    fresh_unit; factory=$(snapshot "$W/unit")
    ! grep -q '^AAX_' <(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh") && ok "no experimental AA set: AA 1.0 is the stable one" || bad "AAX_ key on the card"
    run aa-output direct; rc_is 1; expect_out "PMCP_FAIL=UNKNOWN_ACTION_aa-output" "no AA output choice (user 2026-12-17)"
    run map-install map-square-fps40; feat; run aa-install; rc_is 0; S=$(cat "$U/carplaymaps/aa/AA_BOOT")
    case "$S" in gamma-*-"$(echo "$SF" | cut -c1-8)"-*) ok "3: the set id carries the AA 1.0 feeder: $S" ;; *) bad "set $S" ;; esac
    [ "$(h "$U/carplaymaps/aa/aa-most-feeder")" = "$SF" ] && ! grep -q 'PMCP_AA_OUTPUT' "$U/carplaymaps/aa/feeder.conf" \
        && ok "3: the set's feeder (v24, direct only), its feeder.conf has no output key" || bad "3: feeder or feeder.conf"
    [ ! -e "$P/aa-extra.conf" ] && ok "3: no switch file" || bad "3 wrote aa-extra.conf: $(cat "$P/aa-extra.conf")"
    new_start; o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "first connection: trial" || bad "AA: $o"
    run confirm; rc_is 0; expect_out "PMCP_AA_CONFIRM_OK set=$S" "5 confirms"
    before=$(aaf)
    if [ $EXPCARD = yes ]; then
        run aa-capture 60; rc_is 0; grep -qx 'PMCP_AA_CAPTURE_S=60' "$P/aa-extra.conf" \
            && ok "experimental card: recording on" || bad "aa-extra.conf: $(cat "$P/aa-extra.conf")"
        run aa-status; expect_out "^AA switches: PMCP_AA_CAPTURE_S=60 $" "aa-status shows the switch (no tr on the unit)"
        [ "$before" = "$(aaf)" ] && ok "recording: no marker or set file changed" || bad "recording changed: $(aaf)"
        run aa-capture 5; rc_is 1; expect_out "AA_CAPTURE_MUST_BE_60_OR_off" "aa-capture: unknown value refused"
        run aa-capture off; rc_is 0; grep -qx 'PMCP_AA_CAPTURE_S=0' "$P/aa-extra.conf" && ok "recording off" || bad "capture off"
        # A203-AA reverse-gear test: the hook itself re-grants the cluster after a main-screen focus change when
        # aa-extra.conf has exactly PMCP_AA_SEC_REASSERT=3 (patch_reassert.py); the gal wrapper is not touched (an earlier
        # AA set is recognised by it)
        gal0=$(h "$U/eso/bin/apps/gal")
        run aa-regrant on; rc_is 0; expect_out "PMCP_AA_REGRANT_OK regrant=on" "aa-regrant on"
        grep -qx 'PMCP_AA_SEC_REASSERT=3' "$P/aa-extra.conf" \
            && grep -qx 'PMCP_AA_CAPTURE_S=0' "$P/aa-extra.conf" && ok "re-grant on: the other switches kept" || bad "aa-extra.conf: $(cat "$P/aa-extra.conf")"
        [ "$before" = "$(aaf)" ] && [ "$gal0" = "$(h "$U/eso/bin/apps/gal")" ] && ok "re-grant: no marker, set file or wrapper changed (no trial)" || bad "re-grant changed: $(aaf)"
        run aa-capture 60; rc_is 0; grep -qx 'PMCP_AA_SEC_REASSERT=3' "$P/aa-extra.conf" && ok "re-grant kept when recording changes" || bad "re-grant lost on capture"
        run aa-capture off; rc_is 0
        run aa-regrant maybe; rc_is 1; expect_out "AA_REGRANT_MUST_BE_on_OR_off" "aa-regrant: unknown value refused"
        grep -qx 'PMCP_AA_SEC_REASSERT=3' "$P/aa-extra.conf" && ok "refused value: switch unchanged" || bad "aa-extra.conf changed"
        run aa-regrant off; rc_is 0; grep -qx 'PMCP_AA_SEC_REASSERT=0' "$P/aa-extra.conf" && ! grep -q 'PMCP_AA_SEC_REASSERT=3' "$P/aa-extra.conf" \
            && ok "re-grant off: line 0" || bad "re-grant off: $(cat "$P/aa-extra.conf")"
        # A215-AA: feeder v17 keep-alive switch (PMCP_AA_KEEPALIVE_MS 1000|0 in aa-extra.conf), the other lines kept
        run aa-keepalive off; rc_is 0; expect_out "PMCP_AA_KEEPALIVE_OK keepalive=off" "aa-keepalive off"
        grep -qx 'PMCP_AA_KEEPALIVE_MS=0' "$P/aa-extra.conf" && grep -qx 'PMCP_AA_SEC_REASSERT=0' "$P/aa-extra.conf" \
            && grep -qx 'PMCP_AA_CAPTURE_S=0' "$P/aa-extra.conf" \
            && ok "keep-alive off: the other switches kept" || bad "aa-extra.conf: $(cat "$P/aa-extra.conf")"
        [ "$before" = "$(aaf)" ] && ok "keep-alive: no marker or set file changed (no trial)" || bad "keep-alive changed: $(aaf)"
        run aa-regrant on; rc_is 0; grep -qx 'PMCP_AA_KEEPALIVE_MS=0' "$P/aa-extra.conf" && ok "keep-alive kept when re-grant changes" || bad "keep-alive lost: $(cat "$P/aa-extra.conf")"
        run aa-regrant off; rc_is 0
        run aa-keepalive 500; rc_is 1; expect_out "AA_KEEPALIVE_MUST_BE_on_OR_off" "aa-keepalive: unknown value refused"
        run aa-keepalive on; rc_is 0; grep -qx 'PMCP_AA_KEEPALIVE_MS=1000' "$P/aa-extra.conf" && ! grep -q 'PMCP_AA_KEEPALIVE_MS=0' "$P/aa-extra.conf" \
            && ok "keep-alive on: line 1000" || bad "keep-alive on: $(cat "$P/aa-extra.conf")"
    else
        run aa-capture 60; rc_is 1; expect_out "AA_EXPERIMENTAL_NOT_ON_THIS_CARD" "release card: no recording button action"
        run aa-regrant on; rc_is 1; expect_out "AA_EXPERIMENTAL_NOT_ON_THIS_CARD" "release card: no re-grant button action"
        run aa-keepalive off; rc_is 1; expect_out "AA_EXPERIMENTAL_NOT_ON_THIS_CARD" "release card: no keep-alive button action"
    fi
    run aa-on-exp; rc_is 1; expect_out "AA_EXPERIMENTAL_NOT_ON_THIS_CARD" "aa-on-exp: no experimental set since AA 1.0"
    run aa-install; rc_is 0; expect_out "PMCP_AA_INSTALL_OK (already installed" "3 again: nothing to do"
    [ "$before" = "$(aaf)" ] && ok "3 again: no marker or set file changed" || bad "3 again changed: $(aaf)"
    run aa-remove; rc_is 0; run aa-install; rc_is 0; [ ! -e "$P/aa-extra.conf" ] && ok "3 after AA remove: no switch file, the set's default" || bad "aa-extra.conf left"
    # (b) an earlier card's switch file with the AA output choice (gone 2026-12-17) and a recording switch: 3 (the stable
    # set) drops the output line and, as before, every experimental switch (a release card has no button to turn one off)
    run aa-remove; rc_is 0
    printf '# AA switches
PMCP_AA_OUTPUT=ring
PMCP_AA_CAPTURE_S=60
' > "$P/aa-extra.conf"
    run aa-install; rc_is 0; expect_out "AA output: pmcp's MOST writer (the only one now; the earlier output choice was dropped)" "(b) 3 says the output choice is gone"
    [ ! -e "$P/aa-extra.conf" ] && [ ! -e "$P/aa-extra.conf.pmcp-new" ] \
        && ok "(b) 3: the switch file with PMCP_AA_OUTPUT=ring and the recording switch is gone" || bad "(b) aa-extra.conf: $(cat "$P/aa-extra.conf" 2>&1)"
    ! grep -q 'PMCP_AA_OUTPUT' "$U/carplaymaps/aa/feeder.conf" && grep -qx 'PMCP_AA_MODE=most' "$U/carplaymaps/aa/feeder.conf" \
        && ok "(b) the set's feeder.conf (v24) has no output key" || bad "(b) feeder.conf"
    # only the output line: the file goes
    run aa-remove; rc_is 0; echo "PMCP_AA_OUTPUT=direct" > "$P/aa-extra.conf"
    run aa-install; rc_is 0; [ ! -e "$P/aa-extra.conf" ] && ok "(b) 3: a file with only the output line is removed" || bad "(b) left: $(cat "$P/aa-extra.conf")"
    run restore; rc_is 0; [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "restore: exact factory tree" || bad "tree after restore"
    fi   # [45]

    if want 47 45 17; then   # section [47], needs 45 17
    echo "[47] AA 1.0: main menu 3 leaves a Java part this card does not support when it is plainly ours; otherwise it refuses"
    jbase() { fresh_unit; run map-install map-square-fps40; run java-on nai; rc_is 0; unit_boot > /dev/null; run java-confirm; rc_is 0
              echo X > "$U/eso/hmi/lsd/jars/pmcp-zz.jar"; read s jars < "$U/carplaymaps/HMI_BOOT"
              echo "$s+zz-0479f0fa $jars pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT"; }
    jtree() { snapshot "$W/unit" | grep '/eso/hmi/lsd/\|/carplaymaps/HMI_BOOT'; }
    jbase; run status-details; expect_out "Unit state: PARTIAL" "unknown package zz: Java part PARTIAL"; j0=$(jtree)
    run aa-install; rc_is 0; expect_out "Java part of a version this card does not support: left as it is" "3 says the Java part stays"
    expect_out "PMCP_AA_ON_OK mode=gamma set=$S" "3 installs AA over it"; [ "$j0" = "$(jtree)" ] && ok "Java part untouched (lsd.sh, JARs, HMI_BOOT)" || bad "3 changed the Java part"
    new_start; o=$(gal_start); [ "$o" = "$HOOKED" ] && ok "AA trial as usual" || bad "AA: $o"
    feat; expect_out "PMCP_FEATURES_RESET_OK" "4 then replaces the Java part"; run status-details; expect_out "Android Auto: on" "AA stays on"
    # A251: an lsd.sh that is neither factory nor ours is no longer a reason to refuse (4 replaces it), so it is not here
    for bad_case in missing-jar odd-name count other-jar dup-jar symlink-jar; do
        jbase
        case $bad_case in
            missing-jar) rm -f "$U/eso/hmi/lsd/jars/pmcp-zz.jar" ;;
            odd-name) read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s ${jars% *} ../pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT" ;;
            count) read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s+yy-11111111 $jars" > "$U/carplaymaps/HMI_BOOT" ;;
            other-jar) echo X > "$U/eso/hmi/lsd/jars/Other.jar"; read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s ${jars% *} Other.jar" > "$U/carplaymaps/HMI_BOOT" ;;
            dup-jar) read s jars < "$U/carplaymaps/HMI_BOOT"; echo "$s+yy-11111111 $jars pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT" ;;
            symlink-jar) rm -f "$U/eso/hmi/lsd/jars/pmcp-zz.jar"; ln -s ../lsd.sh "$U/eso/hmi/lsd/jars/pmcp-zz.jar" ;;
        esac
        before=$(snapshot "$W/unit" | grep -v '/ramdisk/')
        run aa-install; rc_is 1; expect_out "AA_INSTALL_NEEDS" "$bad_case: 3 refuses"
        [ "$before" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "$bad_case: nothing changed" || bad "$bad_case: 3 changed the unit"
    done

    # [50] and [55] (updates from the v1.6.0 and v1.7.1 release cards) removed in A251: the installer keeps no knowledge of
    # earlier cards; anything of ours that is not this card's is replaced by the button for that part ([19], [35], [57]).
    fi   # [47]

    if want 56; then   # section [56]
    echo "[56] main menu 10 Reinstall (A188): remove everything, then this card's versions of what was on"
    reinst() {
        _f="$W/sd/menu/reinstall.sh"; [ -f "$_f" ] || _f="$T/fixtures/reinstall.sh"
        sed -e "s#/bin/ksh \$PMCP#$SH $W/sd/pmcp.sh#" -e "s#reinstall-plan map-square #reinstall-plan $MAINV #" "$_f" > "$W/reinstall.sh"
        PMCP_TEST_ROOT="$W/unit" $SH "$W/reinstall.sh" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "10 (reinstall.sh)"
    }
    start_unit
    reinst; rc_is 0; expect_out "REINSTALL_NOTHING_INSTALLED_USE_2_3_4" "factory unit: nothing to reinstall"; expect_out "PMCP_FAIL=REINSTALL_NO_PLAN" "factory unit: stops"
    [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "factory unit: nothing changed" || bad "reinstall changed a factory unit"
    # a unit with a non-default layout, rg + nai np sl (sl in turnto mode), AA with an earlier card's output choice ring
    # (gone 2026-12-17), an earlier np and an earlier AA set (as another card left them)
    run map-install map-clean; rc_is 0; run rg-system-on; rc_is 0
    for p in nai np rg sl; do run java-on $p; rc_is 0; done
    new_start; unit_boot > /dev/null; run java-confirm; rc_is 0; run speedlimit-mode turnto; rc_is 0
    run aa-install; rc_is 0; echo "PMCP_AA_OUTPUT=ring" > "$W/unit/mnt/persist/pmcp/aa-extra.conf"
    old_java np; printf x >> "$U/carplaymaps/aa/libgal_hook.so"; echo "gamma-0a1b2c3d-5d2a0a02-716516eb" > "$U/carplaymaps/aa/AA_BOOT"
    reinst; rc_is 0; expect_out "PMCP_REINSTALL_OK" "reinstall done"
    expect_out "PMCP_PLAN map-install map-clean" "plan keeps the map layout"; expect_out "PMCP_PLAN java-on sl" "plan keeps sl"
    grep -q "PMCP_PLAN aa-output" "$W/out" && bad "plan still has an AA output step" || ok "plan: no AA output step"; expect_out "speed-limit mode now: turnto" "the speed-limit mode is reported"
    expect_out "PMCP_RESTORE_OK" "restore ran first"
    [ "$(cat "$U/carplaymaps/VARIANT")" = map-clean ] && ok "layout map-clean back" || bad "layout: $(cat "$U/carplaymaps/VARIANT")"
    [ "$(cut -d' ' -f1 "$U/carplaymaps/HMI_BOOT")" = "$NAI+$NP+$RG+$(jid sl)" ] && ok "the same packages, this card's versions" || bad "set: $(cat "$U/carplaymaps/HMI_BOOT")"
    [ ! -e "$U/eso/hmi/lsd/jars/pmcp-np-old.jar" ] && [ "$(h "$U/eso/hmi/lsd/jars/$NPF")" = "$(jsha np)" ] && ok "earlier np gone" || bad "JARs: $(ls "$U/eso/hmi/lsd/jars" | grep pmcp | tr '\n' ' ')"
    [ "$(h "$U/carplaymaps/aa/libgal_hook.so")" = "$(msha AA_HOOK)" ] && ! grep -q 'PMCP_AA_OUTPUT' "$W/unit/mnt/persist/pmcp/aa-extra.conf" 2>/dev/null \
        && ok "this card's AA set, no output choice left" || bad "AA after reinstall"
    [ ! -e "$W/unit/mnt/persist/pmcp/native-speedlimit-mode" ] && ok "speed-limit mode set again only after Confirm" || bad "mode file written without a confirmed set"
    run status-details; expect_out "Unit state: JAVA" "after reinstall: JAVA"; expect_out "Android Auto: on mode=gamma" "after reinstall: AA on"
    o=$(unit_boot); case "$o" in "boot=trial "*) ok "first start is a trial" ;; *) bad "boot: $o" ;; esac
    # restore refuses (not a pmcp carplaymaps): nothing written, the plan is not run
    printf x >> "$U/carplaymaps/rollback/lsd.sh"; broken=$(snapshot "$W/unit")
    reinst; rc_is 0; expect_out "PMCP_FAIL=REINSTALL_" "not a pmcp install: reinstall stops"
    [ "$broken" = "$(snapshot "$W/unit")" ] && ok "not a pmcp install: nothing changed" || bad "reinstall wrote on a non-pmcp install"
    fresh_unit
    fi   # [56]

    if want 57 17; then   # section [57], needs 17
    echo "[57] MOST bridge: pmcp-most, the only one (user 2026-12-17); an earlier card's mathsls bridge is replaced by 2 and 1"
    MAN57=$(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh")
    BR_P=$(msha PMCP_MOST); WR_P=$(msha PMCP_MOST_WRAPPER); SU_P=$(msha PMCP_MOST_SUP)
    # mathsls's bridge, supervisor and wrapper of the cards up to 2.2.1: recognition constants in pmcp.sh (no payload file);
    # the files themselves from upstream/mathsls (install.sh clones it for the CarPlay pairing files)
    oldc() { sed -n "s/^.*OLD_MATHSLS_$1_SHA=\"\([0-9a-f]*\)\".*/\1/p" "$SDB/pmcp/pmcp.sh"; }
    OLD_BR=$(oldc BRIDGE); OLD_SU=$(oldc SUP); OLD_WR=$(oldc WRAPPER)
    MS_UP="$REPO/upstream/mathsls/$(pf mathsls_payload)"
    MS_BR="$MS_UP/profiles/$(pf id)/$(pf cluster)/altscreen-most-bridge"; MS_SU="$MS_UP/common/carplay-cluster-supervisor"
    MS_WR="$MS_UP/common/dio_manager.wrapper.sh"
    AB="$U/carplaymaps/altscreen-most-bridge"; LDIO="$U/eso/bin/apps/dio_manager"; MK="$W/unit/mnt/persist/pmcp/most-bridge"
    SV="$U/carplaymaps/carplay-cluster-supervisor"; SM="$W/unit/mnt/persist/pmcp/most-sup"
    MSD="$W/unit/ramdisk/most-src"
    EXP57=no; case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) EXP57=yes ;; esac
    [ -n "$BR_P" ] && [ -n "$WR_P" ] && [ -n "$SU_P" ] && ok "manifest: the pmcp-most set (bridge, wrapper, supervisor)" || bad "card without the pmcp-most set"
    echo "$MAN57" | grep -q '^BRIDGE \|^SUPERVISOR \|^WRAPPER ' && bad "manifest still has mathsls's BRIDGE, SUPERVISOR or WRAPPER" \
        || ok "manifest: none of mathsls's bridge, supervisor, wrapper"
    [ ! -e "$SDB/pmcp/payload/common/altscreen-most-bridge" ] && [ ! -e "$SDB/pmcp/payload/common/carplay-cluster-supervisor" ] \
        && [ ! -e "$SDB/pmcp/payload/common/dio_manager.wrapper.sh" ] && ok "payload: none of mathsls's three files" || bad "payload: mathsls bridge files left"
    [ -n "$(msha SEC)" ] && [ -n "$(msha PAIR_HELPER)" ] && [ -n "$(msha PAIR_CORE)" ] && ok "manifest: mathsls's CarPlay pairing files stay" || bad "pairing files missing"
    [ "$OLD_BR" = fed7dce45f923384fec47861c448b753913f0561ed7e2a279860a5d13f8a44f4 ] && [ "$OLD_SU" = 8e6ac3a85f04c3faca4850c9f09021bdd628fa1653d718f9c3db3be9d8057569 ] \
        && [ "$OLD_WR" = 8c12f6974adf9c8c9eb746e7d033e7fb35a9605e49c31ff2129e8ba938b2633d ] && ok "pmcp.sh: recognition constants of mathsls's bridge, supervisor, wrapper" || bad "OLD_MATHSLS constants: $OLD_BR $OLD_SU $OLD_WR"
    _hm=$(sed -n "/^HASHMAP='/,/^'/p" "$SDB/pmcp/pmcp.sh")
    for _x in "$OLD_BR" "$OLD_SU" "$OLD_WR"; do echo "$_hm" | grep -q "^$_x [0-9a-f]\{40\}$" || bad "HASHMAP: no SHA-1 for ${_x:0:8}"; done
    ls "$SDB/pmcp/menu" | grep -q '^bridge-pmcp-most\|^bridge-mathsls\|^most-sup-\|^aa-output-' && bad "card has Bridge switch, most-sup or AA output buttons" \
        || ok "no Bridge switch, most-sup or AA output buttons"
    [ -f "$SDB/pmcp/menu/bridge-status.sh" ] && ok "Bridge status (read-only) stays" || bad "no bridge-status button"
    [ "$(h "$SDB/pmcp/payload/pmcp-most/pmcp-most-sup")" = "$SU_P" ] && ok "payload: pmcp-most-sup pinned" || bad "pmcp-most-sup payload"
    [ "$(h "$SDB/pmcp/payload/pmcp-most/altscreen-most-bridge")" = "$(h "$PROJ/bridge/prebuilt/altscreen-most-bridge")" ] \
        && [ "$(h "$SDB/pmcp/payload/pmcp-most/pmcp-most-sup")" = "$(h "$PROJ/bridge/prebuilt/pmcp-most-sup")" ] \
        && ok "payload: the bridge and the supervisor are bridge/prebuilt's" || bad "payload not from bridge/prebuilt"
    start_unit; run map-install map-square-fps40; rc_is 0
    run bridge pmcp-most; rc_is 1; expect_out "PMCP_FAIL=UNKNOWN_ACTION_bridge" "no bridge switch action"
    run most-sup pmcp; rc_is 1; expect_out "PMCP_FAIL=UNKNOWN_ACTION_most-sup" "no most-sup action"
    if [ $EXP57 = no ]; then
        ls "$SDB/pmcp/menu" | grep -q '^dm-' && bad "release card has dm buttons" || ok "release card: no dm buttons"
        run dm-path pmcp; rc_is 1; expect_out "PMCP_FAIL=UNKNOWN_ACTION_dm-path" "release card: no dm-path action"
    fi
    restore_exact "restore from pmcp-most gives the exact factory tree"
        # one start of the live dio_manager file in the fake unit (supervisor and pairing helper not started); prints
        # "exec pid=N" for the pid that dio_manager would get (the wrapper's own, exec keeps it)
        dio_start() {
            sed -e "s#/mnt/app/carplaymaps#$U/carplaymaps#g" -e "s#/ramdisk/#$W/unit/ramdisk/#g" \
                -e 's#^        "$SUPERVISOR" >/dev/null 2>&1$#        :#' -e 's#^            "$PAIR_HELPER" --server >/dev/null 2>&1$#            :#' \
                -e 's#^exec "$REAL" "$@"#echo "exec pid=$$"; exit 0#' "$LDIO" > "$W/dio-start.sh"
            env -u LD_PRELOAD $SH "$W/dio-start.sh" 2>&1 | tail -1
        }
        # contract line check (pmcp_most_contract.h 2.): one line, v=1 first, key=value pairs, <= 255 bytes with '\n'
        cline() {
            [ -f "$1" ] && [ "$(wc -l < "$1" | tr -d ' ')" = 1 ] && [ "$(wc -c < "$1" | tr -d ' ')" -le 255 ] \
                && awk 'NR==1 && $1=="v=1" { for (i = 1; i <= NF; i++) if ($i !~ /^[a-z_]+=[A-Za-z0-9_-]+$/) exit 1; exit 0 } { exit 1 }' "$1"
        }
        # the full pmcp-most set (bridge, wrapper, our supervisor), its kept copies, and nothing of mathsls's bridge
        pm_set() {
            [ "$(h "$AB")" = "$BR_P" ] && [ -x "$AB" ] && [ "$(h "$LDIO")" = "$WR_P" ] && [ -x "$LDIO" ] && [ "$(h "$SV")" = "$SU_P" ] && [ -x "$SV" ]
        }
        kept_ok() {
            [ "$(h "$U/carplaymaps/bridge/pmcp-most")" = "$BR_P" ] && [ "$(h "$U/carplaymaps/bridge/dio_manager.wrapper-pmcp-most.sh")" = "$WR_P" ] \
                && [ "$(h "$U/carplaymaps/bridge/pmcp-most-sup")" = "$SU_P" ]
        }
        no_ms() {
            [ ! -e "$U/carplaymaps/bridge/mathsls" ] && [ ! -e "$U/carplaymaps/bridge/carplay-cluster-supervisor.mathsls" ] \
                && [ ! -e "$U/carplaymaps/dio_manager.wrapper.sh" ] && [ ! -e "$MK" ] && [ ! -e "$SM" ]
        }
        deadpid=$($SH -c 'echo $$')
        start_unit
        run teardown off; rc_is 1; expect_out "TEARDOWN_NEEDS_PMCP_MAP_STATE_STOCK" "factory unit: teardown off refused"
        [ ! -e "$W/unit/mnt/persist/pmcp/TEARDOWN_SHIM_OFF" ] && ok "factory unit: no teardown flag written" || bad "flag written on a factory unit"
        run bridge-status; rc_is 0; expect_out "^MOST bridge: none (no CarPlay map installed" "bridge-status on a factory unit: no bridge"
        [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "factory unit: nothing written" || bad "refused action wrote files"
        run map-install map-square-fps40; rc_is 0; expect_out "^MOST bridge: pmcp-most with the pmcp MOST supervisor$" "2 says pmcp-most"
        pm_set && no_ms && ok "install: pmcp-most, its wrapper and our supervisor; nothing of mathsls's bridge, no marker" || bad "install: bridge files"
        kept_ok && ok "install: the bridge, the supervisor and the wrapper kept in carplaymaps/bridge" || bad "install: kept copies"
        [ -z "$(find "$W/unit" -name '*.pmcp-new')" ] && ok "install: no staging leftovers" || bad "leftovers: $(find "$W/unit" -name '*.pmcp-new')"
        run status-details; expect_out "^MOST bridge: pmcp-most (${BR_P:0:8})$" "status: pmcp-most and its sha8"
        expect_out "^  dio_manager wrapper: pmcp-most$" "status: pmcp-most wrapper"
        expect_out "^  MOST supervisor: pmcp$" "status: our supervisor"
        grep -q "not this card's MOST bridge set\|mathsls" "$W/out" && bad "status calls a complete install unfinished or names mathsls" || ok "status: set complete, no mathsls"
        expect_out "Unit state: VIDEO" "pmcp-most wrapper: the map part is ours (VIDEO)"
        before=$(snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v '/persist/pmcp/gem.log')
        run map-install map-square-fps40; rc_is 0; expect_out "already installed: variant map-square-fps40, nothing changed" "2 again: already installed"
        [ "$before" = "$(snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v '/persist/pmcp/gem.log')" ] && ok "2 again changes no file" || bad "2 again changed files"

        echo "  - wrapper: MOST contract owner and wired.session"
        grep -Eq '(^|[^a-z_-])(printf|tr|cut)( |$)' "$LDIO" && bad "pmcp-most wrapper uses printf/tr/cut" || ok "pmcp-most wrapper: no printf, tr, cut"
        rm -rf "$MSD"; o=$(dio_start); p=${o#exec pid=}
        case "$p" in ""|*[!0-9]*) bad "wrapper did not reach the exec: $o" ;; *) ok "wrapper reaches the exec of dio_manager" ;; esac
        [ "$(cat "$MSD/owner")" = "v=1 src=wired pid=$p gen=1 since_ms=0 kind=proxy" ] && cline "$MSD/owner" \
            && ok "owner: v=1 src=wired pid=<dio_manager pid> gen=1 since_ms=0 kind=proxy" || bad "owner: $(cat "$MSD/owner" 2>&1)"
        [ "$(cat "$MSD/wired.session")" = "v=1 state=start gen=1 pid=$p ts_ms=0 reason=start" ] && cline "$MSD/wired.session" \
            && ok "wired.session: v=1 state=start gen=1 pid=<same> ts_ms=0 reason=start" || bad "session: $(cat "$MSD/wired.session" 2>&1)"
        [ "$(ls "$MSD" | tr '\n' ' ')" = "owner wired.session " ] && ok "no tmp file left in most-src" || bad "most-src: $(ls "$MSD")"
        o=$(dio_start); p=${o#exec pid=}
        grep -qx "v=1 src=wired pid=$p gen=2 since_ms=0 kind=proxy" "$MSD/owner" && grep -qx "v=1 state=start gen=2 pid=$p ts_ms=0 reason=start" "$MSD/wired.session" \
            && ok "next dio_manager start: gen 2 (earlier wired owner replaced)" || bad "second start: $(cat "$MSD/owner")"
        echo "v=1 src=aa pid=$$ gen=7 since_ms=5 kind=in" > "$MSD/owner"; rm -f "$MSD/wired.session"
        dio_start > /dev/null
        [ "$(cat "$MSD/owner")" = "v=1 src=aa pid=$$ gen=7 since_ms=5 kind=in" ] && [ ! -e "$MSD/wired.session" ] \
            && ok "live owner of another source (aa): wrapper backs off, writes nothing" || bad "took a live aa owner: $(cat "$MSD/owner")"
        echo "v=1 src=aa pid=$deadpid gen=7 since_ms=5 kind=in" > "$MSD/owner"
        o=$(dio_start); p=${o#exec pid=}
        grep -qx "v=1 src=wired pid=$p gen=8 since_ms=0 kind=proxy" "$MSD/owner" && grep -q " gen=8 " "$MSD/wired.session" \
            && ok "dead owner: taken, gen 7 -> 8" || bad "dead owner: $(cat "$MSD/owner")"
        echo "v=1 src=wireless pid=$$ gen=4294967295 since_ms=5 kind=proxy" > "$MSD/owner"
        o=$(dio_start); p=${o#exec pid=}
        grep -qx "v=1 src=wired pid=$p gen=1 since_ms=0 kind=proxy" "$MSD/owner" && ok "live Wi-Fi owner: the cable wins; gen 4294967295 -> 1 (0 skipped)" || bad "wireless owner: $(cat "$MSD/owner")"
        echo "garbage" > "$MSD/owner"
        dio_start > /dev/null; grep -q "^v=1 src=wired pid=[0-9]* gen=1 " "$MSD/owner" && ok "unparsable owner: taken, gen 1" || bad "garbage owner: $(cat "$MSD/owner")"
        rm -rf "$MSD"; echo x > "$MSD"
        o=$(dio_start); case "$o" in "exec pid="[0-9]*) ok "most-src not creatable: dio_manager still starts" ;; *) bad "wrapper stopped: $o" ;; esac
        rm -f "$MSD"

        echo "  - wrapper: automatic CarPlay snapshot (cp-auto.txt, no CP save log needed)"
        CAL="$W/ca-logs"; CA="$CAL/cp-auto.txt"; RG="$W/unit/ramdisk/carplay-route-guidance"
        # the wrapper with a fake carplay0 (file cp0), dio_manager alive while the file cpalive exists, intervals 2 s / 4 s
        ca_run() { # ca_run LOGROOT: one wrapper run in the background; returns when the watcher wrote its exit line
            sed -e "s#/mnt/app/carplaymaps#$U/carplaymaps#g" -e "s#/ramdisk/#$W/unit/ramdisk/#g" -e "s#/mnt/persist/pmcp/#$W/unit/mnt/persist/pmcp/#g" \
                -e 's#^        "$SUPERVISOR" >/dev/null 2>&1$#        :#' -e 's#^            "$PAIR_HELPER" --server >/dev/null 2>&1$#            :#' \
                -e "s#ifconfig carplay0 >/dev/null 2>&1#test -e $W/cp0#" -e 's#NEXT=60#NEXT=2#' -e 's#NEXT=300#NEXT=4#' \
                -e 's#pidin -p $P 2>/dev/null#echo "$P 1 a b READY"#' -e "s#test \$K -lt 99#test \$K -lt ${CA_CAP:-99}#" \
                -e "s#^exec \"\$REAL\" \"\$@\"#echo \"exec pid=\$\$\"; while test -e $W/cpalive; do sleep 1; done; exit 0#" "$LDIO" > "$W/dio-ca.sh"
            env -u LD_PRELOAD PMCP_LOG_ROOT="$1" $SH "$W/dio-ca.sh" > "$W/ca-out" 2>&1 &
        }
        ca_wait_exit() { # wait (max 20 s) for the n-th "exit pid" line in dio-exit.log
            i=0; while [ "$(grep -c 'exit pid=' "$CAL/dio-exit.log" 2>/dev/null)" != "$1" ] && [ $i -lt 40 ]; do sleep 0.5; i=$((i + 1)); done
        }
        grep -q 'cp-auto.txt' "$LDIO" && ok "live wrapper has the automatic snapshot" || bad "live wrapper without cp-auto"
        rm -rf "$CAL" "$RG"; mkdir -p "$CAL" "$RG"; echo "adapter status A" > "$RG/adapter-status.txt"
        : > "$W/cp0"; : > "$W/cpalive"; ca_run "$CAL"
        i=0; while ! grep -q 'why=periodic' "$CA" 2>/dev/null && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
        cp "$CA" "$W/ca-copy" 2>/dev/null
        grep -q 'why=periodic' "$W/ca-copy" && grep -q '^adapter status A$' "$W/ca-copy" && grep -q '^--- .*/ramdisk/most-src/owner (first 200 lines)$' "$W/ca-copy" \
            && ok "snapshot while carplay0 is up: route guidance status and MOST owner" || bad "periodic snapshot: $(cat "$W/ca-copy" 2>&1)"
        grep -q "^exec pid=" "$W/ca-out" && ok "snapshot run: dio_manager started as before" || bad "wrapper output: $(cat "$W/ca-out")"
        rm -f "$W/cp0"
        i=0; while ! grep -q 'why=gone' "$CA" 2>/dev/null && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
        grep -q 'why=gone' "$CA" && ok "snapshot after carplay0 went away" || bad "no gone snapshot: $(head -1 "$CA" 2>&1)"
        # the thread sample +0 (the stop window) comes before the gone snapshot, which waits >= 4 s
        a=$(grep -n ' +0 1:READY$' "$CAL/dio-exit.log" | head -1 | cut -d: -f1); b=$(grep -n ' cp-auto gone$' "$CAL/dio-exit.log" | head -1 | cut -d: -f1)
        [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] && ok "gone snapshot after the +0 thread sample (dio-exit.log order)" || bad "order: $(cat "$CAL/dio-exit.log")"
        echo "adapter status B" > "$RG/adapter-status.txt"; rm -f "$W/cpalive"; ca_wait_exit 1
        head -1 "$CA" | grep -q 'why=exit' && grep -q '^adapter status B$' "$CA" && [ ! -e "$CA.new" ] && [ ! -e "$CA.1" ] \
            && ok "snapshot at the dio_manager exit, renamed, one file for one run" || bad "exit snapshot: $(ls "$CAL"; head -1 "$CA" 2>&1)"
        # three more runs with a session: the ring keeps 3 runs (cp-auto.txt, .1, .2)
        for r in 2 3 4; do
            echo "adapter status run $r" > "$RG/adapter-status.txt"; : > "$W/cp0"; : > "$W/cpalive"; ca_run "$CAL"
            i=0; while ! grep -q "^adapter status run $r\$" "$CA" 2>/dev/null && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
            rm -f "$W/cp0" "$W/cpalive"; ca_wait_exit $r
        done
        grep -q '^adapter status run 4$' "$CA" && grep -q '^adapter status run 3$' "$CA.1" && grep -q '^adapter status run 2$' "$CA.2" \
            && [ ! -e "$CA.3" ] && ok "ring: newest run in cp-auto.txt, then .1 and .2, no more" || bad "ring: $(ls "$CAL")"
        # a run that never saw carplay0 (no session): the files stay as they are
        before=$(cat "$CA" "$CA.1" "$CA.2" | shasum); : > "$W/cpalive"; ca_run "$CAL"; sleep 1; rm -f "$W/cpalive"; ca_wait_exit 5
        [ "$before" = "$(cat "$CA" "$CA.1" "$CA.2" | shasum)" ] && ok "run without carplay0: no snapshot, ring unchanged" || bad "ring changed without a session"
        # size cap: a big diagnostics file is cut at 24 KB, marked
        awk 'BEGIN { for (i = 0; i < 400; i++) { s = ""; for (j = 0; j < 20; j++) s = s "0123456789"; print i, s } }' > "$RG/guidance-evidence.txt"
        : > "$W/cp0"; : > "$W/cpalive"; ca_run "$CAL"; sleep 1; rm -f "$W/cp0" "$W/cpalive"; ca_wait_exit 6
        sz=$(wc -c < "$CA" | tr -d ' ')
        [ "$sz" -le 24700 ] && grep -q '^--- truncated at 24576 bytes$' "$CA" && ok "snapshot capped at 24 KB ($sz B), marked" || bad "cap: $sz B"
        rm -f "$RG/guidance-evidence.txt"
        # the write cap (99 periodic and gone writes; here 1): the exit snapshot is still written
        rm -rf "$CAL"; mkdir -p "$CAL"; : > "$W/cp0"; : > "$W/cpalive"; CA_CAP=1 ca_run "$CAL"
        i=0; while ! grep -q 'why=periodic' "$CA" 2>/dev/null && [ $i -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
        sleep 5; head -1 "$CA" | grep -q 'why=periodic n=1 ' && ok "cap reached: no more periodic writes" || bad "cap: $(head -1 "$CA")"
        rm -f "$W/cp0" "$W/cpalive"; ca_wait_exit 1
        head -1 "$CA" | grep -q 'why=exit n=2 ' && ok "cap reached: the exit snapshot is still written" || bad "cap exit: $(head -1 "$CA")"
        # leftovers of an interrupted write are cleared at the first write of the next run
        echo old > "$CA.new.123"; : > "$W/cp0"; : > "$W/cpalive"; ca_run "$CAL"; sleep 3; rm -f "$W/cp0" "$W/cpalive"; ca_wait_exit 2
        [ -z "$(ls "$CAL" | grep '\.new')" ] && ok "temp files: per-run name, leftovers cleared" || bad "temp leftovers: $(ls "$CAL")"
        # a snapshot that cannot be written (the log root not writable for new files): dio_manager starts and ends as before
        rm -rf "$CAL"; mkdir -p "$CAL"; : > "$CAL/dio-exit.log"; chmod 555 "$CAL"; : > "$W/cp0"; : > "$W/cpalive"; ca_run "$CAL"; sleep 3
        grep -q "^exec pid=" "$W/ca-out" && ok "unwritable snapshot: dio_manager still starts" || bad "unwritable: $(cat "$W/ca-out")"
        rm -f "$W/cp0" "$W/cpalive"; ca_wait_exit 1
        grep -q 'exit pid=' "$CAL/dio-exit.log" && [ ! -f "$CA" ] && ok "unwritable snapshot: the watcher still ends, no file" || bad "unwritable: $(ls "$CAL")"
        chmod 755 "$CAL"
        # no log root (its parent missing): no watcher, no snapshot, dio_manager starts
        rm -rf "$W/ca-none"; : > "$W/cp0"; : > "$W/cpalive"; ca_run "$W/ca-none/logs"; sleep 3; rm -f "$W/cp0" "$W/cpalive"; sleep 2
        grep -q "^exec pid=" "$W/ca-out" && [ ! -e "$W/ca-none" ] && ok "no log root: no snapshot, nothing made, dio_manager starts" || bad "no log root: $(cat "$W/ca-out")"
        # the unit's log root: log-clear empties the snapshots, restore removes them (exact factory tree below)
        PL="$W/unit/mnt/ota/pmcp/logs"; mkdir -p "$PL"; echo s > "$PL/cp-auto.txt"; echo s > "$PL/cp-auto.txt.1"; echo s > "$PL/cp-auto.txt.2"
        run log-clear; rc_is 0
        ls "$PL" 2>/dev/null | grep -q '^cp-auto' && bad "log-clear left cp-auto files: $(ls "$PL")" || ok "log-clear deletes cp-auto.txt, .1, .2"
        echo s > "$PL/cp-auto.txt"; echo s > "$PL/cp-auto.txt.1"

        echo "  - teardown shim (pmcp-teardown.so, dio-teardown/)"
        TD="$U/carplaymaps/pmcp-teardown.so"; TD_P=$(msha PMCP_TEARDOWN); TOFF="$W/unit/mnt/persist/pmcp/TEARDOWN_SHIM_OFF"
        if [ -n "$TD_P" ]; then
        # 2.2.1: every card carries the shim (car-confirmed 2026-12-17); its off/on buttons on every card's diagnostics
        # screen (supervisor finding F4, user 2026-12-17)
            # the wrapper with the flag path in the fake unit, a test log root, and the exec printing LD_PRELOAD
            dio_preload() {
                rm -rf "$W/td-logs"; mkdir -p "$W/td-logs"
                sed -e "s#/mnt/app/carplaymaps#$U/carplaymaps#g" -e "s#/ramdisk/#$W/unit/ramdisk/#g" -e "s#/mnt/persist/pmcp/#$W/unit/mnt/persist/pmcp/#g" \
                    -e 's#^        "$SUPERVISOR" >/dev/null 2>&1$#        :#' -e 's#^            "$PAIR_HELPER" --server >/dev/null 2>&1$#            :#' \
                    -e 's#^exec "$REAL" "$@"#echo "preload=$LD_PRELOAD"; exit 0#' "$LDIO" > "$W/dio-preload.sh"
                env -u LD_PRELOAD PMCP_LOG_ROOT="$W/td-logs" $SH "$W/dio-preload.sh" 2>&1 | tail -1
            }
            [ -n "$TD_P" ] && [ "$(h "$SDB/pmcp/payload/pmcp-most/pmcp-teardown.so")" = "$(h "$PROJ/dio-teardown/prebuilt/pmcp-teardown.so")" ] \
                && [ "$TD_P" = "$(h "$PROJ/dio-teardown/prebuilt/pmcp-teardown.so")" ] && ok "payload: pmcp-teardown.so is dio-teardown/prebuilt's, pinned" || bad "teardown payload"
            [ "$(h "$TD")" = "$TD_P" ] && [ -r "$TD" ] && [ ! -x "$TD" ] && ok "install: carplaymaps/pmcp-teardown.so, this card's, mode 644" || bad "install: teardown shim $(ls -l "$TD" 2>&1)"
            grep -q 'pmcp-teardown.so' "$LDIO" && ok "live wrapper knows the teardown shim" || bad "live wrapper without the teardown block"
            rm -f "$TOFF"; o=$(dio_preload)
            case "$o" in "preload=$TD:"*core.so*) ok "wrapper: pmcp-teardown.so is the first preload, core.so after it" ;; *) bad "preload order: $o" ;; esac
            grep -q "teardown-shim=preloaded" "$W/td-logs/launcher.log" && ok "launcher.log: teardown-shim=preloaded" || bad "launcher.log: $(cat "$W/td-logs/launcher.log" 2>&1)"
            cp "$TD" "$W/td-full"; : > "$TD"; o=$(dio_preload)
            case "$o" in *pmcp-teardown*) bad "empty pmcp-teardown.so preloaded: $o" ;; "preload="*core.so*) ok "empty pmcp-teardown.so: not preloaded, dio_manager starts" ;; *) bad "empty .so: $o" ;; esac
            cat "$W/td-full" > "$TD"; rm -f "$W/td-full"
            run status-details; expect_out "^  teardown shim: in place$" "status: teardown shim in place"
            mkdir -p "${TOFF%/*}"; : > "$TOFF"; o=$(dio_preload)
            case "$o" in *pmcp-teardown*) bad "TEARDOWN_SHIM_OFF: still preloaded: $o" ;; "preload="*core.so*) ok "TEARDOWN_SHIM_OFF: not preloaded, dio_manager starts" ;; *) bad "flag: $o" ;; esac
            grep -q "teardown-shim=off" "$W/td-logs/launcher.log" && ok "launcher.log: teardown-shim=off" || bad "launcher.log flag: $(cat "$W/td-logs/launcher.log" 2>&1)"
            run status-details; expect_out "^  teardown shim: switched off$" "status: switched off"
            rm -f "$TOFF"; mv "$TD" "$W/td.bak"; o=$(dio_preload)
            case "$o" in *pmcp-teardown*) bad "missing .so preloaded: $o" ;; "preload="*core.so*) ok "no pmcp-teardown.so: dio_manager starts as before" ;; *) bad "missing .so: $o" ;; esac
            grep -q "teardown-shim" "$W/td-logs/launcher.log" && bad "launcher.log names a missing shim" || ok "no pmcp-teardown.so: no teardown-shim line"
            run status-details; expect_out "^  teardown shim: not this card's file$" "status: shim missing"
            expect_out "not this card's MOST bridge set" "status: missing shim = not this card's set"
            run map-install map-square-fps40; rc_is 0; expect_out "MOST bridge updated" "2 puts a missing shim back"
            [ "$(h "$TD")" = "$TD_P" ] && [ ! -x "$TD" ] && pm_set && ok "2: shim back (644), pmcp-most set intact" || bad "2: shim not back"
            echo "an older shim" > "$TD"
            run map-install map-square-fps40; rc_is 0; [ "$(h "$TD")" = "$TD_P" ] && ok "2 overwrites a shim that is not this card's" || bad "foreign shim kept"
            [ -z "$(find "$W/unit" -name '*.pmcp-new')" ] && ok "shim update: no staging leftovers" || bad "leftovers: $(find "$W/unit" -name '*.pmcp-new')"
            # a stale staging copy (power loss inside map_put: the shim is not in place yet), then 2
            rm -f "$TD"; echo half > "$TD.pmcp-new"; run map-install map-square-fps40; rc_is 0
            [ -z "$(find "$W/unit" -name '*.pmcp-new')" ] && [ "$(h "$TD")" = "$TD_P" ] && ok "2 after a stale pmcp-teardown.so.pmcp-new: cleaned, shim intact" || bad "stale shim copy: $(find "$W/unit" -name '*.pmcp-new')"
            # a corrupted shim on the card: 2 refuses before any write
            cp "$W/sd/payload/pmcp-most/pmcp-teardown.so" "$W/td-pay.bak"; printf 'X' >> "$W/sd/payload/pmcp-most/pmcp-teardown.so"; rm -f "$TD"
            before=$(snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v '/persist/pmcp/gem.log')
            run map-install map-square-fps40; rc_is 1; expect_out "HASH_MISMATCH_PMCP_TEARDOWN" "corrupted shim on the card: 2 refused"
            [ "$before" = "$(snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v '/persist/pmcp/gem.log')" ] && ok "corrupted shim on the card: nothing changed" || bad "corrupted shim payload changed files"
            cp "$W/td-pay.bak" "$W/sd/payload/pmcp-most/pmcp-teardown.so"; run map-install map-square-fps40; rc_is 0
            [ "$(h "$TD")" = "$TD_P" ] && ok "card repaired: 2 puts the shim in place" || bad "shim after repair"
            # an install of v2.1.1 (its pmcp-most wrapper, no shim): 2 brings the new wrapper and the shim
            if git -C "$PROJ" show 908bd98:installer/pmcp-most/dio_manager.wrapper.sh > "$W/wr-211" 2>/dev/null \
                && [ "$(h "$W/wr-211")" = 2d8ab92d3f10a3fc2cf3342716b3cd52656d94721d774b0bb3e99d3050cd6dee ]; then
                cat "$W/wr-211" > "$LDIO"; cat "$W/wr-211" > "$U/carplaymaps/bridge/dio_manager.wrapper-pmcp-most.sh"; rm -f "$TD"
                run map-install map-square-fps40; rc_is 0
                pm_set && kept_ok && [ "$(h "$TD")" = "$TD_P" ] && [ ! -x "$TD" ] && [ -z "$(find "$W/unit" -name '*.pmcp-new')" ] \
                    && ok "2 over a v2.1.1 install: new wrapper, shim 644, no leftovers" || bad "2 over v2.1.1: $(h "$LDIO") $(ls -l "$TD" 2>&1)"
            else
                echo "  (v2.1.1 wrapper from git 908bd98 not available: upgrade check skipped)"
            fi
            # (c) "Teardown shim: off/on" on every card (release too), on the diagnostics screen only (F4, user 2026-12-17)
            run teardown off; rc_is 0; expect_out "PMCP_TEARDOWN_OK shim=off" "Teardown shim: off"
            [ -e "$TOFF" ] && ok "teardown off: flag written" || bad "teardown off: no flag"
            run status-details; expect_out "^  teardown shim: switched off$" "status after teardown off"
            run teardown on; rc_is 0; [ ! -e "$TOFF" ] && ok "teardown on: flag removed" || bad "teardown on: flag left"
            run teardown on; rc_is 0; [ ! -e "$TOFF" ] && ok "teardown on again: fine" || bad "teardown on twice"
            run teardown maybe; rc_is 1; expect_out "TEARDOWN_MUST_BE_on_OR_off" "teardown: bad argument refused"
            [ "$(sed -n 's#^/bin/ksh /net/mmx/fs/sda0/pmcp/pmcp.sh ##p' "$SDB/pmcp/menu/teardown-off.sh" 2>/dev/null)" = "teardown off" ] \
                && [ "$(sed -n 's#^/bin/ksh /net/mmx/fs/sda0/pmcp/pmcp.sh ##p' "$SDB/pmcp/menu/teardown-on.sh" 2>/dev/null)" = "teardown on" ] \
                && ok "(c) Teardown shim buttons on this ${EXP57/no/release} card" || bad "(c) teardown buttons missing or wrong"
            _dg=$(tr -d '\r' < "$SDB/esd/Launcher-sda0.esd" | sed -n '/^screen diagnostics/,/^screen features/p')
            echo "$_dg" | grep -q 'menu/teardown-off.sh' && echo "$_dg" | grep -q 'menu/teardown-on.sh' \
                && echo "$_dg" | grep -q '"Teardown shim: off (dio_manager without pmcp-teardown.so; from the next unit start)"' \
                && ok "(c) Teardown shim: off/on on the diagnostics screen" || bad "(c) teardown buttons not on diagnostics"
            [ "$(grep -c 'menu/teardown-off.sh' "$SDB/esd/Launcher-sda0.esd")" = 1 ] && ok "(c) Teardown shim buttons once (not on experimental too)" || bad "(c) teardown buttons twice"
            rm -rf "$W/td-logs" "$W/td.bak" "$W/dio-preload.sh" "$W/td-pay.bak" "$W/wr-211"
        else
        bad "card without pmcp-teardown.so (every card carries it since 2.2.1)"
        fi

        echo "  - CarPlay log with the bridge files"
        new_start; PL="$W/unit/mnt/ota/pmcp/logs"; mkdir -p "$PL" "$MSD"   # A251: logs on /mnt/ota
        echo "bridge: older half" > "$PL/bridge.log.1"; echo "bridge: newer half" > "$PL/bridge.log"
        echo "boot_ms=43001 up_ms=40002 pid=456 latency-reset seq=9 queued=2058 discarded=2050 limit=2048 resets=1" > "$PL/events.log"
        echo "boot_ms=12001 up_ms=9002 pid=455 start stage=2" > "$PL/events.log.1"
        echo "up_ms=1 supervisor-started pid=7" > "$PL/sup.log"
        echo "td older" > "$PL/dio-teardown.log.1"; echo "2026-12-13 21:54:37.953 pid=50 teardown action=shutdown n=1" > "$PL/dio-teardown.log"
        echo "v=1 src=wired pid=123 gen=3 since_ms=0 kind=proxy" > "$MSD/owner"
        echo "v=1 state=start gen=3 pid=123 ts_ms=0 reason=start" > "$MSD/wired.session"
        echo "v=1 ready=1 pid=456 owner_gen=3 ring_gen=2 seq=10 frames=10 drops=0 overruns=0 latency_resets=0 age_ms=5 queue_pkts=0 queue_hi=9 reclaims=0 most_errno=0 up_ms=1000" > "$MSD/consumer"
        run cp-log-save; rc_is 0; expect_out "PMCP_CP_LOG_SAVED file=logs/cp-log-1.txt" "cp log saved"
        L56="$U/carplaymaps/logs/cp-log-1.txt"
        grep -qx -- "--- MOST bridge: pmcp-most; supervisor: pmcp" "$L56" && ok "cp log: active bridge and supervisor" || bad "cp log: bridge line"
        [ "$(sed -n '/^--- logs\/bridge.log.1 /,/^--- logs\/bridge.log /p' "$L56" | sed -n 2p)" = "bridge: older half" ] \
            && [ "$(sed -n '/^--- logs\/bridge.log (/,/^--- logs\/sup.log /p' "$L56" | sed -n 2p)" = "bridge: newer half" ] \
            && ok "cp log: bridge.log.1 then bridge.log" || bad "cp log: bridge logs"
        [ "$(sed -n '/^--- logs\/events.log /,/^--- logs\/bridge.log.1 /p' "$L56" | sed -n 2p)" = "boot_ms=43001 up_ms=40002 pid=456 latency-reset seq=9 queued=2058 discarded=2050 limit=2048 resets=1" ] \
            && [ "$(sed -n '/^--- logs\/events.log.1 /,/^--- logs\/events.log /p' "$L56" | sed -n 2p)" = "boot_ms=12001 up_ms=9002 pid=455 start stage=2" ] \
            && ok "cp log: events.log.1 then events.log (rotated bridge events) before the bridge logs" || bad "cp log: events.log"
        grep -qx "up_ms=1 supervisor-started pid=7" "$L56" && ok "cp log: supervisor log" || bad "cp log: sup.log"
        [ "$(sed -n '/^--- logs\/dio-teardown.log.1 /,/^--- logs\/dio-teardown.log /p' "$L56" | sed -n 2p)" = "td older" ] \
            && grep -qx "2026-12-13 21:54:37.953 pid=50 teardown action=shutdown n=1" "$L56" && ok "cp log: dio-teardown.log.1 then dio-teardown.log" || bad "cp log: teardown log"
        grep -qx "v=1 src=wired pid=123 gen=3 since_ms=0 kind=proxy" "$L56" && grep -qx "v=1 state=start gen=3 pid=123 ts_ms=0 reason=start" "$L56" \
            && grep -q "^v=1 ready=1 pid=456 " "$L56" && [ "$(tail -1 "$L56")" = "--- end" ] && ok "cp log: owner, wired.session, consumer; complete" || bad "cp log: contract files"
        run status-details; expect_out "bridge (this start): v=1 ready=1 pid=456" "status: the bridge's consumer line"
        before=$(snapshot "$W/unit")
        run bridge-status; rc_is 0
        expect_out "^MOST bridge: pmcp-most (${BR_P:0:8})$" "bridge-status: pmcp-most and its sha8"
        expect_out "^  bridge (this start):$" "bridge-status: the consumer heading"; expect_out "^    v=1 ready=1 pid=456 " "bridge-status: the consumer line"
        expect_out "^  v=1 src=wired pid=123 gen=3 since_ms=0 kind=proxy$" "bridge-status: owner"
        expect_out "^  v=1 state=start gen=3 pid=123 ts_ms=0 reason=start$" "bridge-status: wired.session"
        expect_out "^  boot_ms=43001 up_ms=40002 pid=456 latency-reset seq=9 queued=2058 " "bridge-status: the event file"
        expect_out "^  up_ms=1 supervisor-started pid=7$" "bridge-status: supervisor log tail"
        [ "$(tail -1 "$W/out")" = "  bridge: newer half" ] && ok "bridge-status: ends with the newest bridge.log line" || bad "bridge-status log tail: $(tail -1 "$W/out")"
        [ "$before" = "$(snapshot "$W/unit")" ] && ok "bridge-status is read-only" || bad "bridge-status changed files"
        echo "up_ms=30000 summary mem_free_kb=1" > "$PL/diag.log"
        for j in pmcp-kombi-view.log pmcp-kombi-view.log.1 pmcp-rg.log pmcp-rg.log.1 pmcp-aa-np.log pmcp-aa-np.log.1 pmcp-ui.log pmcp-ui.log.1; do echo "java $j" > "$PL/$j"; done
        run log-clear; rc_is 0; [ ! -e "$U/carplaymaps/logs" ] && pm_set && ok "9 deletes the CarPlay log, the bridge set stays" || bad "log-clear"
        [ -d "$PL" ] && [ -z "$(ls -A "$PL")" ] && ok "9 empties /mnt/ota/pmcp/logs (A251; also the Java logs of rg (view and change log), np, ui), the directory stays" || bad "log-clear left logs: $(ls -A "$PL")"
        rm -rf "$W/unit/mnt/ota"

        echo "  - (a) an earlier card's install with mathsls's bridge (cards up to 2.2.1): ours, 2 and 1 bring pmcp-most"
        if card_ok "$MS_BR" "mathsls bridge (upstream/mathsls)" && card_ok "$MS_SU" "mathsls supervisor" && card_ok "$MS_WR" "mathsls wrapper" \
            && [ "$(h "$MS_BR")" = "$OLD_BR" ] && [ "$(h "$MS_SU")" = "$OLD_SU" ] && [ "$(h "$MS_WR")" = "$OLD_WR" ]; then
            # ms_old CHOICE: what an earlier card left with mathsls's bridge in use: its bridge, supervisor and wrapper live,
            # the copies in carplaymaps (wrapper copy, bridge/mathsls, bridge/carplay-cluster-supervisor.mathsls) and the
            # choice marker most-bridge (mathsls | pmcp-most | none) plus, on experimental cards, most-sup
            ms_old() {
                cat "$MS_BR" > "$AB"; cat "$MS_SU" > "$SV"; cat "$MS_WR" > "$LDIO"; chmod 755 "$AB" "$SV" "$LDIO"
                mkdir -p "$U/carplaymaps/bridge" "${MK%/*}"
                cp "$MS_WR" "$U/carplaymaps/dio_manager.wrapper.sh"; cp "$MS_BR" "$U/carplaymaps/bridge/mathsls"
                cp "$MS_SU" "$U/carplaymaps/bridge/carplay-cluster-supervisor.mathsls"
                chmod 755 "$U/carplaymaps/dio_manager.wrapper.sh" "$U/carplaymaps/bridge/mathsls" "$U/carplaymaps/bridge/carplay-cluster-supervisor.mathsls"
                rm -f "$MK" "$SM"; [ "$1" = none ] || echo "$1" > "$MK"; [ "${2:-}" = sup ] && echo mathsls > "$SM"
                return 0
            }
            ms_old mathsls sup
            run status-details; expect_out "Unit state: VIDEO" "(a) mathsls's bridge (your choice): a pmcp install, map part works (VIDEO)"
            expect_out "^MOST bridge: mathsls (${OLD_BR:0:8})$" "(a) status: mathsls of an earlier card"
            expect_out "^  dio_manager wrapper: mathsls (earlier card)$" "(a) status: mathsls's wrapper"
            expect_out "^  MOST supervisor: mathsls (an earlier card's)$" "(a) status: mathsls's supervisor"
            expect_out "mathsls bridge files of an earlier card" "(a) status: leftovers named"
            expect_out "not this card's MOST bridge set" "(a) status: not this card's set"
            expect_out "^  teardown shim: not loaded$" "(a) status: shim not loaded under mathsls's wrapper"
            run teardown on; rc_is 0; expect_out "not loaded now: the live dio_manager wrapper is not this card's" "(a) teardown under mathsls's wrapper: says not loaded"
            run reinstall-plan map-square-fps40; rc_is 0; grep -q "PMCP_PLAN bridge" "$W/out" && bad "(a) 10 plans a bridge step" || ok "(a) 10: no bridge step"
            run java-on nai; rc_is 0; HB=$(cat "$U/carplaymaps/HMI_BOOT")
            run map-install map-square-fps40; rc_is 0
            expect_out "^MOST bridge: your choice mathsls (an earlier card) is not on this card any more; pmcp-most replaces it$" "(a) 2 says the choice mathsls is gone"
            expect_out "MOST bridge: pmcp-most (was mathsls); supervisor: pmcp" "(a) 2: pmcp-most, was mathsls"
            expect_out "PMCP_MAP_INSTALL_OK (variant map-square-fps40 already installed; MOST bridge updated)" "(a) 2: map unchanged, bridge updated"
            grep -q "removing everything first\|PMCP_RESTORE_OK" "$W/out" && bad "(a) 2 restored" || ok "(a) 2: no restore"
            pm_set && kept_ok && no_ms && [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$HB" ] && [ -z "$(find "$W/unit" -name '*.pmcp-new')" ] \
                && ok "(a) 2: pmcp-most set, mathsls's files and both markers gone, Java set kept, no staging leftovers" || bad "(a) 2 update: $(ls "$U/carplaymaps" "$U/carplaymaps/bridge" "${MK%/*}" | tr '\n' ' ')"
            run status-details; grep -q "not this card's MOST bridge set\|mathsls" "$W/out" && bad "(a) status after 2 still names mathsls" || ok "(a) status after 2: this card's set"
            run map-install map-square-fps40; rc_is 0; expect_out "already installed: variant map-square-fps40, nothing changed" "(a) 2 again: already installed"
            run java-off nai; rc_is 0
            # a v1.9.0-like install: mathsls's set, no carplaymaps/bridge, no choice
            ms_old none; rm -rf "$U/carplaymaps/bridge"
            run map-install map-square-fps40; rc_is 0
            expect_out "^MOST bridge: mathsls of an earlier card is not on this card any more; pmcp-most replaces it$" "(a) no choice (v1.9.0-like): 2 says so"
            pm_set && kept_ok && no_ms && ok "(a) no choice, no bridge/: 2 brings the pmcp-most set and its copies" || bad "(a) v1.9.0-like: $(ls "$U/carplaymaps")"
            # a 2.x install with pmcp-most chosen: only mathsls's copies and the markers are left over; 2 removes them
            ms_old pmcp-most sup
            cat "$SDB/pmcp/payload/pmcp-most/altscreen-most-bridge" > "$AB"; cat "$SDB/pmcp/payload/pmcp-most/pmcp-most-sup" > "$SV"
            cat "$SDB/pmcp/payload/pmcp-most/dio_manager.wrapper.sh" > "$LDIO"; pm_set || bad "(a) test setup: pmcp-most set not in place"
            run status-details; expect_out "mathsls bridge files of an earlier card" "(a) leftovers next to pmcp-most: status names them"
            run map-install map-square-fps40; rc_is 0; expect_out "MOST bridge updated" "(a) 2 with leftovers: bridge set updated"
            grep -q "is not on this card any more" "$W/out" && bad "(a) leftovers only: 2 claims mathsls was in use" || ok "(a) leftovers only: no mathsls note"
            pm_set && no_ms && ok "(a) 2: leftovers and markers removed, pmcp-most set intact" || bad "(a) leftovers: $(ls "$U/carplaymaps" "$U/carplaymaps/bridge" | tr '\n' ' ')"
            # Install all over an earlier card's mathsls install: says so, then restore and everything fresh
            if [ -f "$W/sd/menu/install-all.sh" ]; then
                ms_old mathsls
                iall; rc_is 0
                expect_out "^- MOST bridge: your choice mathsls (an earlier card) is not on this card any more; pmcp-most replaces it$" "(a) 1 says the choice mathsls is gone"
                expect_out "PMCP_RESTORE_OK" "(a) 1: restore first"; expect_out "PMCP_INSTALL_ALL_OK" "(a) 1: Install all done"
                pm_set && kept_ok && no_ms && ok "(a) 1: fresh pmcp-most set, nothing of mathsls" || bad "(a) 1: bridge files"
            fi
            # restore from an earlier card's mathsls install: the exact factory tree (factory dio_manager from stock_first)
            ms_old mathsls sup
            restore_exact "(a) restore from an earlier card's mathsls install: exact factory tree"
            start_unit; run map-install map-square-fps40; rc_is 0
        elif [ -e "$MS_BR" ] && [ -e "$MS_SU" ] && [ -e "$MS_WR" ]; then
            # present but not the files earlier cards installed: the migration test would silently prove nothing
            bad "(a) upstream/mathsls files differ from OLD_MATHSLS_* (earlier cards' set): migration test not run"
        fi
        echo "  - foreign bridge and supervisor files, restore"
        echo junk >> "$AB"
        run status-details; expect_out "MOST bridge: not this card's file" "foreign bridge file reported"
        run map-install map-square-fps40; rc_is 0; pm_set && no_ms && ok "2 replaces a foreign bridge file" || bad "foreign bridge not replaced"
        # A251: a supervisor that is not this card's (an earlier card's, any file) with a Java set: 2 overwrites it, nothing
        # restored (A247 needed a list of earlier supervisors for this; car 2026-11-27, wl and AA lost)
        run java-on nai; rc_is 0; HB=$(cat "$U/carplaymaps/HMI_BOOT")
        echo "an earlier supervisor" > "$U/carplaymaps/carplay-cluster-supervisor"
        run status-details; expect_out "^  MOST supervisor: not a file of this card$" "status: a supervisor not this card's is named"
        run map-install map-square-fps40; rc_is 0
        grep -q "removing everything first\|PMCP_RESTORE_OK" "$W/out" && bad "2 restored for a foreign supervisor" || ok "2 with a foreign supervisor: no restore"
        expect_out "PMCP_MAP_INSTALL_OK (variant map-square-fps40 already installed; MOST bridge updated)" "2: supervisor overwritten (bridge set update)"
        [ "$(h "$U/carplaymaps/carplay-cluster-supervisor")" = "$(h "$SDB/pmcp/payload/pmcp-most/pmcp-most-sup")" ] \
            && [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$HB" ] && ok "2: this card's supervisor, Java set kept" || bad "2: supervisor or Java set"
        run java-off nai; rc_is 0
        # A251: the bridge of the card before (93bad193, in no list) with a Java set: 2 overwrites it, nothing restored
        # (car 2026-11-28: card a6e484fe took it for mixed files and removed AA and the Java set again)
        if git -C "$T/../.." show 48926d2:bridge/prebuilt/altscreen-most-bridge > "$W/br-93ba" 2>/dev/null \
            && [ "$(h "$W/br-93ba")" = 93bad193f7351eecdb6808e8ffd96ae5e8b31caf8e2ab08802e6d57e46dab79c ]; then
            run java-on nai; rc_is 0; HB=$(cat "$U/carplaymaps/HMI_BOOT")
            cat "$W/br-93ba" > "$U/carplaymaps/altscreen-most-bridge"
            run map-install map-square-fps40; rc_is 0
            grep -q "removing everything first\|PMCP_RESTORE_OK" "$W/out" && bad "2 restored for an earlier bridge" || ok "2 with the 93bad193 bridge: no restore"
            [ "$(h "$U/carplaymaps/altscreen-most-bridge")" = "$(h "$SDB/pmcp/payload/pmcp-most/altscreen-most-bridge")" ] \
                && [ "$(cat "$U/carplaymaps/HMI_BOOT")" = "$HB" ] && ok "2: this card's bridge, Java set kept" || bad "2: bridge or Java set"
            run status-details; expect_out "Unit state: JAVA" "2 with an earlier bridge: JAVA"
            run java-off nai; rc_is 0
        else
            echo "  (93bad193 bridge from git 48926d2 not available: earlier-bridge check skipped)"
        fi
        restore_exact "restore from pmcp-most: exact factory tree"
        start_unit; run map-install map-square-fps40; rc_is 0; echo junk >> "$AB"
        cp "$SDB/pmcp/payload/pmcp-most/altscreen-most-bridge" "$W/pm.bak"; printf 'X' >> "$W/sd/payload/pmcp-most/altscreen-most-bridge"
        before=$(snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v '/persist/pmcp/gem.log')
        run map-install map-square-fps40; rc_is 1; expect_out "HASH_MISMATCH_PMCP_MOST" "corrupted payload: 2 refused"
        [ "$before" = "$(snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v '/persist/pmcp/gem.log')" ] && ok "corrupted payload: nothing changed" || bad "corrupted payload changed files"
        cp "$W/pm.bak" "$W/sd/payload/pmcp-most/altscreen-most-bridge"
        restore_exact "restore after a refused update: exact factory tree"


    # MOST supervisor stage 5 (docs 23, A218): the factory VW encoder's MOST path. Every card: the lsd.sh block makes the
    # link, and restore / the last java-off / the rescue card put the factory displaymanager.json back when it is ours
    # (verified copy in rollback/). Experimental cards: dm-path pmcp|factory, dm-link drop|make, dm-diag.
    fi   # [57]
    if want 63; then   # section [63]
    echo "[63] AID map scale, wired CarPlay (AID_SCALE_CP): copies per layout, the wrapper's choice, fail-safe to core.so"
    LDIO="$U/eso/bin/apps/dio_manager"; CM="$U/carplaymaps"; AF="$W/unit/mnt/persist/pmcp/AID_SCALE_CP"
    # the card: both copies of every layout, each differing from the layout's core.so only in the physical size
    # (build_core.py phys_w 0x2ad0, phys_h 0x2af0: 240x144 -> 267x160 / 300x180 mm)
    _bad=""
    for _k in $(sed -n "s/^CORE_\([a-z0-9-]*\) .*/\1/p" "$SDB/pmcp/pmcp.sh"); do
        for _p in 90 80; do
            [ -n "$(msha AID${_p}_$_k)" ] && [ "$(h "$SDB/pmcp/payload/core/$_k-aid$_p/core.so")" = "$(msha AID${_p}_$_k)" ] || _bad="$_bad AID${_p}_$_k"
            python3 -I - "$SDB/pmcp/payload/core/$_k/core.so" "$SDB/pmcp/payload/core/$_k-aid$_p/core.so" $_p <<'PYEOF' || _bad="$_bad diff:$_k-$_p"
import struct, sys
a, b = open(sys.argv[1], "rb").read(), open(sys.argv[2], "rb").read()
want = {"90": (267, 160), "80": (300, 180)}[sys.argv[3]]
def imm(d, o):
    i = struct.unpack_from("<I", d, o)[0]
    if i & 0xFFF00000 == 0xE3A00000:
        r, v = (i >> 8) & 0xF, i & 0xFF
        return ((v >> 2 * r) | (v << (32 - 2 * r))) & 0xFFFFFFFF if r else v
    if i & 0xFFF00000 == 0xE3000000:
        return ((i >> 16) & 0xF) << 12 | (i & 0xFFF)
    return None
diff = [i for i in range(len(a)) if a[i] != b[i]]
sys.exit(0 if len(a) == len(b) and all(0x2AD0 <= i < 0x2AD4 or 0x2AF0 <= i < 0x2AF4 for i in diff)
         and (imm(a, 0x2AD0), imm(a, 0x2AF0)) == (240, 144) and (imm(b, 0x2AD0), imm(b, 0x2AF0)) == want else 1)
PYEOF
        done
    done
    [ -z "$_bad" ] && ok "card: 90 % and 80 % copy of every layout, pinned, only the physical size differs" || bad "scale copies:$_bad"
    # one start of the live wrapper (flag, ramdisk and carplaymaps in the fake unit); prints the preload and the
    # arguments dio_manager would get
    aid_dio() {
        rm -rf "$W/as-logs"; mkdir -p "$W/as-logs" "$W/unit/ramdisk"
        sed -e "s#/mnt/app/carplaymaps#$CM#g" -e "s#/ramdisk/#$W/unit/ramdisk/#g" -e "s#/mnt/persist/pmcp/#$W/unit/mnt/persist/pmcp/#g" \
            -e 's#^        "$SUPERVISOR" >/dev/null 2>&1$#        :#' -e 's#^            "$PAIR_HELPER" --server >/dev/null 2>&1$#            :#' \
            -e 's|^exec "$REAL" "$@"|echo "preload=$LD_PRELOAD args=$#:$1:$2"; exit 0|' "$LDIO" > "$W/dio-as.sh"
        env -u LD_PRELOAD PMCP_LOG_ROOT="$W/as-logs" $SH "$W/dio-as.sh" a1 "b 2" 2>&1 | tail -1
    }
    # aid_case LABEL WANT(core.so|core-aid90.so|core-aid80.so) RESULT-PATTERN
    aid_case() {
        rm -f "$W/unit/ramdisk/pmcp-aid-scale"
        o=$(aid_dio); r=$(cat "$W/unit/ramdisk/pmcp-aid-scale" 2>/dev/null)
        case "$o" in
            *"$CM/$2:"*"args=2:a1:b 2") case "$r" in $3) ok "$1: $2 ($r)" ;; *) bad "$1: result '$r' (wanted $3)" ;; esac ;;
            *) bad "$1: wanted $2, got: $o" ;;
        esac
    }
    start_unit; run map-install $MAINV; rc_is 0
    for _p in 90 80; do
        [ "$(h "$CM/core-aid$_p.so")" = "$(msha AID${_p}_$MAINV)" ] && [ -r "$CM/core-aid$_p.so" ] && [ ! -x "$CM/core-aid$_p.so" ] \
            && ok "install: core-aid$_p.so is $MAINV's $_p % copy, mode 644" || bad "install: core-aid$_p.so $(ls -l "$CM/core-aid$_p.so" 2>&1)"
    done
    s90=$(shasum -a 1 < "$CM/core-aid90.so" | cut -d' ' -f1); s80=$(shasum -a 1 < "$CM/core-aid80.so" | cut -d' ' -f1)
    [ "$(cat "$CM/AID_SCALE_SET")" = "variant $MAINV
90 $s90 75099
80 $s80 75099" ] && ok "install: AID_SCALE_SET names the layout and the copies' SHA-1" || bad "AID_SCALE_SET: $(cat "$CM/AID_SCALE_SET" 2>&1)"
    [ "$(cat "$CM/FEATURES")" = "features aid-scale" ] && ok "install: FEATURES = features aid-scale (the ui's marker)" || bad "FEATURES: $(cat "$CM/FEATURES" 2>&1)"
    ls "$U" | grep -q '^\.carplaymaps-' && bad "install left staging" || ok "install: no staging left"
    grep -q 'pmcp-aid-scale' "$LDIO" && ok "live wrapper has the AID map scale block" || bad "live wrapper without the scale block"
    grep -Eq '(^|[^a-z_-])(printf|tr|cut)( |$)' "$LDIO" && bad "wrapper uses printf/tr/cut" || ok "wrapper: no printf, tr, cut"
    bash --posix -n "$LDIO" 2>/dev/null && ok "wrapper: bash --posix -n" || bad "wrapper: posix syntax"
    grep -v '^ *#' "$LDIO" | grep -q 'sha1sum\|/net/rcc\|shasum' && bad "wrapper hashes at start (sha1sum or /net/rcc)" \
        || ok "wrapper: no hashing, no /net/rcc tool in the dio_manager start (supervisor 2026-12-21)"
    rm -rf "$W/unit/mnt/persist/pmcp"
    aid_case "no flag" core.so "scale=100 why=no-flag"
    grep -q '^aid-scale=100 why=no-flag$' "$W/as-logs/launcher.log" && ok "launcher.log: aid-scale=100 why=no-flag" || bad "launcher.log: $(cat "$W/as-logs/launcher.log" 2>&1)"
    mkdir -p "${AF%/*}"
    echo 100 > "$AF"; aid_case "flag 100" core.so "scale=100 why=flag-100"
    echo 90 > "$AF"; aid_case "flag 90" core-aid90.so "scale=90 core=core-aid90.so layout=$MAINV"
    grep -q "^aid-scale=90 core=core-aid90.so layout=$MAINV\$" "$W/as-logs/launcher.log" && ok "launcher.log: aid-scale=90" || bad "launcher.log 90: $(cat "$W/as-logs/launcher.log" 2>&1)"
    echo 80 > "$AF"; aid_case "flag 80" core-aid80.so "scale=80 core=core-aid80.so layout=$MAINV"
    printf 90 > "$AF"; aid_case "flag 90 without a newline" core-aid90.so "scale=90 *"
    for _v in 70 85 0900 abc "90 80" "-1"; do echo "$_v" > "$AF"; aid_case "flag '$_v'" core.so "scale=100 why=flag-invalid"; done
    : > "$AF"; aid_case "empty flag" core.so "scale=100 why=no-flag"
    rm -f "$AF"; mkdir "$AF"; aid_case "flag is a directory" core.so "scale=100 why=no-flag"; rmdir "$AF"
    echo 90 > "$AF"
    run status-details; expect_out "^  AID map scale copies: in place$" "status: copies in place"
    aid_dio >/dev/null; run status-details; expect_out "AID map scale this start: scale=90 core=core-aid90.so" "status: this start's choice"
    # every broken or unverified piece: core.so, dio_manager still starts with its arguments
    mv "$CM/core-aid90.so" "$W/c90"; aid_case "copy missing" core.so "scale=100 why=copy-missing want=90"
    : > "$CM/core-aid90.so"; aid_case "copy empty" core.so "scale=100 why=copy-missing want=90"
    cp "$W/c90" "$CM/core-aid90.so"; printf x >> "$CM/core-aid90.so"; aid_case "copy one byte longer" core.so "scale=100 why=size-mismatch want=90"
    head -c 1000 "$W/c90" > "$CM/core-aid90.so"; aid_case "copy cut short" core.so "scale=100 why=size-mismatch want=90"
    cp "$W/c90" "$CM/core-aid90.so"; cp "$CM/AID_SCALE_SET" "$W/set"
    rm -f "$CM/AID_SCALE_SET"; aid_case "AID_SCALE_SET missing" core.so "scale=100 why=set-not-this-layout want=90"
    sed "s/^variant .*/variant map-square-fps40/" "$W/set" > "$CM/AID_SCALE_SET"; aid_case "AID_SCALE_SET of another layout" core.so "scale=100 why=set-not-this-layout want=90"
    grep -v '^90 ' "$W/set" > "$CM/AID_SCALE_SET"; aid_case "AID_SCALE_SET without the 90 line" core.so "scale=100 why=set-invalid want=90"
    sed "s/^90 [0-9a-f]*/90 XYZ/" "$W/set" > "$CM/AID_SCALE_SET"; aid_case "AID_SCALE_SET with a bad SHA-1" core.so "scale=100 why=set-invalid want=90"
    sed "s/^\(90 [0-9a-f]*\) .*/\1 75x99/" "$W/set" > "$CM/AID_SCALE_SET"; aid_case "AID_SCALE_SET size not a number" core.so "scale=100 why=set-invalid want=90"
    sed "s/^\(90 [0-9a-f]*\) .*/\1/" "$W/set" > "$CM/AID_SCALE_SET"; aid_case "AID_SCALE_SET without the size" core.so "scale=100 why=set-invalid want=90"
    sed "s/^\(90 [0-9a-f]*\) .*/\1 75100/" "$W/set" > "$CM/AID_SCALE_SET"; aid_case "AID_SCALE_SET with another size" core.so "scale=100 why=size-mismatch want=90"
    cp "$W/set" "$CM/AID_SCALE_SET"; mv "$CM/VARIANT" "$W/variant"; aid_case "VARIANT missing" core.so "scale=100 why=set-not-this-layout want=90"
    mv "$W/variant" "$CM/VARIANT"
    aid_case "all intact again" core-aid90.so "scale=90 *"
    chmod 000 "$W/unit/ramdisk"; o=$(aid_dio); chmod 755 "$W/unit/ramdisk"
    case "$o" in *"$CM/core-aid90.so:"*"args=2:a1:b 2") ok "ramdisk not writable: the choice stands, dio_manager starts" ;; *) bad "ramdisk not writable: $o" ;; esac
    # 2 on the same layout puts a missing or changed piece back (no restore); switch brings the new layout's copies
    rm -f "$CM/FEATURES" "$CM/AID_SCALE_SET"; printf x >> "$CM/core-aid80.so"
    run status-details; expect_out "AID map scale copies: not this card's" "status: copies not this card's"
    run map-install $MAINV; rc_is 0; expect_out "AID map scale copies added" "2: copies added on the same layout"
    [ "$(h "$CM/core-aid80.so")" = "$(msha AID80_$MAINV)" ] && [ "$(cat "$CM/FEATURES")" = "features aid-scale" ] && cmp -s "$CM/AID_SCALE_SET" "$W/set" \
        && ok "2: copies, AID_SCALE_SET and FEATURES are this card's again" || bad "2 repair: $(ls "$CM")"
    run map-install $MAINV; rc_is 0; expect_out "already installed: variant $MAINV, nothing changed" "2 again: nothing changed"
    run switch map-square-fps40; rc_is 0
    [ "$(h "$CM/core-aid90.so")" = "$(msha AID90_map-square-fps40)" ] && [ "$(h "$CM/core-aid80.so")" = "$(msha AID80_map-square-fps40)" ] \
        && [ "$(sed -n 1p "$CM/AID_SCALE_SET")" = "variant map-square-fps40" ] && [ "$(cat "$CM/FEATURES")" = "features aid-scale" ] \
        && ok "switch: the new layout's copies, AID_SCALE_SET and FEATURES" || bad "switch: $(cat "$CM/AID_SCALE_SET" 2>&1)"
    echo 80 > "$AF"; aid_case "after switch, flag 80" core-aid80.so "scale=80 core=core-aid80.so layout=map-square-fps40"
    ls "$CM" | grep -q 'pmcp-new' && bad "switch left .pmcp-new files" || ok "switch: no .pmcp-new left"
    # an interrupted switch (core.so and VARIANT new, the old layout's copies and set): core.so
    cp "$CM/AID_SCALE_SET" "$W/set2"; echo map-square > "$CM/VARIANT"
    aid_case "interrupted switch (set of the old layout)" core.so "scale=100 why=set-not-this-layout want=80"
    echo map-square-fps40 > "$CM/VARIANT"
    # an earlier card's install (no copies, no set, no marker): 2 adds them; the wrapper meanwhile uses core.so
    rm -f "$CM/core-aid90.so" "$CM/core-aid80.so" "$CM/AID_SCALE_SET" "$CM/FEATURES"
    aid_case "earlier install without copies" core.so "scale=100 why=copy-missing want=80"
    run map-install map-square-fps40; rc_is 0; expect_out "AID map scale copies added" "2 on an earlier install: copies added"
    aid_case "after 2" core-aid80.so "scale=80 *"
    run switch map-square-fps40; rc_is 1; expect_out "SWITCH_ALREADY_map-square-fps40" "switch to the same layout: refused"
    expect_out "missing AID map scale copies are added by" "switch to the same layout: says 2 / Install all adds copies"
    # a corrupted copy on the card stops switch and 2 (map overwrite) before anything on the unit changes (layout,
    # copies, AID_SCALE_SET and FEATURES of the old layout stay; the start keeps the old layout's copy)
    nopend() { ls -a "$CM" "$U" | grep -q 'pmcp-new\|^\.carplaymaps-' && echo leftovers; }
    unit_now() { snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v '/persist/pmcp/gem.log'; }
    A80="$W/sd/payload/core/$MAINV-aid80/core.so"; cp "$A80" "$W/a80.bak"; printf x >> "$A80"
    before=$(unit_now)
    run switch $MAINV; rc_is 1; expect_out "AID80_$MAINV" "switch: corrupted 80 % copy on the card refused"
    [ "$before" = "$(unit_now)" ] && [ -z "$(nopend)" ] && ok "switch refused: unit unchanged (old layout, its copies and set), no .pmcp-new" || bad "switch refused: unit changed $(nopend)"
    aid_case "after the refused switch" core-aid80.so "scale=80 core=core-aid80.so layout=map-square-fps40"
    printf x >> "$CM/libcarplay-security-bridge.so"; before=$(unit_now)
    run map-install $MAINV; rc_is 1; expect_out "AID80_$MAINV" "2 on mixed map files: corrupted 80 % copy on the card refused"
    [ "$before" = "$(unit_now)" ] && [ -z "$(nopend)" ] && ok "2 refused: unit unchanged, no .pmcp-new" || bad "2 refused: unit changed $(nopend)"
    cp "$W/a80.bak" "$A80"
    # 2 on mixed map files with the copies (Install all's map step): map overwrite, new layout with its copies
    run map-install $MAINV; rc_is 0; expect_out "map files overwritten with this card's; variant $MAINV" "2 on mixed map files: overwritten"
    scale_files() { [ "$(h "$CM/core-aid90.so")" = "$(msha AID90_$1)" ] && [ "$(h "$CM/core-aid80.so")" = "$(msha AID80_$1)" ] \
        && [ "$(sed -n 1p "$CM/AID_SCALE_SET")" = "variant $1" ] && [ "$(cat "$CM/FEATURES")" = "features aid-scale" ]; }
    scale_files $MAINV && [ -z "$(nopend)" ] && ok "map overwrite: $MAINV's copies, AID_SCALE_SET, FEATURES, no .pmcp-new" || bad "map overwrite: $(ls "$CM")"
    aid_case "after the map overwrite" core-aid80.so "scale=80 core=core-aid80.so layout=$MAINV"
    # a card without the copies for the target layout: switch takes the old ones away, the start uses core.so
    sed -i.bak '/^AID[89]0_map-square-fps40 /d' "$W/sd/pmcp.sh"
    run switch map-square-fps40; rc_is 0; expect_out "no copies for layout map-square-fps40 on this card" "card without the layout's copies: switch says so"
    ls "$CM" | grep -q '^core-aid\|^AID_SCALE_SET$\|^FEATURES$\|pmcp-new' && bad "copies left: $(ls "$CM")" || ok "switch without copies: no copies, no AID_SCALE_SET, no FEATURES"
    aid_case "layout without copies" core.so "scale=100 why=copy-missing want=80"
    run status-details; expect_out "^  AID map scale copies: not on this card$" "status: not on this card"
    restore_exact "restore with the scale copies and the flag: exact factory tree"
    # install from a card without the copies of its layout: no copies, no set, no marker; restore exact
    start_unit; sed -i.bak "/^AID[89]0_$MAINV /d" "$W/sd/pmcp.sh"
    run map-install $MAINV; rc_is 0
    ls "$CM" | grep -q '^core-aid\|^AID_SCALE_SET$\|^FEATURES$' && bad "install without copies: $(ls "$CM")" || ok "install from a card without the copies: no copies, no AID_SCALE_SET, no FEATURES"
    mkdir -p "${AF%/*}"; echo 90 > "$AF"; aid_case "install without copies, flag 90" core.so "scale=100 why=copy-missing want=90"
    restore_exact "restore of an install without copies: exact factory tree"
    fi   # [63]
    if want 58; then   # section [58]
    echo "[58] VW encoder MOST path: link in lsd.sh, factory displaymanager.json back on every card, dm-* (experimental)"
    DMJF="$W/unit/mnt/system/etc/eso/production/displaymanager.json"
    DMF=0374c1f236a947a4d728085034e2c96d21f6f0dc4a727bcc379468612bb1ded0
    LSDP="$SDB/pmcp/payload/lsd/lsd.sh"
    grep -qx 'ln -Ps /dev/mlb/isoTX2 /dev/pmcp-isoTX2 2>/dev/null' "$LSDP" && ok "lsd.sh block makes the encoder link" || bad "no link line in lsd.sh"
    l_ln=$(grep -n '^ln -Ps /dev/mlb/isoTX2 ' "$LSDP" | cut -d: -f1); l_if=$(grep -n 'RUN_MODE}" != swdl' "$LSDP" | head -1 | cut -d: -f1)
    [ -n "$l_ln" ] && [ -n "$l_if" ] && [ "$l_ln" -lt "$l_if" ] && ok "link line before the update-mode / DISABLED condition" || bad "link line order ($l_ln/$l_if)"
    # A247: the block starts the MOST supervisor (our verified copy, --boot) in the background, except in update mode or
    # with DISABLED; run the exact lines from lsd.sh with a stub at PMCP_DIR/bridge/pmcp-most-sup
    sb=$(awk '/^if \[ "\$\{RUN_MODE\}" != swdl \] && \[ ! -e \$PMCP_P\/DISABLED \] && \[ -x \$PMCP_DIR\/bridge\/pmcp-most-sup \]; then$/{f=1} f{print} f&&/^fi$/{exit}' "$LSDP")
    [ "$(echo "$sb" | wc -l | tr -d ' ')" = 3 ] && echo "$sb" | grep -qx '    ( unset LD_PRELOAD; $PMCP_DIR/bridge/pmcp-most-sup --boot >/dev/null 2>&1 ) &' \
        && ok "lsd.sh block starts the supervisor with --boot" || bad "no supervisor start in lsd.sh"
    mkdir -p "$W/a247/app/bridge" "$W/a247/p"
    printf '#!/bin/sh\necho "$* preload=${LD_PRELOAD:-none}" >> "%s/a247/ran"\n' "$W" > "$W/a247/app/bridge/pmcp-most-sup"; chmod 755 "$W/a247/app/bridge/pmcp-most-sup"
    a247() { rm -f "$W/a247/ran"; (PMCP_DIR="$W/a247/app"; PMCP_P="$W/a247/p"; RUN_MODE=$1; LD_PRELOAD=x.so; eval "$sb"; wait); cat "$W/a247/ran" 2>/dev/null; }
    [ "$(a247 normal)" = "--boot preload=none" ] && ok "normal start: --boot, without LD_PRELOAD" || bad "normal start: $(a247 normal)"
    [ -z "$(a247 swdl)" ] && ok "update mode: no supervisor" || bad "update mode started it"
    : > "$W/a247/p/DISABLED"; [ -z "$(a247 normal)" ] && ok "DISABLED: no supervisor" || bad "DISABLED started it"; rm -f "$W/a247/p/DISABLED"
    # what dm-path pmcp leaves, made by hand (also for release cards, which cannot make it)
    dm_ours() {
        cp "$DMJF" "$U/carplaymaps/rollback/displaymanager.json"
        sed 's#"device" : "/dev/mlb/isoTX2",#"device" : "/dev/pmcp-isoTX2",#' "$DMJF" > "$W/dmj"; cat "$W/dmj" > "$DMJF"
    }
    start_unit; run map-install map-square-fps40; rc_is 0; run java-on nai; rc_is 0
    dm_ours; [ "$(wc -c < "$DMJF" | tr -d ' ')" = 5984 ] && ok "setup: our displaymanager.json is one byte longer" || bad "setup size"
    run status-details; expect_out "VW encoder MOST path: pmcp" "status shows the encoder path"
    run java-off nai; rc_is 0; [ "$(h "$DMJF")" = $DMF ] && [ ! -e "$U/carplaymaps/rollback/displaymanager.json" ] \
        && ok "last java-off: factory displaymanager.json back first (the factory lsd.sh makes no link)" || bad "java-off left our json"
    run java-on nai; rc_is 0; dm_ours
    restore_exact "restore with our displaymanager.json: exact factory tree"
    start_unit; run map-install map-square-fps40; rc_is 0; run java-on nai; rc_is 0
    echo "changed by someone else" >> "$DMJF"; cp "$DMJF" "$W/dmj.other"
    run restore; rc_is 0; cmp -s "$DMJF" "$W/dmj.other" && ok "restore leaves a displaymanager.json that is not ours" || bad "restore touched a foreign json"
    echo "  - an lsd.sh neither factory nor this card's (A251: whatever it is, java-update replaces it in place, one trial)"
    # an older block of ours (this card's minus the A247 supervisor start) and any other text after the factory lines
    sed '/^# MOST supervisor (A247)/,/^fi$/d' "$LSDP" > "$W/lsd-old.sh"
    { cat "$W/lsd-old.sh"; echo "# changed by someone else"; } > "$W/lsd-other.sh"
    for LSDX in lsd-old lsd-other; do
    start_unit; run map-install map-square-fps40; rc_is 0; run java-on nai; rc_is 0; run java-on zoom; rc_is 0
    SID=$(cut -d' ' -f1 "$U/carplaymaps/HMI_BOOT"); unit_boot > /dev/null; run java-confirm; rc_is 0
    cat "$W/$LSDX.sh" > "$U/eso/hmi/lsd/lsd.sh"
    run status-details; expect_out "Unit state: JAVA" "$LSDX: still JAVA (the set works as it is)"
    expect_out "lsd.sh neither factory nor this card's ($B_FEAT replaces it)" "$LSDX: status names it"
    o=$(unit_boot); case "$o" in "boot=yes set=$SID "*) ok "$LSDX: the confirmed set loads" ;; *) bad "boot with $LSDX: $o" ;; esac
    run java-on dn; rc_is 1; expect_out "JAVA_SET_LSD_SH_NOT_THIS_CARDS_RUN_JAVA_UPDATE_FIRST" "$LSDX: java-on waits for java-update"
    run java-update; rc_is 0; expect_out "PMCP_JAVA_UPDATE_OK set=$SID" "$LSDX: java-update: same set"
    expect_out "lsd.sh: replaced by this card's (it was neither factory nor this card's)" "$LSDX: java-update says lsd.sh was replaced"
    [ "$(h "$U/eso/hmi/lsd/lsd.sh")" = "$(h "$LSDP")" ] && ok "this card's lsd.sh in place" || bad "lsd.sh not replaced"
    [ ! -e "$W/unit/mnt/persist/pmcp/ok.$SID" ] && [ ! -e "$W/unit/mnt/persist/pmcp/trial.$SID" ] && ok "trial and confirm markers of the set reset" || bad "markers: $(ls "$W/unit/mnt/persist/pmcp")"
    o=$(unit_boot); case "$o" in "boot=trial set=$SID "*) ok "next start: one trial with the new lsd.sh" ;; *) bad "boot after update: $o" ;; esac
    run java-confirm; rc_is 0; run java-update; rc_is 1; expect_out "JAVA_UPDATE_ALREADY_CURRENT" "java-update again: already current"
    run status-details; grep -q "lsd.sh neither factory" "$W/out" && bad "status still names another lsd.sh" || ok "status: lsd.sh current"
    restore_exact "restore after the lsd.sh update ($LSDX): exact factory tree"
    done
    if sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh" | grep -q '^DM_JSON '; then
        echo "  - experimental: dm-path, dm-link, dm-diag"
        for b in dm-diag dm-path-pmcp dm-path-factory dm-link-drop dm-link-make; do
            [ -f "$SDB/pmcp/menu/$b.sh" ] && grep -q "$b" "$SDB/esd/Launcher-sda0.esd" || bad "button $b missing"
        done; ok "five VW encoder buttons on the experimental screen"
        start_unit; run map-install map-square-fps40; rc_is 0
        before=$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')
        run dm-path pmcp; rc_is 1; expect_out "DM_PATH_PMCP_NEEDS_JAVA_STATE_VIDEO" "dm-path pmcp without this card's Java set: refused"
        [ "$before" = "$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')" ] && ok "refused: nothing changed" || bad "refused dm-path changed files"
        run java-on nai; rc_is 0
        run dm-path pmcp; rc_is 0; expect_out "PMCP_DM_PATH_OK path=pmcp (from the next unit start" "dm-path pmcp"
        DMP=$(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh" | sed -n 's/^DM_JSON \([0-9a-f]*\) .*/\1/p')
        [ "$(h "$DMJF")" = "$DMP" ] && [ "$(h "$U/carplaymaps/rollback/displaymanager.json")" = $DMF ] \
            && ok "our displaymanager.json live, verified factory copy kept" || bad "dm-path pmcp files"
        [ "$(grep -c 'isoTX2' "$DMJF")" = 1 ] && grep -q '"device" : "/dev/pmcp-isoTX2",' "$DMJF" && [ "$(wc -c < "$DMJF" | tr -d ' ')" = 5984 ] \
            && ok "only the MOST encoder device changed (one byte longer)" || bad "json content"
        diff "$U/carplaymaps/rollback/displaymanager.json" "$DMJF" | grep -c '^[<>]' | grep -qx 2 && ok "one line differs from the factory file" || bad "json diff"
        [ -z "$(find "$W/unit" -name '*.pmcp-new' -o -name '*.pmcp-restore')" ] && ok "no staging leftovers" || bad "leftovers"
        before=$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')
        run dm-path pmcp; rc_is 0; expect_out "path=pmcp (already, nothing changed)" "dm-path pmcp again: already"
        [ "$before" = "$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')" ] && ok "again: no file changed" || bad "second press changed files"
        run status-details; expect_out "VW encoder MOST path: pmcp" "status: pmcp path"
        echo "  - dm-link (this start only; a plain symlink in the fake unit)"
        mkdir -p "$W/unit/dev/mlb"; rm -f "$W/unit/dev/pmcp-isoTX2"
        before=$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')
        run dm-link make; rc_is 0; expect_out "PMCP_DM_LINK_OK link=present (was missing; this start only) path=pmcp" "dm-link make"
        [ -L "$W/unit/dev/pmcp-isoTX2" ] && [ "$(readlink "$W/unit/dev/pmcp-isoTX2")" = "$W/unit/dev/mlb/isoTX2" ] && ok "link to the MOST device" || bad "link"
        run dm-link make; rc_is 0; expect_out "link=present (was present" "dm-link make again: fine"
        run dm-link drop; rc_is 0; expect_out "PMCP_DM_LINK_OK link=missing (was present" "dm-link drop"
        expect_out "keeps it until the next AID view change" "drop: says the held channel stays"
        [ ! -L "$W/unit/dev/pmcp-isoTX2" ] && ok "link removed" || bad "link left"
        run dm-link drop; rc_is 0; expect_out "link=missing (was missing" "drop again: fine"
        [ "$before" = "$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')" ] && ok "dm-link writes no file" || bad "dm-link changed files"
        run dm-link sideways; rc_is 1; expect_out "DM_LINK_MUST_BE_drop_OR_make" "dm-link: bad argument"
        echo "  - dm-diag (read-only, one file for the log card)"
        run dm-link make; before=$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log')
        run dm-diag; rc_is 0; expect_out "PMCP_DM_DIAG_OK file=logs/dm-diag-1.txt" "dm-diag saved"
        expect_out "VW encoder MOST path: pmcp; link: present" "dm-diag: path and link on screen"
        D58="$U/carplaymaps/logs/dm-diag-1.txt"
        grep -q '"device" : "/dev/pmcp-isoTX2",' "$D58" && [ "$(tail -1 "$D58")" = "--- end" ] && ok "dm-diag file: json line, complete" || bad "dm-diag file"
        [ "$before" = "$(snapshot "$W/unit" | grep -v '/persist/pmcp/gem.log' | grep -v '/carplaymaps/logs/')" ] && ok "dm-diag writes only its log file" || bad "dm-diag changed other files"
        rm -rf "$W/lc58" "$W/lcm"; mkdir -p "$W/lc58/net" "$W/lcm"; ln -s "$W/unit" "$W/lc58/net/mmx"
        PMCP_LOGCARD_TEST_ROOT="$W/lc58" $SH "$PROJ/installer/logcard/pmcp-logs.sh" "$W/lcm" >/dev/null 2>&1
        cmp -s "$W/lcm/PMCP_LOGS/dm-diag-1.txt" "$D58" && grep -q "RESULT=OK .*dm_diag=1" "$W/lcm/PMCP_LOGS/PMCP_LOGS_RESULT.txt" \
            && ok "log card copies dm-diag-1.txt" || bad "log card: dm-diag"
        run log-clear; rc_is 0; [ ! -e "$D58" ] && ok "main menu 9 deletes it" || bad "log-clear left dm-diag"
        run dm-path factory; rc_is 0; expect_out "PMCP_DM_PATH_OK path=factory (from the next unit start)" "dm-path factory"
        [ "$(h "$DMJF")" = $DMF ] && [ ! -e "$U/carplaymaps/rollback/displaymanager.json" ] && ok "factory json back, copy removed" || bad "dm-path factory files"
        run dm-path factory; rc_is 0; expect_out "path=factory (already, nothing changed)" "dm-path factory again: already"
        run dm-path pmcp; rc_is 0
        cp "$W/sd/payload/dm/displaymanager.json" "$W/dm.bak"; printf 'X' >> "$W/sd/payload/dm/displaymanager.json"
        run dm-path factory; rc_is 0; run dm-path pmcp; rc_is 1; expect_out "HASH_MISMATCH_DM_JSON" "corrupted payload: refused"
        [ "$(h "$DMJF")" = $DMF ] && ok "corrupted payload: factory json stays" || bad "corrupted payload changed json"
        cp "$W/dm.bak" "$W/sd/payload/dm/displaymanager.json"
        run dm-path pmcp; rc_is 0
        restore_exact "restore after dm-path pmcp: exact factory tree"
        start_unit; run map-install map-square-fps40; run java-on nai
        echo "changed by someone else" >> "$DMJF"
        run dm-path pmcp; rc_is 1; expect_out "DM_JSON_NOT_FACTORY_NOTHING_CHANGED_other" "foreign json: dm-path pmcp refused"
        run dm-path factory; rc_is 1; expect_out "DM_JSON_NOT_OURS_NOTHING_CHANGED" "foreign json: dm-path factory refused"
    else
        ls "$SDB/pmcp/menu" | grep -q '^dm-' && bad "release card has dm buttons" || ok "release card: no dm buttons"
        start_unit; run map-install map-square-fps40; rc_is 0
        run dm-path pmcp; rc_is 1; expect_out "PMCP_FAIL=UNKNOWN_ACTION_dm-path" "release card: no dm-path action"
        [ ! -e "$SDB/pmcp/payload/dm" ] && ok "release card: no encoder json payload" || bad "release card carries dm payload"
    fi

    # WL project's HMI hook (A220): experimental cards only, a regular Java package, not in main menu 4
    fi   # [58]
    if want 59; then   # section [59]
    echo "[59] package wl (WL HMI hook): experimental cards only, not in main 4, own JAR, full Java lifecycle"
    if [ -n "$(jsha wl)" ]; then
        WL=$(jid wl); WLF=$(jf wl)
        [ "$WLF" = "pmcp-wl-$(jdate wl).jar" ] && [ "$(h "$SDB/pmcp/payload/jars/$WLF")" = "$(jsha wl)" ] && ok "payload: $WLF" || bad "wl payload"
        ia_steps | grep -q '^java-on wl$' && ok "wl in Install all (experimental card: all its changes)" || bad "wl not in Install all"
        [ -f "$SDB/pmcp/menu/java-on-wl.sh" ] && [ -f "$SDB/pmcp/menu/java-off-wl.sh" ] && ok "wl on/off buttons" || bad "wl buttons"
        start_unit; run map-install map-square-fps40; rc_is 0; run java-on nai; rc_is 0
        run java-on wl; rc_is 0; expect_out "PMCP_JAVA_ON_OK package=wl set=$NAI+$WL" "java-on wl: set nai+wl"
        [ -f "$U/eso/hmi/lsd/jars/$WLF" ] && ok "wl JAR on the unit" || bad "wl JAR missing"
        o=$(unit_boot); case "$o" in "boot=trial set=$NAI+$WL jars="*"/X/lsd/jars/$WLF") ok "next start: trial, wl loaded last" ;; *) bad "boot: $o" ;; esac
        run java-confirm; rc_is 0
        run java-off wl; rc_is 0; [ ! -e "$U/eso/hmi/lsd/jars/$WLF" ] && [ "$(cut -d' ' -f1 "$U/carplaymaps/HMI_BOOT")" = "$NAI" ] \
            && ok "java-off wl: JAR removed, set nai" || bad "java-off wl"
        run java-on wl; rc_is 0
        restore_exact "restore with wl: exact factory tree"
    else
        ls "$SDB/pmcp/menu" | grep -q 'java-on-wl' && bad "release card has wl buttons" || ok "release card: no wl buttons"
        grep -q '^JAR_wl ' "$SDB/pmcp/pmcp.sh" && bad "release card carries the wl JAR" || ok "release card: no wl JAR"
    fi
    fi   # [59]

    if want 60 17; then   # section [60], needs 17
    echo "[60] v1.9.0 release card 04a8963c (mathsls bridge, map-square-fps40, hash-named JARs, AA) -> this card's installer"
    # A251 rule: this card knows only factory files and its own. Release cards (v2.0.0): 1. Install all = restore, then
    # everything fresh. Experimental cards: 2, 3, 4 in that order (4 needs 3 first when the AA set is an earlier card's).
    V190SD="${PMCP_V190_SD:-$SDB/../release-v1.9.0/card1-install}"
    if card_ok "$V190SD/pmcp/pmcp.sh" 04a8963c; then
        runc() { _c=$1; shift; PMCP_TEST_ROOT="$W/unit" $SH "$_c/pmcp/pmcp.sh" "$@" > "$W/out" 2>&1; echo $? > "$W/rc"; }
        start_unit
        runc "$V190SD" map-install map-square-fps40; rc_is 0; runc "$V190SD" rg-system-on; rc_is 0
        for p in nai np rg zoom dn sl ui; do runc "$V190SD" java-on $p; rc_is 0; done
        new_start; unit_boot > /dev/null; runc "$V190SD" java-confirm; rc_is 0
        runc "$V190SD" speedlimit-mode turnto; rc_is 0
        runc "$V190SD" aa-install; rc_is 0; runc "$V190SD" aa-output direct; rc_is 0
        new_start; gal_start > /dev/null; runc "$V190SD" aa-confirm; rc_is 0
        runc "$V190SD" status; expect_out "Unit state: JAVA" "v1.9.0 install: state JAVA"
        if [ -f "$W/sd/menu/install-all.sh" ]; then
            iall; rc_is 0; [ -n "${PMCP_TEST_DBG:-}" ] && cp "$W/out" "$PMCP_TEST_DBG/60-install-all.txt"
            expect_out "PMCP_RESTORE_OK" "v1.9.0 -> 1: restore first"; expect_out "PMCP_INSTALL_ALL_OK" "v1.9.0 -> 1: Install all done"
        else
            run map-install $MAINV; rc_is 0; run aa-install; rc_is 0; feat; rc_is 0; expect_out "PMCP_FEATURES_ON_OK" "v1.9.0 -> 2, 3, 4 done"
        fi
        grep -q "PMCP_FAIL=" "$W/out" && bad "v1.9.0 -> install: a PMCP_FAIL" || ok "v1.9.0 -> install: no PMCP_FAIL"
        for f in "$NPF" "$RGF" "$UIF"; do [ -f "$U/eso/hmi/lsd/jars/$f" ] && ok "v1.9.0 updated: $f in place" || bad "v1.9.0 updated: $f missing"; done
        ls "$U/eso/hmi/lsd/jars" | grep -E 'pmcp-[a-z]+-[0-9a-f]{8}\.jar' && bad "v1.9.0 updated: a hash-named JAR of v1.9.0 left" || ok "v1.9.0 updated: no JAR of v1.9.0 left"
        if [ "$NO_TRIAL" = 1 ]; then
            expect_out "PMCP_INSTALL_ALL_OK" "v1.9.0 updated: release card, nothing to confirm"
        else
            # experimental cards: one Confirm, no trial start needed first (f0d716c); it confirms the Java and AA sets
            new_start; unit_boot > /dev/null; gal_start > /dev/null; run confirm; rc_is 0
        fi
        new_start; unit_boot > /dev/null
        run status-details; expect_out "Unit state: JAVA" "v1.9.0 updated: state JAVA"; expect_out "Android Auto: on" "v1.9.0 updated: AA on"
        expect_out "MOST bridge: pmcp-most" "v1.9.0 updated: our bridge pmcp-most"
        expect_out "CP map layout: $MAINV" "v1.9.0 updated: map $MAINV"
        restore_exact "v1.9.0 updated: restore gives the exact factory tree"
    fi
    fi   # [60]

    if want 61 17 60; then   # section [61], needs 17 60
    echo "[61] v2.0.0 release card 202611291433 (pmcp-most, map-square-kf10, one Install all with trial + Confirm) -> this card's installer"
    # the previous release's real card (zip from the v2.0.0 release, unpacked): its own "1. Install all" and "2. Confirm",
    # then this card's installer over it
    V200SD="${PMCP_V200_SD:-$SDB/../release-v2.0.0/x/mhi2-aid-carplay-cards-202611291433/card1-install}"
    if card_ok "$V200SD/pmcp/pmcp.sh" 202611291433; then
        runc() { _c=$1; shift; PMCP_TEST_ROOT="$W/unit" $SH "$_c/pmcp/pmcp.sh" "$@" > "$W/out" 2>&1; echo $? > "$W/rc"; }
        start_unit
        sed -e "s#/bin/ksh \$PMCP#$SH $V200SD/pmcp/pmcp.sh#" "$V200SD/pmcp/menu/install-all.sh" > "$W/install-all-v200.sh"
        PMCP_TEST_ROOT="$W/unit" $SH "$W/install-all-v200.sh" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "v2.0.0 1 (install-all.sh)"
        rc_is 0; expect_out "PMCP_INSTALL_ALL_OK" "v2.0.0 card: its Install all done"
        new_start; unit_boot > /dev/null; runc "$V200SD" confirm; rc_is 0
        new_start; gal_start > /dev/null; runc "$V200SD" confirm; rc_is 0
        runc "$V200SD" status; expect_out "Unit state: JAVA" "v2.0.0 install: state JAVA"
        if [ -f "$W/sd/menu/install-all.sh" ]; then
            iall; rc_is 0; [ -n "${PMCP_TEST_DBG:-}" ] && cp "$W/out" "$PMCP_TEST_DBG/61-install-all.txt"
            expect_out "PMCP_RESTORE_OK" "v2.0.0 -> 1: restore first"; expect_out "PMCP_INSTALL_ALL_OK" "v2.0.0 -> 1: Install all done"
        else
            run map-install $MAINV; rc_is 0; run aa-install; rc_is 0; feat; rc_is 0; expect_out "PMCP_FEATURES_ON_OK" "v2.0.0 -> 2, 3, 4 done"
        fi
        grep -q "PMCP_FAIL=" "$W/out" && bad "v2.0.0 -> install: a PMCP_FAIL" || ok "v2.0.0 -> install: no PMCP_FAIL"
        for f in "$NPF" "$RGF" "$UIF"; do [ -f "$U/eso/hmi/lsd/jars/$f" ] && ok "v2.0.0 updated: $f in place" || bad "v2.0.0 updated: $f missing"; done
        ls "$U/eso/hmi/lsd/jars" | grep -q 'pmcp-ui-202611' && bad "v2.0.0 updated: the ui JAR of v2.0.0 left" || ok "v2.0.0 updated: no ui JAR of v2.0.0 left"
        if [ "$NO_TRIAL" = 1 ]; then
            expect_out "PMCP_INSTALL_ALL_OK" "v2.0.0 updated: release card, nothing to confirm"
        else
            # experimental cards: one Confirm, no trial start needed first (f0d716c); it confirms the Java and AA sets
            new_start; unit_boot > /dev/null; gal_start > /dev/null; run confirm; rc_is 0
        fi
        new_start; unit_boot > /dev/null
        run status-details; expect_out "Unit state: JAVA" "v2.0.0 updated: state JAVA"; expect_out "Android Auto: on" "v2.0.0 updated: AA on"
        expect_out "MOST bridge: pmcp-most" "v2.0.0 updated: our bridge pmcp-most"
        expect_out "CP map layout: $MAINV" "v2.0.0 updated: map $MAINV"
        restore_exact "v2.0.0 updated: restore gives the exact factory tree"
    fi
    fi   # [61]

    if [ "$NO_TRIAL" = 1 ]; then
    if want 71; then   # section [71]
    echo "[71] release card: no trial and no Confirm (user 2026-12-11): Install all and single packages stay at once"
    # the release card's own behaviour: pmcp.sh without the host-test trial switch
    nt_run() { PMCP_TEST_TRIAL=0 run "$@"; }
    nt_iall() {
        sed -e "s#/bin/ksh \$PMCP#$SH $W/sd/pmcp.sh#" "$W/sd/menu/install-all.sh" > "$W/install-all.sh"
        PMCP_TEST_TRIAL=0 PMCP_TEST_ROOT="$W/unit" $SH "$W/install-all.sh" > "$W/out" 2>&1; echo $? > "$W/rc"; noexec "1 (install-all.sh, no trial)"
    }
    P="$W/unit/mnt/persist/pmcp"
    start_unit
    nt_iall; rc_is 0; expect_out "PMCP_INSTALL_ALL_OK" "1. Install all done"
    read _s _rest < "$U/carplaymaps/HMI_BOOT"
    expect_out "PMCP_JAVA_SET_OK set=$_s" "Java set marked at install"
    [ -e "$P/ok.$_s" ] && ok "ok marker of the installed set" || bad "no ok.$_s"
    [ ! -e "$P/trial.$_s" ] && ok "no trial marker written by the installer" || bad "trial marker at install"
    _l1=$(grep -n 'PMCP_JAVA_SET_OK' "$W/out" | head -1 | cut -d: -f1); _l2=$(grep -n '^PMCP_INSTALL_ALL_OK' "$W/out" | head -1 | cut -d: -f1)
    [ -n "$_l1" ] && [ -n "$_l2" ] && [ "$_l1" -lt "$_l2" ] && ok "sets marked before the OK line" || bad "marker line after the OK line ($_l1/$_l2)"
    expect_out "nothing to confirm" "says there is nothing to confirm"
    grep -q 'TRIAL\|press .*Confirm' "$W/out" && bad "Install all still talks about a trial or Confirm" || ok "no trial or Confirm text"
    if [ -s "$U/carplaymaps/aa/AA_BOOT" ]; then
        _a=$(cat "$U/carplaymaps/aa/AA_BOOT")
        expect_out "PMCP_AA_SET_OK set=$_a" "AA set marked at install"
        [ -e "$P/aa-ok.$_a" ] && ok "aa-ok marker of the installed AA set" || bad "no aa-ok.$_a"
        new_start; o=$(gal_start); case "$o" in *"preload="*libgal_hook.so*) ok "first AA connection: our hook, no trial" ;; *) bad "gal: $o" ;; esac
        [ ! -e "$P/aa-trial.$_a" ] && ok "first AA connection writes no AA trial marker" || bad "AA trial marker written"
    fi
    o=$(unit_boot); case "$o" in "boot=yes set=$_s "*) ok "first start loads the set (no trial)" ;; *) bad "first boot: $o" ;; esac
    o=$(unit_boot); case "$o" in "boot=yes set=$_s "*) ok "second start loads it too" ;; *) bad "second boot: $o" ;; esac
    nt_run status; rc_is 0; expect_out "^Java: .* - confirmed$" "release: Status says the Java set is confirmed"
    nt_run java-on sl; rc_is 0; read _s2 _rest < "$U/carplaymaps/HMI_BOOT"
    [ "$_s2" != "$_s" ] && [ -e "$P/ok.$_s2" ] && ok "On sl: the new set is marked at once" || bad "On sl: set $_s2 not marked"
    grep -q 'trial' "$W/out" && bad "On sl talks about a trial" || ok "On sl: no trial text"
    o=$(unit_boot); case "$o" in "boot=yes set=$_s2 "*) ok "next start loads the new set" ;; *) bad "boot after On sl: $o" ;; esac
    nt_run java-off sl; rc_is 0; read _s3 _rest < "$U/carplaymaps/HMI_BOOT"
    [ -e "$P/ok.$_s3" ] && ok "Off sl: the set is marked at once" || bad "Off sl: set $_s3 not marked"
    nt_iall; rc_is 0; expect_out "PMCP_INSTALL_ALL_OK" "1. Install all again (remove first, then fresh)"
    read _s4 _rest < "$U/carplaymaps/HMI_BOOT"; [ -e "$P/ok.$_s4" ] && ok "second Install all: set marked" || bad "second Install all: no ok.$_s4"
    restore_exact "release card without trial: remove everything gives the exact factory tree"
    fi   # [71]
    fi

    if want 81 17; then   # section [81], needs 17 (iall)
    echo "[81] Status: short (one line per part, then the problems), Status details: everything; lines <= 48 characters"
    U="$W/unit/mnt/app"
    st81() {   # $1 = the state's name: the short Status
        run status
        _long=$(awk 'length > 48' "$W/out")
        [ -z "${PMCP_TEST_SHOW_STATUS:-}" ] || { echo "  --- Status, $1:"; sed 's/^/  | /' "$W/out"; }   # opt-in sample
        [ -z "$_long" ] && ok "$1: every Status line <= 48 characters" || { bad "$1: lines over 48: $(echo "$_long" | head -3)"; }
        [ "$(tail -1 "$W/out")" = PMCP_STATUS_OK ] && ok "$1: PMCP_STATUS_OK last" || bad "$1: last line $(tail -1 "$W/out")"
        _n=$(wc -l < "$W/out" | tr -d ' ')
        [ "$_n" -le 20 ] && ok "$1: short Status, $_n lines" || bad "$1: Status has $_n lines (more than 20)"
        _o=$(grep -o '^\(CP\|WL\|AA\|Java\|Bridge\|Route guidance\|Problems\):' "$W/out" | tr '\n' ' ')
        [ "$_o" = "CP: WL: AA: Java: Bridge: Route guidance: Problems: " ] && ok "$1: CP, WL, AA, Java, Bridge, Route guidance, Problems" || bad "$1: parts $_o"
        grep -q '^Versions on the unit:$\|^Unit state: \|^Boot log\|^Installed packages' "$W/out" && bad "$1: details in the short Status" || ok "$1: no details"
    }
    std81() {   # $1 = the state's name: Status details
        run status-details
        _long=$(awk 'length > 48' "$W/out")
        [ -z "${PMCP_TEST_SHOW_STATUS:-}" ] || { echo "  --- Status details, $1:"; sed 's/^/  | /' "$W/out"; }
        [ -z "$_long" ] && ok "$1: every Status details line <= 48 characters" || { bad "$1: details lines over 48: $(echo "$_long" | head -3)"; }
        [ "$(tail -1 "$W/out")" = PMCP_STATUS_DETAILS_OK ] && ok "$1: PMCP_STATUS_DETAILS_OK last" || bad "$1: details last line $(tail -1 "$W/out")"
        _v=$(grep -n '^Versions on the unit:$' "$W/out" | cut -d: -f1); _u=$(grep -n '^Unit state: ' "$W/out" | cut -d: -f1)
        [ -n "$_v" ] && [ -n "$_u" ] && [ "$_v" -lt "$_u" ] && ok "$1: details: versions before the state" || bad "$1: details: versions block missing or late"
    }
    start_unit; st81 "factory unit"
    expect_out "^CP: not installed$" "factory: CP not installed"; expect_out "^WL: not installed$" "factory: WL not installed"
    expect_out "^AA: off$" "factory: AA off"; expect_out "^Java: none$" "factory: no Java"
    expect_out "^Bridge: none$" "factory: no bridge"; expect_out "^Route guidance: off$" "factory: RG off"
    expect_out "^Problems: none$" "factory: Problems: none"
    std81 "factory unit"
    expect_out "^CP: not installed$" "details factory: CP not installed"; expect_out "^Java: none loaded (factory start)$" "details factory: no Java"
    expect_out "^lsd.sh: factory$" "details factory: lsd.sh"
    iall; st81 "installed (Install all)"
    _cv=$(sed -n 's/^PMCP_VERSION="\(.*\)"$/\1/p' "$SDB/pmcp/pmcp.sh"); _cx=""; case "$_cv" in *-exp-*) _cx=" exp" ;; esac
    _cn=${_cv#pmcp-}; _cn=${_cn%%-*}
    expect_out "^CP: $_cn (${_cv##*-})$_cx - OK$" "installed: CP version - OK"
    expect_out "^AA: $(cat "$U/carplaymaps/aa/AA_BOOT" | awk '{print $1}') - on$" "installed: AA set id - on"
    _js=$(awk '{print $1}' "$U/carplaymaps/HMI_BOOT" | tr '+' '\n' | sed 's/-[0-9]*$//' | tr '\n' ' '); _js=${_js% }
    _jm=trial; [ -e "$W/unit/mnt/persist/pmcp/ok.$(awk '{print $1}' "$U/carplaymaps/HMI_BOOT")" ] && _jm=confirmed
    expect_out "^Java: $_js - $_jm$" "installed: Java packages in load order - $_jm"
    expect_out "^Bridge: pmcp-most - OK$" "installed: Bridge pmcp-most OK"; expect_out "^Route guidance: on$" "installed: RG on"
    if [ -n "$WLJOINT" ]; then   # joint card: the fake WL's Install all installs it, its daemon never runs on the host
        expect_out "^Problems:$" "clean install (joint card): Problems listed"; expect_out "^  WL: not running$" "clean install (joint card): only the fake WL, not running"
        [ "$(sed -n '/^Problems:$/,/^More:/p' "$W/out" | grep -c '^  ')" = 1 ] && ok "clean install (joint card): that is the only problem" || bad "clean install (joint card): more problems"
    else
        expect_out "^Problems: none$" "clean install: Problems: none"
    fi
    std81 "installed (Install all)"
    expect_out "^CP: $_cv$" "details installed: CP version line"
    expect_out "^CP map layout: $MAINV$" "details installed: map layout on its own line"
    for _p in $(awk '{print $1}' "$U/carplaymaps/HMI_BOOT" | tr '+' ' '); do
        expect_out "^Java ${_p%-*}: ${_p##*-}$" "details installed: JAR line ${_p%-*}"
    done
    expect_out "^lsd.sh: this card's$" "details installed: lsd.sh ours"
    expect_out "^AA: gamma-" "details installed: AA set"
    expect_out "^iAP2 driver: this card's$" "details installed: iAP2 driver"
    expect_out "^gal: AA wrapper (this card's)$" "details installed: gal"
    expect_out "^This card's packages:$" "details installed: this card's packages"
    _jars=$(grep -c '^Java ' "$W/out"); _set=$(awk '{print NF-1}' "$U/carplaymaps/HMI_BOOT")
    [ "$_jars" = "$_set" ] && ok "details installed: every JAR of the set listed ($_jars)" || bad "details installed: $_jars Java lines, set has $_set"
    old_java np; st81 "an earlier Java set"
    expect_out "^Problems:$" "earlier np: Problems listed"; expect_out "^  Java np: not this card's ($B_FEAT)$" "earlier np: one problem line"
    std81 "an earlier Java set"
    expect_out "^Java np: 199001010000 (not this card's)$" "details: earlier np JAR named, one line"
    # a foreign JAR next to the set (not loaded): a problem line in the short Status
    iall; echo foreign > "$U/eso/hmi/lsd/jars/pmcp-foreign.jar"; st81 "a foreign JAR"
    expect_out "^  unused JAR: pmcp-foreign.jar$" "foreign JAR: problem line"
    rm -f "$U/eso/hmi/lsd/jars/pmcp-foreign.jar"
    mkdir -p "$W/unit/mnt/persist/pmcp"; i=0; while [ $i -lt 12 ]; do echo "boot $i: a long boot log line that is much longer than the forty-eight characters of a GEM line" >> "$W/unit/mnt/persist/pmcp/boot.log"; i=$((i+1)); done
    st81 "a long boot log"
    std81 "a long boot log"
    expect_out "^  boot 0: a long boot log line that is much l\.\.\.$" "details: boot log line cut with ..."
    mkdir -p "$U/wlcp/bt"; [ -s "$U/wlcp/bt/INSTALLED" ] || echo "version wlcp-202612091200" > "$U/wlcp/bt/INSTALLED"
    st81 "WL installed"
    expect_out "^WL: wlcp-[0-9]\{12\} - not running$" "WL installed: WL's own version, not running"
    expect_out "^  WL: not running$" "WL installed, not running: problem line"
    std81 "WL installed"
    expect_out "^WL: wlcp-[0-9]\{12\}$" "details WL installed: WL's own version"
    fresh_unit
    fi   # [81]

    if want 82; then   # section [82]
    echo "[82] Flags and settings (experimental cards): the packages' flag lists (FLAGS 1), read-only, lines <= 48 characters"
    U="$W/unit/mnt/app"; P82="$W/unit/mnt/persist/pmcp"; FX82="$T/fixtures/flags"
    fl82() {   # $1 = the state's name: run flags; read-only (the unit tree unchanged), <= 48 characters, PMCP_FLAGS_OK last
        _t0=$(snapshot "$W/unit")
        run flags; rc_is 0
        [ -z "${PMCP_TEST_SHOW_STATUS:-}" ] || { echo "  --- Flags and settings, $1:"; sed 's/^/  | /' "$W/out"; }   # opt-in sample
        _long=$(awk 'length > 48' "$W/out")
        [ -z "$_long" ] && ok "$1: every line <= 48 characters" || bad "$1: lines over 48: $(echo "$_long" | head -3)"
        [ "$(tail -1 "$W/out")" = PMCP_FLAGS_OK ] && ok "$1: PMCP_FLAGS_OK last" || bad "$1: last line $(tail -1 "$W/out")"
        [ "$_t0" = "$(snapshot "$W/unit")" ] && ok "$1: read-only, unit tree unchanged" || bad "$1: flags changed the unit tree"
        LC_ALL=C grep -q '[^ -~]' "$W/out" && bad "$1: a character that is not printable ASCII" || ok "$1: ASCII only"
    }
    case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in
    *-exp-*)
    # the card's descriptors: CP's generated (installer/cp_flags.py), AA's the AA package's aa/unit/FLAGS
    [ "$(head -1 "$SDB/pmcp/payload/cp/FLAGS")" = "FLAGS 1" ] && grep -q "^pkg|cp|pmcp-" "$SDB/pmcp/payload/cp/FLAGS" && ok "card: CP flag list" || bad "card: CP FLAGS"
    cmp -s "$SDB/pmcp/payload/aa/FLAGS" "$PROJ/aa/unit/FLAGS" && ok "card: AA flag list = aa/unit/FLAGS" || bad "card: AA FLAGS"
    start_unit; fl82 "factory unit"
    expect_out "^/mnt/persist/pmcp: none (factory)$" "factory: no /mnt/persist/pmcp"
    expect_out "^CP: not installed$" "factory: CP not installed"
    expect_out "^AA: not installed$" "factory: AA not installed"
    expect_out "^WL: not installed$" "factory: WL not installed"
    grep -q "^Unknown files" "$W/out" && bad "factory: a dir listed without a descriptor" || ok "factory: no dir without a descriptor"
    # installed unit (1. Install all): CP and AA install their flag lists
    sed -e "s#/bin/ksh \$PMCP#$SH $W/sd/pmcp.sh#" "$W/sd/menu/install-all.sh" > "$W/install-all.sh"
    PMCP_TEST_ROOT="$W/unit" $SH "$W/install-all.sh" > "$W/out" 2>&1; noexec "1 (install-all.sh, [82])"
    expect_out "PMCP_INSTALL_ALL_OK" "Install all OK"
    [ "$(h "$U/carplaymaps/FLAGS")" = "$(msha CP_FLAGS)" ] && ok "Install all: carplaymaps/FLAGS = this card's" || bad "carplaymaps/FLAGS"
    [ "$(h "$U/carplaymaps/aa/FLAGS")" = "$(msha AA_FLAGS)" ] && [ "$(msha AA_FLAGS)" = "$(h "$PROJ/aa/unit/FLAGS")" ] && ok "Install all: carplaymaps/aa/FLAGS = aa/unit/FLAGS" || bad "carplaymaps/aa/FLAGS"
    fl82 "installed, no flags set"
    expect_out "^CP:$" "CP header"
    expect_out "^  version: pmcp-2.2.2-exp-" "CP version from its flag list"
    expect_out "^  MAP_LAYOUT: $MAINV (default)$" "map layout = the default"
    expect_out "^  AID_MAP_OFF: off (default)$" "AID_MAP_OFF off"
    grep -A1 '^  AID_SCALE_CP: 100 (default)$' "$W/out" | grep -q '^  CarPlay AID size 240x144 mm$' && ok "AID_SCALE_CP 100, 240x144 mm" || bad "AID_SCALE_CP lines"
    grep -A1 '^  AID_SCALE_AA: 100 (default)$' "$W/out" | grep -q '^  AA AID DPI 138$' && ok "AID_SCALE_AA 100, DPI 138" || bad "AID_SCALE_AA lines"
    expect_out "^  DM_PATH: factory (default)$" "probe: VW encoder path factory"
    expect_out "^  obsolete files: none$" "no obsolete files"
    expect_out "^AA:$" "AA header"
    expect_out "^  version: hook-" "AA version from its flag list"
    expect_out "^  aa-off: on (default)$" "AA flag aa-off (kill sense, no file = on)"
    expect_out "^  PMCP_AA_KEEPALIVE_MS: unset (default 1000)$" "AA conf: keep-alive unset"
    expect_out "^  PMCP_AA_MODE: most (default analyze)$" "AA conf: live feeder.conf value"
    expect_out "^  features: aid-scale aid-map-off$" "AA features"
    expect_out "^  set: gamma-7e1c0eba-" "AA set id from AA_BOOT"
    if [ -n "$WLJOINT" ]; then   # the fake WL is installed by Install all and ships no flag list
        expect_out "^WL: no flag list (older install)$" "WL installed (joint card), no flag list"
    else
        expect_out "^WL: not installed$" "WL not installed"
    fi
    grep -A1 '^Unknown files in /mnt/persist/pmcp:$' "$W/out" | grep -q '^  none$' && ok "no unknown files" || bad "unknown files"
    # flags set, an obsolete marker, an unknown file, WL with its flag list
    mkdir -p "$P82"   # an experimental card's Install all starts a trial: the lsd.sh block makes the directory at the start
    : > "$P82/AID_MAP_OFF"; : > "$P82/ROAD_NAME_NEXT"; echo turnto > "$P82/native-speedlimit-mode"; : > "$P82/TEARDOWN_SHIM_OFF"
    : > "$P82/AA_DISABLED"
    { echo "# pmcp: AA switches (GEM)"; echo "PMCP_AA_KEEPALIVE_MS=0"; echo "PMCP_AA_OUTPUT=ring"; echo "SOME_KEY=AA:BB:CC:DD:EE:FF"; } > "$P82/aa-extra.conf"
    : > "$P82/most-bridge"; echo "secret-ish" > "$P82/mystery.flag"
    echo 90 > "$P82/AID_SCALE_CP"; printf '80\r\n' > "$P82/AID_SCALE_AA"   # as the ui writes it; CRLF as the AA hook accepts
    : > "$P82/last-boot"; : > "$P82/ok.someset"; : > "$P82/AID_TIME_ARRIVAL.pmcp-new"; : > "$P82/aa-ok.x"   # bookkeeping
    mkdir -p "$U/wlcp/bt" "$W/unit/mnt/persist/wlcp"; cp "$FX82/wl-FLAGS" "$U/wlcp/bt/FLAGS"
    { echo "name = My Car Name"; echo "device_id = 02:11:22:33:44:55"; echo "duck_mode = hard"; printf 'duck_soft_level=30\r\n'; } > "$U/wlcp/bt/airplayd.conf"
    echo "MySSID-1234" > "$W/unit/mnt/persist/wlcp/SECRET_SSID"; : > "$W/unit/mnt/persist/wlcp/DNSMASQ_AUTH_OFF"; : > "$W/unit/mnt/persist/wlcp/gem.log.1"
    fl82 "installed unit with flags"
    expect_out "^/mnt/persist/pmcp: present$" "/mnt/persist/pmcp present"
    expect_out "^  AID_MAP_OFF: on (default off)$" "AID_MAP_OFF on"
    expect_out "^  ROAD_NAME_NEXT: on (default off)$" "ROAD_NAME_NEXT on"
    expect_out "^  AID_TIME_ARRIVAL: off (default)$" "AID_TIME_ARRIVAL off"
    expect_out "^  TEARDOWN_SHIM_OFF: on (default off)$" "TEARDOWN_SHIM_OFF on"
    expect_out "^  native-speedlimit-mode: turnto (default off)$" "speed limit mode turnto"
    grep -A1 '^  AID_SCALE_CP: 90 (default 100)$' "$W/out" | grep -q '^  CarPlay AID size 267x160 mm$' && ok "AID_SCALE_CP 90: 267x160 mm" || bad "AID_SCALE_CP 90 lines"
    grep -A1 '^  AID_SCALE_AA: 80 (default 100)$' "$W/out" | grep -q '^  AA AID DPI 110$' && ok "AID_SCALE_AA 80 (CRLF): DPI 110" || bad "AID_SCALE_AA 80 lines"
    expect_out "^  aa-off: off (default on)$" "AA_DISABLED: aa-off off"
    expect_out "^  PMCP_AA_KEEPALIVE_MS: 0 (default 1000)$" "keep-alive 0 from aa-extra.conf"
    expect_out "^  obsolete most-bridge: present$" "obsolete most-bridge present"
    expect_out "^  obsolete PMCP_AA_OUTPUT: present$" "obsolete PMCP_AA_OUTPUT present"
    expect_out "^  (1. Install all removes the obsolete files)$" "obsolete: what removes them"
    expect_out "^WL:$" "WL header"
    expect_out "^  version: wlcp-202612201429$" "WL version"
    expect_out "^  dnsmasq-auth: off (default)$" "WL kill flag present = off"
    expect_out "^  bt-client: off (default on)$" "WL enable flag absent = off"
    expect_out "^  duck_mode: hard (default soft)$" "WL conf 'key = value'"
    expect_out "^  duck_soft_level: 30 (default 25)$" "WL conf with CRLF"
    expect_out "^  features: aid-scale soft-duck$" "WL features"
    [ "$(grep -c 'AID_SCALE_CP\|AID scale' "$W/out")" = 1 ] && ok "an item of two lists shown once (CP's ext, WL's duplicate skipped)" || bad "AID scale shown $(grep -c 'AID_SCALE_CP\|AID scale' "$W/out") times"
    grep -A3 '^Unknown files in /mnt/persist/pmcp:$' "$W/out" | grep -q '^  mystery.flag$' && ok "unknown file named under its dir" || bad "unknown file not under its dir"
    grep -A2 '^Unknown files in /mnt/persist/wlcp:$' "$W/out" | grep -q '^  SECRET_SSID$' && ok "WL's dir: unknown file named" || bad "WL dir unknown file"
    grep -q '^  \(ok\|trial\|aa-ok\|aa-trial\)\.\|^  last-boot$\|^  gem.log\|^  AID_TIME_ARRIVAL.pmcp-new$\|^  aa-extra.conf$\|^  AA_DISABLED$' "$W/out" \
        && bad "a known file (any descriptor's known records) listed as unknown" || ok "known files of CP, AA and WL not listed"
    grep -q 'AA:BB\|secret-ish\|MySSID\|02:11\|My Car\|device_id\|SOME_KEY' "$W/out" && bad "flags printed a value it must not (address, name, unknown content)" \
        || ok "no address, no name, no unknown file content, no denied key"
    grep -q 'future\|something' "$W/out" && bad "unknown record shown" || ok "unknown record ignored"
    # values outside the lists: invalid, never shown as they are; WL list of another format; AA list missing
    echo "street-x" > "$P82/native-speedlimit-mode"; echo "PMCP_AA_CAPTURE_S=6O x" > "$P82/aa-extra.conf"
    echo 70 > "$P82/AID_SCALE_CP"; printf '90\n\n' > "$P82/AID_SCALE_AA"
    cp "$FX82/wl-FLAGS-v2" "$U/wlcp/bt/FLAGS"; rm -f "$U/carplaymaps/aa/FLAGS"
    fl82 "invalid values, other lists"
    expect_out "^  native-speedlimit-mode: invalid (uses off)$" "invalid speed limit mode"
    grep -A1 '^  AID_SCALE_CP: invalid (uses 100)$' "$W/out" | grep -q '^  CarPlay AID size 240x144 mm$' && ok "AID_SCALE_CP 70: invalid, 240x144 mm" || bad "AID_SCALE_CP invalid lines"
    grep -A1 '^  AID_SCALE_AA: invalid (uses 100)$' "$W/out" | grep -q '^  AA AID DPI 138$' && ok "AID_SCALE_AA two lines: invalid, DPI 138" || bad "AID_SCALE_AA invalid lines"
    expect_out "^AA: no flag list (older install)$" "AA without FLAGS: older install"
    expect_out "^  set: gamma-7e1c0eba-" "AA without FLAGS: set id still shown"
    expect_out "^WL: flag list unreadable$" "WL list of another format: unreadable"
    grep -q '^Unknown files in /mnt/persist/wlcp:$' "$W/out" && bad "dir of an unreadable list listed" || ok "unreadable list: its dir not listed"
    grep -A4 '^Unknown files in /mnt/persist/pmcp:$' "$W/out" | grep -q '^  AA_DISABLED$' && ok "without AA's list AA_DISABLED is unknown" || bad "AA_DISABLED without AA's list"
    echo 100 > "$P82/AID_SCALE_CP"; printf '90\t\n' > "$P82/AID_SCALE_AA"
    fl82 "AID scale with a tab"
    expect_out "^  AID_SCALE_AA: invalid (uses 100)$" "90 + tab: invalid (only CR is accepted)"
    run status-details; rc_is 0
    expect_out "^AID_SCALE_AA: invalid (uses 100)$" "status details: 90 + tab invalid"
    printf '80\r\n' > "$P82/AID_SCALE_AA"; run status-details; rc_is 0
    expect_out "^AID_SCALE_AA: 80 (AA AID DPI 110)$" "status details: 80 CRLF"
    # AA install with the set id unchanged: the flag list comes back, no trial, nothing else changes
    _a82=$(cat "$U/carplaymaps/aa/AA_BOOT"); ls "$P82" > "$W/p82.before"
    run aa-install; rc_is 0; expect_out "already installed" "aa-install: set already installed"
    expect_out "AA flag list: carplaymaps/aa/FLAGS" "aa-install: flag list written"
    [ "$(h "$U/carplaymaps/aa/FLAGS")" = "$(msha AA_FLAGS)" ] && [ "$(cat "$U/carplaymaps/aa/AA_BOOT")" = "$_a82" ] && ok "aa-install: FLAGS back, set id unchanged" || bad "aa-install FLAGS"
    ls "$P82" | cmp -s - "$W/p82.before" && ok "aa-install: no marker changed (no trial)" || bad "aa-install changed markers"
    # a FLAGS copy that fails never fails the AA install
    rm -f "$U/carplaymaps/aa/FLAGS"; chmod 555 "$U/carplaymaps/aa"
    run aa-install; rc_is 0; expect_out "note: AA flag list not written" "aa-install: copy failure is a note"
    chmod 755 "$U/carplaymaps/aa"
    run restore; rc_is 0
    [ ! -e "$U/carplaymaps" ] && ok "restore: carplaymaps (FLAGS, aa/FLAGS) gone" || bad "restore left carplaymaps"
    fresh_unit ;;
    *)
    start_unit; run flags; rc_is 1
    expect_out "UNKNOWN_ACTION_flags" "release card: no flags action"
    [ "$factory" = "$(snapshot "$W/unit")" ] && ok "release: unit tree unchanged" || bad "release: flags changed the unit"
    run status-details; rc_is 0
    expect_out "^AID_SCALE_CP: 100 (CarPlay AID 240x144 mm)$" "release status details: AID_SCALE_CP absent = 100"
    mkdir -p "$P82"; echo 80 > "$P82/AID_SCALE_CP"; echo 90 > "$P82/AID_SCALE_AA"
    run status-details; rc_is 0
    expect_out "^AID_SCALE_CP: 80 (CarPlay AID 300x180 mm)$" "release status details: AID_SCALE_CP 80"
    expect_out "^AID_SCALE_AA: 90 (AA AID DPI 124)$" "release status details: AID_SCALE_AA 90"
    printf '90\t\n' > "$P82/AID_SCALE_AA"; run status-details; rc_is 0
    expect_out "^AID_SCALE_AA: invalid (uses 100)$" "release status details: 90 + tab invalid"
    # release cards install the flag lists too (read only on experimental cards)
    fresh_unit
    sed -e "s#/bin/ksh \$PMCP#$SH $W/sd/pmcp.sh#" "$W/sd/menu/install-all.sh" > "$W/install-all.sh"
    PMCP_TEST_ROOT="$W/unit" $SH "$W/install-all.sh" > "$W/out" 2>&1; noexec "1 (install-all.sh, [82] release)"
    expect_out "PMCP_INSTALL_ALL_OK" "release Install all OK"
    [ "$(h "$U/carplaymaps/FLAGS")" = "$(msha CP_FLAGS)" ] && [ "$(h "$U/carplaymaps/aa/FLAGS")" = "$(msha AA_FLAGS)" ] && ok "release Install all: both flag lists" || bad "release flag lists"
    fresh_unit ;;
    esac
    fi   # [82]

    if want 80 17; then   # section [80], needs 17 (iall)
    echo "[80] packages (2.2.2): Install all = the package list, register INSTALLED, pkg-install (experimental cards)"
    case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) _x80=yes ;; *) _x80=no ;; esac
    REGF="$U/carplaymaps/INSTALLED"
    # the tree without the register and /ramdisk (a simulated start and the action lock write there)
    # (and without WL's files: a card with WL installs them in Install all's last step, which has no single action)
    tree80() { snapshot "$W/unit" | grep -v '/ramdisk/' | grep -v ' ./mnt/app/carplaymaps/INSTALLED$' | grep -v ' ./mnt/[a-z]*/wlcp/'; }
    pkgl() { sed -n "/^PACKAGES='$/,/^'$/p" "$SDB/pmcp/pmcp.sh" | awk -v t="$1" '$1==t'; }
    pver() { pkgl PKG | awk -v i="$1" '$2==i {print $4}'; }
    [ -n "$(pkgl PKG)" ] && [ "$(pkgl PKG | awk '$6=="yes" && $3!="delegated" {print $2}' | head -1)" = map ] \
        && ok "package list in pmcp.sh, map first" || bad "no package list"
    grep -l 'pkg-install' "$W/sd/menu/"*.sh > "$W/pkgbtn" 2>/dev/null; grep -c 'pkg-install' "$SDB/esd/Launcher-sda0.esd" > "$W/pkgesd"
    [ ! -s "$W/pkgbtn" ] && [ "$(cat "$W/pkgesd")" = 0 ] && ok "no button runs pkg-install" || bad "a button runs pkg-install: $(cat "$W/pkgbtn")"
    grep -q '/net/mmx/fs/sda0' <(sed -n '/^# ---------------------------------------------------------------- packages/,/^# Java packages known to this build/p' "$W/sd/pmcp.sh") \
        && bad "package core names a fixed mount path" || ok "package core: no fixed mount path"
    # the steps one by one (pmcp.sh actions, as the per-part buttons did up to 2.0.0) = 1. Install all on a factory unit
    start_unit
    while read _a _b; do run $_a $_b; [ "$(cat "$W/rc")" = 0 ] || bad "single step $_a $_b: $(tail -2 "$W/out")"; done <<STEPS
$(ia_steps)
STEPS
    _one=$(tree80)
    start_unit; iall; rc_is 0; expect_out "PMCP_INSTALL_ALL_OK steps=$(ia_steps | wc -l | tr -d ' ')" "Install all: one step per package"
    _all=$(tree80)
    [ "$_one" = "$_all" ] && ok "Install all (package list) = its steps one by one: the same unit tree" \
        || { bad "Install all differs from its steps"; diff <(echo "$_one") <(echo "$_all") | head -6 | sed 's/^/       | /'; }
    _want=$(pkgl PKG | awk '$6=="yes" {print $2" "$4}')
    _got=$(awk '{print $1" "$2}' "$REGF" 2>/dev/null)
    [ "$(echo "$_got" | sort)" = "$(echo "$_want" | sort)" ] && ok "register INSTALLED: every package of Install all with this card's version" || bad "register: $(tr '\n' '|' < "$REGF" 2>/dev/null)"
    grep -q " card=$(sed -n 's/^PMCP_VERSION="\(.*\)"$/\1/p' "$SDB/pmcp/pmcp.sh")$" "$REGF" && ok "register names this card" || bad "register card field: $(head -1 "$REGF")"
    iall; rc_is 0
    [ "$(tree80)" = "$_all" ] && [ "$(awk '{print $1" "$2}' "$REGF" | sort)" = "$(echo "$_want" | sort)" ] && ok "Install all over an install: the same tree and register" || bad "second Install all differs"
    # the settings page's choices stay through Install all (user 2026-12-23), nothing else of /mnt/persist/pmcp does
    _ps="$W/unit/mnt/persist/pmcp"; _cr=$(printf '\r')
    mkdir -p "$_ps"
    : > "$_ps/AID_MAP_OFF"; echo arrival > "$_ps/AID_TIME_ARRIVAL"; echo next > "$_ps/ROAD_NAME_NEXT"; echo 80 > "$_ps/AID_SCALE_AA"
    echo 80 > "$_ps/AID_SCALE_CP"; echo street > "$_ps/native-speedlimit-mode"; : > "$_ps/TEARDOWN_SHIM_OFF"; : > "$_ps/ok.old-set"
    echo PMCP_AA_KEEPALIVE_MS=0 > "$_ps/aa-extra.conf"; : > "$_ps/DISABLED"
    iall; rc_is 0; expect_out "PMCP_INSTALL_ALL_OK" "settings: Install all OK"
    [ "$(wc -c < "$_ps/AID_MAP_OFF" | tr -d ' ')" = 0 ] && [ "$(cat "$_ps/AID_TIME_ARRIVAL")" = arrival ] && [ "$(cat "$_ps/ROAD_NAME_NEXT")" = next ] \
        && [ "$(od -An -c "$_ps/AID_SCALE_AA" | tr -d ' ')" = '80\n' ] && ok "settings: map off, arrival time, next road, AA scale 80 kept" || bad "settings lost: $(ls "$_ps" | tr '\n' ' ')"
    [ "$(grep -c 'PMCP_SETTING_KEPT ' "$W/out")" = 4 ] && ok "settings: one line each" || bad "setting lines: $(grep 'SETTING' "$W/out")"
    _x=""; for f in AID_SCALE_CP native-speedlimit-mode TEARDOWN_SHIM_OFF ok.old-set aa-extra.conf DISABLED; do [ ! -e "$_ps/$f" ] || _x="$_x $f"; done
    [ -z "$_x" ] && ! ls "$_ps" | grep -q 'pmcp-new$' && ok "settings: CarPlay scale, speed limit, switches, old markers, DISABLED gone; no staged file" || bad "still there:$_x $(ls "$_ps" | tr '\n' ' ')"
    for f in AID_MAP_OFF AID_TIME_ARRIVAL ROAD_NAME_NEXT AID_SCALE_AA; do rm -f "$_ps/$f"; done
    [ "$(tree80)" = "$_all" ] && ok "settings: apart from them the tree of a fresh Install all" || { bad "settings: another tree"; diff <(echo "$_all") <(tree80) | head -6 | sed 's/^/       | /'; }
    for v in "70" "100" "90 " ""; do mkdir -p "$_ps"; echo "$v" > "$_ps/AID_SCALE_AA"; iall; [ ! -e "$_ps/AID_SCALE_AA" ] && [ "$(cat "$W/rc")" = 0 ] \
        && ok "settings: AA scale '$v' = 100 %, no file" || bad "AA scale '$v' carried over: $(cat "$_ps/AID_SCALE_AA" 2>&1)"; done
    mkdir -p "$_ps"; echo "90$_cr" > "$_ps/AID_SCALE_AA"; mkdir "$_ps/ROAD_NAME_NEXT"; iall; rc_is 0
    [ "$(cat "$_ps/AID_SCALE_AA")" = 90 ] && [ ! -e "$_ps/ROAD_NAME_NEXT" ] && ok "settings: CRLF 90 kept as 90, a directory is no setting" || bad "CRLF/directory: $(ls "$_ps" | tr '\n' ' ')"
    restore_exact "settings: Remove everything still removes them all"
    # Install all stopping halfway (a factory unit, java-on zoom cannot stage its JAR): the register holds exactly the
    # packages before zoom
    start_unit; mkdir -p "$U/eso/hmi/lsd/jars/$ZOOMF.pmcp-new/x"
    iall; expect_out "PMCP_FAIL=INSTALL_ALL_STOPPED_AT_java-on_zoom" "Install all stops at java-on zoom"
    _before=$(pkgl PKG | awk '$6=="yes" {if ($2=="zoom") exit; print $2}' | tr '\n' ' ')
    [ "$(awk '{print $1}' "$REGF" | tr '\n' ' ')" = "$_before" ] && ok "stopped Install all: register = the packages before zoom" \
        || bad "register after the stop: $(awk '{print $1}' "$REGF" | tr '\n' ' ') (wanted $_before)"
    chmod -R u+rwx "$U/eso/hmi/lsd/jars/$ZOOMF.pmcp-new"; rm -rf "$U/eso/hmi/lsd/jars/$ZOOMF.pmcp-new"   # java-on chmod 644'd it
    # the same stop with a setting on the unit: it is back right after the map step, so the next try finds it
    start_unit; mkdir -p "$_ps" "$U/eso/hmi/lsd/jars/$ZOOMF.pmcp-new/x"; echo 90 > "$_ps/AID_SCALE_AA"
    iall; expect_out "PMCP_FAIL=INSTALL_ALL_STOPPED_AT_java-on_zoom" "settings: Install all stops at java-on zoom"
    [ "$(cat "$_ps/AID_SCALE_AA" 2>/dev/null)" = 90 ] && ok "settings: kept by an Install all that stopped halfway" || bad "setting lost by the stopped Install all"
    chmod -R u+rwx "$U/eso/hmi/lsd/jars/$ZOOMF.pmcp-new"; rm -rf "$U/eso/hmi/lsd/jars/$ZOOMF.pmcp-new"
    # a setting that cannot be written back: a warning, the install completes
    start_unit; mkdir -p "$_ps"; echo 90 > "$_ps/AID_SCALE_AA"; cp "$W/sd/pmcp.sh" "$W/pmcp.keep"
    sed 's#^    _sp_f="$PERSIST/$1"$#    _sp_f="$PERSIST/no-such-dir/$1"#' "$W/pmcp.keep" > "$W/sd/pmcp.sh"
    iall; cp "$W/pmcp.keep" "$W/sd/pmcp.sh"; rc_is 0; expect_out "PMCP_SETTING_NOT_KEPT AID_SCALE_AA" "settings: a failed write is shown"
    expect_out "PMCP_INSTALL_ALL_OK" "settings: a failed write does not stop Install all"
    start_unit; mkdir -p "$_ps"; echo next > "$_ps/ROAD_NAME_NEXT"
    sed 's#then echo "$2" > "$_sp_f.pmcp-new"; else#then : > "$_sp_f.pmcp-new"; else#' "$W/pmcp.keep" > "$W/sd/pmcp.sh"
    cmp -s "$W/pmcp.keep" "$W/sd/pmcp.sh" && bad "settings: the short write was not simulated"
    iall; cp "$W/pmcp.keep" "$W/sd/pmcp.sh"; rc_is 0; expect_out "PMCP_SETTING_NOT_KEPT ROAD_NAME_NEXT" "settings: a short write is shown"
    [ ! -e "$_ps/ROAD_NAME_NEXT" ] && ok "settings: a short write leaves no flag" || bad "a short flag file is left"
    # a register that cannot be written: Install all still completes, the unit as without the register
    start_unit; export PMCP_TEST_REG_FAIL=1; iall; unset PMCP_TEST_REG_FAIL; rc_is 0
    expect_out "PMCP_INSTALL_ALL_OK" "register write failing: Install all OK"
    [ ! -e "$REGF" ] && [ "$(tree80)" = "$_all" ] && ok "register write failing: no register, the same unit tree" || bad "register write failure changed the install"
    export PMCP_TEST_REG_FAIL=1; run java-off dn; unset PMCP_TEST_REG_FAIL; rc_is 0
    expect_out "PMCP_WARN=INSTALLED_REGISTER_WRITE_FAILED_" "register write failing: a warning only"
    iall; rc_is 0
    run status-details; rc_is 0
    expect_out "Installed packages (carplaymaps/INSTALLED):" "Status shows the register"
    expect_out "^  ui: $(pver ui)$" "Status: ui line"
    expect_out "^This card's packages:$" "Status shows this card's packages"
    if [ $_x80 = no ]; then
        run pkg-install nai; rc_is 1; expect_out "UNKNOWN_ACTION_pkg-install" "release card: no pkg-install action"
        restore_exact "release: Remove everything removes the register with carplaymaps"
    else
        _t=$(snapshot "$W/unit" | grep -v '/ramdisk/')
        run pkg-install nai; rc_is 0; expect_out "PMCP_PKG_ALREADY id=nai" "pkg-install of this card's JAR in the set: nothing to do"
        [ "$_t" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "already: unit unchanged" || bad "already changed the unit"
        run pkg-install nosuch; rc_is 1; expect_out "PKG_NOT_ON_THIS_CARD_nosuch" "unknown package refused"
        run pkg-install rg-system; rc_is 0; expect_out "PMCP_PKG_ALREADY id=rg-system" "rg-system on: already"
        run pkg-install sl; rc_is 0; expect_out "PMCP_PKG_OK id=sl version=$(pver sl)" "pkg-install sl (not in Install all): java-on"
        grep -q "$SLF" "$U/carplaymaps/HMI_BOOT" && grep -q "^sl $(pver sl) " "$REGF" && ok "sl in the set and in the register" || bad "sl: $(cat "$U/carplaymaps/HMI_BOOT")"
        run java-off sl; rc_is 0
        grep -q '^sl ' "$REGF" && bad "java-off sl left sl in the register" || ok "java-off: register follows the Java set"
        old_java np
        run pkg-install np; rc_is 0; expect_out "^- java-update" "earlier np JAR in the set: java-update"
        expect_out "PMCP_PKG_OK id=np version=$(pver np)" "pkg-install np OK"
        jar_replaced pmcp-np-old.jar "$NPF" np "earlier np JAR replaced by this card's"
        grep -q "^np $(pver np) " "$REGF" && ok "register: np at this card's date" || bad "register np: $(grep '^np ' "$REGF")"
        cp "$REGF" "$W/reg.keep"; grep -v '^rg ' "$W/reg.keep" > "$REGF"
        run pkg-install ui; rc_is 1; expect_out "PKG_ui_NEEDS_rg$" "requires: ui without rg in the register refused"
        { grep -v '^rg ' "$W/reg.keep"; echo "rg 202601010000 card=old"; } > "$REGF"
        run pkg-install ui; rc_is 1; expect_out "PKG_ui_NEEDS_rg_$(pkgl PKG | awk '$2=="ui" {print $7}' | sed 's/.*>=//')_UNIT" "requires: ui with an older rg refused"
        expect_out "UNIT_HAS_202601010000" "requires: the unit's rg version shown"
        cp "$W/reg.keep" "$REGF"
        run pkg-install ui; rc_is 0; expect_out "PMCP_PKG_ALREADY id=ui" "requires met: ui already"
        run pkg-install map; rc_is 0; expect_out "PMCP_PKG_OK id=map version=$(pver map)" "pkg-install map: map-install, OK"
        run pkg-install aa; rc_is 0; expect_out "PMCP_PKG_OK id=aa" "pkg-install aa: aa-install, OK"
        [ "$(tree80)" = "$_all" ] && ok "after the single packages: the tree of a fresh Install all" || { bad "single packages left another tree"; diff <(echo "$_all") <(tree80) | head -6 | sed 's/^/       | /'; }
        _t=$(snapshot "$W/unit" | grep -v '/ramdisk/'); printf x >> "$W/sd/payload/$(sed -n 's/^JAR_zoom [0-9a-f]* [0-9]* //p' "$W/sd/pmcp.sh")"
        run pkg-install zoom; rc_is 1; expect_out "HASH_MISMATCH_JAR_zoom\|SIZE_MISMATCH_JAR_zoom\|PMCP_FAIL=.*JAR_zoom" "changed card file: refused"
        [ "$_t" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "changed card file: unit unchanged" || bad "changed card file changed the unit"
        restore_exact "pkg-install, then Remove everything: the exact factory tree"
        run pkg-install nai; rc_is 1; expect_out "PKG_NEEDS_INSTALL_ALL_FIRST_STATE_STOCK" "factory unit: pkg-install refused"
        [ "$factory" = "$(snapshot "$W/unit" | grep -v '/ramdisk/')" ] && ok "factory unit: nothing written" || bad "pkg-install changed a factory unit"
        fresh_unit
    fi
    fi   # [80]

    if want 90; then   # section [90]
    echo "[90] another mod taken over by 1. Install all (issue #16): known mods (foreign_states.py), refusals, interruptions"
    U="$W/unit/mnt/app"
    FS="$T/foreign_states.py"
    MSW="$REPO/upstream/mathsls/$(pf mathsls_payload)/common/dio_manager.wrapper.sh"
    STOCK_DIO=$(pf stock.DIO | sed -n 2p)
    [ -f "$MSW" ] || bad "mathsls wrapper missing: $MSW (the foreign states need it)"
    # fm STATE: a fresh factory unit (factory = its tree), then the foreign state (pre = its tree)
    fm() { fresh_unit; rm -f "$W/stop_runtime.calls"; factory=$(snapshot "$W/unit"); python3 -I "$FS" "$W/unit" "$1" "$MSW" || bad "foreign_states.py $1"; pre=$(snapshot "$W/unit"); }
    # the mod's files: every file of the foreign state that is not a factory file, as "path-below-/mnt/app sha" (a path may
    # hold a space)
    foreign_set() { comm -23 <(echo "$pre" | grep -v '  \./ramdisk/' | sort) <(echo "$factory" | sort) | sed -E 's#^([0-9a-f]{64})  \./mnt/app/(.*)$#\2 \1#' | sort -u; }
    # the quarantine (every /mnt/app/pmcp-foreign/<date>/ folder): the same form, without the date folder, MANIFEST.txt
    # and MOVED.txt
    quar_set() { [ -d "$U/pmcp-foreign" ] && (cd "$U/pmcp-foreign" && find . -mindepth 2 -type f -exec shasum -a 256 {} +) \
        | sed -E 's#^([0-9a-f]{64})  \./[^/]*/(.*)$#\2 \1#' | grep -v '^MANIFEST\.txt \|^MOVED\.txt ' | sort -u; }
    # the factory tree plus the quarantine, nothing else
    tk_factory() { [ "$factory" = "$(snapshot "$W/unit" | grep -v '  \./ramdisk/' | grep -v '  \./mnt/app/pmcp-foreign/')" ]; }
    tk_kept() { [ "$(quar_set)" = "$(foreign_set)" ] && ok "$1: every file of the mod in /mnt/app/pmcp-foreign" \
        || { bad "$1: quarantine differs from the mod's files"; diff <(foreign_set) <(quar_set) | head -6 | sed 's/^/       | /'; }; }
    # one quarantine folder, its MANIFEST.txt names every file in it with its SHA-1 and size
    tk_manifest() {
        _qd=$(ls "$U/pmcp-foreign" 2>/dev/null)
        [ "$(echo "$_qd" | grep -c .)" = 1 ] && ok "$1: one quarantine folder ($_qd)" || { bad "$1: quarantine folders: $(echo $_qd)"; return; }
        _qm=yes
        while IFS= read -r _qf; do
            _qr=${_qf#./}
            case "$_qr" in MANIFEST.txt|MOVED.txt) continue ;; esac
            _qs="$_qr $(shasum -a 1 < "$U/pmcp-foreign/$_qd/$_qr" | cut -d' ' -f1) $(wc -c < "$U/pmcp-foreign/$_qd/$_qr" | tr -d ' ')"
            grep -qxF "$_qs" "$U/pmcp-foreign/$_qd/MANIFEST.txt" 2>/dev/null || _qm="$_qr"
        done < <(cd "$U/pmcp-foreign/$_qd" && find . -type f)
        [ "$_qm" = yes ] && ok "$1: MANIFEST.txt: path, SHA-1, size of every file" || bad "$1: not in MANIFEST.txt: $_qm"
    }
    # the unit still starts: dio_manager factory or the mathsls wrapper with its folder; every JAR the live lsd.sh loads is
    # there (or was missing in the foreign state already)
    tk_boots() {
        _d=$(h "$U/eso/bin/apps/dio_manager"); _b=yes
        if [ "$_d" != "$STOCK_DIO" ]; then
            [ "$_d" = "$(h "$MSW")" ] && [ "$(h "$U/carplaymaps/stock_first/dio_manager.real")" = "$STOCK_DIO" ] && [ -f "$U/carplaymaps/core.so" ] || _b="dio_manager"
        fi
        for _j in $(grep -o -- '-Xbootclasspath/p:[^"]*' "$U/eso/hmi/lsd/lsd.sh" | sed 's#-Xbootclasspath/p:##' | tr ':' ' '); do
            _j=${_j#\$BASE_DIR/lsd/jars/}
            [ -e "$U/eso/hmi/lsd/jars/$_j" ] || echo "$pre" | grep -q " \./mnt/app/eso/hmi/lsd/jars/$_j\$" || _b="$_b jar:$_j"
        done
        # no card (an older one too) may ever see our carplaymaps next to the mod's JARs
        [ -s "$U/carplaymaps/PMCP_VERSION" ] && ls "$U/eso/hmi/lsd/jars" | grep -q 'CarPlay\|VCAndroid' && _b="$_b pmcp+foreign-jar"
        [ "$_b" = yes ] && ok "$1: the unit still starts (dio_manager and lsd.sh JARs)" || bad "$1: would not start: $_b"
    }
    _lsdno="F16:LSD_UNKNOWN_LINES F17:LSD_UNKNOWN_LINES F18:LSD_UNKNOWN_LINES F18m:LSD_UNKNOWN_LINES F19:LSD_UNKNOWN_LINES F20:LSD_UNKNOWN_LINES"
    case "$SH" in
        # mksh (scope): the rebuilt lsd.sh, the last line without a newline, one interruption
        *mksh) TK_OK_ST="F4r"; TK_NO_ST="F8:LSD_UNKNOWN_LINES F18:LSD_UNKNOWN_LINES"; TK_INT="F4r:install-all:3" ;;
        *) TK_OK_ST="F1 F2 F3 F4 F4r F5 F6 F6m F12 F12s F13"
           TK_NO_ST="F7:DIO_NO_FACTORY_COPY F8:LSD_UNKNOWN_LINES F9:DIO_NO_FACTORY_COPY F10a:MACSINSPACE_CLUSTER_MAP F10b:OMONOB_MM_IPOD F10c:ROUTE_GUIDANCE_MOD F14:UNKNOWN_JAR F15:UNKNOWN_CARPLAYMAPS $_lsdno"
           TK_INT="F1:install-all:all F1:restore:all F4:install-all:all F4:restore:all F4r:install-all:all F4r:restore:all" ;;
    esac
    for _st in $TK_OK_ST; do
        fm $_st
        run takeover-check; rc_is 0; expect_out "^PMCP_TAKEOVER_PLAN_OK$" "$_st: Check another mod: takeover planned"
        [ -z "$(awk 'length > 48' "$W/out")" ] && ok "$_st: check lines <= 48 characters" || bad "$_st: long lines: $(awk 'length > 48' "$W/out" | head -2)"
        [ "$pre" = "$(snapshot "$W/unit")" ] && ok "$_st: Check another mod wrote nothing" || bad "$_st: takeover-check changed the unit"
        case $_st in
            F3|F4|F4r|F6|F6m) expect_out "^  V70-PLAINTEXT-TOOLBOX-1.2.2-MATHSLS-1$" "$_st: mathsls named (its VERSION)"
                          expect_out "^dio_manager: mathsls wrapper; factory copy$" "$_st: dio_manager from the mod's factory copy" ;;
            *) expect_out "^dio_manager: factory$" "$_st: dio_manager factory" ;;
        esac
        case $_st in
            F1|F4|F6) expect_out "^  eso/hmi/lsd/lsd.sh.bu$" "$_st: lsd.sh from lsd.sh.bu" ;;
            F3) expect_out "^  carplaymaps/rollback/lsd.sh$" "$_st: lsd.sh from carplaymaps/rollback" ;;
            F4r) expect_out "^lsd.sh: factory after taking out 1 known mod$" "$_st: lsd.sh rebuilt without the merged line" ;;
            F13) expect_out "^lsd.sh: factory after taking out 2 known mod$" "$_st: lsd.sh rebuilt (NavActiveIgnore line, HMI_JXE line)" ;;
            F12) expect_out "^  eso/hmi/lsd/lsd.sh.before_NavActiveIgnore$" "$_st: MacsInSpace lsd.sh.before_ copy" ;;
            F12s) expect_out "^  eso/hmi/lsd/lsd.sh.before_Nav Active Ignore$" "$_st: MacsInSpace copy with a space in its name" ;;
        esac
        case $_st in F1|F4) expect_out "^Found: NavActiveIgnore.jar (MQB Toolbox)$" "$_st: Toolbox NavActiveIgnore named" ;; esac
        run verify; rc_is 0; expect_out "known mod: 1. Install all can take it over" "$_st: Check card and unit names the takeover"
        expect_out "not a pmcp install: \|not the factory file: lsd.sh" "$_st: UNKNOWN names its condition"
        run install-all; rc_is 0; expect_out "^PMCP_INSTALL_ALL_OK" "$_st: 1. Install all took it over and installed everything"
        expect_out "^- taking over another mod" "$_st: Install all says it takes the mod over"
        expect_out "^- the other mod's files are kept in /mnt/app/pmcp-foreign/" "$_st: Install all says where the mod's files are"
        expect_out "^- to go back to the mod: install it again with its own tool$" "$_st: and how to go back to the mod"
        case $_st in F3|F4|F4r|F6|F6m)
            expect_out "^- restart the unit now; on the iPhone: Forget This Car" "$_st: restart and Forget This Car (mod's pairings moved)"
            grep -q "^stop_runtime install-all$" "$W/stop_runtime.calls" 2>/dev/null && ok "$_st: the mod's CarPlay helpers stopped before its folder moved" \
                || bad "$_st: stop_runtime not called" ;;
        esac
        run verify; expect_out "PMCP_VERIFY_OK state=JAVA" "$_st: state JAVA after Install all"
        [ -z "$(ls -a "$U/eso/hmi/lsd" | grep '^lsd\.sh\.\|^lsd\.shr$')" ] && ! ls "$U/eso/hmi/lsd/jars" | grep -q 'CarPlay\|VCAndroid' \
            && ok "$_st: no file of the mod left next to lsd.sh or in jars/" || bad "$_st: left: $(ls -a "$U/eso/hmi/lsd" "$U/eso/hmi/lsd/jars" | tr '\n' ' ')"
        tk_kept "$_st"
        tk_manifest "$_st"
        run restore; rc_is 0; expect_out "PMCP_RESTORE_OK" "$_st: Remove everything after the takeover"
        tk_factory && ok "$_st: the exact factory tree plus the quarantine" || bad "$_st: tree differs from factory + quarantine"
        tk_kept "$_st after Remove everything"
    done
    # refused: before any write, by Check another mod, Check card and unit, Install all and Remove everything
    for _sc in $TK_NO_ST; do
        _st=${_sc%%:*}; _c=${_sc#*:}
        fm $_st
        run takeover-check; rc_is 0; expect_out "^PMCP_TAKEOVER_REFUSED=$_c$" "$_st: Check another mod refuses ($_c)"
        [ -z "$(awk 'length > 48' "$W/out")" ] && ok "$_st: check lines <= 48 characters" || bad "$_st: long lines"
        run verify; expect_out "PMCP_TAKEOVER_REFUSED=$_c" "$_st: Check card and unit names the refusal"
        run install-all; rc_is 1; expect_out "PMCP_FAIL=TAKEOVER_REFUSED_$_c$" "$_st: Install all refuses"
        run restore; rc_is 1; expect_out "PMCP_FAIL=TAKEOVER_REFUSED_$_c$" "$_st: Remove everything refuses"
        [ "$pre" = "$(snapshot "$W/unit")" ] && ok "$_st: unit byte-identical after all four" || bad "$_st: refused, but the unit changed"
    done
    case "$SH" in *mksh) ;; *)
    # a pmcp install with another mod's JAR next to it: refused, nothing written
    fresh_unit; factory=$(snapshot "$W/unit"); run install-all; rc_is 0
    echo "mathsls CarPlayNavigationPatch" > "$U/eso/hmi/lsd/jars/CarPlayNavigationPatch.jar"; pre=$(snapshot "$W/unit")
    run verify; expect_out "foreign CarPlayNavigationPatch.jar next to pmcp" "F11: UNKNOWN names the foreign JAR"
    run install-all; rc_is 1; expect_out "PMCP_FAIL=TAKEOVER_REFUSED_MIXED_WITH_PMCP$" "F11: our install + another mod: Install all refuses"
    run restore; rc_is 1; expect_out "PMCP_FAIL=TAKEOVER_REFUSED_MIXED_WITH_PMCP$" "F11: Remove everything refuses"
    [ "$pre" = "$(snapshot "$W/unit")" ] && ok "F11: unit byte-identical" || bad "F11: the unit changed"
    ;; esac
    # an interruption after each takeover step, finished by pressing 1. Install all or Remove everything again (on this
    # card: run on the release and the experimental tree). STATE:FINISHER:all|N
    for _ti in $TK_INT; do
        _st=${_ti%%:*}; _fin=${_ti#*:}; _only=${_fin#*:}; _fin=${_fin%%:*}
        if [ "$_only" = all ]; then _n=1; else _n=$_only; fi
        while [ $_n -le 30 ]; do
            fm $_st
            export PMCP_TEST_TK_STOP=$_n; run install-all; unset PMCP_TEST_TK_STOP
            grep -q "PMCP_TEST_STOP after takeover step $_n\$" "$W/out" || break
            tk_boots "$_st stop $_n"
            if [ -f "$U/carplaymaps/TAKEOVER" ]; then
                run java-on nai; rc_is 1; expect_out "TAKEOVER_UNFINISHED_NOTHING_CHANGED" "$_st stop $_n: a single part's button refuses"
                run log-clear; rc_is 1; expect_out "TAKEOVER_UNFINISHED_NOTHING_CHANGED" "$_st stop $_n: any button not on the allow-list refuses"
                run status; rc_is 0
                run takeover-check; expect_out "^PMCP_TAKEOVER_NOT_NEEDED state=PARTIAL$" "$_st stop $_n: Check another mod: unfinished takeover"
            fi
            run $_fin; rc_is 0
            if [ $_fin = install-all ]; then expect_out "^PMCP_INSTALL_ALL_OK" "$_st stop $_n, then 1. Install all: finished"; run restore; rc_is 0
            else expect_out "PMCP_RESTORE_OK" "$_st stop $_n, then Remove everything: finished"; fi
            tk_factory && ok "$_st stop $_n, $_fin: the factory tree plus the quarantine" || bad "$_st stop $_n, $_fin: tree differs"
            tk_kept "$_st stop $_n, $_fin"
            tk_manifest "$_st stop $_n, $_fin"
            _n=$((_n + 1))
            [ "$_only" = all ] || break
        done
        [ "$_only" != all ] || { [ $_n -gt 4 ] && ok "$_st, $_fin: finished every interruption ($((_n - 1)) takeover steps)" || bad "$_st, $_fin: only $((_n - 1)) steps"; }
    done
    fresh_unit
    fi   # [90]

    # a card with WL's installer: the release card's bundled copy (WL_SH) or the joint card's WL tree (WL_CARD_SH)
    { [ -n "$(msha WL_SH)" ] || grep -q "^WL_CARD_SH='[0-9a-f]" "$SDB/pmcp/pmcp.sh"; } && wl_join_tests

    [ -s "$W/noexec" ] && { bad "pmcp.sh called a command the unit does not have ($(wc -l < "$W/noexec" | tr -d ' ') runs)"; sort -u "$W/noexec" | head -5 | sed 's/^/       | /'; } \
        || ok "no run of this card's pmcp.sh called a command missing on the unit (printf, tr, cut)"
done

rm -rf "$W"
[ "$SKIPS" = 0 ] || echo "SKIPPED (earlier cards not present, update tests only): $SKIPS"
echo "FAILED CHECKS: $FAILS"
[ $FAILS -gt 255 ] && exit 255   # an exit status wraps at 256
exit $FAILS
