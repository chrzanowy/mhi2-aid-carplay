#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Test card for the joint installer (docs 33, run_tests.sh [70]): a fake WL bundle (installer/wl_bundle.py format) whose
# wlcp.sh only records its calls, then this project's card built with it (PMCP_WL_BUNDLE_PIN). Host test tree only, never
# for a car. The bundle's JAR is the pinned WL JAR of build_sd.py (WL_JAR_PIN), so the Java checks see a real wl package.
# Usage: installer/test/wl_card.sh OUT_DIR   (OUT_DIR must not exist; other env as for build_sd.py)
#        then: PMCP_TEST_SCOPE=wl installer/test/run_tests.sh OUT_DIR/card ksh mksh
set -eu
T=$(cd "$(dirname "$0")" && pwd); PROJ=$(cd "$T/../.." && pwd)
OUT=${1:?out dir}; [ ! -e "$OUT" ] || { echo "exists: $OUT"; exit 2; }
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
JAR="$PROJ/$(sed -n 's/^WL_JAR_PIN = ("\([^"]*\)".*/\1/p' "$PROJ/installer/build_sd.py")"
[ -f "$JAR" ] || { echo "no WL JAR at $JAR"; exit 2; }
python3 -I - "$T/../wl_bundle.py" "$JAR" "$OUT/wl-bundle-test.tar" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("wl_bundle", sys.argv[1])
W = importlib.util.module_from_spec(spec)
spec.loader.exec_module(W)
sh = b'''#!/bin/ksh
# fake wlcp.sh (installer/test/wl_card.sh): records the call, fails the action named in WL_FAKE_FAIL
R="${WLCP_TEST_ROOT:?test only}"
mkdir -p "$R/ramdisk"; echo "$*" >> "$R/ramdisk/wl-calls.log"
if [ "${WL_FAKE_FAIL:-}" = "$1" ]; then echo "WLCP_FAIL=FAKE_$1"; exit 1; fi
case "$1" in
    wl-install) mkdir -p "$R/mnt/app/wlcp/bt" "$R/mnt/persist/wlcp"; echo fake > "$R/mnt/app/wlcp/bt/wlcpd"; echo "WL_INSTALL_OK version=test" ;;
    wl-uninstall) rm -f "$R/mnt/app/wlcp/bt/wlcpd"; echo "WLCP_UNINSTALL_OK (fake)" ;;
    wl-status) echo "WL: on"; echo "WLCP_STATUS_OK" ;;
    logs-clear) echo "WLCP_LOGS_CLEAR_OK" ;;
    wl-logs-save|telnet-wifi-on|telnet-wifi-off) echo "WLCP_DIAG_OK $1" ;;
    switch) case "$3" in on) echo "RESULT=SWITCH_${2}_ON (fake)" ;; off) echo "RESULT=SWITCH_${2}_OFF (fake)" ;; *) echo "RESULT=SWITCH_${2}_TOGGLED (fake)" ;; esac ;;
    *) echo "WLCP_FAIL=UNKNOWN_ACTION_$1"; exit 1 ;;
esac
exit 0
'''
files = {"wlcp/wlcp.sh": sh, "wlcp/payload/bt/wlcpd": b"fake daemon\n", "wlcp/bin/selftest.bin": bytes(range(256)),
         "jar/pmcp-wl.jar": open(sys.argv[2], "rb").read(), "NOTICE/LICENSE": b"GPL-3.0 (test)\n"}
open(sys.argv[3], "wb").write(W.make("202612091200", "0" * 40, files))
PY
B="$OUT/wl-bundle-test.tar"
PMCP_WL_BUNDLE_PIN="$B $(shasum -a 256 "$B" | cut -d' ' -f1) $(wc -c < "$B" | tr -d ' ')" \
    python3 -I "$PROJ/installer/build_sd.py" "$OUT/card" > "$OUT/build.log"
tail -1 "$OUT/build.log" > /dev/null
head -1 "$OUT/card/BUILD-MANIFEST.txt"
