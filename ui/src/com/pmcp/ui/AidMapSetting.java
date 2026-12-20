/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import java.io.File;
import java.io.FileOutputStream;

/**
 * "Navigation map on AID": the switch the MOST supervisor v1 (bridge/src/pmcp_most_sup.c) reads every 0.5 s.
 *  - Off = the file /mnt/persist/pmcp/AID_MAP_OFF exists: the supervisor never takes the AID channel, and gives it back
 *    at once when it holds it (the AID shows the factory picture). On = the file is missing (the default).
 *  - Applies at once (no restart, no card); the restore card and "5. Remove everything" remove /mnt/persist/pmcp, so a
 *    factory unit has no switch left.
 *  - Android Auto: aa-most-feeder v23 (202612091900) and later read the same file (start of each session, then every
 *    0.5 s) and give the channel back the same way (AA 331ed5e).
 *  - The row works when a reader is there: our supervisor runs (/ramdisk/pmcp-most/sup.pid; not with mathsls's), or the
 *    installed Android Auto set (carplaymaps/aa/AA_BOOT gamma-HOOK-FEEDER-CONF) has a feeder that reads the file
 *    (AA_FLAG_FEEDERS: add every later feeder pin). Otherwise it is blocked.
 */
final class AidMapSetting extends Setting {
    static final String[] LABELS = {"On", "Off (factory picture)"};
    /** sha8 of feeder builds that read AID_MAP_OFF (AA set id part 2). */
    static final String[] AA_FLAG_FEEDERS = {"2b28911f"};

    private final String persist;
    private final String flag;
    private final String supPid;
    private final String aaBoot;

    AidMapSetting(String root) {
        persist = new StringBuffer(root).append("/mnt/persist/pmcp").toString();
        flag = new StringBuffer(persist).append("/AID_MAP_OFF").toString();
        supPid = new StringBuffer(root).append("/ramdisk/pmcp-most/sup.pid").toString();
        aaBoot = new StringBuffer(root).append("/mnt/app/carplaymaps/aa/AA_BOOT").toString();
    }

    /** The feeder sha8 of the installed AA set (AA_BOOT "gamma-HOOK-FEEDER-CONF"), or null. */
    static String feeder(String aaBootPath) {
        String set = SpeedLimitSetting.firstLine(aaBootPath);
        if (set == null || !set.startsWith("gamma-")) {
            return null;
        }
        int a = set.indexOf('-');
        int b = set.indexOf('-', a + 1);
        int c = set.indexOf('-', b + 1);
        if (b < 0 || c < 0) {
            return null;
        }
        return set.substring(b + 1, c);
    }

    /** The hook sha8 of the installed AA set (AA_BOOT "gamma-HOOK-FEEDER-CONF", part 1), or null. */
    static String hook(String aaBootPath) {
        String set = SpeedLimitSetting.firstLine(aaBootPath);
        if (set == null || !set.startsWith("gamma-")) {
            return null;
        }
        int a = set.indexOf('-');
        int b = set.indexOf('-', a + 1);
        int c = b < 0 ? -1 : set.indexOf('-', b + 1);
        if (b < 0 || c < 0 || b == a + 1) {
            return null;
        }
        return set.substring(a + 1, b);
    }

    /** true when the installed AA set's feeder reads AID_MAP_OFF. */
    boolean aaReads() {
        return AidScaleSetting.listed(feeder(aaBoot), AA_FLAG_FEEDERS);
    }

    String label() {
        return "Navigation map on AID";
    }

    int count() {
        return LABELS.length;
    }

    String choice(int i) {
        return LABELS[i];
    }

    int current() {
        try {
            return new File(flag).exists() ? 1 : 0;
        } catch (Throwable error) {
            return -1;
        }
    }

    String invalidText() {
        return "Unknown";
    }

    String blocked(int i) {
        try {
            if (!new File(persist).isDirectory()) {
                return "pmcp is not installed.";
            }
            if (!new File(supPid).isFile() && !aaReads()) {
                return "Needs the pmcp MOST supervisor or Android Auto feeder v23+ (neither here now).";
            }
            return null;
        } catch (Throwable error) {
            UiLog.log("AID_MAP_CHECK_FAILED", error);
            return "Cannot read the switch.";
        }
    }

    String hint() {
        return null;
    }

    String select(int i) throws Exception {
        if (i < 0 || i >= LABELS.length) {
            throw new IllegalArgumentException("Unknown choice.");
        }
        String why = blocked(i);
        if (why != null) {
            throw new IllegalStateException(why);
        }
        File file = new File(flag);
        if (i == 1) {
            if (!file.exists()) {
                FileOutputStream out = new FileOutputStream(file);
                try {
                    out.getFD().sync();
                } finally {
                    out.close();
                }
            }
            if (!file.isFile()) {
                throw new IllegalStateException("Could not save.");
            }
            UiLog.log("AID_MAP_OFF");
            return "Saved. The AID shows the factory picture now.";
        }
        if (file.exists() && !file.delete()) {
            throw new IllegalStateException("Could not save.");
        }
        if (file.exists()) {
            throw new IllegalStateException("Could not save.");
        }
        UiLog.log("AID_MAP_ON");
        return "Saved. The phone map returns to the AID within a few seconds.";
    }
}
