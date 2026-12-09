# SPDX-License-Identifier: GPL-3.0-or-later
"""Host tests of installer/wl_bundle.py. Usage: python3 -I installer/test/test_wl_bundle.py
Prints "WL BUNDLE TESTS: N ok, M failed"; exit status 1 on any failure."""
import hashlib
import importlib.util
import io
import pathlib
import sys
import tarfile

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("wl_bundle", HERE.parent / "wl_bundle.py")
W = importlib.util.module_from_spec(spec)
spec.loader.exec_module(W)

OK = BAD = 0


def ok(cond, what):
    global OK, BAD
    if cond:
        OK += 1
        print("ok     " + what)
    else:
        BAD += 1
        print("FAILED " + what)


def sha(b):
    return hashlib.sha256(b).hexdigest()


COMMIT = "0123456789abcdef0123456789abcdef01234567"
GOOD = {"wlcp/wlcp.sh": b"#!/bin/ksh\necho hi\n", "wlcp/payload/bt/wlcpd": b"\x7fELF" + b"x" * 100,
        "wlcp/bin/selftest.bin": bytes(range(256)), "jar/pmcp-wl.jar": b"PK\x03\x04jar",
        "NOTICE/LICENSE": b"GPL-3.0\n", "NOTICE/UxPlay-LGPL.txt": b"LGPL\n"}


def load(data):
    return W.load(data, sha(data), len(data))


def err(data):
    try:
        load(data)
        return None
    except W.BundleError as e:
        return str(e)


def raw_tar(entries, manifest=None):
    """entries: [(name, bytes or None for a symlink)] -> tar; manifest text added first when given."""
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:", format=tarfile.USTAR_FORMAT) as tar:
        if manifest is not None:
            d = manifest.encode()
            i = tarfile.TarInfo("MANIFEST"); i.size = len(d); tar.addfile(i, io.BytesIO(d))
        for name, data in entries:
            i = tarfile.TarInfo(name)
            if data is None:
                i.type = tarfile.SYMTYPE; i.linkname = "/etc/passwd"; tar.addfile(i)
            else:
                i.size = len(data); tar.addfile(i, io.BytesIO(data))
    return out.getvalue()


def manifest_for(files, version="202612091200"):
    return "wl-bundle 1\nversion %s\ncommit %s\n" % (version, COMMIT) + "".join(
        "file %s %d %s\n" % (sha(d), len(d), p) for p, d in sorted(files.items()))


b = W.make("202612091200", COMMIT, GOOD)
r = load(b)
ok(r["version"] == "202612091200" and r["commit"] == COMMIT, "good bundle: version and commit")
ok(r["files"] == GOOD, "good bundle: every file back, MANIFEST not among them")
ok(W.make("202612091200", COMMIT, GOOD) == b, "make is deterministic")
try:
    W.load(b, sha(b), len(b) + 1)
    ok(False, "pin size mismatch refused")
except W.BundleError:
    ok(True, "pin size mismatch refused")
try:
    W.load(b, "0" * 64, len(b))
    ok(False, "pin sha mismatch refused")
except W.BundleError:
    ok(True, "pin sha mismatch refused")

for name, files, man, want in [
    ("no wlcp.sh", {k: v for k, v in GOOD.items() if k != "wlcp/wlcp.sh"}, None, "missing wlcp/wlcp.sh"),
    ("no jar", {k: v for k, v in GOOD.items() if k != "jar/pmcp-wl.jar"}, None, "missing jar/pmcp-wl.jar"),
    ("no NOTICE", {k: v for k, v in GOOD.items() if not k.startswith("NOTICE/")}, None, "no NOTICE/"),
    ("stray file", dict(GOOD, **{"etc/x": b"1"}), None, "outside"),
    ("other jar", dict(GOOD, **{"jar/other.jar": b"1"}), None, "outside"),
]:
    e = err(W.make("202612091200", COMMIT, files))
    ok(e is not None and want in e, "refused: %s (%s)" % (name, e))

ents = sorted(GOOD.items())
ok("not a regular file" in (err(raw_tar(ents + [("wlcp/link", None)], manifest_for(GOOD))) or ""), "refused: symlink member")
ok("bad member path" in (err(raw_tar(ents + [("../x", b"1")], manifest_for(GOOD))) or ""), "refused: .. path")
ok("bad member path" in (err(raw_tar(ents + [("/abs", b"1")], manifest_for(GOOD))) or ""), "refused: absolute path")
ok("bad member path" in (err(raw_tar(ents + [("wlcp/./x", b"1")], manifest_for(GOOD))) or ""), "refused: . part")
ok("member twice" in (err(raw_tar(ents + [("wlcp/wlcp.sh", b"2")], manifest_for(GOOD))) or ""), "refused: member twice")
ok("no MANIFEST" in (err(raw_tar(ents)) or ""), "refused: no MANIFEST")
ok("differ" in (err(raw_tar(ents + [("wlcp/extra", b"1")], manifest_for(GOOD))) or ""), "refused: unlisted member")
ok("differ" in (err(raw_tar(ents[1:], manifest_for(GOOD))) or ""), "refused: listed but missing")
bad = dict(GOOD); bad["wlcp/wlcp.sh"] = b"changed"
ok("does not match" in (err(raw_tar(sorted(bad.items()), manifest_for(GOOD))) or ""), "refused: member changed")
ok("first line" in (err(raw_tar(ents, "wl-bundle 2\n" + manifest_for(GOOD).split("\n", 1)[1])) or ""), "refused: format 2")
ok("version" in (err(raw_tar(ents, manifest_for(GOOD, "2026120912"))) or ""), "refused: short version")
ok("commit" in (err(raw_tar(ents, manifest_for(GOOD).replace(COMMIT, "abc"))) or ""), "refused: short commit")
ok("listed twice" in (err(raw_tar(ents, manifest_for(GOOD) + "file %s %d wlcp/wlcp.sh\n" % (sha(GOOD["wlcp/wlcp.sh"]), len(GOOD["wlcp/wlcp.sh"])))) or ""),
   "refused: listed twice")
import gzip
gz = gzip.compress(b)
ok("not an uncompressed tar" in (err(gz) or ""), "refused: compressed")

print("WL BUNDLE TESTS: %d ok, %d failed" % (OK, BAD))
sys.exit(1 if BAD else 0)
