#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The AA package for the CP installer: provider descriptor aa/package.json (contract work/drafts-20261218/
per-package-install.md, AA = provider, CP = installer and card owner).

  python3 -I aa/make_package.py VERSION     # VERSION = YYYYMMDDHHMM (Polish time) of this AA release; rewrites
                                            # aa/unit/FLAGS and aa/package.json from the files in the repository
  python3 -I aa/make_package.py --check     # exit 1 unless aa/package.json and aa/unit/FLAGS match the files

Every file of the AA set is listed with the payload key build_sd.py uses (CP pins it from here), its source in this
repository, the path on the card payload, sha256, size and mode. The set id the installer computes is
gamma-<AA_HOOK 8>-<AA_FEEDER 8>-<AA_HOOK_CONF 8> (pmcp.sh aa_set_id); it is written here only for the record.
"""
import hashlib
import json
import pathlib
import re
import subprocess
import sys

AA = pathlib.Path(__file__).resolve().parent
PROJ = AA.parent
OUT = AA / "package.json"
FLAGS = AA / "unit/FLAGS"

# key, source in the repository, card payload path (build_sd PAYLOAD), mode
FILES = [
    ("AA_WRAPPER", "aa/unit/gal.wrapper.sh", "aa/gal.wrapper.sh", "755"),
    ("AA_HOOK", "aa/prebuilt/libgal_hook.so", "aa/libgal_hook.so", "644"),
    ("AA_DMDT_FLUSH", "aa/prebuilt/libdmdt_flush.so", "aa/libdmdt_flush.so", "644"),
    ("AA_FEEDER", "aa/prebuilt/aa-most-feeder", "aa/aa-most-feeder", "755"),
    ("AA_HOOK_CONF", "aa/unit/gal-hook-gamma.conf", "aa/gal-hook.conf", "644"),
    ("AA_MODE", "aa/unit/feeder-gamma.conf", "aa/feeder.conf", "644"),
    ("AA_FLAGS", "aa/unit/FLAGS", "aa/FLAGS", "644"),
]


def flags_bytes():
    sys.path.insert(0, str(AA / "unit"))
    import aa_flags
    return ("\n".join(aa_flags.lines()) + "\n").encode("ascii")


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def descriptor(version):
    files = []
    for key, src, card, mode in FILES:
        p = PROJ / src
        files.append({"key": key, "src": src, "card": card, "sha256": sha(p), "size": p.stat().st_size, "mode": mode})
    h = {f["key"]: f["sha256"][:8] for f in files}
    b = (AA / "hook/build.sh").read_text()
    fe = (AA / "feeder/aa_most_feeder.c").read_text()
    return {
        "v": 1, "id": "aa", "provider": "AA", "version": version, "kind": "ours",
        "label": "Android Auto: gal wrapper, hook, feeder, settings",
        "components": {
            "hook": "%s-%s" % (re.search(r"^COMMIT=([0-9a-f]{7})", b, re.M).group(1),
                               re.search(r"gamma\) TAG=([a-z0-9-]+) ;;", b).group(1)),
            "feeder": "v%s %s" % (re.search(r'#define FEEDER_REV "(\d+)"', fe).group(1),
                                  re.search(r'#define FEEDER_VERSION "(\d{12})"', fe).group(1)),
        },
        "set_id": "gamma-%s-%s-%s" % (h["AA_HOOK"], h["AA_FEEDER"], h["AA_HOOK_CONF"]),
        "files": files,
        "requires": ["map"],
        "restart": "phone",
        "install_all": True,
        "features": ["aid-scale", "aid-map-off"],
        "notes": "AID_SCALE_AA / AID_MAP_OFF are written by the ui (CP's files); FLAGS is read by CP's "
                 "\"Flags and settings (read-only)\" button",
    }


def text(d):
    return json.dumps(d, indent=1) + "\n"


def main():
    if len(sys.argv) == 2 and sys.argv[1] == "--check":
        bad = []
        if not FLAGS.exists() or FLAGS.read_bytes() != flags_bytes():
            bad.append("aa/unit/FLAGS is not what aa_flags.py writes (run make_package.py VERSION)")
        try:
            cur = json.loads(OUT.read_text())
        except (OSError, ValueError):
            cur = None
        if cur is None or text(cur) != text(descriptor(cur.get("version", ""))):
            bad.append("aa/package.json does not match the files (run make_package.py VERSION)")
        for b in bad:
            print("FAIL  " + b)
        if not bad:
            print("ok    aa/package.json %s and aa/unit/FLAGS match the files" % cur["version"])
        return 1 if bad else 0
    if len(sys.argv) != 2 or not re.fullmatch(r"20\d{10}", sys.argv[1]):
        sys.exit("usage: make_package.py YYYYMMDDHHMM | --check")
    FLAGS.write_bytes(flags_bytes())
    OUT.write_text(text(descriptor(sys.argv[1])))
    subprocess.run([sys.executable, "-I", str(AA / "unit/test_aa_flags.py")], check=True, stdout=subprocess.DEVNULL)
    print(OUT.read_text(), end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())
