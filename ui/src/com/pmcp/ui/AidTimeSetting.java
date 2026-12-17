/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import java.io.File;
import java.io.FileOutputStream;

/**
 * "Time on AID" (next RC after 2.2.1): the destination time on the AID during CarPlay guidance.
 *  - Remaining time (the default, as before) = the file /mnt/persist/pmcp/AID_TIME_ARRIVAL is missing.
 *  - Arrival time = the file exists: the car clock plus the phone's remaining time (car time, not the phone's time
 *    zone); without a car clock the AID keeps the remaining time.
 *  - The reader is pmcp-rg.jar (rg/lanes/AidTimeMode.java, at most once per second, any error = remaining time), so it
 *    applies within a second, no restart and no card. Android Auto is unchanged.
 *  - The flag is staged in AID_TIME_ARRIVAL.pmcp-new, renamed over the flag, then read back; nothing is left half-written.
 *  - The restore card and "Remove everything" remove /mnt/persist/pmcp, so a factory unit has no flag left.
 */
final class AidTimeSetting extends Setting {
    static final String[] LABELS = {"Remaining time", "Arrival time"};
    static final byte[] DATA = {'a', 'r', 'r', 'i', 'v', 'a', 'l', '\n'};
    /** The first rg (JAR date, set id part "rg-DATE") that reads AID_TIME_ARRIVAL (rg/lanes/AidTimeMode.java). */
    static final String RG_MIN_DATE = "202612172314";

    private final String persist;
    private final String flag;
    private final String bootPath;

    AidTimeSetting(String root) {
        persist = new StringBuffer(root).append("/mnt/persist/pmcp").toString();
        flag = new StringBuffer(persist).append("/AID_TIME_ARRIVAL").toString();
        bootPath = new StringBuffer(root).append("/mnt/app/carplaymaps/HMI_BOOT").toString();
    }

    String label() {
        return "Time on AID";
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
        return "Unknown (remaining time)";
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
            if (!RoadNameSetting.rgAtLeast(set, RG_MIN_DATE)) {
                return "Needs a newer route guidance (rg): Install all from a newer card.";
            }
            return null;
        } catch (Throwable error) {
            UiLog.log("AID_TIME_CHECK_FAILED", error);
            return "Cannot read the package state.";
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
            UiLog.log("AID_TIME_REMAINING");
            return "Saved. The AID shows the remaining time within a second.";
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
        UiLog.log("AID_TIME_ARRIVAL");
        return "Saved. The AID shows the arrival time (car clock) within a second.";
    }
}
