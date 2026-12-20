#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""AA gamma: "AID map scale" (user 2026-12-20, contract with the CP session). Host tool, run after patch_reassert.py.

  python3 -I patch_scale.py SRC_DIR

Copies pmcp_scale.c / pmcp_scale.h into src/ and, in gal_hook.c load_environment(), right after the insets are read
(GAL_SECONDARY_INSETS_RIGHT, so DPI and insets are final), scales the DPI by /mnt/persist/pmcp/AID_SCALE_AA (written by the ui settings page: "100"/"90"/"80"
= 138/124/110 for the conf's 138; absent or anything else = 100 %). gal reads it once per start, so a change applies from the next
phone connection. For 90 / 80 the manoeuvre card's place can be set apart: GAL_PMCP_INSETS_90 / GAL_PMCP_INSETS_80
("top,bottom,left,right" in the conf; missing or invalid = the base GAL_SECONDARY_INSETS). The gal wrapper stays as it is (pmcp.sh recognises an earlier AA set by it). One log line:
event=config.aid_scale percent=P source=absent|invalid|file dpi_conf=N dpi=M insets=t,b,l,r
insets_from=base|base(no_key)|base(invalid_key)|step fix=pmcp.
Each replacement must match exactly once.
"""
import pathlib
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent

DPI_OLD = '''    value = getenv("GAL_SECONDARY_INSETS_RIGHT");
    if (value != NULL) g_config.insets_right = (unsigned)strtoul(value, NULL, 0);
'''
DPI_NEW = DPI_OLD + '''    {
        /* pmcp: AID map scale from the ui settings page (pmcp_scale.h); 100 % = the conf's DPI and insets. A smaller
         * step may move the manoeuvre card: GAL_PMCP_INSETS_<percent> (conf) replaces the insets when it is valid. */
        const char *scale_why, *ins_why = "base";
        char ins_key[32];
        unsigned scale_pct = pmcp_scale_percent(&scale_why), dpi_conf = g_config.dpi, ins[4];
        g_config.dpi = pmcp_scale_dpi(g_config.dpi, scale_pct);
        if (scale_pct < 100u) {
            snprintf(ins_key, sizeof ins_key, "GAL_PMCP_INSETS_%u", scale_pct);
            value = getenv(ins_key);
            if (value == NULL || value[0] == 0) ins_why = "base(no_key)";
            else if (!pmcp_scale_insets(value, g_config.width, g_config.height, ins)) ins_why = "base(invalid_key)";
            else {
                g_config.insets_top = ins[0]; g_config.insets_bottom = ins[1];
                g_config.insets_left = ins[2]; g_config.insets_right = ins[3];
                ins_why = "step";
            }
        }
        gal_hook_logf("event=config.aid_scale percent=%u source=%s dpi_conf=%u dpi=%u insets=%u,%u,%u,%u insets_from=%s fix=pmcp",
                      scale_pct, scale_why, dpi_conf, g_config.dpi, g_config.insets_top, g_config.insets_bottom,
                      g_config.insets_left, g_config.insets_right, ins_why);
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
