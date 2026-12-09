# SPDX-License-Identifier: GPL-3.0-or-later
"""The WL bundle: what the wireless CarPlay project (WL) hands to this installer (docs 33 §2.1; user 2026-12-09: one
installer for CP + AA + WL, released by this project). Host tool, used by build_sd.py; no file of the bundle is ever run here.

Format, version 1: one uncompressed tar (ustar or pax), regular files only, plus a text member MANIFEST:

    wl-bundle 1
    version YYYYMMDDHHMM
    commit <40 hex: the WL source commit the files were built from>
    file <sha256> <size> <path>          one line per other member, each member exactly once

Members (paths: ASCII letters, digits, ".", "_", "-", "/"; relative; no "..", no "." or empty part):
    wlcp/wlcp.sh            WL's sub-installer (required). It finds its own files from its path: the whole wlcp/ tree
                            goes to the card as it is, under pmcp/payload/wlcp/.
    wlcp/...                its payload, self test file, ...
    jar/pmcp-wl.jar         the WL HMI hook (required): the Java package wl of this installer's set.
    NOTICE/...              licence and attribution texts (at least one file): copied to pmcp/notice/wl/.
Nothing else. The bundle's own sha256 and size are pinned in build_sd.py (WL_BUNDLE_PIN); every member is checked
against MANIFEST. Any deviation stops the build.
"""
import hashlib
import io
import re
import tarfile

MAX_BYTES = 64 * 1024 * 1024
_PATH = re.compile(r"^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$")


class BundleError(Exception):
    pass


def _sha(data):
    return hashlib.sha256(data).hexdigest()


def _path_ok(p):
    return bool(_PATH.match(p)) and all(part not in (".", "..") for part in p.split("/"))


def load(data, want_sha, want_size):
    """bytes of the tar -> {"version", "commit", "files": {path: bytes}} (MANIFEST not included). Raises BundleError."""
    if len(data) != want_size or _sha(data) != want_sha:
        raise BundleError("bundle pin mismatch: size=%d sha256=%s" % (len(data), _sha(data)))
    if len(data) > MAX_BYTES:
        raise BundleError("bundle larger than %d bytes" % MAX_BYTES)
    members = {}
    try:
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:") as tar:
            for m in tar.getmembers():
                if not m.isreg():
                    raise BundleError("not a regular file: %s" % m.name)
                if not _path_ok(m.name):
                    raise BundleError("bad member path: %r" % m.name)
                if m.name in members:
                    raise BundleError("member twice: %s" % m.name)
                f = tar.extractfile(m)
                members[m.name] = f.read() if f else b""
    except tarfile.TarError as e:
        raise BundleError("not an uncompressed tar: %s" % e)
    if "MANIFEST" not in members:
        raise BundleError("no MANIFEST")
    try:
        lines = members.pop("MANIFEST").decode("ascii").split("\n")
    except UnicodeDecodeError:
        raise BundleError("MANIFEST is not ASCII")
    if lines and lines[-1] == "":
        lines.pop()
    if len(lines) < 3 or lines[0] != "wl-bundle 1":
        raise BundleError("MANIFEST: first line must be 'wl-bundle 1'")
    m = re.match(r"^version (\d{12})$", lines[1])
    if not m:
        raise BundleError("MANIFEST: second line must be 'version YYYYMMDDHHMM'")
    version = m.group(1)
    m = re.match(r"^commit ([0-9a-f]{40})$", lines[2])
    if not m:
        raise BundleError("MANIFEST: third line must be 'commit <40 hex>'")
    commit = m.group(1)
    listed = {}
    for line in lines[3:]:
        m = re.match(r"^file ([0-9a-f]{64}) (\d+) (\S+)$", line)
        if not m:
            raise BundleError("MANIFEST: bad line %r" % line)
        h, size, path = m.group(1), int(m.group(2)), m.group(3)
        if path in listed:
            raise BundleError("MANIFEST: listed twice: %s" % path)
        listed[path] = (h, size)
    if set(listed) != set(members):
        raise BundleError("MANIFEST and members differ: only listed %s, only in tar %s"
                          % (sorted(set(listed) - set(members)), sorted(set(members) - set(listed))))
    for path, (h, size) in listed.items():
        if len(members[path]) != size or _sha(members[path]) != h:
            raise BundleError("member does not match MANIFEST: %s" % path)
        if not (path.startswith("wlcp/") or path.startswith("NOTICE/") or path == "jar/pmcp-wl.jar"):
            raise BundleError("member outside wlcp/, NOTICE/, jar/pmcp-wl.jar: %s" % path)
    for need in ("wlcp/wlcp.sh", "jar/pmcp-wl.jar"):
        if need not in members:
            raise BundleError("missing %s" % need)
    if not any(p.startswith("NOTICE/") for p in members):
        raise BundleError("no NOTICE/ file")
    return {"version": version, "commit": commit, "files": members}


def make(version, commit, files):
    """Test helper and reference writer: {path: bytes} -> tar bytes with MANIFEST (deterministic)."""
    lines = ["wl-bundle 1", "version " + version, "commit " + commit]
    for path in sorted(files):
        lines.append("file %s %d %s" % (_sha(files[path]), len(files[path]), path))
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:", format=tarfile.USTAR_FORMAT) as tar:
        for path, data in [("MANIFEST", ("\n".join(lines) + "\n").encode("ascii"))] + sorted(files.items()):
            info = tarfile.TarInfo(path)
            info.size = len(data)
            info.mtime = 0
            info.mode = 0o755 if path.endswith(".sh") else 0o644
            tar.addfile(info, io.BytesIO(data))
    return out.getvalue()
