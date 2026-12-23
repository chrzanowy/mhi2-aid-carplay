/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import java.io.File;
import java.io.FileOutputStream;

/**
 * "AID map scale (Android Auto)": how much map the phone draws for the AID. A lower percent = more map, smaller labels.
 * Flag file /mnt/persist/pmcp/AID_SCALE_AA. CarPlay has no such row: the iPhone keeps its own scale on the cluster
 * whatever physical size it is told (car test 2026-12-23, wired and wireless).
 *
 * File contract (for the reader):
 *  - Exactly one line with the percent number: "100\n", "90\n" or "80\n" (choosing 100 % writes "100").
 *  - 70 % was dropped (too small): "70" is invalid = 100 %.
 *  - Missing file = 100 % (the default). Anything else (other numbers, a directory, unreadable) = 100 % for the reader;
 *    the row shows it as unknown.
 *  - GAL_SECONDARY_DPI = 138 * percent / 100, rounded (90 -> 124, 80 -> 110), from the next phone connection.
 *  - Written like the other flags: staged in AID_SCALE_AA.pmcp-new, synced, renamed over the flag, read back.
 *  - "Remove everything" removes /mnt/persist/pmcp, so a factory unit has no flag left; "Install all" keeps the choice.
 *
 * Reader: AA_SCALE_HOOKS (gal hook sha8, AA set id part 1 of AA_BOOT "gamma-HOOK-FEEDER-CONF"): hook g4 7e1c0eba. Add
 * every later hook pin by appending. The row is never blocked for a missing reader; the saved note then says that the
 * choice takes effect once supported.
 */
final class AidScaleSetting extends Setting {
    static final String[] LABELS = {"100% (default)", "90%", "80%"};
    static final String[] PERCENT = {"100", "90", "80"};
    /** sha8 of gal hook builds that read AID_SCALE_AA (AA set id part 1): g4. Append later hooks. */
    static final String[] AA_SCALE_HOOKS = {"7e1c0eba"};

    private final String persist;
    private final String flag;
    private final String aaBoot;

    AidScaleSetting(String root) {
        persist = new StringBuffer(root).append("/mnt/persist/pmcp").toString();
        flag = new StringBuffer(persist).append("/AID_SCALE_AA").toString();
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
        return listed(AidMapSetting.hook(aaBoot), AA_SCALE_HOOKS);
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
        return "AID map scale (Android Auto)";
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
        return "Saved. Applies from the next phone connection.";
    }

    String select(int i) throws Exception {
        if (i < 0 || i >= LABELS.length) {
            throw new IllegalArgumentException("Unknown choice.");
        }
        String why = blocked(i);
        if (why != null) {
            throw new IllegalStateException(why);
        }
        String tag = new StringBuffer("AID_SCALE_AA ").append(PERCENT[i]).toString();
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
