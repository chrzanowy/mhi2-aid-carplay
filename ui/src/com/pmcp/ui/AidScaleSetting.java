/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import java.io.File;
import java.io.FileOutputStream;

/**
 * "AID map scale (CarPlay)" and "AID map scale (Android Auto)": how much map the phone draws for the AID. A lower
 * percent = more map, smaller labels. Two rows, one flag file each:
 *  - CarPlay: /mnt/persist/pmcp/AID_SCALE_CP, one file for wired AND wireless CarPlay (both use the same value).
 *  - Android Auto: /mnt/persist/pmcp/AID_SCALE_AA.
 *
 * File contract (for the readers):
 *  - Exactly one line with the percent number: "100\n", "90\n" or "80\n" (choosing 100 % writes "100").
 *  - 70 % was dropped (too small): "70" is invalid = 100 %.
 *  - Missing file = 100 % (the default, today's values). Anything else (other numbers, a directory, unreadable) = 100 %
 *    for the readers; the row shows it as unknown.
 *  - CarPlay: physical display size sent to the phone = 240x144 mm * 100 / percent
 *    (90 -> 267x160 mm, 80 -> 300x180 mm); wired (core.so) and wireless (airplayd) alike.
 *  - Android Auto: GAL_SECONDARY_DPI = 138 * percent / 100, rounded (90 -> 124, 80 -> 110).
 *  - Applies from the next phone connection (wireless may need the next unit start). The UI only writes the file.
 *  - Written like the other flags: staged in AID_SCALE_xx.pmcp-new, synced, renamed over the flag, read back.
 *  - The restore card and "Remove everything" remove /mnt/persist/pmcp, so a factory unit has no flag left.
 *
 * Readers: CP_WIRED_READERS (PMCP_VERSION lines of CP cores that read AID_SCALE_CP), WL_READERS (WL versions from
 * wlcp/bt/INSTALLED "version X") and AA_SCALE_FEEDERS (feeder sha8, AA set id part 2) are EMPTY until a reader ships:
 * add every later pin. The rows are never blocked for a missing reader (there is no experimental-only row mechanism
 * in the page), so an experimental card can write the flag already; without a known reader the saved note says that
 * it takes effect once supported.
 */
final class AidScaleSetting extends Setting {
    static final String[] LABELS = {"100% (default)", "90%", "80%"};
    static final String[] PERCENT = {"100", "90", "80"};
    /** PMCP_VERSION first lines of CP builds whose core.so reads AID_SCALE_CP (none yet). */
    static final String[] CP_WIRED_READERS = {};
    /** WL versions (wlcp/bt/INSTALLED "version X") whose airplayd reads AID_SCALE_CP (none yet). */
    static final String[] WL_READERS = {};
    /** sha8 of feeder builds that read AID_SCALE_AA (AA set id part 2; none yet). */
    static final String[] AA_SCALE_FEEDERS = {};

    private final boolean carplay;
    private final String persist;
    private final String flag;
    private final String cpVersion;
    private final String wlInstalled;
    private final String aaBoot;

    AidScaleSetting(String root, boolean carplay) {
        this.carplay = carplay;
        persist = new StringBuffer(root).append("/mnt/persist/pmcp").toString();
        flag = new StringBuffer(persist).append(carplay ? "/AID_SCALE_CP" : "/AID_SCALE_AA").toString();
        cpVersion = new StringBuffer(root).append("/mnt/app/carplaymaps/PMCP_VERSION").toString();
        wlInstalled = new StringBuffer(root).append("/mnt/app/wlcp/bt/INSTALLED").toString();
        aaBoot = new StringBuffer(root).append("/mnt/app/carplaymaps/aa/AA_BOOT").toString();
    }

    static boolean listed(String value, String[] list) {
        if (value == null) {
            return false;
        }
        for (int k = 0; k < list.length; k++) {
            if (list[k].equals(value)) {
                return true;
            }
        }
        return false;
    }

    /** true when an installed component is known to read this row's file. */
    boolean readerPresent() {
        if (!carplay) {
            return listed(AidMapSetting.feeder(aaBoot), AA_SCALE_FEEDERS);
        }
        if (listed(SpeedLimitSetting.firstLine(cpVersion), CP_WIRED_READERS)) {
            return true;
        }
        String wl = SpeedLimitSetting.firstLine(wlInstalled);
        return wl != null && wl.startsWith("version ") && listed(wl.substring(8).trim(), WL_READERS);
    }

    static byte[] data(int i) {
        String text = new StringBuffer(PERCENT[i]).append('\n').toString();
        byte[] out = new byte[text.length()];
        for (int k = 0; k < out.length; k++) {
            out[k] = (byte) text.charAt(k);
        }
        return out;
    }

    String label() {
        return carplay ? "AID map scale (CarPlay)" : "AID map scale (Android Auto)";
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
            if (!file.isFile()) {
                return -1;
            }
            byte[] got = SpeedLimitSetting.readSmall(file, 16);
            for (int i = 0; i < PERCENT.length; i++) {
                if (SpeedLimitSetting.equalsBytes(got, data(i))) {
                    return i;
                }
            }
            return -1;
        } catch (Throwable error) {
            return -1;
        }
    }

    String invalidText() {
        return "Unknown (100%)";
    }

    String blocked(int i) {
        try {
            if (!new File(persist).isDirectory()) {
                return "pmcp is not installed.";
            }
            return null;
        } catch (Throwable error) {
            UiLog.log("AID_SCALE_CHECK_FAILED", error);
            return "Cannot read the switch.";
        }
    }

    String hint() {
        return null;
    }

    private String saved() {
        if (!readerPresent()) {
            return "Saved. Takes effect once supported (no installed part reads it yet).";
        }
        return carplay ? "Saved. Applies from the next phone connection (wireless: maybe from the next unit start)."
                : "Saved. Applies from the next phone connection.";
    }

    String select(int i) throws Exception {
        if (i < 0 || i >= LABELS.length) {
            throw new IllegalArgumentException("Unknown choice.");
        }
        String why = blocked(i);
        if (why != null) {
            throw new IllegalStateException(why);
        }
        String tag = new StringBuffer(carplay ? "AID_SCALE_CP " : "AID_SCALE_AA ").append(PERCENT[i]).toString();
        File file = new File(flag);
        if (file.isDirectory()) {
            throw new IllegalStateException("Flag path is a directory.");
        }
        byte[] data = data(i);
        File staged = new File(new StringBuffer(flag).append(".pmcp-new").toString());
        if (staged.exists() && !staged.delete()) {
            throw new IllegalStateException("Cannot remove the old staged file.");
        }
        boolean renamed = false;
        try {
            FileOutputStream out = new FileOutputStream(staged);
            try {
                out.write(data);
                out.getFD().sync();
            } finally {
                out.close();
            }
            if (!SpeedLimitSetting.equalsBytes(SpeedLimitSetting.readSmall(staged, 16), data)) {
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
        if (!file.isFile() || !SpeedLimitSetting.equalsBytes(SpeedLimitSetting.readSmall(file, 16), data)) {
            throw new IllegalStateException("Saved file did not read back.");
        }
        UiLog.log(tag);
        return saved();
    }
}
