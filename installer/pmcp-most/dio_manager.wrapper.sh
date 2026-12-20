#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# pmcp-most set (default bridge since v2.0; GEM "Bridge: pmcp-most"): mathsls's dio_manager.wrapper.sh (GPL-3.0,
# upstream/mathsls/MU1161/791_AID12.3/payload/common, sha256 8c12f697...) unchanged, plus one block before the exec:
# the MOST contract owner for the wired CarPlay stream (docs/en/07-installer.md, "Experimental: own MOST bridge"),
# and the launcher log moved from /ramdisk to the log root (block "pmcp: launcher log" below), the dio exit watcher
# and the teardown shim preload (block "pmcp: teardown shim"), and the AID map scale choice of core.so (block
# "pmcp: AID map scale").

ROOT=/mnt/app/carplaymaps
REAL="$ROOT/stock_first/dio_manager.real"
CORE="$ROOT/core.so"
SEC="$ROOT/libcarplay-security-bridge.so"
PAIR_ROOT="$ROOT/security_bridge"
PAIR_HELPER="$PAIR_ROOT/carplay-pairing-helper"
PAIR_CORE="$PAIR_ROOT/libCarPlayPairingCore.so"
SUPERVISOR="$ROOT/carplay-cluster-supervisor"
BRIDGE="$ROOT/altscreen-most-bridge"
PIDFILE=/ramdisk/carplay-dio-manager.pid
# pmcp: launcher log in the log root (one directory for every CarPlay log, user decision 2026-11-28; PMCP_LOG_ROOT
# overrides it, as for the bridge and the supervisor). The logs dir is made only if its parent (/mnt/ota/pmcp, made
# by the installer, removed by restore) already exists; else no log. Cap 16 KB: a file over 15 KB moves to
# launcher.log.1 at the start of this run (one copy; a run adds well under 1 KB). Done before LD_PRELOAD is set.
LOGROOT=${PMCP_LOG_ROOT:-/mnt/ota/pmcp/logs}
LOG=/dev/null
if test -d "$LOGROOT" || { test -d "${LOGROOT%/*}" && mkdir "$LOGROOT" 2>/dev/null; }; then
    LOG="$LOGROOT/launcher.log"
    (
        unset LD_PRELOAD
        S=$(awk '{ n += length($0) + 1 } END { print n + 0 }' "$LOG" 2>/dev/null)
        case $S in ""|*[!0-9]*) S=0 ;; esac
        if test "$S" -gt 15360; then mv -f "$LOG" "$LOG.1"; fi
    ) >/dev/null 2>&1
fi

log_line() {
    echo "$1" >> "$LOG" 2>/dev/null || true
}

if test ! -x "$REAL" || test ! -r "$CORE"; then
    log_line "fatal=runtime-missing"
    exit 127
fi

export IPL_CONFIG_DIR=/etc/eso/production
export IPL_CONFIG_DIR_DIO_MANAGER=/etc/eso/production
export PATH=/proc/boot:/sbin:/bin:/usr/bin:/usr/sbin:/armle/usr/bin:/armle/usr/sbin:/armle/sbin:/armle/bin
export LD_LIBRARY_PATH=/mnt/app/root/lib-target:/eso/lib:/mnt/app/usr/lib:/mnt/app/armle/lib:/mnt/app/armle/lib/dll:/mnt/app/armle/usr/lib
export CARPLAY_ALTSCREEN_ENABLE=1
export CARPLAY_ALTSCREEN_LOG=/dev/null
export CARPLAY_ALTSCREEN_CAPTURE_DIR=/ramdisk
unset CARPLAY_CLUSTER_INTRO
unset CARPLAY_CLUSTER_INTRO_FPS

echo $$ > "$PIDFILE" 2>/dev/null || true

if test -x "$SUPERVISOR" && test -x "$BRIDGE"; then
    (
        unset LD_PRELOAD
        "$SUPERVISOR" >/dev/null 2>&1
    ) &
    log_line "cluster-supervisor=start-requested"
fi

# pmcp: AID map scale (user 2026-12-20, ui row "AID map scale (CarPlay)"): /mnt/persist/pmcp/AID_SCALE_CP "90" or "80"
# preloads the installed layout's copy with the physical size 240x144 mm * 100 / percent (core-aid90.so 267x160,
# core-aid80.so 300x180; patches/mu1161/build_core.py SCALES) instead of core.so, from this phone connection on. The
# copy is used only when all of this holds, else core.so exactly as before: the flag's first line is exactly 90 or 80,
# the copy is there and not empty, AID_SCALE_SET (written by pmcp.sh after its own hash check of the copies, removed
# before core.so or a copy changes) names the layout in VARIANT, and the copy's size (ls -l) is the size in
# AID_SCALE_SET. No hashing here (supervisor 2026-12-21: no qnet, no /net/rcc tool in the dio_manager start); the hash is
# checked when pmcp.sh writes the copy. No flag or 100: nothing is read but the flag. Result: /ramdisk/pmcp-aid-scale (one line, the snapshot and
# Status details show it) and launcher.log.
AIDF=/mnt/persist/pmcp/AID_SCALE_CP
AIDR=/ramdisk/pmcp-aid-scale
aid_pick() {
    P=
    test -f "$AIDF" && read P < "$AIDF"
    case "$P" in
        "") echo "scale=100 why=no-flag"; return 0 ;;
        100) echo "scale=100 why=flag-100"; return 0 ;;
        90|80) ;;
        *) echo "scale=100 why=flag-invalid"; return 0 ;;
    esac
    F="$ROOT/core-aid$P.so"
    test -f "$F" && test -s "$F" && test -r "$F" || { echo "scale=100 why=copy-missing want=$P"; return 0; }
    V=; TV=; S=; Z=
    test -f "$ROOT/VARIANT" && read V < "$ROOT/VARIANT"
    if test -f "$ROOT/AID_SCALE_SET"; then
        while read K A B; do
            case "$K" in variant) TV=$A ;; "$P") S=$A; Z=$B ;; esac
        done < "$ROOT/AID_SCALE_SET"
    fi
    test -n "$V" && test "$TV" = "$V" || { echo "scale=100 why=set-not-this-layout want=$P"; return 0; }
    case "$S" in ""|*[!0-9a-f]*) echo "scale=100 why=set-invalid want=$P"; return 0 ;; esac
    case "$Z" in ""|*[!0-9]*) echo "scale=100 why=set-invalid want=$P"; return 0 ;; esac
    set -- $(ls -l "$F" 2>/dev/null)
    test "$5" = "$Z" || { echo "scale=100 why=size-mismatch want=$P"; return 0; }
    echo "scale=$P core=core-aid$P.so layout=$V"
}
# in a subshell without LD_PRELOAD, its errors dropped
AIDS=$(unset LD_PRELOAD; aid_pick 2>/dev/null)
case "$AIDS" in
    "scale=90 core=core-aid90.so "*) CORE="$ROOT/core-aid90.so" ;;
    "scale=80 core=core-aid80.so "*) CORE="$ROOT/core-aid80.so" ;;
    scale=100*) ;;
    *) AIDS="scale=100 why=check-failed" ;;
esac
(
    unset LD_PRELOAD
    rm -f "$AIDR.tmp.$$"
    echo "$AIDS" > "$AIDR.tmp.$$" && mv -f "$AIDR.tmp.$$" "$AIDR"
) >/dev/null 2>&1
log_line "aid-$AIDS"

PRELOAD="$CORE"
if test -r "$SEC"; then
    PRELOAD="$CORE:$SEC"
    export CARPLAY_SECURITY_BRIDGE_LOG=/dev/null
    if test -x "$PAIR_HELPER" && test -r "$PAIR_CORE"; then
        (
            unset LD_PRELOAD
            export LD_LIBRARY_PATH="$PAIR_ROOT:$LD_LIBRARY_PATH"
            export CARPLAY_PAIRING_STORE="$PAIR_ROOT"
            "$PAIR_HELPER" --server >/dev/null 2>&1
        ) &
        log_line "pairing-helper=start-requested"
    fi
fi

if test -r "$ROOT/libcardshim.so"; then
    PRELOAD="$ROOT/libcardshim.so:$PRELOAD"
    log_line "cardshim=preloaded"
fi

# pmcp: teardown shim (dio-teardown/README.md, built from dio-teardown/src): on the final AirPlay session teardown it
# shuts down core.so's AID map socket (stream 111), so that core.so's reader thread lets the session go and
# dio_manager ends within the factory stopTimeout after the cable is unplugged. It must be the FIRST preload (its
# AirPlayReceiverSessionTearDown wraps core.so's). Missing or empty file = start as before. The flag file switches it off here
# (not preloaded at all) and inside the library (pass-through) as a second layer.
if test -s "$ROOT/pmcp-teardown.so"; then
    if test -e /mnt/persist/pmcp/TEARDOWN_SHIM_OFF; then
        log_line "teardown-shim=off"
    else
        PRELOAD="$ROOT/pmcp-teardown.so:$PRELOAD"
        log_line "teardown-shim=preloaded"
    fi
fi

# pmcp: MOST contract v1.1 (bridge/contract/pmcp_most_contract.h, 2.1 owner, 2.2 session). This wrapper holds the
# owner of the wired CarPlay stream on behalf of core.so (src=wired kind=proxy). Its pid stays the pid of dio_manager
# after the exec below, so the owner lives exactly as long as the process that writes the ring. Taken when there is no
# owner, its pid is dead, it is Wi-Fi (the cable wins) or an earlier start of this same wired source (only one factory
# dio_manager runs). gen = previous + 1, 0 skipped. The unit shell has no millisecond monotonic clock: since_ms=0 and
# ts_ms=0 (since_ms=0 = the 10 s age rule does not apply; the session start is written right away anyway). No 20 ms
# re-verify (no sub-second sleep in this shell). Best effort, in a subshell without LD_PRELOAD: any failure leaves the
# files as they were and dio_manager starts as before.
(
    unset LD_PRELOAD
    MS=/ramdisk/most-src
    mkdir -p $MS || exit 0
    G=0; OP=; OS=
    if test -f $MS/owner && read L < $MS/owner; then
        for W in $L; do
            case $W in gen=*) G=${W#gen=} ;; pid=*) OP=${W#pid=} ;; src=*) OS=${W#src=} ;; esac
        done
    fi
    # not a number, or 10 digits (near the u32 wrap, beyond this shell's 32-bit arithmetic): start again at 1
    case $G in ""|*[!0-9]*|??????????*) G=0 ;; esac
    case $OP in ""|*[!0-9]*) OP= ;; esac
    if test -n "$OP" && test "$OS" != wireless && test "$OS" != wired && kill -0 $OP; then
        exit 0
    fi
    N=$((G + 1))
    rm -f $MS/owner.tmp.$$ $MS/wired.session.tmp.$$
    echo "v=1 src=wired pid=$$ gen=$N since_ms=0 kind=proxy" > $MS/owner.tmp.$$ || exit 0
    mv -f $MS/owner.tmp.$$ $MS/owner || exit 0
    echo "v=1 state=start gen=$N pid=$$ ts_ms=0 reason=start" > $MS/wired.session.tmp.$$ || exit 0
    mv -f $MS/wired.session.tmp.$$ $MS/wired.session
) >/dev/null 2>&1

# pmcp: dio exit watcher (user 2026-12-12; the black screen after unplugging the cable: dio_manager does not end by
# itself within the factory stopTimeout 3000 ms, so SI kills it, TIMEOUT_SHUTDOWN). One background shell per run,
# without LD_PRELOAD and without inherited fds; it never signals dio_manager. Every 2 s (1 s after carplay0 went
# away): is carplay0 there (ifconfig) and is this pid ($$ = dio_manager after the exec) alive. After carplay0 goes
# away it writes the thread states of this pid (pidin -p, one line "tid:STATE:blocked ...", at most 600 characters)
# once a second for at most 20 s, only when they change, then the exit. At most 60 lines per run.
# Log: dio-exit.log in the log root, 16 KB + .1 (moved at the start of this run), only when the launcher log is on.
# Time stamps: plain date output, as pmcp.sh and the log card use it (date +%T printed nothing on the unit, 2026-12-13).
# Automatic CarPlay snapshot (user 2026-12-16: testers need no "CP save log"): the /ramdisk files that cp-log-save
# collects and that are gone at the next start (route guidance status, MOST contract, supervisor diagnostics, speed
# limit state) go to cp-auto.txt in the log root: 60 s after carplay0 first came up, then every 300 s, 4 s after
# carplay0 went away (after the factory 3 s stop window and the first thread samples; logged in dio-exit.log) and when
# dio_manager exits; only in runs that saw carplay0. One file per run, written as cp-auto.txt.new.PID and renamed; the
# first write of a run moves the earlier files to .1 and .2 (3 runs kept). At most 24 KB a file (the rest is dropped,
# marked); at most 99 periodic and gone writes a run, the exit write always. The log card copies the log root, the one
# log-clear button empties it, restore removes it.
if test "$LOG" != /dev/null; then
    (
        unset LD_PRELOAD
        P=$$
        DL="$LOGROOT/dio-exit.log"
        S=$(awk '{ n += length($0) + 1 } END { print n + 0 }' "$DL" 2>/dev/null)
        case $S in ""|*[!0-9]*) S=0 ;; esac
        if test "$S" -gt 15360; then mv -f "$DL" "$DL.1"; fi
        T=$(date 2>/dev/null)
        echo "$T start pid=$P" >> "$DL"
        SEEN=0; GONE=0; N=0; LAST=; TOT=0; I=2
        CA="$LOGROOT/cp-auto.txt"; ROT=0; E=0; NEXT=60; K=0; PEND=0; G=0
        snap() {
            if test "$1" != exit; then
                test $K -lt 99 || return 0
            fi
            K=$((K + 1))
            if test $ROT = 0; then
                ROT=1
                rm -f "$CA".new.* 2>/dev/null
                if test -s "$CA"; then
                    mv -f "$CA.1" "$CA.2" 2>/dev/null
                    mv -f "$CA" "$CA.1" 2>/dev/null
                fi
            fi
            {
                echo "pmcp cp-auto pid=$P why=$1 n=$K $(date 2>/dev/null)"
                for F in carplay-route-guidance/adapter-status.txt carplay-route-guidance/guidance-evidence.txt \
                    pmcp-wl-rg/adapter-status.txt pmcp-wl-rg/guidance-evidence.txt most-src/owner most-src/wired.session \
                    most-src/wireless.session most-src/isotx2 most-src/consumer pmcp-speedlimit.state \
                    carplaymaps-diagnostics/last-bridge.log carplaymaps-diagnostics/last-supervisor.log \
                    carplay-cluster-supervisor.log pmcp-aid-scale; do
                    test -s "/ramdisk/$F" || continue
                    echo "--- /ramdisk/$F (first 200 lines)"
                    sed '200q' "/ramdisk/$F" 2>/dev/null
                done
                echo "--- end"
            } 2>/dev/null | awk -v m=24576 '{ n += length($0) + 1; if (n > m) { print "--- truncated at " m " bytes"; exit } print }' \
                > "$CA.new.$P" 2>/dev/null && mv -f "$CA.new.$P" "$CA" 2>/dev/null
        }
        while kill -0 $P 2>/dev/null; do
            if ifconfig carplay0 >/dev/null 2>&1; then
                if test $TOT -lt 60 && { test $SEEN = 0 || test $GONE = 1; }; then
                    echo "$(date 2>/dev/null) carplay0 up" >> "$DL"; TOT=$((TOT + 1))
                fi
                SEEN=1; GONE=0; I=2; PEND=0
            elif test $SEEN = 1; then
                if test $GONE = 0; then
                    test $TOT -lt 60 && echo "$(date 2>/dev/null) carplay0 gone" >> "$DL"
                    TOT=$((TOT + 1)); GONE=1; N=0; LAST=; I=1; PEND=1; G=0
                fi
                if test $N -lt 20 && test $TOT -lt 60; then
                    L=$(pidin -p $P 2>/dev/null | awk -v p=$P '$1 == p {
                        b = ""; if ($5 ~ /^(REPLY|SEND|RECEIVE|CONDVAR|MUTEX|JOIN|SEM)$/) b = $6
                        o = o " " $2 ":" $5 (b == "" ? "" : ":" b) } END { print substr(o, 2, 600) }')
                    if test -n "$L" && test "$L" != "$LAST"; then
                        echo "$(date 2>/dev/null) +$N $L" >> "$DL"; LAST=$L; TOT=$((TOT + 1))
                    fi
                    N=$((N + 1))
                fi
                # the gone snapshot only after the stop window and the first thread samples
                G=$((G + 1))
                if test $PEND = 1 && test $G -ge 5; then
                    PEND=0
                    test $TOT -lt 60 && echo "$(date 2>/dev/null) cp-auto gone" >> "$DL"
                    TOT=$((TOT + 1))
                    snap gone
                fi
            fi
            sleep $I
            if test $SEEN = 1 && test $GONE = 0; then
                E=$((E + I))
                if test $E -ge $NEXT; then
                    snap periodic; E=0; NEXT=300
                fi
            fi
        done
        test $SEEN = 1 && snap exit
        echo "$(date 2>/dev/null) exit pid=$P" >> "$DL"
    ) </dev/null >/dev/null 2>&1 3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&- &
fi

export LD_PRELOAD="$PRELOAD"
log_line "launch=carplay-maps-video-only"
exec "$REAL" "$@"

log_line "fatal=dio-manager-exec-failed"
exit 126
