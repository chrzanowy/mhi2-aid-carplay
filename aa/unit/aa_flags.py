#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""AA flag descriptor (FLAGS 1) for CP's exp-only GEM button "Flags and settings (read-only)".

  python3 -I aa/unit/aa_flags.py OUT_FILE

Writes the file that the AA set installs as /mnt/app/carplaymaps/aa/FLAGS (pin key AA_FLAGS in installer/build_sd.py,
CP's side). Format: work/drafts/generic-flags-design.md, agreed with CP 2026-12-20: ASCII, LF, one record per line,
fields split by "|". The reader prints the set id from aa/AA_BOOT itself, so pkg carries the hook tag + feeder version.

Everything here comes from the tables below. test_aa_flags.py checks them against the code (feeder CONF_KEYS/EXTRA_KEYS
and env defaults, the hook's getenv calls and pmcp patches, the gal wrapper), so the list cannot drift silently.
Only keys listed here are ever printed; none of them holds an address, a MAC, a key or a name.
"""
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
AA = HERE.parent

CM = "/mnt/app/carplaymaps/aa"
P = "/mnt/persist/pmcp"

FEATURES = ["aid-scale", "aid-map-off"]

# flag: name, file, sense (kill = file present means OFF, enable = file present means ON), default (no file), text <= 40
FLAGS = [
    ("aa-off", P + "/AA_DISABLED", "kill", "on", "AA hook off, factory gal"),
    ("aa-capture", P + "/aa-capture", "enable", "off", "AAP 1.7 dump on next start (one-shot)"),
]

# files of the AA set in CP's dir /mnt/persist/pmcp that are not flags (the reader unions known records; * = prefix)
KNOWN = [P + "/aa-extra.conf", P + "/aa-extra.conf.pmcp-new", P + "/aa-ok.*", P + "/aa-trial.*", P + "/aa-stream.h264*"]

# conf: file, key, default = what the code uses when the key is absent from that file
CONF = [
    (P + "/aa-extra.conf", "PMCP_AA_SEC_REASSERT", "0"),
    (P + "/aa-extra.conf", "PMCP_AA_KEEPALIVE_MS", "1000"),
    (P + "/aa-extra.conf", "PMCP_AA_CAPTURE_S", "0"),
    (CM + "/feeder.conf", "PMCP_AA_MODE", "analyze"),
    (CM + "/feeder.conf", "PMCP_AA_SYNC_HOLD_MS", "0"),
    (CM + "/gal-hook.conf", "GAL_DUALSCREEN_AAP_MINOR", "none"),
    (CM + "/gal-hook.conf", "GAL_SECONDARY_DPI", "140"),
    (CM + "/gal-hook.conf", "GAL_SECONDARY_INSETS", "40,40,127,127"),
    (CM + "/gal-hook.conf", "GAL_PMCP_INSETS_90", "base"),
    (CM + "/gal-hook.conf", "GAL_PMCP_INSETS_80", "base"),
    (CM + "/gal-hook.conf", "GAL_PMCP_RG", "0"),
]


def versions():
    b = (AA / "hook/build.sh").read_text()
    commit = re.search(r"^COMMIT=([0-9a-f]{7})", b, re.M).group(1)
    tag = re.search(r"gamma\) TAG=([a-z0-9-]+) ;;", b).group(1)
    f = (AA / "feeder/aa_most_feeder.c").read_text()
    fv = re.search(r'#define FEEDER_VERSION "(\d{12})"', f).group(1)
    return "hook-%s-%s feeder-%s" % (commit, tag, fv)


def lines():
    out = ["FLAGS 1", "pkg|aa|" + versions()]
    out += ["feature|" + f for f in FEATURES]
    out += ["flag|" + "|".join(r) for r in FLAGS]
    out += ["known|" + k for k in KNOWN]
    out += ["conf|" + "|".join(r) for r in CONF]
    return out


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: aa_flags.py OUT_FILE")
    pathlib.Path(sys.argv[1]).write_bytes(("\n".join(lines()) + "\n").encode("ascii"))


if __name__ == "__main__":
    main()
