#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Foreign-mod states on the fake unit for run_tests [90] (takeover of another mod, issue #16).

  python3 -I foreign_states.py UNIT STATE MATHSLS_WRAPPER

UNIT is the fake unit root (run_tests $W/unit, factory files in place). STATE is one of STATES below. MATHSLS_WRAPPER is
mathsls's dio_manager.wrapper.sh (GPL-3.0, upstream/mathsls; pmcp.sh recognises it by its hash, OLD_MATHSLS_WRAPPER).

Each mod is our re-implementation of what its installer does to the unit's files, read from its source (never run):
  MQB Toolbox install_nav_active_ignore.sh (jilleb mib2-toolbox in the mathsls 1.2.2 ZIP), M.I.B. apps/installjava
  (v0.3.7, VW train, P4512: no JAR copied), mathsls 1.2.2 install-carplay-maps.sh and cpmap_restore_core.sh,
  MacsInSpace scripts/lsd_jar.sh add, MQB Toolbox install_lsdjxe.sh (its HMI_JXE line).
The two GNU sed calls (sed -ir) also leave lsd.shr (-i with the suffix r). Binaries of the mods are dummies (no hash of
theirs is known to pmcp.sh except the wrapper's); the NavActiveIgnore dummies have the real JARs' sizes (pmcp.sh names
the tool by them). Exit 2 on an unknown state.
"""
import os
import pathlib
import re
import shutil
import sys

NAI_LINE = b'BOOTCLASSPATH="$BOOTCLASSPATH -Xbootclasspath/p:$BASE_DIR/lsd/jars/NavActiveIgnore.jar"'
BCP = re.compile(rb'^[ \t]*BOOTCLASSPATH="\$BOOTCLASSPATH -Xbootclasspath/p:([^" \t]+)"[ \t]*(#.*)?$')
TOOLBOX_NAI_SIZE = 27179
MIB_NAI_SIZE = 23733
JXE_FAC = b'HMI_JXE=$IFS_DIR/lsd.jxe'
JXE_MOD = b'HMI_JXE=/net/mmx/mnt/app/eso/hmi/engdefs/scripts/mqb/lsd/lsd.jxe'


class Unit:
    def __init__(self, root, wrapper):
        self.app = pathlib.Path(root) / "mnt/app"
        self.lsd = self.app / "eso/hmi/lsd/lsd.sh"
        self.jars = self.app / "eso/hmi/lsd/jars"
        self.dio = self.app / "eso/bin/apps/dio_manager"
        self.root = self.app / "carplaymaps"
        self.wrapper = pathlib.Path(wrapper).read_bytes()

    def dummy(self, path, tag, size=None):
        data = (b"foreign mod dummy: " + tag.encode() + b"\n")
        if size:
            data = (data * (size // len(data) + 1))[:size]
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def gnu_sed_ir(self, insert):
        """sed -ir 's,^$J9,INSERT\\n$J9,g' lsd.sh: lsd.shr = the file before, INSERT before every line starting with $J9"""
        old = self.lsd.read_bytes()
        (self.lsd.parent / "lsd.shr").write_bytes(old)
        out = b"".join((insert + l) if l.startswith(b"$J9") else l for l in old.splitlines(True))
        self.lsd.write_bytes(out)

    # MQB Toolbox install_nav_active_ignore.sh
    def toolbox_nai(self):
        self.dummy(self.jars / "NavActiveIgnore.jar", "NavActiveIgnore (MQB Toolbox)", TOOLBOX_NAI_SIZE)
        bu = self.lsd.parent / "lsd.sh.bu"
        if bu.exists():
            os.replace(bu, self.lsd)
        if b"NavActiveIgnore.jar" not in self.lsd.read_bytes():
            if not bu.exists():
                shutil.copyfile(self.lsd, bu)
            self.gnu_sed_ir(NAI_LINE + b"\n")

    # M.I.B. installjava, VW train (the JAR itself only on some trains: not on P4512)
    def mib_nai(self):
        bu = self.lsd.parent / "lsd.sh.bu"
        if b"Append jar files" not in self.lsd.read_bytes():
            if not bu.exists():
                shutil.copyfile(self.lsd, bu)
            self.gnu_sed_ir(b"#Append jar files\n" + NAI_LINE + b"\n")

    # MacsInSpace lsd_jar.sh add NAME: copy the JAR, keep lsd.sh.before_<Tag>, one line before every "$J9 " line
    def macs_add(self, name):
        self.dummy(self.jars / name, "MacsInSpace " + name, MIB_NAI_SIZE if name == "NavActiveIgnore.jar" else None)
        line = b'BOOTCLASSPATH="$BOOTCLASSPATH -Xbootclasspath/p:$BASE_DIR/lsd/jars/' + name.encode() + b'"'
        old = self.lsd.read_bytes()
        (self.lsd.parent / ("lsd.sh.before_" + name[:-4])).write_bytes(old)
        self.lsd.write_bytes(b"".join((line + b"\n" + l) if l.startswith(b"$J9 ") else l for l in old.splitlines(True)))

    # MQB Toolbox install_lsdjxe.sh: HMI_JXE points at its own lsd.jxe (backup only on the SD card)
    def toolbox_lsdjxe(self):
        self.lsd.write_bytes(self.lsd.read_bytes().replace(JXE_FAC, JXE_MOD))

    def classpath_items(self):
        items = []
        for l in self.lsd.read_bytes().split(b"\n"):
            if re.match(rb"^[ \t]*#", l):
                continue
            for m in re.finditer(rb"-Xbootclasspath/p:([^\" \t]+)", l):
                items += [i for i in m.group(1).split(b":") if i]
        return items

    # mathsls 1.2.2 install-carplay-maps.sh (MU1161 791)
    def mathsls_install(self):
        nav_install, nav_own = True, True
        for it in self.classpath_items():
            if not it.startswith(b"$BASE_DIR/"):
                continue
            f = self.app / "eso/hmi" / it[len(b"$BASE_DIR/"):].decode()
            if f.name == "CarPlayNavigationPatch.jar" and f.exists():
                nav_install = False
                break
            if f.name == "NavActiveIgnore.jar" and f.exists():   # has the navigation classes: kept, own not added
                nav_install, nav_own = False, False
                break
        new = self.app / ".carplaymaps-new-4242"
        old = self.app / ".carplaymaps-old-4242"
        (new / "stock_first").mkdir(parents=True)
        (new / "rollback").mkdir()
        (new / "security_bridge").mkdir()
        stock = None
        for c in (self.root / "stock_first/dio_manager.real", self.root / "rollback/dio_manager",
                  self.app / "carplaymaps-open/stock_first/dio_manager.real", self.app / "carplaymaps-open/rollback/dio_manager",
                  self.app / "eso/bin/apps/dio_manager.stock"):
            if c.exists() and c.stat().st_size > 500000:
                stock = c
                break
        if stock is None and self.dio.stat().st_size > 500000:
            stock = self.dio
        assert stock, "FACTORY_DIO_MANAGER_NOT_FOUND"
        base = self.lsd
        if (self.root / "VERSION").exists() and (self.root / "rollback/lsd.sh").exists():
            base = self.root / "rollback/lsd.sh"
        else:
            for c in (self.root / "map_control_rollback/lsd.sh", self.root / "rollback/lsd.sh", self.app / "carplaymaps-open/rollback/lsd.sh"):
                if c.exists() and b"CarPlayClusterControls.jar" not in c.read_bytes():
                    base = c
                    break
        shutil.copyfile(stock, new / "stock_first/dio_manager.real")
        shutil.copyfile(base, new / "rollback/lsd.sh")
        cpcc, cpnp = self.jars / "CarPlayClusterControls.jar", self.jars / "CarPlayNavigationPatch.jar"
        if (self.root / "rollback/JAR_ABSENT").exists():
            (new / "rollback/JAR_ABSENT").touch()
        elif (self.root / "rollback/CarPlayClusterControls.jar").exists():
            shutil.copyfile(self.root / "rollback/CarPlayClusterControls.jar", new / "rollback/CarPlayClusterControls.jar")
        elif cpcc.exists():
            shutil.copyfile(cpcc, new / "rollback/CarPlayClusterControls.jar")
        else:
            (new / "rollback/JAR_ABSENT").touch()
        if (self.root / "rollback/NAV_JAR_ABSENT").exists():
            (new / "rollback/NAV_JAR_ABSENT").touch()
        elif (self.root / "rollback/CarPlayNavigationPatch.jar").exists():
            shutil.copyfile(self.root / "rollback/CarPlayNavigationPatch.jar", new / "rollback/CarPlayNavigationPatch.jar")
        elif cpnp.exists():
            shutil.copyfile(cpnp, new / "rollback/CarPlayNavigationPatch.jar")
        else:
            (new / "rollback/NAV_JAR_ABSENT").touch()
        add = b"$BASE_DIR/lsd/jars/CarPlayClusterControls.jar"
        if nav_own:
            add += b":$BASE_DIR/lsd/jars/CarPlayNavigationPatch.jar"
        # the awk: every matching class path line goes, one merged line at the first of them (else before the first $J9)
        lines = self.lsd.read_bytes().split(b"\n")
        if lines and lines[-1] == b"":
            lines = lines[:-1]
        remove, insert, kept, seen, j9 = set(), None, b"", set(), None
        for i, l in enumerate(lines):
            if re.match(rb"^[ \t]*#", l):
                continue
            m = BCP.match(l)
            if m:
                remove.add(i)
                insert = i if insert is None else insert
                for it in m.group(1).split(b":"):
                    if it.endswith(b"/CarPlayClusterControls.jar") or it.endswith(b"/CarPlayNavigationPatch.jar"):
                        continue
                    if it and it not in seen:
                        seen.add(it)
                        kept += b":" + it
            if j9 is None and re.match(rb"^[ \t]*\$J9[ \t]", l):
                j9 = i
        insert = j9 if insert is None else insert
        out = []
        for i, l in enumerate(lines):
            if i == insert:
                out.append(b'BOOTCLASSPATH="$BOOTCLASSPATH -Xbootclasspath/p:' + add + kept + b'"')
            if i not in remove:
                out.append(l)
        patched = b"\n".join(out) + b"\n"
        for n, tag in (("core.so", "core"), ("altscreen-most-bridge", "bridge"), ("carplay-cluster-supervisor", "supervisor"),
                       ("libcarplay-security-bridge.so", "sec"), ("security_bridge/carplay-pairing-helper", "pair"),
                       ("security_bridge/libCarPlayPairingCore.so", "paircore"), ("libcardshim.so", "cardshim")):
            self.dummy(new / n, "mathsls " + tag)
        (new / "dio_manager.wrapper.sh").write_bytes(self.wrapper)
        (new / "CLUSTER_ZOOM").write_bytes(b"1.0\n")
        (new / "VERSION").write_bytes(b"V70-PLAINTEXT-TOOLBOX-1.2.2-MATHSLS-1\n")
        (new / "PROFILE").write_bytes(b"MU1161/791\n")
        (new / "CLUSTER_AUTO_ENABLE").touch()
        if self.root.exists():
            os.replace(self.root, old)
        os.replace(new, self.root)
        self.dummy(cpcc, "mathsls CarPlayClusterControls")
        if nav_install:
            self.dummy(cpnp, "mathsls CarPlayNavigationPatch")
        self.lsd.write_bytes(patched)
        self.dio.write_bytes(self.wrapper)
        os.chmod(self.dio, 0o755)
        if old.exists():
            shutil.rmtree(old)

    # mathsls cpmap_restore_core.sh / restore-carplay-maps.sh
    def mathsls_restore(self):
        shutil.copyfile(self.root / "stock_first/dio_manager.real", self.dio)
        shutil.copyfile(self.root / "rollback/lsd.sh", self.lsd)
        for name, absent in (("CarPlayClusterControls.jar", "JAR_ABSENT"), ("CarPlayNavigationPatch.jar", "NAV_JAR_ABSENT")):
            if (self.root / "rollback" / name).exists():
                shutil.copyfile(self.root / "rollback" / name, self.jars / name)
            elif (self.root / "rollback" / absent).exists() and (self.jars / name).exists():
                (self.jars / name).unlink()
        shutil.rmtree(self.root)


# state -> (steps, expected: ok | refusal code)
def build(u, state):
    steps = {
        # known mods: 1. Install all takes them over
        "F1": [u.toolbox_nai],
        "F2": [u.mib_nai],
        "F3": [u.mathsls_install],
        "F4": [u.toolbox_nai, u.mathsls_install],                        # issue #16
        "F4r": [u.toolbox_nai, u.mathsls_install, lambda: drop(u, "lsd.sh.bu", "lsd.shr")],   # lsd.sh rebuilt
        "F5": [u.toolbox_nai, u.mathsls_install, u.mathsls_restore],
        "F6": [u.toolbox_nai, u.mathsls_install, u.mathsls_restore, u.mathsls_install],
        "F6m": [u.mib_nai, u.mathsls_install],
        "F12": [lambda: u.macs_add("NavActiveIgnore.jar"), lambda: u.macs_add("VCAndroidAuto.jar")],
        "F13": [u.toolbox_lsdjxe, u.toolbox_nai, lambda: drop(u, "lsd.sh.bu", "lsd.shr")],
        # MacsInSpace backup copy whose name holds a space (every path is read line by line)
        "F12s": [lambda: u.macs_add("NavActiveIgnore.jar"),
                 lambda: os.replace(u.lsd.parent / "lsd.sh.before_NavActiveIgnore", u.lsd.parent / "lsd.sh.before_Nav Active Ignore")],
        # refused before any write
        "F7": [u.mathsls_install, lambda: (u.root / "stock_first/dio_manager.real").unlink()],
        "F8": [u.toolbox_nai, lambda: append(u.lsd, b"# local edit\n")],
        "F9": [u.mathsls_install, lambda: flip(u.root / "stock_first/dio_manager.real")],
        "F10a": [u.toolbox_nai, lambda: (u.app / "eso/lib/gal_dualscreen").mkdir(parents=True)],
        "F10b": [u.mathsls_install, lambda: u.dummy(u.root / "stock_first/mm-ipod.real", "omonob mm-ipod")],
        "F10c": [u.toolbox_nai, lambda: (u.app / "carplay-route-guidance").mkdir(parents=True)],
        "F14": [u.toolbox_nai, lambda: u.dummy(u.jars / "SomethingElse.jar", "unknown")],
        "F15": [u.mathsls_install, lambda: (u.root / "VERSION").write_bytes(b"V3.2-OMONOB-ENCRYPTED\n")],
        # lsd.sh close to a known one, but not it: LSD_UNKNOWN_LINES (lsd.sh.bu, a factory copy, is there each time)
        "F16": [u.toolbox_nai, lambda: edit(u.lsd, lambda b: b.replace(b"\n", b"\r\n"))],                 # CRLF
        "F17": [u.toolbox_nai, lambda: edit(u.lsd, lambda b: b.replace(NAI_LINE + b"\n", NAI_LINE + b" \n"))],   # trailing space
        "F18": [u.toolbox_nai, lambda: append(u.lsd, b"echo unknown")],                                      # last line, no newline
        "F18m": [u.toolbox_nai, lambda: append(u.lsd, NAI_LINE)],                         # a mod line as last line, no newline
        "F19": [u.toolbox_nai, lambda: edit(u.lsd, lambda b: b.replace(NAI_LINE, b"  " + NAI_LINE))],     # indented
        "F20": [u.toolbox_nai, lambda: edit(u.lsd, lambda b: b.replace(NAI_LINE, NAI_LINE[:-1] + b' -Dx=1"'))],   # extra word
    }
    if state not in steps:
        sys.exit(2)
    for s in steps[state]:
        s()


def drop(u, *names):
    for n in names:
        (u.lsd.parent / n).unlink()


def edit(p, f):
    p.write_bytes(f(p.read_bytes()))


def append(p, data):
    with open(p, "ab") as f:
        f.write(data)


def flip(p):
    b = bytearray(p.read_bytes())
    b[4096] ^= 0xFF
    p.write_bytes(bytes(b))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    build(Unit(sys.argv[1], sys.argv[3]), sys.argv[2])
