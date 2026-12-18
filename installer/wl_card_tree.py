# SPDX-License-Identifier: GPL-3.0-or-later
"""The WL card tree on the joint experimental card (user 2026-12-18): the WL project's own card tree (its build_card.py
output: wlcp/, WLCP_CARD_MANIFEST.txt, WLCP_README.txt, esd/Launcher-sda0.esd) goes onto this project's experimental
card byte for byte, except WL's esd file: the card has one GEM menu file, built here, with WL's screen rendered from
wlcp/menu/wl-screen.json (format v1, below) exactly as WL's own esd_file() renders it. The screen header and its place
are this project's.

Checks (any failure stops the build, nothing is written):
  - WLCP_CARD_MANIFEST.txt: first line the version, then "SHA256 SIZE PATH" per file; every listed file matches and the
    tree has no other file;
  - the version is "wlcp-" + the pinned WL bundle's version, and every wlcp/ file of the bundle is in the tree with the
    same bytes (the tree adds only wlcp/menu/ and wlcp/package.json);
  - wlcp/package.json (provider descriptor, v1): the delegated package "wl" whose contract pmcp.sh implements (wl_run);
  - wlcp/menu/wl-screen.json (v1): one ASCII line, LF; keys v, screen "WL", version, notes, buttons; each button
    {id, script, rel, label}: rel = wlcp/menu/<id>.sh (a listed file), script = MEDIA_ROOT + "/" + rel.
"""
import hashlib
import json
import pathlib
import re


class TreeError(Exception):
    pass


ROOT_FILES = ("WLCP_CARD_MANIFEST.txt", "WLCP_README.txt")
WL_ESD = "esd/Launcher-sda0.esd"     # WL's own menu file: replaced by the joint menu on the joint card
# the delegated package's contract as pmcp.sh's wl_run implements it; any other value = a contract this card does not know
WL_PACKAGE_FIXED = {
    "v": 1, "id": "wl", "provider": "WL", "kind": "delegated", "shell": "/bin/ksh",
    "command": "wlcp/wlcp.sh wl-install", "result_ok_prefix": "WL_INSTALL_OK ", "result_fail_prefix": "WLCP_FAIL=",
    "uninstall_command": "wlcp/wlcp.sh wl-uninstall", "uninstall_ok_prefix": "WLCP_UNINSTALL_OK",
    "manifest": "WLCP_CARD_MANIFEST.txt", "restart": "unit", "exit_status_authoritative": True,
}
WL_PACKAGE_KEYS = set(WL_PACKAGE_FIXED) | {"version", "build", "label", "pairs_with"}
SAFE_TEXT = re.compile(r'^[ -!#-~]*$')   # printable ASCII without '"' (GEM label and esd quoting)


def _sha(b):
    return hashlib.sha256(b).hexdigest()


def _ascii_line(raw, what):
    try:
        text = raw.decode("ascii")
    except UnicodeDecodeError:
        raise TreeError("%s: not ASCII" % what)
    if not text.endswith("\n") or "\n" in text[:-1] or "\r" in text:
        raise TreeError("%s: must be one line ending in LF" % what)
    try:
        return json.loads(text)
    except ValueError as e:
        raise TreeError("%s: not JSON (%s)" % (what, e))


def check_package(pkg, version):
    if not isinstance(pkg, dict) or set(pkg) != WL_PACKAGE_KEYS:
        raise TreeError("wlcp/package.json: keys %r" % sorted(pkg) if isinstance(pkg, dict) else "wlcp/package.json: not an object")
    for k, v in WL_PACKAGE_FIXED.items():
        if pkg[k] != v or type(pkg[k]) is not type(v):
            raise TreeError("wlcp/package.json: %s is %r, this card implements %r" % (k, pkg[k], v))
    if pkg["version"] != version:
        raise TreeError("wlcp/package.json: version %r, the tree is %r" % (pkg["version"], version))
    for k in ("build", "label"):
        if not isinstance(pkg[k], str) or not pkg[k] or not SAFE_TEXT.match(pkg[k]):
            raise TreeError("wlcp/package.json: %s must be printable ASCII" % k)
    pw = pkg["pairs_with"]
    if not isinstance(pw, dict) or pw.get("id") != "wl-jar" or set(pw) != {"id", "note"}:
        raise TreeError("wlcp/package.json: pairs_with must be the wl JAR (wl-jar)")


def check_screen(scr, version, listed, media_root):
    if not isinstance(scr, dict) or set(scr) != {"v", "screen", "version", "notes", "buttons"}:
        raise TreeError("wl-screen.json: keys must be v, screen, version, notes, buttons")
    if scr["v"] != 1 or scr["screen"] != "WL" or scr["version"] != version:
        raise TreeError("wl-screen.json: v/screen/version %r %r %r" % (scr["v"], scr["screen"], scr["version"]))
    if not isinstance(scr["notes"], list) or not all(isinstance(n, str) and n and SAFE_TEXT.match(n) for n in scr["notes"]):
        raise TreeError("wl-screen.json: notes must be printable ASCII strings")
    bs = scr["buttons"]
    if not isinstance(bs, list) or not bs:
        raise TreeError("wl-screen.json: no buttons")
    seen = set()
    for b in bs:
        if not isinstance(b, dict) or set(b) != {"id", "script", "rel", "label"}:
            raise TreeError("wl-screen.json: a button must have exactly id, script, rel, label")
        i = b["id"]
        if not isinstance(i, str) or not re.match(r"^[a-z0-9][a-z0-9-]*$", i) or i in seen:
            raise TreeError("wl-screen.json: bad or repeated button id %r" % (i,))
        seen.add(i)
        if b["rel"] != "wlcp/menu/%s.sh" % i or b["rel"] not in listed:
            raise TreeError("wl-screen.json: button %s: rel %r is not its listed menu script" % (i, b["rel"]))
        if b["script"] != media_root + "/" + b["rel"]:
            raise TreeError("wl-screen.json: button %s: script %r is not %s/%s" % (i, b["script"], media_root, b["rel"]))
        if not isinstance(b["label"], str) or not b["label"] or not SAFE_TEXT.match(b["label"]):
            raise TreeError("wl-screen.json: button %s: label must be printable ASCII without quotes" % i)


def load(tree, bundle, media_root):
    """TREE (path), BUNDLE (wl_bundle.load result) -> {"version", "build", "package", "screen", "files": {rel: bytes}}.
    FILES = what goes onto the card (everything listed except WL's esd file, plus the manifest itself)."""
    tree = pathlib.Path(tree)
    try:
        man_raw = (tree / "WLCP_CARD_MANIFEST.txt").read_bytes()
    except OSError as e:
        raise TreeError("no WLCP_CARD_MANIFEST.txt: %s" % e)
    lines = man_raw.decode("ascii", "replace").splitlines()
    if not lines or not re.match(r"^wlcp-\d{12}$", lines[0]):
        raise TreeError("WLCP_CARD_MANIFEST.txt: first line must be wlcp-YYYYMMDDHHMM")
    version = lines[0]
    listed = {}
    for l in lines[1:]:
        p = l.split()
        if len(p) != 3 or not re.match(r"^[0-9a-f]{64}$", p[0]) or not p[1].isdigit():
            raise TreeError("WLCP_CARD_MANIFEST.txt: bad line %r" % l)
        if p[2] in listed or p[2].startswith("/") or ".." in p[2].split("/"):
            raise TreeError("WLCP_CARD_MANIFEST.txt: bad path %r" % p[2])
        listed[p[2]] = (p[0], int(p[1]))
    present = {str(f.relative_to(tree)) for f in tree.rglob("*") if f.is_file() or f.is_symlink()}
    if present != set(listed) | {"WLCP_CARD_MANIFEST.txt"}:
        raise TreeError("WL tree: unlisted/missing files %r" % sorted(present ^ (set(listed) | {"WLCP_CARD_MANIFEST.txt"})))
    files = {}
    for rel, (h, size) in sorted(listed.items()):
        f = tree / rel
        if f.is_symlink():
            raise TreeError("WL tree: symlink %s" % rel)
        if not (rel.startswith("wlcp/") or rel in ROOT_FILES or rel == WL_ESD):
            raise TreeError("WL tree: file outside wlcp/ and its root files: %s" % rel)
        data = f.read_bytes()
        if _sha(data) != h or len(data) != size:
            raise TreeError("WL tree: %s differs from WLCP_CARD_MANIFEST.txt" % rel)
        if rel != WL_ESD:
            files[rel] = data
    for need in ("wlcp/wlcp.sh", "wlcp/package.json", "wlcp/menu/wl-screen.json", "WLCP_README.txt"):
        if need not in files:
            raise TreeError("WL tree: %s missing" % need)
    if version != "wlcp-" + bundle["version"]:
        raise TreeError("WL tree %s is not the pinned WL bundle's version (wlcp-%s)" % (version, bundle["version"]))
    for rel, data in bundle["files"].items():
        if rel.startswith("wlcp/") and files.get(rel) != data:
            raise TreeError("WL tree: %s is not the pinned WL bundle's file" % rel)
    extra = sorted(r for r in files if r.startswith("wlcp/") and r not in bundle["files"]
                   and not r.startswith("wlcp/menu/") and r != "wlcp/package.json")
    if extra:
        raise TreeError("WL tree: wlcp/ files not in the pinned bundle: %r" % extra)
    pkg = _ascii_line(files["wlcp/package.json"], "wlcp/package.json")
    check_package(pkg, version)
    scr = _ascii_line(files["wlcp/menu/wl-screen.json"], "wlcp/menu/wl-screen.json")
    check_screen(scr, version, set(files), media_root)
    files["WLCP_CARD_MANIFEST.txt"] = man_raw
    return {"version": version, "build": pkg["build"], "package": pkg, "screen": scr, "files": files}


def render_screen(scr, header):
    """esd lines of the WL screen: HEADER (this project's 'screen NAME PARENT' line), then exactly WL's esd_file() body:
    the version and the notes as keyValue lines, each button as a script entry, in list order (CRLF joined by the caller)."""
    def kv(text):
        return ['keyValue', '    value   String sys 0x00000000 0', '    label   "%s"' % text, '    poll    0', '']
    out = [header, '']
    for t in [scr["version"]] + scr["notes"]:
        out += kv(t)
    for b in scr["buttons"]:
        out += ['script', '    value   sys 1 0x0100 "%s"' % b["script"], '    label   "%s"' % b["label"], '']
    return out
