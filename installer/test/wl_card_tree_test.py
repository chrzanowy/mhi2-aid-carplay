# SPDX-License-Identifier: GPL-3.0-or-later
"""Host test of installer/wl_card_tree.py (the joint experimental card's WL tree checks): a valid fake tree loads and
renders, and each broken variant is refused (fail-closed). Usage: python3 -I installer/test/wl_card_tree_test.py"""
import hashlib
import importlib.util
import json
import pathlib
import shutil
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("wl_card_tree", HERE.parent / "wl_card_tree.py")
M = importlib.util.module_from_spec(spec)
spec.loader.exec_module(M)
MEDIA = "/net/mmx/fs/sda0"
VER = "202612091200"
BUNDLE = {"version": VER, "files": {"wlcp/wlcp.sh": b"#!/bin/ksh\necho WL_INSTALL_OK x\n", "wlcp/payload/bt/wlcpd": b"d\n",
                                    "jar/pmcp-wl.jar": b"PK", "NOTICE/LICENSE": b"GPL\n"}}
PKG = {"v": 1, "id": "wl", "provider": "WL", "version": "wlcp-" + VER, "build": "test0000", "kind": "delegated",
       "label": "Wireless CarPlay (test)", "shell": "/bin/ksh", "command": "wlcp/wlcp.sh wl-install",
       "result_ok_prefix": "WL_INSTALL_OK ", "result_fail_prefix": "WLCP_FAIL=", "uninstall_command": "wlcp/wlcp.sh wl-uninstall",
       "uninstall_ok_prefix": "WLCP_UNINSTALL_OK", "manifest": "WLCP_CARD_MANIFEST.txt", "restart": "unit",
       "exit_status_authoritative": True, "pairs_with": {"id": "wl-jar", "note": "t"}}


def screen(**over):
    s = {"v": 1, "screen": "WL", "version": "wlcp-" + VER, "notes": ["Note."],
         "buttons": [{"id": "wl-install", "script": MEDIA + "/wlcp/menu/wl-install.sh", "rel": "wlcp/menu/wl-install.sh",
                      "label": "WL install"}]}
    s.update(over)
    return s


def tree(d, pkg=None, scr=None, ver=None, raw_scr=None, extra=None, drop_manifest_line=None, wlcp_sh=None):
    f = {p: b for p, b in BUNDLE["files"].items() if p.startswith("wlcp/")}
    if wlcp_sh is not None:
        f["wlcp/wlcp.sh"] = wlcp_sh
    f["wlcp/menu/wl-install.sh"] = b"#!/bin/ksh\n"
    f["wlcp/package.json"] = (json.dumps(pkg or PKG, separators=(",", ":")) + "\n").encode()
    f["wlcp/menu/wl-screen.json"] = raw_scr if raw_scr is not None else (json.dumps(scr or screen(), separators=(",", ":")) + "\n").encode()
    f["WLCP_README.txt"] = b"r\n"
    f["esd/Launcher-sda0.esd"] = b"# wl\r\n"
    f.update(extra or {})
    for p, b in f.items():
        (d / p).parent.mkdir(parents=True, exist_ok=True)
        (d / p).write_bytes(b)
    lines = ["%s  %d  %s" % (hashlib.sha256(b).hexdigest(), len(b), p) for p, b in sorted(f.items()) if p != drop_manifest_line]
    (d / "WLCP_CARD_MANIFEST.txt").write_text((ver or "wlcp-" + VER) + "\n" + "\n".join(lines) + "\n")
    return d


fails = 0


def case(name, refused, **kw):
    global fails
    d = pathlib.Path(tempfile.mkdtemp(prefix="wltree-"))
    try:
        tree(d / "t", **kw)
        try:
            r = M.load(d / "t", BUNDLE, MEDIA)
            got = False
        except M.TreeError as e:
            r, got = str(e), True
        if got == refused:
            print("  ok   %s%s" % (name, (": " + r) if got else ""))
        else:
            fails += 1
            print("  FAIL %s (%s)" % (name, r if got else "loaded"))
        return r
    finally:
        shutil.rmtree(d)


print("[wl-card-tree] joint card: WL tree checks (fail-closed)")
r = case("valid tree loads", False)
if isinstance(r, dict):
    lines = M.render_screen(r["screen"], "screen WL =>M.I.B.<=")
    want = ['screen WL =>M.I.B.<=', '', 'keyValue', '    value   String sys 0x00000000 0', '    label   "wlcp-%s"' % VER,
            '    poll    0', '', 'keyValue', '    value   String sys 0x00000000 0', '    label   "Note."', '    poll    0', '',
            'script', '    value   sys 1 0x0100 "%s/wlcp/menu/wl-install.sh"' % MEDIA, '    label   "WL install"', '']
    if lines == want and "esd/Launcher-sda0.esd" not in r["files"] and "WLCP_CARD_MANIFEST.txt" in r["files"]:
        print("  ok   render = WL's esd_file() body; WL's esd not copied, its manifest is")
    else:
        fails += 1
        print("  FAIL render %r" % lines)
case("tree version is not the pinned bundle's", True, ver="wlcp-202612091201")
case("package.json version differs", True, pkg=dict(PKG, version="wlcp-202612091201"))
case("package.json unknown contract (command)", True, pkg=dict(PKG, command="wlcp/wlcp.sh install"))
case("package.json not authoritative exit status", True, pkg=dict(PKG, exit_status_authoritative=False))
case("package.json extra key", True, pkg=dict(PKG, env={"X": "1"}))
case("package.json not JSON", True, extra={"wlcp/package.json": b"{v:1\n"})
case("wl-screen.json two lines", True, raw_scr=b'{"v":1}\n{}\n')
case("wl-screen.json CRLF", True, raw_scr=(json.dumps(screen(), separators=(",", ":")) + "\r\n").encode())
case("wl-screen.json v2", True, scr=screen(v=2))
case("wl-screen.json other version", True, scr=screen(version="wlcp-202612091201"))
case("button script outside the card", True, scr=screen(buttons=[{"id": "wl-install", "script": "/tmp/x.sh",
                                                                    "rel": "wlcp/menu/wl-install.sh", "label": "x"}]))
case("button rel not listed", True, scr=screen(buttons=[{"id": "zz", "script": MEDIA + "/wlcp/menu/zz.sh",
                                                           "rel": "wlcp/menu/zz.sh", "label": "x"}]))
case("button label with a quote", True, scr=screen(buttons=[{"id": "wl-install", "script": MEDIA + "/wlcp/menu/wl-install.sh",
                                                               "rel": "wlcp/menu/wl-install.sh", "label": 'a"b'}]))
case("unlisted file in the tree", True, drop_manifest_line="WLCP_README.txt")
case("wlcp.sh not the bundle's", True, wlcp_sh=b"#!/bin/ksh\necho changed\n")
case("wlcp/ file not in the bundle", True, extra={"wlcp/payload/bt/extra": b"x"})
case("file outside wlcp/", True, extra={"pmcp/pmcp.sh": b"x"})
print("FAILED CHECKS: %d" % fails)
sys.exit(1 if fails else 0)
