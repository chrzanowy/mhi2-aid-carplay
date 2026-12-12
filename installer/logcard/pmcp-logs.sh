#!/bin/ksh
# SPDX-License-Identifier: GPL-3.0-or-later
# pmcp log card: runs in update mode (RUN_MODE=swdl) at the END of M.I.B.'s Launcher/stuff.sh, when M.I.B. has made the
# card writable. Chain as on the rescue card: Swdlautorun.txt -> software update -> M.I.B. finalScript.sh -> stuff.sh.
#
# Read-only on the unit. It copies to PMCP_LOGS/ on this card (2026-12-12: everything for CP, AA and WL):
#   - the log directories as they are: /mnt/ota/pmcp/logs (CP + AA) -> ota-pmcp-logs/, /mnt/ota/wlcp/logs (WL) ->
#     ota-wlcp-logs/; the newest 10 factory SmartPhoneIntegrator dumps -> si-dumps/; WL's selected logs and state
#     files (WL's list; never its keys, identity or run-time configs) and the names in its directories;
#   - the AA logs saved in GEM by "AA save log" (pmcp.sh aa-log-save): /mnt/app/carplaymaps/logs/aa-log-*.txt;
#   - the CarPlay logs saved by "CP save log" (pmcp.sh cp-log-save): /mnt/app/carplaymaps/logs/cp-log-*.txt;
#   - pmcp's boot log, GEM button log, Wi-Fi test log (left by the experimental Wi-Fi card) and markers from /mnt/persist/pmcp
#     (boot.log, gem.log, wifi-test.log, last-boot, the marker list).
# Existing files on the card are never overwritten (a number is added). Nothing on the unit is changed or deleted:
# "9. Delete saved logs" on the GEM main screen does that once the copies are checked on a computer.
# Lessons of the rescue card apply: M.I.B.'s PATH, no action behind a redirect, the result line last.
#
#   pmcp-logs.sh MEDIUM

N=${PMCP_LOGCARD_TEST_ROOT:-}/net/mmx
export PATH=/proc/boot:/sbin:/bin:/usr/bin:/usr/sbin:/net/mmx/bin:/net/mmx/usr/bin:/net/mmx/usr/sbin:/net/mmx/sbin:/net/mmx/mnt/app/armle/bin:/net/mmx/mnt/app/armle/sbin:/net/mmx/mnt/app/armle/usr/bin:/net/mmx/mnt/app/armle/usr/sbin
export LD_LIBRARY_PATH=/net/mmx/mnt/app/root/lib-target:/net/mmx/mnt/eso/lib:/net/mmx/eso/lib:/net/mmx/mnt/app/usr/lib:/net/mmx/mnt/app/armle/lib:/net/mmx/mnt/app/armle/lib/dll:/net/mmx/mnt/app/armle/usr/lib
[ -n "${PMCP_LOGCARD_TEST_ROOT:-}" ] && export PATH=/bin:/usr/bin

MED="${1:-$N/fs/sda0}"
OUT="$MED/PMCP_LOGS"
LOGS="$N/mnt/app/carplaymaps/logs"
PERSIST="$N/mnt/persist/pmcp"

[ -n "${PMCP_LOGCARD_TEST_ROOT:-}" ] || mount -uw "$MED" 2>/dev/null
mkdir -p "$OUT" 2>/dev/null
RES="$OUT/PMCP_LOGS_RESULT.txt"
# flush: the card and the unit's files sit on MMX (/net/mmx...), and update mode runs this script on RCC, which has no
# sync (car 2026-11-16, WL session): sync on MMX first; the local sync only as the fallback (and in the host tests)
flush() {
    if [ -z "${PMCP_LOGCARD_TEST_ROOT:-}" ]; then on -f mmx sync >/dev/null 2>&1 && return 0; fi
    sync >/dev/null 2>&1
}

log() { echo "$*" >> "$RES" 2>/dev/null; }

size_of() {
    l=`ls -ln "$1" 2>/dev/null` || return 1
    set -- $l
    echo "$5"
}

# first free name on the card: NAME, NAME-2, NAME-3 ... (never overwrite)
free_name() {
    _b=${1%.txt}
    _d="$OUT/$1"; _i=2
    while [ -e "$_d" ]; do _d="$OUT/$_b-$_i.txt"; _i=$((_i + 1)); done
    echo "$_d"
}

COPIED=0
FAILED=0
copy_one() {
    _dst=`free_name "$2"`
    cp "$1" "$_dst" 2>/dev/null
    if [ -n "`size_of "$1"`" ] && [ "`size_of "$_dst"`" = "`size_of "$1"`" ]; then
        COPIED=$((COPIED + 1)); log "copied $1 -> ${_dst##*/} (`size_of "$_dst"` B)"
    else
        FAILED=$((FAILED + 1)); log "FAILED $1 -> ${_dst##*/}"
    fi
}

log "=== PMCP LOGS start"
log "`date 2>&1`"
log "medium=$MED"
AA=0
for f in "$LOGS"/aa-log-*.txt; do
    [ -f "$f" ] || continue
    AA=$((AA + 1))
    copy_one "$f" "${f##*/}"
done
CP=0
for f in "$LOGS"/cp-log-*.txt; do
    [ -f "$f" ] || continue
    CP=$((CP + 1))
    copy_one "$f" "${f##*/}"
done
# experimental cards: GEM "VW encoder: MOST path, link, its log lines" (pmcp.sh dm-diag, MOST supervisor stage 5)
DM=0
for f in "$LOGS"/dm-diag-*.txt; do
    [ -f "$f" ] || continue
    DM=$((DM + 1))
    copy_one "$f" "${f##*/}"
done
[ -f "$PERSIST/boot.log.1" ] && copy_one "$PERSIST/boot.log.1" pmcp-boot-log-1.txt
[ -f "$PERSIST/boot.log" ] && copy_one "$PERSIST/boot.log" pmcp-boot-log.txt
[ -f "$PERSIST/last-boot" ] && copy_one "$PERSIST/last-boot" pmcp-last-boot.txt
# GEM button log (pmcp.sh: every button's output; the SD card is read-only in GEM), older half first
[ -f "$PERSIST/gem.log.1" ] && copy_one "$PERSIST/gem.log.1" pmcp-gem-log-1.txt
[ -f "$PERSIST/gem.log" ] && copy_one "$PERSIST/gem.log" pmcp-gem-log.txt
# Wi-Fi test log left by the experimental Wi-Fi card (GEM "Wi-Fi test", A-WL12), older half first
[ -f "$PERSIST/wifi-test.log.1" ] && copy_one "$PERSIST/wifi-test.log.1" pmcp-wifi-test.1.txt
[ -f "$PERSIST/wifi-test.log" ] && copy_one "$PERSIST/wifi-test.log" pmcp-wifi-test.txt
# experimental cards: phone video recorded by the experimental feeder (GEM "AA record"), for the pmcp bridge host tests
[ -f "$PERSIST/aa-stream.h264" ] && copy_one "$PERSIST/aa-stream.h264" aa-stream.h264
[ -f "$PERSIST/aa-stream.h264.idx" ] && copy_one "$PERSIST/aa-stream.h264.idx" aa-stream.h264.idx
log "markers in /mnt/persist/pmcp: `ls "$PERSIST" 2>&1`"

# One log card for CP, AA and WL (user 2026-12-12): whole log directories as they are on the unit, each into a new
# directory on the card (NAME, NAME-2, ... never over an earlier copy), every file checked by its size. Symbolic links
# are not followed. Read-only on the unit like everything above.
TREE=0
function copy_dir {
    typeset s="$1" d="$2" f b
    mkdir -p "$d" 2>/dev/null
    for f in "$s"/*; do
        [ -L "$f" ] && continue
        b=${f##*/}
        if [ -d "$f" ]; then
            copy_dir "$f" "$d/$b"
        elif [ -f "$f" ]; then
            cp "$f" "$d/$b" 2>/dev/null
            if [ -n "`size_of "$f"`" ] && [ "`size_of "$d/$b"`" = "`size_of "$f"`" ]; then
                TREE=$((TREE + 1))
            else
                FAILED=$((FAILED + 1)); log "FAILED $f"
            fi
        fi
    done
}
copy_tree() {
    if [ ! -d "$1" ]; then log "not on the unit: $1"; return 0; fi
    _t="$OUT/$2"; _i=2
    while [ -e "$_t" ]; do _t="$OUT/$2-$_i"; _i=$((_i + 1)); done
    _n=$TREE; copy_dir "$1" "$_t"
    log "copied $1 -> ${_t##*/}/ ($((TREE - _n)) files)"
}
# CP and AA: the log root (MOST bridge, supervisor, launcher, dio-exit, settings page, Java, AA hook and feeder logs)
copy_tree "$N/mnt/ota/pmcp/logs" ota-pmcp-logs
# the factory SmartPhoneIntegrator dumps (dio_manager core, pidin, sloginfo of the moment it was killed): the
# newest SI_DUMPS_MAX, and the whole list with sizes
SYS="$N/mnt/ota/system/logs"
SI_DUMPS_MAX=10
SI=0
if [ -d "$SYS" ]; then
    log "factory logs in /mnt/ota/system/logs:"
    ls -l "$SYS" >> "$RES" 2>&1
    _t="$OUT/si-dumps"; _i=2
    while [ -e "$_t" ]; do _t="$OUT/si-dumps-$_i"; _i=$((_i + 1)); done
    for f in `ls -t "$SYS" 2>/dev/null`; do
        case "$f" in smartphone_integrator_error_*) ;; *) continue ;; esac
        [ $SI -lt $SI_DUMPS_MAX ] || break
        [ -f "$SYS/$f" ] || continue
        mkdir -p "$_t" 2>/dev/null
        cp "$SYS/$f" "$_t/$f" 2>/dev/null
        if [ -n "`size_of "$SYS/$f"`" ] && [ "`size_of "$_t/$f"`" = "`size_of "$SYS/$f"`" ]; then
            SI=$((SI + 1))
        else
            FAILED=$((FAILED + 1)); log "FAILED $SYS/$f"
        fi
    done
    log "copied $SI SmartPhoneIntegrator dumps -> ${_t##*/}/"
else
    log "not on the unit: $SYS"
fi
# WL (wireless CarPlay), the list from the WL project (2026-12-12). Only what is named here is copied: never the
# pairing keys (/mnt/persist/wlcp/pairing, /mnt/app/wlcp/pairing), the identity (/mnt/persist/wlcp/identity,
# bt-local-addr), the run-time daemon configs (/ramdisk/wlcp/run), /mnt/app/wlcp/*.conf or the Wi-Fi driver; phone
# lists and route samples are left out too. For those directories only the names go to the card (wlcp-names.txt).
WLP="$N/mnt/persist/wlcp"; WLA="$N/mnt/app/wlcp"; WLR="$N/ramdisk/wlcp"
copy_tree "$N/mnt/ota/wlcp/logs" ota-wlcp-logs
# copy_some SRC_DIR DEST_NAME PATTERN...: the plain files in SRC_DIR (not below) whose names match a pattern
copy_some() {
    _s="$1"; _dn="$2"; shift 2
    [ -d "$_s" ] || { log "not on the unit: $_s"; return 0; }
    _t="$OUT/$_dn"; _i=2
    while [ -e "$_t" ]; do _t="$OUT/$_dn-$_i"; _i=$((_i + 1)); done
    _n=$TREE
    for f in "$_s"/*; do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        b=${f##*/}; _m=no
        for _p in "$@"; do case "$b" in $_p) _m=yes ;; esac; done
        [ $_m = yes ] || continue
        mkdir -p "$_t" 2>/dev/null
        cp "$f" "$_t/$b" 2>/dev/null
        if [ -n "`size_of "$f"`" ] && [ "`size_of "$_t/$b"`" = "`size_of "$f"`" ]; then
            TREE=$((TREE + 1))
        else
            FAILED=$((FAILED + 1)); log "FAILED $f"
        fi
    done
    log "copied $_s (selected) -> ${_t##*/}/ ($((TREE - _n)) files)"
}
copy_some "$WLA/logs" app-wlcp-logs "bt-*.txt"
copy_some "$WLP" persist-wlcp gem.log gem.log.1 wifi-test.log wifi-test.log.1 wifi-test.count probe.log probe.log.1 settings
copy_some "$WLR" ramdisk-wlcp "*.log" "*.log.1" "*.log.old" status receiver-state receiver-ready wlcp-guard.state \
    wlcp-guard.err airplayd.err reset.result app-state log-space-ok policy phone-gone bt-release bt-reopen bt-last \
    bt-pending bt-count "*.pid" "*.started" "*.hb" fw-watch.count
copy_some "$WLR/hmi" ramdisk-wlcp-hmi state
copy_some "$WLA/bt" app-wlcp-bt INSTALLED
_wn=`free_name wlcp-names.txt`
for d in "$WLP" "$WLP/identity" "$WLR" "$WLR/run" "$WLA" "$WLA/bt"; do
    echo "--- ${d#$N} (names only)"; ls -l "$d" 2>&1
done > "$_wn" 2>/dev/null
log "names (no contents) of the WL directories -> ${_wn##*/}"
flush
if [ $FAILED -gt 0 ]; then
    log "RESULT=FAILED copied=$COPIED failed=$FAILED aa_logs=$AA cp_logs=$CP tree_files=$TREE si_dumps=$SI"
elif [ $((AA + CP + DM + TREE + SI)) -eq 0 ]; then
    log "RESULT=NO_LOGS copied=$COPIED (run AA save log or CP save log in GEM first)"
else
    log "RESULT=OK copied=$COPIED aa_logs=$AA cp_logs=$CP dm_diag=$DM tree_files=$TREE si_dumps=$SI"
fi
log "=== PMCP LOGS end"
flush
exit 0
