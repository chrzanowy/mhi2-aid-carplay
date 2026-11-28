"""Assemble the complete pmcp INSTALL card (card 1) from a verified build_sd.py output. Host tool.
  python3 -I build_card_install.py SD_BUILD_DIR OUT_DIR   (an -exp- build needs PMCP_CARD_EXPERIMENTAL=1;
                                                          PMCP_PROFILE as for build_sd.py, default MU1161)
Output (A251, user 2026-11-28: no M.I.B. files on the card any more, our menu only):
  - pmcp/ and esd/Launcher-sda0.esd from SD_BUILD_DIR (every file checked against its BUILD-MANIFEST.txt first);
  - BUILD-MANIFEST.txt (copied), PMCP_INSTRUKCJA.txt, PMCP_CARD_MANIFEST.txt (hash of every file on the card).
Nothing on this card runs by itself: the installer is started from GEM, one action (batch) at a time.
The rescue card (build_rescue.py) is a separate card; this script refuses anything that would mix the two.
"""
import hashlib
import os
import pathlib
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parent.parent
PROJ = HERE.parent         # this project (any folder name)


def _load_profile():
    # scripts/profile.py shares its name with a stdlib module, so load it by path (python3 -I has no script dir on sys.path)
    import importlib.util
    spec = importlib.util.spec_from_file_location("pmcp_fwprofile", PROJ / "scripts/profile.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.load(os.environ.get("PMCP_PROFILE", "MU1161"))   # same profile as the build_sd.py run


FW = _load_profile()

README = """CARD 1 - INSTALL: CarPlay map on the AID (VW MHI2 %(id)s, AID %(cluster)s) - build %(ver)s
====================================================================================

This is the CarPlay-on-AID installer (no M.I.B. functions on this card). Nothing starts by itself.
Everything runs from the green menu (GEM):

  Card in slot SD1. Hold MENU ~10 s -> =>M.I.B.<= (our buttons are right there)
  The header must show: %(ver)s

  1. Check card and unit (read-only)        -> PMCP_VERIFY_OK state=STOCK
  2. Install CarPlay                        -> restart (volume knob ~10 s), check the map
  3. Install Android Auto (optional)        -> Google Maps from an Android phone on the AID
  4. Install additional features            -> restart: this first start is a TRIAL
  5. Confirm: everything works              -> press it in that same start; restart; done
     (no Confirm, or black screen: restart again -> factory start, nothing to fix)
  2, 3 and 4 also update an earlier install and replace versions this card does not support.
  8. Remove everything (back to factory files) -> undo it all
  10. Reinstall                             -> remove everything, then this card's versions of what was on
  More (diagnostics, logs, single features on/off, Android Auto details): pmcp_advanced

Photograph each result (the card is read-only in GEM, there is no log file).
Do not copy the rescue card (pmcp-rescue/, Swdlautorun.txt) onto this card.
"""


def sha(b):
    return hashlib.sha256(b).hexdigest()


def main():
    sdb, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    if out.exists():
        sys.exit("output exists: %s" % out)
    # 1. the installer build: exactly the files of its BUILD-MANIFEST.txt, nothing more, nothing less
    man = (sdb / "BUILD-MANIFEST.txt").read_text().splitlines()
    ver, entries = man[0], [l.split() for l in man[1:] if l.strip()]
    if not ver.startswith(("pmcp-0.9.0-%s-" % FW["version_tag"], "pmcp-0.9.0-exp-%s-" % FW["version_tag"])):
        sys.exit("unexpected build version: %s" % ver)
    if "-exp-" in ver and os.environ.get("PMCP_CARD_EXPERIMENTAL") != "1":
        sys.exit("experimental build %s: set PMCP_CARD_EXPERIMENTAL=1 to make an install card of it" % ver)
    listed = set()
    for h, size, rel in entries:
        data = (sdb / rel).read_bytes()
        if sha(data) != h or len(data) != int(size):
            sys.exit("build file differs from its manifest: %s" % rel)
        listed.add(rel)
    present = {str(p.relative_to(sdb)) for p in sdb.rglob("*") if p.is_file()} - {"BUILD-MANIFEST.txt"}
    if present != listed:
        sys.exit("build dir has unlisted/missing files: %r" % sorted(present ^ listed))
    if not all(r.startswith("pmcp/") or r == "esd/Launcher-sda0.esd" for r in listed):
        sys.exit("build contains files outside pmcp/ and esd/Launcher-sda0.esd")
    if "pmcp/ODBLOKUJ_ETAP_B" in listed:
        sys.exit("stage B must not be unlocked in a build")
    # 2. the installer and our menu (the whole GEM menu file: the =>M.I.B.<= screen with our buttons, no M.I.B. screens)
    for rel in sorted(listed):
        dst = out / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(sdb / rel, dst)
    esd = (out / "esd/Launcher-sda0.esd").read_bytes()
    if not esd.startswith(b"#") or b"\r\nscreen   =>M.I.B.<= main\r\n" not in esd or b"patch_unit_aio" in esd:
        sys.exit("our menu file is not our own =>M.I.B.<= menu")
    (out / "PMCP_INSTRUKCJA.txt").write_text(README % {"ver": ver, "id": FW["id"], "cluster": FW["cluster"]})
    shutil.copyfile(sdb / "BUILD-MANIFEST.txt", out / "BUILD-MANIFEST.txt")   # run_tests.sh reads it from the card root
    # 3. final guards and the card manifest
    for bad in ("Swdlautorun.txt", "pmcp-rescue", "PMCP_RESCUE_README.txt", "pmcp-ratunek", "PMCP_RATUNEK_README.txt",
                "pmcp/ODBLOKUJ_ETAP_B"):
        if (out / bad).exists():
            sys.exit("install card must not contain %s" % bad)
    lines = ["%s  %8d  %s" % (sha(p.read_bytes()), p.stat().st_size, p.relative_to(out))
             for p in sorted(out.rglob("*")) if p.is_file()]
    (out / "PMCP_CARD_MANIFEST.txt").write_text(ver + "\n" + "\n".join(lines) + "\n")
    print(ver, "files:", len(lines))


if __name__ == "__main__":
    main()
