/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import java.io.File;
import java.io.FileOutputStream;

/**
 * The CarPlay row is not on the page since 2026-12-23: in the car the iPhone ignored the physical size, wired and wireless
 * (it keeps the cluster at @2x). Only the Android Auto row is shown (MenuHook.settings); the rest here is unchanged.
 *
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
 * Readers:
 *  - Wired: a capability: /mnt/app/carplaymaps/FEATURES has a line "features ..." whose space-separated names include
 *    "aid-scale" (CP_FEATURE). The CP installer writes it with the layout's verified core.so copies for 90/80 % and
 *    removes it while core.so changes and on restore. No file or no such name = not supported.
 *  - Wireless: a capability, not a version: /mnt/app/wlcp/bt/FLAGS starts with the line "FLAGS 1" and has a line
 *    "feature|aid-scale" (fields split by "|"; WL_FEATURE). No file, another header or no such line = not supported.
 *  - The CarPlay row has a reader when wired OR wireless reads the file (both use the same value).
 *  - AA_SCALE_HOOKS (gal hook sha8, AA set id part 1 of AA_BOOT "gamma-HOOK-FEEDER-CONF"): hook g4 7e1c0eba. Add every
 *    later hook pin by appending. The rows are never blocked for a missing reader (there is no experimental-only row mechanism
 * in the page), so an experimental card can write the flag already; without a known reader the saved note says that
 * it takes effect once supported.
 */
final class AidScaleSetting extends Setting {
    static final String[] LABELS = {"100% (default)", "90%", "80%"};
    static final String[] PERCENT = {"100", "90", "80"};
    /** Name in carplaymaps/FEATURES ("features NAME ...") when the wired CarPlay start reads AID_SCALE_CP. */
    static final String CP_FEATURE = "aid-scale";
    /** Feature name in wlcp/bt/FLAGS ("feature|NAME") of WL builds whose airplayd reads AID_SCALE_CP. */
    static final String WL_FEATURE = "aid-scale";
    /** sha8 of gal hook builds that read AID_SCALE_AA (AA set id part 1): g4. Append later hooks. */
    static final String[] AA_SCALE_HOOKS = {"7e1c0eba"};

    private final boolean carplay;
    private final String persist;
    private final String flag;
    private final String cpFeatures;
    private final String wlFlags;
    private final String aaBoot;

    AidScaleSetting(String root, boolean carplay) {
        this.carplay = carplay;
        persist = new StringBuffer(root).append("/mnt/persist/pmcp").toString();
        flag = new StringBuffer(persist).append(carplay ? "/AID_SCALE_CP" : "/AID_SCALE_AA").toString();
        cpFeatures = new StringBuffer(root).append("/mnt/app/carplaymaps/FEATURES").toString();
        wlFlags = new StringBuffer(root).append("/mnt/app/wlcp/bt/FLAGS").toString();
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

    /**
     * true when the WL flags file at path (at most 4 KB) starts with the line "FLAGS 1" and has a line that equals
     * "feature|" + name (fields split by "|"). No file, another header or no such line = false.
     */
    static boolean wlFeature(String path, String name) {
        byte[] data = SpeedLimitSetting.readSmall(new File(path), 4096);
        if (data == null) {
            return false;
        }
        String text;
        try {
            text = new String(data, "ISO-8859-1");
        } catch (Throwable error) {
            return false;
        }
        String want = new StringBuffer("feature|").append(name).toString();
        int start = 0;
        int n = 0;
        while (start < text.length()) {
            int end = text.indexOf('\n', start);
            if (end < 0) {
                end = text.length();
            }
            String line = text.substring(start, end);
            if (n == 0 && !"FLAGS 1".equals(line)) {
                return false;
            }
            if (n > 0 && want.equals(line)) {
                return true;
            }
            n++;
            start = end + 1;
        }
        return false;
    }

    /**
     * true when the CP features file at path (at most 4 KB) has a line whose first word is "features" and whose other
     * words (split by spaces or tabs, a trailing CR dropped) include name. No file or no such line = false.
     */
    static boolean cpFeature(String path, String name) {
        byte[] data = SpeedLimitSetting.readSmall(new File(path), 4096);
        if (data == null) {
            return false;
        }
        String text;
        try {
            text = new String(data, "ISO-8859-1");
        } catch (Throwable error) {
            return false;
        }
        int start = 0;
        while (start < text.length()) {
            int end = text.indexOf('\n', start);
            if (end < 0) {
                end = text.length();
            }
            String line = text.substring(start, end);
            if (line.endsWith("\r")) {
                line = line.substring(0, line.length() - 1);
            }
            java.util.StringTokenizer words = new java.util.StringTokenizer(line, " \t");
            if (words.hasMoreTokens() && "features".equals(words.nextToken())) {
                while (words.hasMoreTokens()) {
                    if (name.equals(words.nextToken())) {
                        return true;
                    }
                }
            }
            start = end + 1;
        }
        return false;
    }

    /** true when an installed component is known to read this row's file. */
    boolean readerPresent() {
        if (!carplay) {
            return listed(AidMapSetting.hook(aaBoot), AA_SCALE_HOOKS);
        }
        if (cpFeature(cpFeatures, CP_FEATURE)) {
            return true;
        }
        return wlFeature(wlFlags, WL_FEATURE);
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
