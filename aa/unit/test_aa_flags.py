#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drift test of aa_flags.py against the AA code. python3 -I aa/unit/test_aa_flags.py [MACS_SRC_DIR]

MACS_SRC_DIR (optional): the MacsInSpace src/ of the pinned commit, for the upstream hook defaults (DPI, insets);
without it those two checks are skipped and said so. Prints "AA FLAGS TESTS: N ok, M failed".
"""
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import aa_flags as F  # noqa: E402

AA = HERE.parent
FEED = (AA / "feeder/aa_most_feeder.c").read_text()
HOOK = "\n".join(p.read_text() for p in sorted((AA / "hook").glob("*.py")) + sorted((AA / "hook").glob("*.c")))
WRAP = (AA / "unit/gal.wrapper.sh").read_text()
GCONF = (AA / "unit/gal-hook-gamma.conf").read_text()
FCONF = (AA / "unit/feeder-gamma.conf").read_text()
oks = fails = 0


def check(cond, what):
    global oks, fails
    if cond:
        oks += 1
        print("ok    " + what)
    else:
        fails += 1
        print("FAIL  " + what)


def c_array(name):
    m = re.search(r"static const char \*const %s\[\] = \{(.*?)\};" % name, FEED, re.S)
    return set(re.findall(r'"([A-Z_]+)"', m.group(1))) if m else set()


def feeder_default(key):
    m = re.search(r'env_ul\("%s", (\d+)ul' % key, FEED) or re.search(r'env_or\("%s", "([^"]*)"\)' % key, FEED)
    return m.group(1) if m else None


# 1. the generated file: syntax, ASCII, lengths, no secrets
with tempfile.TemporaryDirectory() as d:
    out = pathlib.Path(d) / "FLAGS"
    subprocess.run([sys.executable, "-I", str(HERE / "aa_flags.py"), str(out)], check=True)
    raw = out.read_bytes()
check(raw.startswith(b"FLAGS 1\n") and raw.endswith(b"\n") and b"\r" not in raw, "header FLAGS 1, LF only")
check(all(b < 128 for b in raw), "ASCII only")
recs = [l.split("|") for l in raw.decode().splitlines()[1:]]
NF = {"pkg": 3, "feature": 2, "flag": 6, "known": 2, "conf": 4}
check(all(r[0] in NF and len(r) == NF[r[0]] and all(x and x == x.strip() for x in r) for r in recs),
      "every record has its field count, no empty or padded field")
check([r[0] for r in recs].count("pkg") == 1 and re.fullmatch(r"hook-[0-9a-f]{7}-pmcp-g\d+ feeder-\d{12}", recs[0][2]) is not None,
      "one pkg record, version " + recs[0][2])
check(all(len(r[5]) <= 40 for r in recs if r[0] == "flag"), "flag texts <= 40 characters")
deny = re.compile(r"MAC|ADDR|KEY|SSID|PASS|SERIAL|SECRET|TOKEN|IDENT", re.I)
check(not any(deny.search(r[2]) for r in recs if r[0] == "conf"), "no conf key matches the deny pattern")
check(all(r[3] in ("kill", "enable") for r in recs if r[0] == "flag"), "flag senses kill/enable")

# 2. flags: the code reads these files with the stated sense
check("$P/AA_DISABLED" in WRAP and "test ! -e $P/AA_DISABLED" in WRAP, "aa-off: the gal wrapper skips the hook when AA_DISABLED exists")
check("$P/aa-capture" in WRAP, "aa-capture: the gal wrapper reads aa-capture")

# 3. conf keys exist where the code reads them, defaults match the code
extra, conf = c_array("EXTRA_KEYS"), c_array("CONF_KEYS")
for f, k, dv in F.CONF:
    if f.endswith("/aa-extra.conf"):
        if k == "PMCP_AA_SEC_REASSERT":
            check('"PMCP_AA_SEC_REASSERT=3"' in HOOK and "found ? 3 : 0" in HOOK and dv == "0", "%s: hook reads it, default 0" % k)
        else:
            check(k in extra and feeder_default(k) == dv, "%s: feeder EXTRA_KEYS, default %s (code %s)" % (k, dv, feeder_default(k)))
    elif f.endswith("/feeder.conf"):
        check(k in conf and feeder_default(k) == dv and re.search("^%s=" % k, FCONF, re.M) is not None,
              "%s: feeder CONF_KEYS + feeder-gamma.conf, default %s (code %s)" % (k, dv, feeder_default(k)))
    elif f.endswith("/gal-hook.conf"):
        if k.startswith("GAL_PMCP_INSETS_"):
            check('"GAL_PMCP_INSETS_%u"' in HOOK and dv == "base", "%s: patch_scale reads it, default base" % k)
        elif k == "GAL_PMCP_RG":
            check('getenv("GAL_PMCP_RG")' in HOOK and 'strcmp(v, "1") == 0' in HOOK and dv == "0", "%s: pmcp_rg reads it, default 0" % k)
        else:
            check(re.search("^%s=" % k, GCONF, re.M) is not None, "%s: in gal-hook-gamma.conf" % k)
    else:
        check(False, "%s: unknown conf file %s" % (k, f))

# 4. upstream hook defaults (needs the MacsInSpace src of the pinned commit)
if len(sys.argv) > 1:
    gh = (pathlib.Path(sys.argv[1]) / "gal_hook.c").read_text()
    nums = [int(x) for x in re.findall(r"(\d+)u", gh[gh.index("static gal_secondary_config g_config"):][:400])]
    dflt = dict((k, v) for _, k, v in F.CONF)
    check(nums[10] == int(dflt["GAL_SECONDARY_DPI"]), "GAL_SECONDARY_DPI default %s = compiled %d" % (dflt["GAL_SECONDARY_DPI"], nums[10]))
    check(",".join(map(str, nums[13:17])) == dflt["GAL_SECONDARY_INSETS"],
          "GAL_SECONDARY_INSETS default %s = compiled %s" % (dflt["GAL_SECONDARY_INSETS"], nums[13:17]))
    check('getenv("GAL_DUALSCREEN_AAP_MINOR")' in gh and "g_aap_minor_overridden" in gh, "GAL_DUALSCREEN_AAP_MINOR: no override when absent (none)")
else:
    print("skip  upstream hook defaults (DPI, insets, AAP minor): no MacsInSpace src given")

# 5. features the AA code really has
check("pmcp_scale_percent" in HOOK, "feature aid-scale: hook reads AID_SCALE_AA")
check("/mnt/persist/pmcp/AID_MAP_OFF" in FEED, "feature aid-map-off: feeder reads AID_MAP_OFF")

print("AA FLAGS TESTS: %d ok, %d failed" % (oks, fails))
sys.exit(1 if fails else 0)
