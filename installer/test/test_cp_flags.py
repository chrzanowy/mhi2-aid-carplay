# SPDX-License-Identifier: GPL-3.0-or-later
"""Host drift tests of CarPlay's flag descriptor (installer/cp_flags.py) and the FLAGS 1 syntax of every descriptor the
experimental "Flags and settings (read-only)" reads (CP's, AA's aa/unit/FLAGS, the WL fixture).

  python3 -I installer/test/test_cp_flags.py [SD_BUILD_DIR...]

With build dirs (build_sd.py output): their payload/cp/FLAGS is checked too (manifest pin, syntax, the card's variants).
Prints "CP FLAGS TESTS: N ok, M failed"; exit status 1 on any failure."""
import hashlib
import importlib.util
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
PROJ = HERE.parent.parent
spec = importlib.util.spec_from_file_location("cp_flags", HERE.parent / "cp_flags.py")
F = importlib.util.module_from_spec(spec)
spec.loader.exec_module(F)

OK = BAD = 0


def ok(cond, what):
    global OK, BAD
    if cond:
        OK += 1
        print("ok     " + what)
    else:
        BAD += 1
        print("FAILED " + what)


PMCP = (PROJ / "installer/template/pmcp.sh.in").read_text()
UI = "\n".join(p.read_text() for p in sorted((PROJ / "ui/src").rglob("*.java")))
RESCUE = (PROJ / "installer/rescue/pmcp-rescue.sh").read_text()
WRAPPER = (PROJ / "installer/pmcp-most/dio_manager.wrapper.sh").read_text()
BUILD = (PROJ / "installer/build_sd.py").read_text()

# the reader's rules (pmcp.sh fl_path, fl_word, the conf key filter)
PATH_RE = re.compile(r"^/(mnt|ramdisk)/[A-Za-z0-9._/-]+\*?$")
WORD_RE = re.compile(r"^[A-Za-z0-9._,-]{1,40}$")
FIELDS = {"pkg": (2, 2), "feature": (1, 1), "flag": (5, 5), "known": (1, 1), "conf": (3, 3), "ext": (4, 4),
          "dir": (1, 1), "old": (2, 3), "probe": (3, 3)}


def syntax(name, data, strict=True, expect_bad=()):
    """FLAGS 1 syntax as the reader reads it. strict: no unknown records (a package's own list). expect_bad: the records
    the reader must skip (a fixture's)."""
    try:
        text = data.decode("ascii")
    except UnicodeDecodeError:
        ok(False, "%s: ASCII only" % name)
        return []
    ok(True, "%s: ASCII only" % name)
    ok("\r" not in text and text.endswith("\n"), "%s: LF lines, last line ended" % name)
    lines = text.split("\n")[:-1]
    ok(lines[:1] == ["FLAGS 1"], "%s: header FLAGS 1" % name)
    recs, bad = [], []
    for ln in lines[1:]:
        f = ln.split("|")
        t = f[0]
        if t not in FIELDS:
            if strict:
                bad.append(ln)
            continue
        lo, hi = FIELDS[t]
        if not lo <= len(f) - 1 <= hi:
            bad.append(ln)
            continue
        paths = {"flag": [2], "known": [1], "conf": [1], "ext": [2], "dir": [1], "old": [2]}.get(t, [])
        for i in paths:
            p = f[i]
            if not PATH_RE.match(p) or ".." in p or "//" in p or (p.endswith("*") and t != "known"):
                bad.append(ln)
        words = {"flag": [1, 4], "conf": [3], "ext": [1, 4], "old": [1], "probe": [1, 3], "feature": [1]}.get(t, [])
        for i in words:
            if not WORD_RE.match(f[i]):
                bad.append(ln)
        if t == "flag" and f[3] not in ("kill", "enable"):
            bad.append(ln)
        if t == "conf" and (not re.match(r"^[A-Za-z0-9_.-]+$", f[2]) or F.DENY.search(f[2])):
            bad.append(ln)
        if t == "ext" and (f[4] not in f[3].split()):
            bad.append(ln)
        recs.append(f)
    ok(sorted(set(bad)) == sorted(expect_bad), "%s: every record well formed (fields, paths, words, sense, conf keys not denied)%s"
       % (name, "" if not bad else ": %r" % bad[:3]))
    return recs


# --- CP's descriptor from the generator: release and experimental
VARIANTS = ["map-clean", "card-clean", "url-map-hybrid", "map-clean-l40", "map-square", "map-square-fps40", "map-square-kf10"]
rel = F.text("pmcp-2.2.2-mu1161-791", VARIANTS, "map-square-kf10", False)
exp = F.text("pmcp-2.2.2-exp-mu1161-791", VARIANTS + ["map-square-kf30"], "map-square-kf10", True)
rr = syntax("CP release", rel)
er = syntax("CP experimental", exp)
ok(not any(r[0] == "probe" for r in rr) and any(r[:2] == ["probe", "DM_PATH"] for r in er),
   "DM_PATH probe only on experimental cards (dm-path is their action)")
ok(rr[0] == ["pkg", "cp", "pmcp-2.2.2-mu1161-791"], "pkg cp + the card's base version (no build time)")
ok(len(rel) < 4096, "CP list small (%d B)" % len(rel))

# every name it shows is one the installer, the ui page, the rescue card or the wrappers use
for name, path, sense, default, txt in F.FLAGS:
    base = path.rsplit("/", 1)[1]
    used = {"DISABLED": RESCUE, "TEARDOWN_SHIM_OFF": WRAPPER, "pmcp-ui-off": UI}.get(name, UI)
    ok(base in used, "flag %s: file %s used by its writer/reader" % (name, base))
    ok(len(txt) <= 40, "flag %s: short text <= 40" % name)
    ok(default == "off" and sense == "enable", "flag %s: an enable switch, off without the file" % name)
ok('"$PERSIST/DISABLED"' in PMCP and '"$PERSIST/TEARDOWN_SHIM_OFF"' in PMCP, "pmcp.sh uses DISABLED and TEARDOWN_SHIM_OFF")
ext = {r[0]: r for r in F.ext_records(VARIANTS, "map-square-kf10")}
ok(re.search(r'^START_VARIANT = "map-square-kf10"$', BUILD, re.M) is not None, "MAP_LAYOUT default = build_sd START_VARIANT")
ok('echo "$ARG" > "$NEW/VARIANT"' in PMCP, "MAP_LAYOUT file = carplaymaps/VARIANT (do_install)")
ok('SL_MODE="$PERSIST/native-speedlimit-mode"' in PMCP and "off|street|turnto) ;;" in PMCP
   and 'MODES = {"off", "turnto", "street"}' in UI, "native-speedlimit-mode values = pmcp.sh and the ui page")
ok(ext["native-speedlimit-mode"][2].split() == ["off", "turnto", "street"], "speed limit modes in the list")
ok("100|90|80) AS_V=$_as_l" in PMCP and 'PERCENT = {"100", "90", "80"}' in UI, "AID scale values = pmcp.sh aid_scale and the ui")
for k in ("AID_SCALE_CP", "AID_SCALE_AA"):
    ok(ext[k][2] == F.SCALE_VALUES and ext[k][3] == "100", "%s: 100 90 80, default 100" % k)
    ok("/mnt/persist/pmcp/" + k in UI, "%s written by the ui" % k)
for r in F.OLD:
    base = r[1].rsplit("/", 1)[1]
    ok(base in PMCP, "obsolete %s: pmcp.sh knows (and removes) it" % r[0])
ok(not F.CONF, "no conf of CP's own (aa-extra.conf is in AA's list)")
for k in F.KNOWN:
    ok(any(k.startswith(d + "/") for d in F.DIRS), "known %s in a dir of the list" % k)
# the reader has no list of its own any more: no flag name in do_flags (only the scale's effective lines by path)
m = re.search(r"\n# -+ flags and settings \(experimental cards only\)\n(.*?)\n#@@EXP_END", PMCP, re.S)
block = m.group(1) if m else ""
ok(bool(block), "pmcp.sh: the flags reader block found")
for name in [r[0] for r in F.FLAGS] + ["native-speedlimit-mode", "most-bridge", "aa-extra.conf", "PMCP_AA_KEEPALIVE_MS"]:
    ok(name not in block, "reader: no hard-coded %s" % name)
ok("$ROOT/FLAGS" in block and "$AADIR/FLAGS" in block and "$APP/wlcp/bt/FLAGS" in block, "reader: the three fixed paths")
ok('map_put "$3" FLAGS' in PMCP and 'check "$NEW/FLAGS"' in PMCP, "pmcp.sh installs and verifies carplaymaps/FLAGS")

# --- AA's list (the AA package) and the WL fixture: same syntax as the reader reads it
aa = (PROJ / "aa/unit/FLAGS").read_bytes()
ar = syntax("AA aa/unit/FLAGS", aa)
ok(re.search(r'"AA_FLAGS": \(PROJ / "aa/unit/FLAGS", "%s", %d, "aa/FLAGS"\)' % (hashlib.sha256(aa).hexdigest(), len(aa)), BUILD)
   is not None, "build_sd.py pins aa/unit/FLAGS (sha256, size) as aa/FLAGS")
ok(not any(r[0] == "ext" for r in ar), "AA: no ext (AID_SCALE_* are CP's)")
wl = (HERE / "fixtures/flags/wl-FLAGS").read_bytes()
# the design example's "ext|AID scale|..." (a label with a space) and the fixture's denied key device_id: the reader
# skips both (CP's own list shows the scale file)
syntax("WL fixture", wl, strict=False, expect_bad=["conf|/mnt/app/wlcp/bt/airplayd.conf|device_id|none",
                                                   "ext|AID scale|/mnt/persist/pmcp/AID_SCALE_CP|100 90 80|100"])

# --- built cards
for d in sys.argv[1:]:
    sd = pathlib.Path(d)
    data = (sd / "pmcp/payload/cp/FLAGS").read_bytes()
    recs = syntax("card %s" % sd.name, data)
    man = re.search(r"^CP_FLAGS ([0-9a-f]{64}) (\d+) cp/FLAGS$", (sd / "pmcp/pmcp.sh").read_text(), re.M)
    ok(man is not None and man.group(1) == hashlib.sha256(data).hexdigest() and int(man.group(2)) == len(data),
       "card %s: manifest CP_FLAGS = payload/cp/FLAGS" % sd.name)
    variants = sorted(m.group(1) for m in re.finditer(r"^CORE_([a-z0-9-]+) ", (sd / "pmcp/pmcp.sh").read_text(), re.M))
    lay = [r for r in recs if r[:2] == ["ext", "MAP_LAYOUT"]]
    ok(lay and sorted(lay[0][3].split()) == variants, "card %s: MAP_LAYOUT values = the card's layouts" % sd.name)
    ver = (sd / "BUILD-MANIFEST.txt").read_text().split("\n", 1)[0]
    ok(recs[0][2] == ver.rsplit("-", 1)[0], "card %s: pkg version = the card's base version" % sd.name)
    ok(("probe" in [r[0] for r in recs]) == ("-exp-" in ver), "card %s: probe only on an experimental card" % sd.name)

print("CP FLAGS TESTS: %d ok, %d failed" % (OK, BAD))
sys.exit(1 if BAD else 0)
