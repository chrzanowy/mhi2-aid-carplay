/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.cpmap.rgi;

import java.io.File;

/**
 * pmcp issue #12: which road the AID turn-to field shows. The settings page row "Road name on AID" (ui RoadNameSetting)
 * writes FLAG: the file exists = "Next road", missing = "Current road" (the default, the behaviour before #12).
 * Read at most once per PERIOD_MS (cached in between); any error reads as "Current road" (fail safe).
 * The restore card and "Remove everything" remove /mnt/persist/pmcp, so a factory unit has no flag left.
 */
public final class RoadNameMode {
    static final String FLAG = "/mnt/persist/pmcp/ROAD_NAME_NEXT";
    static final long PERIOD_MS = 1000;
    /** Host tests point this somewhere else (or at null to simulate a read error). */
    static volatile File flag = new File(FLAG);
    private static volatile long readAt = -1;
    private static volatile boolean next;
    /** Host tests: how many times the flag was looked at. */
    static volatile long reads;

    private RoadNameMode() {
    }

    /** true = show the upcoming maneuver's road. time: the bridge clock (a clock reversal reads again). */
    static boolean next(long time) {
        long at = readAt;
        if (at < 0 || time < at || time - at >= PERIOD_MS) {
            boolean value;
            try {
                File f = flag;
                value = f != null && f.isFile();
            } catch (Throwable error) {
                value = false;
            }
            next = value;
            readAt = time;
            reads++;
        }
        return next;
    }

    /** Host tests only. */
    static void reset(File file) {
        flag = file;
        readAt = -1;
        next = false;
        reads = 0;
    }
}
