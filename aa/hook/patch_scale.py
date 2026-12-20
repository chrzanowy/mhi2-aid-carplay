#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""AA gamma: "AID map scale" (user 2026-12-20, contract with the CP session). Host tool, run after patch_reassert.py.

  python3 -I patch_scale.py SRC_DIR

Copies pmcp_scale.c / pmcp_scale.h into src/ and, in gal_hook.c load_environment(), right after GAL_SECONDARY_DPI is
read, scales the DPI by /mnt/persist/pmcp/AID_SCALE_AA (written by the ui settings page: "100"/"90"/"80"
= 138/124/110 for the conf's 138; absent or anything else = 100 %). gal reads it once per start, so a change applies from the next
phone connection. The gal wrapper stays as it is (pmcp.sh recognises an earlier AA set by it). One log line:
event=config.aid_scale percent=P source=absent|invalid|file dpi_conf=N dpi=M fix=pmcp.
Each replacement must match exactly once.
"""
import pathlib
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent

DPI_OLD = '''    if (value != NULL && strtoul(value, NULL, 0) != 0) g_config.dpi = (unsigned)strtoul(value, NULL, 0);
'''
DPI_NEW = DPI_OLD + '''    {
        /* pmcp: AID map scale from the ui settings page (pmcp_scale.h); 100 % = the conf's DPI */
        const char *scale_why;
        unsigned scale_pct = pmcp_scale_percent(&scale_why), dpi_conf = g_config.dpi;
        g_config.dpi = pmcp_scale_dpi(g_config.dpi, scale_pct);
        gal_hook_logf("event=config.aid_scale percent=%u source=%s dpi_conf=%u dpi=%u fix=pmcp",
                      scale_pct, scale_why, dpi_conf, g_config.dpi);
    }
'''
INC_OLD = '#include "focus_ctl.h"\n'
INC_NEW = INC_OLD + '#include "pmcp_scale.h"\n'


def main():
    src = pathlib.Path(sys.argv[1])
    p = src / "src/gal_hook.c"
    t = p.read_text()
    for old, new in [(DPI_OLD, DPI_NEW), (INC_OLD, INC_NEW)]:
        n = t.count(old)
        if n != 1:
            sys.exit("patch_scale: expected 1 match, found %d: %r" % (n, old[:70]))
        t = t.replace(old, new)
    p.write_text(t)
    for f in ("pmcp_scale.c", "pmcp_scale.h"):
        shutil.copyfile(HERE / f, src / "src" / f)
    print("patch_scale: OK")


if __name__ == "__main__":
    main()
