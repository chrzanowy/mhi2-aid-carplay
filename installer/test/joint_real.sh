#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The joint installer with WL's REAL package on a fake MU1161 (our backup's factory files, also its btstack and
# connectivity.json): pmcp.sh and wlcp.sh as they are on the cards; only pmcp.sh gets the stand-ins for printf, tr and cut.
#   joint_real.sh PART SHELL NEW_CARD OLD_CARD [RESCUE_DIR]     PART: new | update | nowrite | switch | stays | direct   (run them side by side)
#   NEW_CARD: a card with the generic WL; OLD_CARD: an earlier joint card (update, switch); RESCUE_DIR: holds pmcp-rescue.sh
# The daemons and the guard are never started: the installed wrapper runs with a fake btstack and a fake guard.
set -u
PART=$1; SH=$(command -v "$2"); NEW=$(cd "$3" && pwd); OLD=$(cd "$4" && pwd); RESC=${5:-}
T=$(cd "$(dirname "$0")" && pwd); BK="${PMCP_BACKUP:?}/advanced"; A="$BK/MU1161-appimg"; Y="$BK/MU1161-system"
W=$(mktemp -d "${JOINT_TMP:-/tmp}/pmcp-joint.XXXX") || exit 1; F=0
[ -n "$W" ] && [ -d "$W" ] || exit 1
U="$W/unit/mnt/app"; P="$W/unit/mnt/persist/wlcp"; BTS="$U/eso/bin/apps/btstack"
ok() { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; F=$((F + 1)); cp "$W/out" "$W/fail$F.out" 2>/dev/null; tail -25 "$W/out" 2>/dev/null | sed 's/^/       | /'; }
ck() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
snap() { (cd "$W/unit" && find . -type f ! -path './ramdisk/*' ! -path './sdlog/*' -exec shasum -a 256 {} + | sort -k2); }
unit() {
    rm -rf "${W:?}/unit"; mkdir -p "$W/unit/ifs" "$W/unit/ramdisk" "$U/eso/bin/apps" "$U/eso/hmi/lsd/jars" "$U/armle/usr/bin" "$U/armle/lib/dll" \
        "$W/unit/mnt/persist/etc" "$W/unit/mnt/ota" "$W/unit/mnt/system/etc/mm" "$W/unit/mnt/system/etc/eso/production" "$W/unit/dev/mlb"
    cp "$A/armle/lib/dll/ipod-drvr-iap2.so" "$U/armle/lib/dll/"; cp "$(find "$Y" -name iap2.cfg | head -1)" "$W/unit/mnt/system/etc/mm/"
    for f in displaymanager.json connectivity.json; do cp "$(find "$Y" -path "*production/$f" | head -1)" "$W/unit/mnt/system/etc/eso/production/"; done
    for f in dio_manager gal btstack; do cp "$A/eso/bin/apps/$f" "$U/eso/bin/apps/"; chmod 755 "$U/eso/bin/apps/$f"; done
    cp "$A/eso/hmi/lsd/lsd.sh" "$U/eso/hmi/lsd/"; cp "$A/eso/hmi/lsd/jars/"* "$U/eso/hmi/lsd/jars/"
    mkfile -n 55830309 "$W/unit/ifs/lsd.jxe" 2>/dev/null || truncate -s 55830309 "$W/unit/ifs/lsd.jxe"
    echo "factory persist content" > "$W/unit/mnt/persist/etc/ffs3.2ver"
    snap > "$W/factory"
}
card() {   # NAME DIR: a copy to run from (WL's files untouched)
    mkdir "$W/$1"; cp -R "$2/pmcp" "$W/$1/pmcp"; [ ! -d "$2/wlcp" ] || cp -R "$2/wlcp" "$W/$1/wlcp"
    [ ! -f "$2/WLCP_CARD_MANIFEST.txt" ] || cp "$2/WLCP_CARD_MANIFEST.txt" "$W/$1/"
    awk -v inc="$T/no_printf.inc" '{print} /^unset LD_PRELOAD$/ && !d {while ((getline l < inc) > 0) print l; d=1}' "$2/pmcp/pmcp.sh" > "$W/$1/pmcp/pmcp.sh"
}
printf '#!/bin/sh\necho "/dev/hd0t177   200000      1000 100000     1%% /x"\n' > "$W/df"; chmod 755 "$W/df"
export WLCP_TEST_DF="$W/df" WLCP_TEST_SHA1="openssl dgst -sha1 -r" WLCP_WT_TICK=0.02 WLCP_TEST_GEMLOG="$W/wlgem.log" PMCP_TEST_GEMLOG="$W/gem.log" PMCP_TEST_KSH="$SH"
export PMCP_TEST_GAWK="${PMCP_TEST_GAWK:-$T/../../../../upstream/tools/gawk-3.1.5/gawk}"; [ -x "$PMCP_TEST_GAWK" ] || export PMCP_TEST_GAWK=$(command -v awk)
run() { local c=$1; shift; PMCP_TEST_ROOT="$W/unit" $SH "$W/$c/pmcp/pmcp.sh" "$@" > "$W/out" 2>&1; echo $? > "$W/rc"; }
iall() { sed -e "s#/bin/ksh \$PMCP#$SH $W/$1/pmcp/pmcp.sh#" "$W/$1/pmcp/menu/install-all.sh" > "$W/ia.sh"; PMCP_TEST_ROOT="$W/unit" $SH "$W/ia.sh" > "$W/out" 2>&1; echo $? > "$W/rc"; }
has() { grep -q -- "$1" "$W/out"; }
two() { cmp -s "$P/second-screen.conf" "$T/fixtures/second-screen.conf" && [ "$(cat "$P/ext-disabled.path")" = /mnt/persist/pmcp/DISABLED ]; }
wlver() { sed -n 's/^version //p' "$U/wlcp/bt/INSTALLED" 2>/dev/null; }
cardver() { sed -n 's/^WLCP_VERSION="\(.*\)"$/\1/p' "$(find "$W/$1" -name wlcp.sh | head -1)"; }
installed() { ck "$2: WL $(cardver "$1") installed, OK line" "has 'PMCP_WL_INSTALL_OK' && has 'PMCP_INSTALL_ALL_OK .*wl=ok' && [ \"\$(wlver)\" = \"$(cardver "$1")\" ]"; }
start() {  # one unit start of btstack through the installed launcher target: "hook" (WL on) or "factory"
    printf '#!/bin/sh\necho "preload=${LD_PRELOAD:-}" > "%s/bt.out"\n' "$W" > "$W/fakebt"; printf '#!/bin/sh\nexit 0\n' > "$W/fakeguard"; chmod 755 "$W/fakebt" "$W/fakeguard"
    rm -rf "${W:?}/unit/ramdisk" "${W:?}/bt.out"; mkdir -p "$W/unit/ramdisk"
    sed -e "s#^BT=.*#BT=$U/wlcp/bt#" -e "s#^REAL=.*#REAL=$W/fakebt#" -e "s#^P=.*#P=$P#" -e "s#^R=.*#R=$W/unit/ramdisk/wlcp#" -e "s#^LOGD=.*#LOGD=$W/unit/mnt/ota/wlcp/logs#" \
        -e "s#^DFB=.*#DFB=$W/df#" -e "s#sleep 90#sleep 0.3#" -e "s#^GD=.*#GD=$W/fakeguard#" -e "s#^GD_SH=.*#GD_SH=$SH#" \
        -e "s#test -e \"\$EXT_F\"#test -e \"$W/unit\$EXT_F\"#" -e "s#\([ =]\)/mnt/persist/pmcp/DISABLED#\1$W/unit/mnt/persist/pmcp/DISABLED#" "$BTS" > "$W/w.sh"
    ( cd "$W" && env -u LD_PRELOAD $SH "$W/w.sh" btstack 1 > "$W/w.log" 2>&1 )
    case "$(cat "$W/bt.out" 2>/dev/null)" in *libwlcp_bthook_bridge.so*) echo hook ;; "preload=") echo factory ;; *) echo "nothing: $(tail -2 "$W/w.log")" ;; esac
}
rescue() {   # the rescue card as in update mode: the unit under /net/mmx, the RAM log on RCC
    mkdir -p "$W/med" "$W/rr/net/rcc/dev/shmem"; ln -sfn "$W/unit" "$W/rr/net/mmx"
    PMCP_RESCUE_TEST_ROOT="$W/rr" PMCP_RESCUE_TEST_SLEEP=0 $SH "$RESC/pmcp-rescue.sh" HW "$W/med" > "$W/out" 2>&1
}
echo "=== $PART $(basename "$SH")"; unit; card new "$NEW"; card old "$OLD"
case $PART in
new)
    iall new; installed new "new install"; ck "both files there" two
    ck "new install: WL's default switches" "[ -e '$P/ENABLED' ] && [ -e '$P/BT_CLIENT_ON' ] && [ ! -e '$P/DNSMASQ_AUTH_OFF' ]"
    ck "a unit start: the wrapper hooks btstack" "[ \"\$(start)\" = hook ]"
    run new status-details; ck "Status details: both files ok" "has '^WL AID map file: ok' && has '^WL rescue switch file: ok'"
    run new flags; ck "flag view (rc 0) or not on this card" "[ \$(cat '$W/rc') = 0 ] || has 'UNKNOWN_ACTION_flags'"
    run new restore; ck "Remove everything" "has 'PMCP_RESTORE_OK' && [ \$(cat '$W/rc') = 0 ]"
    ck "our two files gone" "[ ! -e '$P/second-screen.conf' ] && [ ! -e '$P/ext-disabled.path' ]"
    snap | grep -v ' ./mnt/persist/wlcp/\| ./mnt/ota/wlcp/\| ./mnt/app/wlcp/logs/' > "$W/now"; diff "$W/factory" "$W/now" > "$W/out"
    ck "the exact factory tree but WL's own settings and logs" "[ ! -s '$W/out' ]"
    iall new; installed new "install again after the removal"; ck "both files there again" two ;;
update)
    # an earlier card with the generic WL writes the two files itself (its own text)
    old_two() { [ -s "$P/second-screen.conf" ] && [ -s "$P/ext-disabled.path" ]; }; grep -q '^WL_F_SECOND=' "$OLD/pmcp/pmcp.sh" && OT=yes || OT=no
    iall old; installed old "earlier card"
    if [ $OT = yes ]; then ck "earlier card: its own two files" old_two; : > "$P/DNSMASQ_AUTH_OFF"
    else ck "earlier card: none of the two files" "[ ! -e '$P/second-screen.conf' ] && [ ! -e '$P/ext-disabled.path' ]"; fi
    echo keep > "$P/HFP_DROP_ON"; mkdir -p "$P/pairing"; echo keep > "$P/pairing/pi"
    iall new; installed new "update"; ck "update: both files there" two; ck "update: dnsmasq-auth on (no switch file)" "[ ! -e '$P/DNSMASQ_AUTH_OFF' ]"; ck "update: switch and pairing kept" "[ -e '$P/HFP_DROP_ON' ] && [ \"\$(cat '$P/pairing/pi')\" = keep ]"
    ck "a unit start: the wrapper hooks btstack" "[ \"\$(start)\" = hook ]"
    iall old; installed old "back to the earlier card"; if [ $OT = yes ]; then ck "back: its own two files" old_two; else ck "back: both files left in place" two; fi; ck "back: switch and pairing kept" "[ -e '$P/HFP_DROP_ON' ] && [ \"\$(cat '$P/pairing/pi')\" = keep ]"
    ck "back: a unit start: the wrapper hooks btstack" "[ \"\$(start)\" = hook ]"
    iall new; installed new "forward again"; ck "forward: both files there" two ;;
nowrite)
    for n in second-screen.conf ext-disabled.path; do
        unit; mkdir -p "$P/$n"; : > "$P/$n/x"; iall new
        ck "$n not writable: said so, CarPlay installed, WL not" "has 'PMCP_WL_FAIL=PMCP_COULD_NOT_WRITE_$n' && has 'BUT wireless CarPlay NOT installed' && [ ! -e '$U/wlcp/bt' ] && cmp -s '$BTS' '$A/eso/bin/apps/btstack'"
        mv "$P/$n" "$W/blocked.$n"; iall new; installed new "then writable"
    done
    cp "$BTS" "$W/bts"; snap | grep ' ./mnt/app/wlcp/bt/' > "$W/b1"; rm -f "${P:?}/second-screen.conf"; mkdir -p "$P/second-screen.conf/x"; iall new
    snap | grep ' ./mnt/app/wlcp/bt/' > "$W/b2"; ck "over an installed WL: that one stays as it was" "has 'PMCP_COULD_NOT_WRITE_second-screen.conf' && cmp -s '$W/b1' '$W/b2' && cmp -s '$BTS' '$W/bts'" ;;
switch)
    iall new; installed new "install"; ck "a start: the wrapper hooks btstack" "[ \"\$(start)\" = hook ]"
    rescue
    ck "rescue card: DISABLED there, the next start is the factory btstack" "[ -e '$W/unit/mnt/persist/pmcp/DISABLED' ] && [ \"\$(start)\" = factory ]"
    ck "rescue card: WL's files stay" "[ \"\$(wlver)\" = \"\$(cardver new)\" ]"
    iall new; installed new "Install all after the rescue card"; ck "a start: the wrapper hooks btstack again" "[ \"\$(start)\" = hook ]"
    # back on the earlier WL with the files left: its own fixed switch
    iall old; installed old "earlier card"; ck "earlier WL: hooks btstack" "[ \"\$(start)\" = hook ]"; mkdir -p "$W/unit/mnt/persist/pmcp"; touch "$W/unit/mnt/persist/pmcp/DISABLED"; ck "earlier WL: DISABLED still stops it" "[ \"\$(start)\" = factory ]"; rm -f "${W:?}/unit/mnt/persist/pmcp/DISABLED"
    # only WL left on the unit (Install all stopped after its removal step): the rescue card still works
    iall new; mkdir -p "$W/unit/mnt/persist/pmcp"; mv "$U/carplaymaps" "$W/away1"; mv "$W/unit/mnt/persist/pmcp" "$W/away2"; ck "only WL on the unit: still hooks btstack" "[ \"\$(start)\" = hook ]"; rescue
    ck "only WL on the unit: the rescue card stops it" "[ \"\$(start)\" = factory ]" ;;
direct)    # WL's own install button (never ours) over the earlier WL, then the rescue card; then an earlier card's removal
    iall old; installed old "earlier card"
    WLCP_TEST_ROOT="$W/unit" $SH "$W/new/wlcp/wlcp.sh" wl-install > "$W/out" 2>&1 < /dev/null
    ck "WL's own button: installed without our two files" "has '^WL_INSTALL_OK ' && [ \"\$(wlver)\" = \"\$(cardver new)\" ] && [ ! -e '$P/ext-disabled.path' ] && [ ! -e '$P/second-screen.conf' ]"
    ck "a start: the wrapper hooks btstack" "[ \"\$(start)\" = hook ]"
    rescue; ck "the rescue card writes the switch path: the next start is the factory btstack" "[ \"\$(cat '$P/ext-disabled.path')\" = /mnt/persist/pmcp/DISABLED ] && [ \"\$(start)\" = factory ]"
    iall new; installed new "Install all"; ck "both files there, hooked again" "two && [ \"\$(start)\" = hook ]"
    rm -f "${P:?}/ext-disabled.path"; mkdir -p "$W/unit/mnt/persist/pmcp"; mv "$U/carplaymaps" "$W/away1"; mv "$W/unit/mnt/persist/pmcp" "$W/away2"
    ck "only WL, no switch path: hooked" "[ \"\$(start)\" = hook ]"; rescue; ck "  ... the rescue card stops it" "[ \"\$(start)\" = factory ]"
    unit; iall new; run old restore; ck "earlier card: Remove everything over the generic WL" "has PMCP_RESTORE_OK && cmp -s '$BTS' '$A/eso/bin/apps/btstack'"
    iall new; installed new "Install all after it"; ck "both files there, hooked" "two && [ \"\$(start)\" = hook ]" ;;
stays)     # OLD_CARD here: a card without WL's installer. Its removal leaves WL on the unit, and the rescue card still reaches it
    iall new; installed new "install"; run old restore
    ck "Remove everything by a card without WL: WL and the switch file stay, the map file goes" "has PMCP_RESTORE_OK && [ \"\$(wlver)\" = \"\$(cardver new)\" ] && [ -s '$P/ext-disabled.path' ] && [ ! -e '$P/second-screen.conf' ]"
    ck "a start: the wrapper hooks btstack" "[ \"\$(start)\" = hook ]"
    rescue; ck "the rescue card stops it" "[ \"\$(start)\" = factory ]"
    iall new; installed new "Install all again"; ck "a start: hooked again, both files there" "[ \"\$(start)\" = hook ] && two" ;;
*) echo "unknown part $PART"; exit 99 ;;
esac
echo "FAILED CHECKS: $F"
if [ $F = 0 ]; then rm -rf "${W:?}"; else echo "kept: $W"; fi
exit $F
