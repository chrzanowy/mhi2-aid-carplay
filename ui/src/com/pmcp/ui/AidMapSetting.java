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
 *  - Only our supervisor reads the file: with mathsls's supervisor (no /ramdisk/pmcp-most/sup.pid) the row is blocked.
 *  - Android Auto: its own writer (aa-most-feeder) must read the same file (AA session; until then only CarPlay).
 */
final class AidMapSetting extends Setting {
    static final String[] LABELS = {"On", "Off (factory picture)"};

    private final String persist;
    private final String flag;
    private final String supPid;

    AidMapSetting(String root) {
        persist = new StringBuffer(root).append("/mnt/persist/pmcp").toString();
        flag = new StringBuffer(persist).append("/AID_MAP_OFF").toString();
        supPid = new StringBuffer(root).append("/ramdisk/pmcp-most/sup.pid").toString();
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
            if (!new File(supPid).isFile()) {
                return "Needs the pmcp MOST supervisor (not running now).";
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
