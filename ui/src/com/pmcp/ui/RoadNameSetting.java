/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import java.io.File;
import java.io.FileOutputStream;

/**
 * "Road name on AID" (issue #12, 2.2): which road the AID turn-to field shows during CarPlay guidance.
 *  - Current road (the default, as before 2.2) = the file /mnt/persist/pmcp/ROAD_NAME_NEXT is missing.
 *  - Next road = the file exists: the road of the upcoming maneuver, else the current road, else empty.
 *  - The reader is pmcp-rg.jar (rg/lanes/RoadNameMode.java, at most once per second, any error = current road), so it
 *    applies within a second, no restart and no card. Android Auto always shows the current road.
 *  - The flag is staged in ROAD_NAME_NEXT.pmcp-new, renamed over the flag, then read back; nothing is left half-written.
 *  - The restore card and "5. Remove everything" remove /mnt/persist/pmcp, so a factory unit has no flag left.
 */
final class RoadNameSetting extends Setting {
    static final String[] LABELS = {"Current road", "Next road"};
    static final byte[] DATA = {'n', 'e', 'x', 't', '\n'};
    /** The first rg (JAR date, set id part "rg-DATE") that reads ROAD_NAME_NEXT (rg/lanes/RoadNameMode.java). */
    static final String RG_MIN_DATE = "202612152307";

    private final String persist;
    private final String flag;
    private final String bootPath;

    RoadNameSetting(String root) {
        persist = new StringBuffer(root).append("/mnt/persist/pmcp").toString();
        flag = new StringBuffer(persist).append("/ROAD_NAME_NEXT").toString();
        bootPath = new StringBuffer(root).append("/mnt/app/carplaymaps/HMI_BOOT").toString();
    }

    String label() {
        return "Road name on AID";
    }

    int count() {
        return LABELS.length;
    }

    String choice(int i) {
        return LABELS[i];
    }

    int current() {
        try {
            File file = new File(flag);
            if (!file.exists()) {
                return 0;
            }
            return file.isFile() ? 1 : -1;
        } catch (Throwable error) {
            return -1;
        }
    }

    String invalidText() {
        return "Unknown (current road)";
    }

    String blocked(int i) {
        try {
            if (!new File(persist).isDirectory()) {
                return "pmcp is not installed.";
            }
            if (i == 0) {
                return null;
            }
            String boot = SpeedLimitSetting.firstLine(bootPath);
            int space = boot == null ? -1 : boot.indexOf(' ');
            String set = boot == null ? "" : space < 0 ? boot : boot.substring(0, space);
            if (!SpeedLimitSetting.hasPackage(set, "rg")) {
                return "Needs the route guidance package (rg).";
            }
            if (!rgReads(set)) {
                return "Needs route guidance (rg) from pmcp 2.2 or later: Install all from a newer card.";
            }
            return null;
        } catch (Throwable error) {
            UiLog.log("ROAD_NAME_CHECK_FAILED", error);
            return "Cannot read the package state.";
        }
    }

    /** true when the set's rg part is "rg-DATE" with a 12-digit DATE >= RG_MIN_DATE (older rg ignores the flag). */
    static boolean rgReads(String set) {
        return rgAtLeast(set, RG_MIN_DATE);
    }

    /** true when the set's rg part is "rg-DATE" with a 12-digit DATE >= min (shared with AidTimeSetting). */
    static boolean rgAtLeast(String set, String min) {
        int start = 0;
        while (start <= set.length()) {
            int plus = set.indexOf('+', start);
            String part = plus < 0 ? set.substring(start) : set.substring(start, plus);
            if (part.startsWith("rg-")) {
                String date = part.substring(3);
                if (date.length() != 12) {
                    return false;
                }
                for (int k = 0; k < 12; k++) {
                    char c = date.charAt(k);
                    if (c < '0' || c > '9') {
                        return false;
                    }
                }
                return date.compareTo(min) >= 0;
            }
            if (plus < 0) {
                return false;
            }
            start = plus + 1;
        }
        return false;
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
        if (file.isDirectory()) {
            throw new IllegalStateException("Flag path is a directory.");
        }
        if (i == 0) {
            if (file.exists() && !file.delete()) {
                throw new IllegalStateException("Could not save.");
            }
            if (file.exists()) {
                throw new IllegalStateException("Could not save.");
            }
            UiLog.log("ROAD_NAME_CURRENT");
            return "Saved. The AID shows the current road within a second.";
        }
        File staged = new File(new StringBuffer(flag).append(".pmcp-new").toString());
        if (staged.exists() && !staged.delete()) {
            throw new IllegalStateException("Cannot remove the old staged file.");
        }
        boolean renamed = false;
        try {
            FileOutputStream out = new FileOutputStream(staged);
            try {
                out.write(DATA);
                out.getFD().sync();
            } finally {
                out.close();
            }
            if (!SpeedLimitSetting.equalsBytes(SpeedLimitSetting.readSmall(staged, 16), DATA)) {
                throw new IllegalStateException("Staged file did not read back.");
            }
            if (!staged.renameTo(file)) {
                throw new IllegalStateException("Could not save.");
            }
            renamed = true;
        } finally {
            if (!renamed) {
                staged.delete();
            }
        }
        if (!file.isFile() || !SpeedLimitSetting.equalsBytes(SpeedLimitSetting.readSmall(file, 16), DATA)) {
            throw new IllegalStateException("Saved file did not read back.");
        }
        UiLog.log("ROAD_NAME_NEXT");
        return "Saved. The AID shows the next road within a second.";
    }
}
