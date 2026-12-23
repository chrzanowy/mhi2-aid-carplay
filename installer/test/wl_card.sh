#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Test card for the joint installer (docs 33, run_tests.sh [70]): a fake WL bundle (installer/wl_bundle.py format) whose
# wlcp.sh only records its calls, then this project's card built with it (PMCP_WL_BUNDLE_PIN). Host test tree only, never
# for a car. The bundle's JAR is the pinned WL JAR of build_sd.py (WL_JAR_PIN), so the Java checks see a real wl package.
# Usage: installer/test/wl_card.sh OUT_DIR   (OUT_DIR must not exist; other env as for build_sd.py)
#        PMCP_WL_TEST_JOINT=1 (with PMCP_BUILD_EXPERIMENTAL=1): also a fake WL card tree (OUT_DIR/wl-tree, WL's
#        build_card.py layout with wl-screen.json and package.json) and the joint experimental card built with it
#        then: PMCP_TEST_SCOPE=wl installer/test/run_tests.sh OUT_DIR/card ksh mksh
set -eu
T=$(cd "$(dirname "$0")" && pwd); PROJ=$(cd "$T/../.." && pwd)
OUT=${1:?out dir}; [ ! -e "$OUT" ] || { echo "exists: $OUT"; exit 2; }
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
JAR="$PROJ/$(sed -n 's/^WL_JAR_PIN = ("\([^"]*\)".*/\1/p' "$PROJ/installer/build_sd.py")"
[ -f "$JAR" ] || { echo "no WL JAR at $JAR"; exit 2; }
python3 -I - "$T/../wl_bundle.py" "$JAR" "$OUT/wl-bundle-test.tar" "${PMCP_WL_TEST_JOINT:+$OUT/wl-tree}" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("wl_bundle", sys.argv[1])
W = importlib.util.module_from_spec(spec)
spec.loader.exec_module(W)
sh = b'''#!/bin/ksh
# fake wlcp.sh (installer/test/wl_card.sh): records the call, fails the action named in WL_FAKE_FAIL
R="${WLCP_TEST_ROOT:?test only}"
mkdir -p "$R/ramdisk"; echo "$*" >> "$R/ramdisk/wl-calls.log"
# the state of the installer's two files at the time of the call: "ACTION SECOND-SCREEN-SUM SWITCH-PATH"
P="$R/mnt/persist/wlcp"
echo "$1 `cksum < "$P/second-screen.conf" 2>/dev/null` `cat "$P/ext-disabled.path" 2>/dev/null`" >> "$R/ramdisk/wl-files.log"
if [ "${WL_FAKE_FAIL:-}" = "$1" ]; then echo "WLCP_FAIL=FAKE_$1"; exit 1; fi
case "$1" in
    wl-install) mkdir -p "$R/mnt/app/wlcp/bt" "$R/mnt/persist/wlcp"; echo fake > "$R/mnt/app/wlcp/bt/wlcpd"
                echo "version wlcp-202612091200" > "$R/mnt/app/wlcp/bt/INSTALLED"; echo "WL_INSTALL_OK version=test" ;;
    wl-uninstall) rm -f "$R/mnt/app/wlcp/bt/wlcpd" "$R/mnt/app/wlcp/bt/INSTALLED"; echo "WLCP_UNINSTALL_OK (fake)" ;;
    wl-status) echo "WL: on"; echo "  a WL status line much longer than the forty-eight characters GEM shows on one line"; echo "WLCP_STATUS_OK" ;;
    logs-clear) echo "WLCP_LOGS_CLEAR_OK" ;;
    wl-logs-save|telnet-wifi-on|telnet-wifi-off) echo "WLCP_DIAG_OK $1" ;;
    switch) case "$3" in on) echo "RESULT=SWITCH_${2}_ON (fake)" ;; off) echo "RESULT=SWITCH_${2}_OFF (fake)" ;; *) echo "RESULT=SWITCH_${2}_TOGGLED (fake)" ;; esac ;;
    *) echo "WLCP_FAIL=UNKNOWN_ACTION_$1"; exit 1 ;;
esac
exit 0
'''
import json
# WL's package descriptor (wlcp/package.json, v1): pmcp checks it against the contract it implements
pkg = (json.dumps({"v": 1, "id": "wl", "provider": "WL", "version": "wlcp-202612091200", "build": "test0000", "kind": "delegated",
    "label": "Wireless CarPlay (test)", "shell": "/bin/ksh", "command": "wlcp/wlcp.sh wl-install", "result_ok_prefix": "WL_INSTALL_OK ",
    "result_fail_prefix": "WLCP_FAIL=", "uninstall_command": "wlcp/wlcp.sh wl-uninstall", "uninstall_ok_prefix": "WLCP_UNINSTALL_OK",
    "manifest": "WLCP_CARD_MANIFEST.txt", "restart": "unit", "exit_status_authoritative": True,
    "pairs_with": {"id": "wl-jar", "note": "test"}}, separators=(",", ":")) + "\n").encode()
files = {"wlcp/wlcp.sh": sh, "wlcp/package.json": pkg, "wlcp/payload/bt/wlcpd": b"fake daemon\n", "wlcp/bin/selftest.bin": bytes(range(256)),
         "jar/pmcp-wl.jar": open(sys.argv[2], "rb").read(), "NOTICE/LICENSE": b"GPL-3.0 (test)\n"}
open(sys.argv[3], "wb").write(W.make("202612091200", "0" * 40, files))
if sys.argv[4]:
    # a fake WL card tree (WL's card/build_card.py layout): the bundle's wlcp/ files, menu scripts, wl-screen.json,
    # package.json, WLCP_README.txt, WL's own esd file and WLCP_CARD_MANIFEST.txt
    import hashlib, pathlib
    t = pathlib.Path(sys.argv[4]); ver = "wlcp-202612091200"
    tf = {p: d for p, d in files.items() if p.startswith("wlcp/")}
    btn = []
    for i, label in (("wl-install", "WL install"), ("wl-status", "WL status (read-only)"), ("sw-dnsmasq-auth", "WL dnsmasq authoritative: on/off")):
        rel = "wlcp/menu/%s.sh" % i
        tf[rel] = ("#!/bin/ksh\n/bin/ksh /net/mmx/fs/sda0/wlcp/wlcp.sh %s\n" % i).encode()
        btn.append({"id": i, "script": "/net/mmx/fs/sda0/" + rel, "rel": rel, "label": label})
    tf["wlcp/menu/wl-screen.json"] = (json.dumps({"v": 1, "screen": "WL", "version": ver, "notes": ["Test note one.", "Test note two."],
                                                  "buttons": btn}, separators=(",", ":")) + "\n").encode()
    tf["WLCP_README.txt"] = b"WL test card\n"
    tf["esd/Launcher-sda0.esd"] = b"# WL's own menu (test)\r\n"
    for p, d in tf.items():
        (t / p).parent.mkdir(parents=True, exist_ok=True); (t / p).write_bytes(d)
    (t / "WLCP_CARD_MANIFEST.txt").write_text(ver + "\n" + "".join("%s  %8d  %s\n" % (hashlib.sha256(d).hexdigest(), len(d), p) for p, d in sorted(tf.items())))
PY
B="$OUT/wl-bundle-test.tar"
env ${PMCP_WL_TEST_JOINT:+PMCP_WL_CARD_TREE=$OUT/wl-tree} PMCP_WL_BUNDLE_PIN="$B $(shasum -a 256 "$B" | cut -d' ' -f1) $(wc -c < "$B" | tr -d ' ')" \
    python3 -I "$PROJ/installer/build_sd.py" "$OUT/card" > "$OUT/build.log"
tail -1 "$OUT/build.log" > /dev/null
head -1 "$OUT/card/BUILD-MANIFEST.txt"
