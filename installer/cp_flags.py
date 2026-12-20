# SPDX-License-Identifier: GPL-3.0-or-later
"""CarPlay's flag descriptor (FLAGS 1) for the experimental GEM button "Flags and settings (read-only)".

build_sd.py writes it to the card (payload/cp/FLAGS, manifest key CP_FLAGS); pmcp.sh installs it as
/mnt/app/carplaymaps/FLAGS on every card (stage A install, main menu 2, so also Install all) and restore removes it with
the rest of carplaymaps. pmcp.sh flags (experimental cards only) reads it next to AA's carplaymaps/aa/FLAGS and WL's
/mnt/app/wlcp/bt/FLAGS. Format (agreed CP/AA/WL 2026-12-20, work/drafts/generic-flags-design.md): ASCII, LF, first line
"FLAGS 1", one record per line, fields split by "|", unknown records ignored by the reader:

  pkg|id|version                      feature|token
  flag|name|file|sense|default|text   sense kill = file present means off, enable = file present means on
  conf|file|key|default               the live value of KEY in that file; default = the code's value without the key
  ext|label|file|values|default       one line, one of the space-separated values, LF or CRLF; absent = default
  dir|DIR                             files in DIR that no record of any descriptor names are listed as unknown
  known|file                          a file in a dir that is not a setting; may end in * (prefix)
  old|name|file[|key]                 (CP) an obsolete file, or a key in a file, that should not exist any more
  probe|name|id|default               (CP) a state pmcp.sh computes itself; id dm-path = the VW encoder's MOST path

Android Auto's switches (AA_DISABLED, aa-extra.conf keys, its bookkeeping files) are in AA's descriptor (aa/unit/FLAGS),
which this card installs with the AA set. The tables below are the names pmcp.sh, the ui settings page and the rescue
card use; installer/test/test_cp_flags.py checks them against those sources, so the list cannot drift silently. The
reader prints only the conf keys a descriptor names; CP lists none that hold an address, key, SSID, serial or name.
"""
import re

P = "/mnt/persist/pmcp"
CM = "/mnt/app/carplaymaps"

# flag: name (the file name the docs use), file, sense, default (no file), text <= 40 (not shown on GEM)
FLAGS = [
    ("DISABLED", P + "/DISABLED", "enable", "off", "rescue card: nothing of ours loads"),
    ("TEARDOWN_SHIM_OFF", P + "/TEARDOWN_SHIM_OFF", "enable", "off", "dio_manager without the teardown shim"),
    ("AID_MAP_OFF", P + "/AID_MAP_OFF", "enable", "off", "settings page: no navigation map on AID"),
    ("AID_TIME_ARRIVAL", P + "/AID_TIME_ARRIVAL", "enable", "off", "settings page: arrival time on AID"),
    ("ROAD_NAME_NEXT", P + "/ROAD_NAME_NEXT", "enable", "off", "settings page: next road name on AID"),
    ("pmcp-ui-off", "/ramdisk/pmcp-ui-off", "enable", "off", "settings page hooks off until next start"),
]

# conf: file, key, default (none of CP's own: aa-extra.conf is AA's descriptor's)
CONF = []

SCALE_VALUES = "100 90 80"          # pmcp.sh aid_scale, the ui rows, core.so/airplayd and the AA hook
SL_MODES = "off turnto street"      # pmcp.sh speedlimit-mode, the ui row


def ext_records(variants, start_variant):
    """ext: label, file, allowed values, default."""
    return [
        ("MAP_LAYOUT", CM + "/VARIANT", " ".join(variants), start_variant),
        ("native-speedlimit-mode", P + "/native-speedlimit-mode", SL_MODES, "off"),
        ("AID_SCALE_CP", P + "/AID_SCALE_CP", SCALE_VALUES, "100"),
        ("AID_SCALE_AA", P + "/AID_SCALE_AA", SCALE_VALUES, "100"),
    ]


# probe: name, id, default (experimental cards: dm-path is one of their actions)
PROBES_EXP = [("DM_PATH", "dm-path", "factory")]

# old: name, file[, key] (main menu 2 / Install all removes them)
OLD = [
    ("most-bridge", P + "/most-bridge"),
    ("most-bridge.pmcp-new", P + "/most-bridge.pmcp-new"),
    ("most-sup", P + "/most-sup"),
    ("most-sup.pmcp-new", P + "/most-sup.pmcp-new"),
    ("PMCP_AA_OUTPUT", P + "/aa-extra.conf", "PMCP_AA_OUTPUT"),
    ("dio_manager.wrapper.sh", CM + "/dio_manager.wrapper.sh"),
    ("mathsls", CM + "/bridge/mathsls"),
    ("cluster-supervisor.mathsls", CM + "/bridge/carplay-cluster-supervisor.mathsls"),
]

DIRS = [P]
# CP's bookkeeping in /mnt/persist/pmcp (Java trial markers, the start and GEM logs): not settings
KNOWN = [P + "/ok.*", P + "/trial.*", P + "/last-boot", P + "/boot.log*", P + "/gem.log*", P + "/wifi-test.log*"]

# conf keys a descriptor may name (the reader also refuses them): addresses, keys, names
DENY = re.compile(r"mac|addr|key|ssid|serial|passw|ident|secret|token|name|id$|uuid", re.I)
FIELD = re.compile(r"^[A-Za-z0-9._ ,()/:*-]*$")


def records(base_version, variants, start_variant, is_exp):
    """The descriptor as a list of field tuples (first: the record type)."""
    ext = ext_records(variants, start_variant)
    out = [("pkg", "cp", base_version)]
    out += [("flag",) + r for r in FLAGS]
    out += [("ext",) + r for r in ext]
    out += [("conf",) + r for r in CONF]
    if is_exp:
        out += [("probe",) + r for r in PROBES_EXP]
    out += [("old",) + r for r in OLD]
    out += [("dir", d) for d in DIRS]
    out += [("known", k) for k in KNOWN]
    # the staging copies of the settings files in a dir (the ui and speedlimit-mode write a copy, then rename it)
    files = sorted({r[1] for r in FLAGS} | {r[1] for r in ext})
    out += [("known", f + ".pmcp-new") for f in files if any(f.startswith(d + "/") for d in DIRS)]
    return out


def text(base_version, variants, start_variant, is_exp):
    """The file's bytes. Raises ValueError on a field the format or the reader does not allow."""
    recs = records(base_version, variants, start_variant, is_exp)
    for r in recs:
        for f in r:
            if not FIELD.match(f) or "|" in f:
                raise ValueError("FLAGS field %r" % f)
    for r in CONF:
        if DENY.search(r[1]):
            raise ValueError("FLAGS conf key %s matches the deny pattern" % r[1])
    data = "FLAGS 1\n" + "".join("|".join(r) + "\n" for r in recs)
    return data.encode("ascii")
