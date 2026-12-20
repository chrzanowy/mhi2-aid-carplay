#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Power-loss test for pmcp.sh (from review 1's harness). For every action of a full chain
# (install ... restore), kill pmcp.sh right before its 1st, 2nd, 3rd ... mutating command on the unit (mv/rm/touch,
# fault_inject.inc), then check what the NEXT BOOT would do and that the tool can still recover:
#   - boot: the lsd.sh block of the killed tree is executed; if it loads JARs without a trial (use=yes), HMI_BOOT must
#     be the one from before the action or a set the user confirmed earlier (nothing untested may load permanently);
#   - state is STOCK/VIDEO/JAVA/PARTIAL (never UNKNOWN), and restore (or nothing, for STOCK) gives the factory tree.
#   fault_inject.sh SD_BUILD_DIR SHELL
#   PMCP_FAULT_SCOPE=speedlimit runs native-limit actions with one retained companion package.
#   PMCP_FAULT_SCOPE=bridge: only the MOST bridge chain (main menu 2 over an earlier card's mathsls bridge; needs
#   upstream/mathsls for its files).
#   PMCP_PROFILE=MU1161 (default): firmware profile (profiles/<ID>/) whose backup folder and lsd.jxe size the unit copy uses.
#   PMCP_FAULT_QUICK=1: own chain only, no replay cross-check (daily); PMCP_FAULT_JOBS=N parallel workers (default 6).
set -u
SDB=$(cd "${1:?sd build dir}" && pwd); SH=${2:?shell}
# release cards (user 2026-12-11) have no trial: the installer marks the set it made as confirmed (pmcp.sh NO_TRIAL=1)
NO_TRIAL=$(sed -n 's/^NO_TRIAL="\([01]\)"$/\1/p' "$SDB/pmcp/pmcp.sh")
REPO=$(cd "$(dirname "$0")/../../.." && pwd)
H=$(cd "$(dirname "$0")" && pwd)
PROJ=$(cd "$H/../.." && pwd)       # this project (any folder name)
export PMCP_PROFILE="${PMCP_PROFILE:-MU1161}"
pf() { python3 -I "$PROJ/scripts/profile.py" get "$PMCP_PROFILE" "$1" || exit 99; }   # a profile value
BKROOT="${PMCP_BACKUP:-$REPO/backup/$(pf backup_dir)}"
BK="$BKROOT/$(pf appimg)"
BKSYS="$BKROOT/$(pf system)"
JXE_SIZE=$(pf lsd_jxe.size)
[ -n "$JXE_SIZE" ] && [ -d "$BK" ] || { echo "profile $PMCP_PROFILE: no lsd.jxe size or no backup at $BK"; exit 99; }
export PMCP_TEST_GAWK="${PMCP_TEST_GAWK:-$REPO/upstream/tools/gawk-3.1.5/gawk}"
W=$(mktemp -d /tmp/pmcp-fi.XXXX)
export PMCP_TEST_GEMLOG="$W/gem.log"   # the GEM button log outside the unit tree (the tree checks stay exact)
U="$W/unit/mnt/app"
FAILS=0; CASES=0
bad() { echo "  FAIL $*"; FAILS=$((FAILS+1)); }

fresh_unit() {
    rm -rf "$W/unit" "$W/sd"
    mkdir -p "$W/unit/ifs" "$W/unit/ramdisk" "$U/eso/bin/apps" "$U/eso/hmi/lsd/jars" "$U/armle/usr/bin" "$W/unit/mnt/persist/etc" \
        "$U/armle/lib/dll" "$W/unit/mnt/system/etc/mm"
    cp "$BK/armle/lib/dll/ipod-drvr-iap2.so" "$U/armle/lib/dll/"
    cp "$BKSYS/mm/iap2.cfg" "$W/unit/mnt/system/etc/mm/"
    mkdir -p "$W/unit/mnt/system/etc/eso/production" "$W/unit/dev/mlb"
    cp "$BKSYS/eso/production/displaymanager.json" "$W/unit/mnt/system/etc/eso/production/"
    mkfile -n $JXE_SIZE "$W/unit/ifs/lsd.jxe" 2>/dev/null || truncate -s $JXE_SIZE "$W/unit/ifs/lsd.jxe"
    cp "$BK/eso/bin/apps/dio_manager" "$U/eso/bin/apps/dio_manager"
    cp "$BK/eso/bin/apps/gal" "$U/eso/bin/apps/gal"
    cp "$BK/eso/hmi/lsd/lsd.sh" "$U/eso/hmi/lsd/lsd.sh"
    cp "$BK/eso/hmi/lsd/jars/"* "$U/eso/hmi/lsd/jars/"
    echo "factory persist content" > "$W/unit/mnt/persist/etc/ffs3.2ver"
    cp -R "$SDB/pmcp" "$W/sd"
    # the joint experimental card: WL's tree next to pmcp/ (pmcp.sh finds it at its card root)
    rm -rf "$W/wlcp"; [ ! -d "$SDB/wlcp" ] || cp -R "$SDB/wlcp" "$W/wlcp"
    awk -v inc="$H/no_printf.inc" '{print} /^unset LD_PRELOAD$/ && !done {while ((getline l < inc) > 0) print l; done=1}' \
        "$W/sd/pmcp.sh" > "$W/sd/pmcp.sh.t" && mv "$W/sd/pmcp.sh.t" "$W/sd/pmcp.sh"
    grep -q '^printf() {' "$W/sd/pmcp.sh" || { echo "no_printf.inc not applied"; exit 99; }
    awk -v inc="$H/fault_inject.inc" '{print} /^unset LD_PRELOAD$/ && !done {while ((getline l < inc) > 0) print l; done=1}' \
        "$W/sd/pmcp.sh" > "$W/sd/pmcp-fi.sh"
}
# one shasum process for the whole tree (same lines as one per file); default: the unit
snapshot() { (cd "${1:-$W/unit}" && find . -type f ! -path './sdlog/*' -exec shasum -a 256 {} + | sort -k2); }
mode_digest() {
    _mode_file="$W/unit/mnt/persist/pmcp/native-speedlimit-mode"
    if [ -e "$_mode_file" ]; then shasum -a 256 < "$_mode_file" | cut -d' ' -f1; else echo absent; fi
}
# Other versions are made from this card (fx:java-old, fx:aa-unknown): pmcp.sh keeps no list of earlier files (A251);
# anything in our places that is not this card's is replaced by the button for that part.
run() { case "$1" in fx:*) fx "${1#fx:}" > "$W/out" 2>&1 ;;
                     *) PMCP_TEST_ROOT="$W/unit" $SH "$W/sd/pmcp.sh" "$@" > "$W/out" 2>&1 ;; esac; }
runfi() { rm -f "$W/cnt"; PMCP_KILL_AT=$1 PMCP_FI_CNT=$W/cnt PMCP_FI_LOG=$W/filog PMCP_TEST_ROOT="$W/unit" $SH "$W/sd/pmcp-fi.sh" "${@:2}" > "$W/outfi" 2>&1; }
# states the main menu's 2, 3 and 4 replace: files of a version this card does not support (another card's set)
fx() {
    case "$1" in
        aa-unknown) printf 'X' >> "$U/carplaymaps/aa/aa-most-feeder"; echo "gamma-11111111-22222222-33333333" > "$U/carplaymaps/aa/AA_BOOT" ;;
        java-unknown) echo X > "$U/eso/hmi/lsd/jars/pmcp-zz.jar"; read _s _j < "$U/carplaymaps/HMI_BOOT"
                      echo "$_s+zz-199001010000 $_j pmcp-zz.jar" > "$U/carplaymaps/HMI_BOOT" ;;
        # np and rg as other JARs of ours (other content, other file name, date 199001010000), the set still confirmed;
        # java-update / 4 replace them in place (A251: not this card's, whatever they are)
        java-old) read _s _j < "$U/carplaymaps/HMI_BOOT"; _ns=$_s; _nj=" $_j "
                  for _p in np:np rg:rg; do
                      _n=${_p%%:*}; _o=${_p#*:}; _f=$(sed -n "s#^JAR_$_n [0-9a-f]* [0-9]* jars/##p" "$W/sd/pmcp.sh")
                      _8=$(sed -n "/^JAR_DATES='/,/^'/s/^$_n \([0-9]\{12\}\)\$/\1/p" "$W/sd/pmcp.sh")
                      case "$_ns" in *"$_n-$_8"*) ;; *) continue ;; esac
                      mv "$U/eso/hmi/lsd/jars/$_f" "$U/eso/hmi/lsd/jars/pmcp-$_o-old.jar"; printf x >> "$U/eso/hmi/lsd/jars/pmcp-$_o-old.jar"
                      _ns=${_ns/$_n-$_8/$_o-199001010000}; _nj=${_nj/ $_f / pmcp-$_o-old.jar }
                  done
                  _nj=${_nj# }; _nj=${_nj% }; echo "$_ns $_nj" > "$U/carplaymaps/HMI_BOOT"
                  for _m in ok trial; do [ -e "$W/unit/mnt/persist/pmcp/$_m.$_s" ] && mv "$W/unit/mnt/persist/pmcp/$_m.$_s" "$W/unit/mnt/persist/pmcp/$_m.$_ns"; done ;;
        rg-unknown) printf 'Z' >> "$U/carplaymaps/rg/rgi-observer" ;;
        dio-mixed) echo junk > "$U/eso/bin/apps/dio_manager" ;;
        # an install of an earlier card (up to 2.2.1) with mathsls's bridge in use: its bridge, wrapper and supervisor
        # live, its copies in carplaymaps and the choice markers (the files from upstream/mathsls; pmcp.sh only
        # recognises them by hash since 2026-12-17)
        bridge-earlier) cat "$MS_BR" > "$U/carplaymaps/altscreen-most-bridge"; cat "$MS_SU" > "$U/carplaymaps/carplay-cluster-supervisor"
                        cat "$MS_WR" > "$U/eso/bin/apps/dio_manager"; mkdir -p "$U/carplaymaps/bridge" "$W/unit/mnt/persist/pmcp"
                        cp "$MS_WR" "$U/carplaymaps/dio_manager.wrapper.sh"; cp "$MS_BR" "$U/carplaymaps/bridge/mathsls"
                        cp "$MS_SU" "$U/carplaymaps/bridge/carplay-cluster-supervisor.mathsls"
                        chmod 755 "$U/carplaymaps/dio_manager.wrapper.sh" "$U/carplaymaps/bridge/mathsls" "$U/carplaymaps/bridge/carplay-cluster-supervisor.mathsls"
                        echo mathsls > "$W/unit/mnt/persist/pmcp/most-bridge"; echo mathsls > "$W/unit/mnt/persist/pmcp/most-sup" ;;
        *) echo "PMCP_FAIL=FX_$1"; return 1 ;;
    esac
    echo "PMCP_FX_OK $1"
}
# the user confirmed the set during its trial boot
confirm_set() {
    if [ -s "$U/carplaymaps/aa/AA_BOOT" ]; then   # likewise for the AA set
        mkdir -p "$W/unit/mnt/persist/pmcp"; read s < "$U/carplaymaps/aa/AA_BOOT"
        rm -f "$W/unit/mnt/persist/pmcp"/aa-ok.*   # like pmcp.sh aa-confirm: one confirmed AA set
        touch "$W/unit/mnt/persist/pmcp/aa-trial.$s" "$W/unit/mnt/persist/pmcp/aa-ok.$s"
    fi
    [ -s "$U/carplaymaps/HMI_BOOT" ] || return 0
    mkdir -p "$W/unit/mnt/persist/pmcp"; read s rest < "$U/carplaymaps/HMI_BOOT"
    touch "$W/unit/mnt/persist/pmcp/trial.$s" "$W/unit/mnt/persist/pmcp/ok.$s"
    echo "set=$s use=yes" > "$W/unit/mnt/persist/pmcp/last-boot"
}
bootsim() {
    # A physical power loss clears MMX RAM, including a lock left by kill -9 in this harness.
    rm -rf "$W/unit/ramdisk"; mkdir -p "$W/unit/ramdisk"
    rm -rf "$W/bs"; cp -Rp "$W/unit" "$W/bs"; L="$W/bs/mnt/app/eso/hmi/lsd/lsd.sh"
    grep -q '>>> pmcp' "$L" || { echo "boot=factory-lsd"; return; }
    { echo 'BASE_DIR=/X; BOOTCLASSPATH=-Xbootclasspath/a:/ifs/lsd.jxe; RUN_MODE='
      sed -n '/^# >>> pmcp: CarPlay AID mod/,/^# <<< pmcp/p' "$L" \
        | sed -e "s#/mnt/app/carplaymaps#$W/bs/mnt/app/carplaymaps#g" -e "s#/mnt/persist/pmcp#$W/bs/mnt/persist/pmcp#g" \
              -e "s|( .PMCP_DIR/rg/rgi-observer.*) &|:|" -e "s|^ln -Ps .*|:|"
      echo 'echo "boot=$PMCP_USE"'; } > "$W/bs.sh"
    $SH "$W/bs.sh" 2>&1 | tail -1
}
# one AA connection on a fresh unit start: "use=yes|trial|no" from the gal wrapper (factory gal: gal=factory)
galsim() {
    G="$W/bs/mnt/app/eso/bin/apps/gal"
    head -1 "$G" 2>/dev/null | grep -q '^#!/bin/sh' || { echo "gal=factory"; return; }
    rm -rf "$W/bs/ramdisk"; mkdir -p "$W/bs/ramdisk"
    sed -e "s#/mnt/app/carplaymaps#$W/bs/mnt/app/carplaymaps#g" -e "s#/mnt/persist/pmcp#$W/bs/mnt/persist/pmcp#g" \
        -e "s#/ramdisk/#$W/bs/ramdisk/#g" -e 's#^exec "$REAL" "$@"#:#' "$G" > "$W/gs.sh"
    $SH "$W/gs.sh" >/dev/null 2>&1
    echo "gal=`sed -e 's/^set=[^ ]* //' -e 's/ capture=.*//' "$W/bs/ramdisk/pmcp-aa-last" 2>/dev/null`"
}
state() { run status-details; sed -n 's/^Unit state: //p' "$W/out"; }

# every chain ends with restore (factory again), so a chain can be left out without changing the others
OWN=("install map-square-fps40" "rg-system-on" "java-on rg" "java-on sl" "java-on ui" \
     "speedlimit-mode turnto" "speedlimit-mode street" "speedlimit-mode off" "java-off sl" "java-off ui" "java-on zoom" "restore" \
     "install map-square-fps40" "aa-on" "rg-system-on" "java-on rg" "java-on nai" "aa-remove" "aa-on" "restore")
# the main menu (2, 3, 4) over versions this card does not support
MAIN=("map-install map-square-fps40" "aa-install" "fx:aa-unknown" "aa-install" "rg-system-on" "java-on rg" "java-on nai" \
      "fx:java-unknown" "fx:rg-unknown" "rg-update" "features-reset" "java-on np" "fx:dio-mixed" "map-install map-square-fps40" "restore")
# A251: a reader that is not this card's (fx:rg-unknown) is overwritten in place by rg-update (4), not reset
OWN+=("${MAIN[@]}")
# AA 1.0 (A153): main menu 3 over a Java part this card does not support (left as it is); experimental cards also
# record. An experimental AA set (AAX_FEEDER) would be swapped in and out as well.
XAA=("map-install map-square-fps40" "java-on nai" "aa-install" "aa-remove" \
     "fx:java-unknown" "aa-install" "restore")
case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*) XAA+=("map-install map-square-fps40" "aa-install" "aa-capture 60" "aa-capture off" "aa-regrant on" "aa-regrant off" "aa-keepalive off" "aa-keepalive on" "restore") ;; esac
grep -q '^AAX_FEEDER ' <(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh") && \
    XAA+=("map-install map-square-fps40" "aa-install" "aa-on-exp" "aa-install" "aa-on-exp" "aa-remove" "aa-on-exp" "restore")
OWN+=("${XAA[@]}")
# packages (2.2.2, experimental cards: pkg-install): a package not in Install all (sl), an earlier np and rg in the set
# (java-update through pkg-install np), rg-system already on; each with the register write (INSTALLED, tmp + mv)
case "$(head -1 "$SDB/BUILD-MANIFEST.txt")" in *-exp-*)
    OWN+=("map-install map-square-fps40" "rg-system-on" "java-on rg" "java-on np" "pkg-install sl" "fx:java-old" "pkg-install np" \
          "fx:rg-unknown" "pkg-install rg-system" "restore") ;; esac
# pmcp-most is the only MOST bridge (user 2026-12-17): main menu 2 brings an earlier card's install with mathsls's bridge
# to pmcp-most; while it runs, the supervisor's path must always hold one of the two verified bridges,
# carplay-cluster-supervisor one of the two verified supervisors and dio_manager one of the two verified wrappers
MAN=$(sed -n "/^MANIFEST='/,/^'/p" "$SDB/pmcp/pmcp.sh")
msha() { echo "$MAN" | sed -n "s/^$1 \([0-9a-f]*\) .*/\1/p"; }
oldc() { sed -n "s/^.*OLD_MATHSLS_$1_SHA=\"\([0-9a-f]*\)\".*/\1/p" "$SDB/pmcp/pmcp.sh"; }
BR_P=$(msha PMCP_MOST); WR_P=$(msha PMCP_MOST_WRAPPER); SU_P=$(msha PMCP_MOST_SUP)
BR_M=$(oldc BRIDGE); WR_M=$(oldc WRAPPER); SU_M=$(oldc SUP)
MS_UP="$REPO/upstream/mathsls/$(pf mathsls_payload)"
MS_BR="$MS_UP/profiles/$(pf id)/$(pf cluster)/altscreen-most-bridge"; MS_SU="$MS_UP/common/carplay-cluster-supervisor"
MS_WR="$MS_UP/common/dio_manager.wrapper.sh"
h256() { [ -f "$1" ] || return 0; shasum -a 256 < "$1" 2>/dev/null | cut -d' ' -f1; }   # a missing file (kill before install) hashes to ""
XBR=()
if [ -n "$BR_P" ] && [ "$(h256 "$MS_BR")" = "$BR_M" ] && [ "$(h256 "$MS_SU")" = "$SU_M" ] && [ "$(h256 "$MS_WR")" = "$WR_M" ]; then
    XBR=("map-install map-square-fps40" "aa-install" "java-on nai" "fx:bridge-earlier" "map-install map-square-fps40" \
         "fx:bridge-earlier" "restore")
else
    if [ "${PMCP_REQUIRE_OLD_CARDS:-0}" = 1 ]; then
        bad "no earlier-card mathsls bridge files in $MS_UP (or they differ from OLD_MATHSLS_*): the bridge migration chain cannot run"
    else
        echo "(no mathsls bridge files in $MS_UP: the earlier-card bridge chain is skipped; PMCP_REQUIRE_OLD_CARDS=1 makes this a failure)"
    fi
fi
[ ${#XBR[@]} -gt 0 ] && OWN+=("${XBR[@]}")   # bash 3.2 (macOS): an empty array is unbound under set -u
# earlier versions made from this card (A188): java-update and 4 over an earlier np and a renamed rg, 3 over an earlier
# AA set (fx:aa-unknown is "old" now: our wrapper, the factory gal copy, a well-formed AA_BOOT)
OLDV=("install map-square-fps40" "rg-system-on" "java-on nai" "java-on np" "java-on rg" "java-on sl" "speedlimit-mode turnto" \
      "fx:java-old" "java-update" "aa-on" "fx:aa-unknown" "aa-install" "restore")
CHAIN=("${OWN[@]}" "${OLDV[@]}")
# quick mode (daily work): the card's own actions only; the full run (earlier cards, replay cross-check) before RC
[ "${PMCP_FAULT_QUICK:-0}" = 1 ] && CHAIN=("${OWN[@]}")
if [ "${PMCP_FAULT_SCOPE:-all}" = bridge ]; then
    [ ${#XBR[@]} -gt 0 ] || { echo "PMCP_FAULT_SCOPE=bridge: no pmcp-most on this card or no mathsls files"; exit 99; }
    CHAIN=("${XBR[@]}")
fi
if [ "${PMCP_FAULT_SCOPE:-all}" = speedlimit ]; then
    # turnto needs rg in the set (rg writes TurnToInfo since v1.4); street (CurrentPositionInfo trial) does not
    CHAIN=("install map-clean" "rg-system-on" "java-on rg" "java-on sl" "speedlimit-mode turnto" "speedlimit-mode street" \
           "speedlimit-mode off" "java-off sl" "restore")
fi
# one action of the chain: kill it before its 1st, 2nd, ... mutating command and check each result
one_target() {
    t=$1; target=${CHAIN[$t]}
    # the tree before this action: its template from the single chain run (see below)
    rm -rf "$W/unit" "$W/tpl"; cp -Rp "$TPL/$t" "$W/unit"; cp -Rp "$TPL/$t" "$W/tpl"
    before_boot=$(cat "$W/tpl/mnt/app/carplaymaps/HMI_BOOT" 2>/dev/null)
    before_aa=$(cat "$W/tpl/mnt/app/carplaymaps/aa/AA_BOOT" 2>/dev/null)
    before_mode=$(mode_digest)
    case "$target" in
        "speedlimit-mode "*) after_mode=$(printf '%s\n' "${target#speedlimit-mode }" | shasum -a 256 | cut -d' ' -f1) ;;
        *) after_mode="$before_mode" ;;
    esac
    n=1
    while :; do
        rm -rf "$W/unit"; cp -Rp "$W/tpl" "$W/unit"
        runfi $n $target
        if ! grep -q "FI_KILLED" "$W/outfi" && grep -q "_OK" "$W/outfi" && ! grep -q "PMCP_FAIL" "$W/outfi"; then
            echo "[$target] completes after $((n-1)) mutating commands"; break
        fi
        CASES=$((CASES+1))
        killed=$(tail -1 "$W/filog" 2>/dev/null | sed "s#$W##g")
        case "$target" in
            "speedlimit-mode "*)
                now_mode=$(mode_digest)
                [ "$now_mode" = "$before_mode" ] || [ "$now_mode" = "$after_mode" ] \
                    || bad "[$target] kill@$n ($killed): partially published mode file"
                ;;
        esac
        bs=$(bootsim)
        now_boot=$(cat "$U/carplaymaps/HMI_BOOT" 2>/dev/null)
        # use=yes is fine for the set from before the action, or for a set the user had confirmed before (its own ok
        # marker existed before the action, e.g. java-off back to an earlier set); anything else loads untested
        now_id=${now_boot%% *}
        if [ "$bs" = "boot=yes" ] && [ "$now_boot" != "$before_boot" ] && [ ! -e "$W/tpl/mnt/persist/pmcp/ok.$now_id" ]; then
            if [ "$NO_TRIAL" = 1 ] && [ -e "$W/unit/mnt/persist/pmcp/ok.$now_id" ]; then
                # release card (no trial, user 2026-12-11): the installer marks a set only after the change is complete,
                # so a set it marked must be whole: every JAR it names is this card's file with this card's hash
                for _j in ${now_boot#* }; do
                    _want=$(awk -v f="jars/$_j" '$1 ~ /^JAR_/ && $4 == f {print $2}' "$W/sd/pmcp.sh")
                    if [ -n "$_want" ]; then
                        [ "$(shasum -a 256 "$U/eso/hmi/lsd/jars/$_j" 2>/dev/null | cut -d' ' -f1)" = "$_want" ] \
                            || bad "[$target] kill@$n ($killed): marked set '$now_id' loads a JAR that is not this card's: $_j"
                    else
                        bad "[$target] kill@$n ($killed): marked set '$now_id' names a JAR this card does not have: $_j"
                    fi
                done
            else
                bad "[$target] kill@$n ($killed): untested set loads without a trial: '$now_boot' (was '$before_boot')"
            fi
        fi
        # the gal wrapper may run the hook without a trial only for a set confirmed before the action
        gs=$(galsim)
        now_aa=$(cat "$U/carplaymaps/aa/AA_BOOT" 2>/dev/null)
        if [ "$gs" = "gal=use=yes" ] && [ "$now_aa" != "$before_aa" ] && [ ! -e "$W/tpl/mnt/persist/pmcp/aa-ok.$now_aa" ]; then
            bad "[$target] kill@$n ($killed): untested AA set runs the hook without a trial: '$now_aa' (was '$before_aa')"
        fi
        # use=yes after a change: the hook, feeder and hook settings are the ones the AA_BOOT id names
        # (id = mode-hook8-feeder8-conf8), and with the id unchanged feeder.conf is the one from before the action.
        # A state left exactly as it was before the action (fx:aa-unknown: its files under its own confirmed id) is not
        # this action's doing.
        _ad="$U/carplaymaps/aa"; _same=yes
        for _f in AA_BOOT libgal_hook.so aa-most-feeder gal-hook.conf feeder.conf; do
            cmp -s "$_ad/$_f" "$W/tpl/mnt/app/carplaymaps/aa/$_f" || _same=no
        done
        if [ "$gs" = "gal=use=yes" ] && [ $_same = no ]; then
            _want=$(echo "$now_aa" | cut -d- -f2-4)
            _have="$(shasum -a 256 "$_ad/libgal_hook.so" | cut -c1-8)-$(shasum -a 256 "$_ad/aa-most-feeder" | cut -c1-8)-$(shasum -a 256 "$_ad/gal-hook.conf" | cut -c1-8)"
            [ "$_want" = "$_have" ] || bad "[$target] kill@$n ($killed): hook runs with files of another set: AA_BOOT '$now_aa', files $_have"
            if [ "$now_aa" = "$before_aa" ] && ! cmp -s "$_ad/feeder.conf" "$W/tpl/mnt/app/carplaymaps/aa/feeder.conf"; then
                bad "[$target] kill@$n ($killed): confirmed set '$now_aa' runs with another feeder.conf"
            fi
        fi
        case "$gs" in "gal=pmcp-aa: "*) bad "[$target] kill@$n ($killed): gal wrapper without the factory gal copy (AA dead)" ;; esac
        if [ "$target" = rg-update ]; then
            # an interrupted update is finished by running it again
            run rg-update; grep -q "PMCP_RG_UPDATE_OK\|RG_UPDATE_ALREADY_CURRENT" "$W/out" && run status-details && grep -q "Route guidance system: on" "$W/out" \
                || bad "[$target] kill@$n ($killed): rg-update again did not finish: $(grep PMCP_FAIL "$W/out")"
        fi
        if [ "$target" = java-update ]; then
            # an earlier card's JAR left behind, no longer listed by HMI_BOOT: status names it as unused
            _stray=""
            for _j in "$U"/eso/hmi/lsd/jars/pmcp-*.jar; do
                [ -e "$_j" ] && ! grep -q " ${_j##*/}" "$U/carplaymaps/HMI_BOOT" 2>/dev/null && _stray="$_stray ${_j##*/}"
            done
            if [ -n "$_stray" ]; then
                run status-details
                for _j in $_stray; do
                    sed -n '/^Unused JAR files (not loaded):$/,/^  (/p' "$W/out" | grep -qxF "  $_j" \
                        || bad "[$target] kill@$n ($killed): status does not name the unused JAR $_j"
                done
            fi
            # an interrupted Java update is finished by running it again
            run java-update; grep -q "PMCP_JAVA_UPDATE_OK\|JAVA_UPDATE_ALREADY_CURRENT" "$W/out" && run status-details && grep -q "Unit state: JAVA" "$W/out" \
                && ! grep -qi "earlier card\|unused JAR" "$W/out" \
                || bad "[$target] kill@$n ($killed): java-update again did not finish: $(grep PMCP_FAIL "$W/out")"
        fi
        case "$target" in
            "map-install "*|aa-install|aa-on-exp|features-reset)
                # the main menu's own repair: the same button pressed again finishes the interrupted run
                rm -rf "$W/rerun"; cp -Rp "$W/unit" "$W/rerun"; mv "$W/unit" "$W/unit.k"; mv "$W/rerun" "$W/unit"
                run $target
                if grep -q "PMCP_FAIL" "$W/out" && ! grep -q "PMCP_FAIL=.*_ALREADY_" "$W/out"; then
                    bad "[$target] kill@$n ($killed): pressing it again did not finish: $(grep PMCP_FAIL "$W/out")"
                fi
                rm -rf "$W/unit"; mv "$W/unit.k" "$W/unit" ;;
        esac
        case "$target" in
            "map-install "*)
                # over an earlier card's mathsls bridge: the supervisor's path holds a complete verified bridge and
                # dio_manager a verified executable wrapper, whatever the moment of the power loss; pressing 2 again
                # brings the pmcp-most set
                if [ -n "$BR_M" ] && [ "$(h256 "$W/tpl/mnt/app/carplaymaps/altscreen-most-bridge")" = "$BR_M" ]; then
                _ab=$(h256 "$U/carplaymaps/altscreen-most-bridge")
                { [ "$_ab" = "$BR_M" ] || [ "$_ab" = "$BR_P" ]; } && [ -x "$U/carplaymaps/altscreen-most-bridge" ] \
                    || bad "[$target] kill@$n ($killed): bridge at the supervisor's path missing or of another hash (${_ab:-none})"
                _dw=$(h256 "$U/eso/bin/apps/dio_manager")
                { [ "$_dw" = "$WR_M" ] || [ "$_dw" = "$WR_P" ]; } && [ -x "$U/eso/bin/apps/dio_manager" ] \
                    || bad "[$target] kill@$n ($killed): dio_manager is not one of the two wrappers ($_dw)"
                _sw=$(h256 "$U/carplaymaps/carplay-cluster-supervisor")
                { [ "$_sw" = "$SU_M" ] || [ "$_sw" = "$SU_P" ]; } && [ -x "$U/carplaymaps/carplay-cluster-supervisor" ] \
                    || bad "[$target] kill@$n ($killed): supervisor missing or of another hash (${_sw:-none})"
                rm -rf "$W/rerun"; cp -Rp "$W/unit" "$W/rerun"; mv "$W/unit" "$W/unit.k"; mv "$W/rerun" "$W/unit"
                run $target; _again=$(grep "PMCP_MAP_INSTALL_OK\|PMCP_FAIL" "$W/out")
                _ab=$(h256 "$U/carplaymaps/altscreen-most-bridge"); _dw=$(h256 "$U/eso/bin/apps/dio_manager")
                _sw=$(h256 "$U/carplaymaps/carplay-cluster-supervisor")
                run status-details
                case "$_again" in PMCP_MAP_INSTALL_OK*) ;; *) _ab="not finished: $_again" ;; esac
                [ "$_ab" = "$BR_P" ] && [ "$_dw" = "$WR_P" ] && [ "$_sw" = "$SU_P" ] && ! grep -q "mathsls\|not this card's MOST bridge set" "$W/out" \
                    && [ ! -e "$U/carplaymaps/bridge/mathsls" ] && [ ! -e "$W/unit/mnt/persist/pmcp/most-bridge" ] \
                    || bad "[$target] kill@$n ($killed): pressing 2 again did not bring the pmcp-most set ($_ab)"
                rm -rf "$W/unit"; mv "$W/unit.k" "$W/unit"
                fi ;;
        esac
        # Android Auto must never be left dead: gal is the factory file, or a wrapper with a verified factory copy
        GALH=$(shasum -a 256 < "$U/eso/bin/apps/gal" | cut -d' ' -f1)
        if [ "$GALH" != 3b422d47a16dd473dc426aa3a88348bfee0da0e7585993a3566df242339346f9 ] \
            && [ "$(shasum -a 256 < "$U/carplaymaps/aa/gal.real" 2>/dev/null | cut -d' ' -f1)" != 3b422d47a16dd473dc426aa3a88348bfee0da0e7585993a3566df242339346f9 ]; then
            bad "[$target] kill@$n ($killed): gal is not factory and no verified factory copy (Android Auto dead)"
        fi
        # AA left half done (killed aa-on / aa-remove, or restore before its AA step finished): aa-remove finishes it
        if run status-details && grep -q "Android Auto: unknown" "$W/out"; then
            run aa-remove; grep -q PMCP_AA_REMOVE_OK "$W/out" || bad "[$target] kill@$n ($killed): aa-remove again did not finish: $(grep PMCP_FAIL "$W/out")"
        fi
        st=$(state)
        case "$st" in
            PARTIAL|VIDEO|JAVA)
                run restore
                if ! grep -q PMCP_RESTORE_OK "$W/out"; then bad "[$target] kill@$n ($killed): restore failed: $(grep PMCP_FAIL "$W/out")"
                elif [ "$(snapshot)" != "$FACTORY" ]; then bad "[$target] kill@$n ($killed): restore left a non-factory tree"
                else res="restore->factory"; fi ;;
            STOCK)
                run install map-clean && run restore
                [ "$(snapshot)" = "$FACTORY" ] && res="STOCK (install+restore ok)" || bad "[$target] kill@$n ($killed): STOCK, tree differs after install+restore" ;;
            *) bad "[$target] kill@$n ($killed): state '$st' (tool locked out)"; res="" ;;
        esac
        echo "[$target] kill@$n ($killed) [$bs $gs] state=$st ${res:-}"
        res=""
        n=$((n+1))
        [ $n -gt 80 ] && { bad "[$target] more than 80 mutating commands"; break; }
    done
}

# targets of this run (the earlier cards' actions and fx: only prepare units)
is_target() {
    case "${CHAIN[$1]}" in fx:*) return 1 ;; esac
    if [ "${PMCP_FAULT_SCOPE:-all}" = speedlimit ]; then
        case "${CHAIN[$1]}" in "java-on sl"|"java-off sl"|"speedlimit-mode "*) ;; *) return 1 ;; esac
    fi
    return 0
}
TARGETS=()
for ((t=0; t<${#CHAIN[@]}; t++)); do is_target $t && TARGETS+=($t); done
LAST=${TARGETS[${#TARGETS[@]}-1]}

# The chain runs once. The tree before each target action is kept as that action's template (cp -Rp: modes, links,
# empty dirs and /ramdisk included); a kill case starts from it instead of replaying the chain from a factory unit.
prep() { run ${CHAIN[$1]}; grep -q "_OK" "$W/out" && ! grep -q "PMCP_FAIL" "$W/out" || { echo "prep ${CHAIN[$1]} failed"; cat "$W/out"; exit 99; }; confirm_set; }
TPL="$W/templates"; mkdir -p "$TPL"
fresh_unit; FACTORY=$(snapshot)
for ((p=0; p<=LAST; p++)); do
    is_target $p && cp -Rp "$W/unit" "$TPL/$p"
    [ $p -lt $LAST ] && prep $p
done
# full mode: a few templates against a replay from a factory unit (first, middle, last target, first after an fx)
if [ "${PMCP_FAULT_QUICK:-0}" != 1 ]; then
    _fx=""; for ((p=0; p<=LAST; p++)); do
        case "${CHAIN[$p]}" in fx:*) _seen=1 ;; *) [ -n "${_seen:-}" ] && is_target $p && { _fx=$p; break; } ;; esac
    done
    for t in ${TARGETS[0]} ${TARGETS[${#TARGETS[@]}/2]} $LAST $_fx; do
        fresh_unit
        for ((p=0; p<t; p++)); do prep $p; done
        [ "$(snapshot)" = "$(snapshot "$TPL/$t")" ] && echo "template $t (${CHAIN[$t]}) = replay" \
            || bad "template $t (${CHAIN[$t]}) differs from a replay of the chain"
    done
fi

# kill cases in parallel: each worker has its own work dir and card copy; output is printed in chain order
JOBS=${PMCP_FAULT_JOBS:-6}
MAINW=$W
for ((k=0; k<JOBS; k++)); do
    (
        W="$MAINW/w$k"; U="$W/unit/mnt/app"; mkdir -p "$W"; cp -Rp "$MAINW/sd" "$W/sd"
        FAILS=0; CASES=0; i=0
        for t in "${TARGETS[@]}"; do
            [ $((i % JOBS)) = $k ] && one_target $t > "$MAINW/log.$t" 2>&1
            i=$((i+1))
        done
        echo "$CASES $FAILS" > "$W/result"
    ) &
done
wait
W=$MAINW
for t in "${TARGETS[@]}"; do cat "$W/log.$t" 2>/dev/null || bad "[${CHAIN[$t]}] no result (worker died)"; done
for ((k=0; k<JOBS; k++)); do
    if read _c _f < "$W/w$k/result" 2>/dev/null; then CASES=$((CASES+_c)); FAILS=$((FAILS+_f)); else bad "worker $k gave no result"; fi
done
rm -rf "$W"
echo "FAULT CASES: $CASES, FAILED: $FAILS"
[ $FAILS -gt 255 ] && exit 255   # an exit status wraps at 256
exit $FAILS
