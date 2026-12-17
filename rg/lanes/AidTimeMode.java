/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.cpmap.rgi;

import java.io.File;

/**
 * pmcp "Time on AID" (next RC after 2.2.1): the AID destination time as the remaining time (the default, as before) or
 * as the arrival time. The settings page row (ui AidTimeSetting) writes FLAG: the file exists = "Arrival time".
 * Read at most once per PERIOD_MS (cached in between); any error reads as "Remaining time" (fail safe).
 *
 * The remaining time does not depend on any time zone, which is why it stays the default: the phone's own ETA is in the
 * phone's time zone. The arrival time is therefore computed in the CAR's time: the car clock the head unit shows
 * (HMI date target, the same object behind the stock ASLTimeAndDateServiceTarget) plus the phone's remaining seconds,
 * rounded to the nearest minute, past midnight wrapped to the next day's hour. The 12/24 h flag follows the system
 * setting exactly as the stock TimeToDestination.setTimeInfo does. No clock (not yet received, unreadable, out of
 * range) = null = the caller keeps the remaining time.
 * The restore card and "Remove everything" remove /mnt/persist/pmcp, so a factory unit has no flag left.
 */
public final class AidTimeMode {
    static final String FLAG = "/mnt/persist/pmcp/AID_TIME_ARRIVAL";
    static final long PERIOD_MS = 1000;
    /** Host tests point this somewhere else (or at null to simulate a read error). */
    static volatile File flag = new File(FLAG);
    private static volatile long readAt = -1;
    private static volatile boolean arrival;
    /** Host tests: how many times the flag was looked at. */
    static volatile long reads;
    /** Host tests only: {hour, minute, second, system time format (-1 = unreadable)} instead of the HMI clock. */
    static volatile int[] testClock;
    /** Host tests only: true = the HMI clock is unavailable even when testClock is null. */
    static volatile boolean testNoClock;

    private AidTimeMode() {
    }

    /** true = show the arrival time. time: the bridge clock (a clock reversal reads again). */
    static boolean arrival(long time) {
        long at = readAt;
        if (at < 0 || time < at || time - at >= PERIOD_MS) {
            boolean value;
            try {
                File f = flag;
                value = f != null && f.isFile();
            } catch (Throwable error) {
                value = false;
            }
            arrival = value;
            readAt = time;
            reads++;
        }
        return arrival;
    }

    /**
     * {hour 0-23, minute 0-59, navigationTimeFormat} of the arrival in car time, or null = keep the remaining time
     * (flag off, no car clock, bad input). remainingSeconds: iAP2 0x5201 key 6, already range-checked by LiveModel.
     */
    static int[] arrivalTime(int remainingSeconds, long time) {
        try {
            if (remainingSeconds < 0 || !arrival(time)) {
                return null;
            }
            int[] clock = carClock();
            if (clock == null) {
                return null;
            }
            long seconds = clock[0] * 3600L + clock[1] * 60L + clock[2] + remainingSeconds;
            int minuteOfDay = (int) (((seconds + 30) / 60) % 1440);
            int format = clock[3] == 0 ? 1 : 0;   // stock: getSystemTimeFormat()==0 -> navigationTimeFormat 1
            return new int[] {minuteOfDay / 60, minuteOfDay % 60, format};
        } catch (Throwable error) {
            return null;
        }
    }

    /** {hour, minute, second, system time format or -1} of the car clock, or null when there is none. */
    static int[] carClock() {
        try {
            int[] fake = testClock;
            if (fake != null) {
                return valid(fake[0], fake[1], fake[2]) ? fake : null;
            }
            if (testNoClock) {
                return null;
            }
            de.vw.mib.asl.internal.system.AslTargetSystemDate date =
                de.vw.mib.asl.internal.system.SystemAccessor.getDateTarget();
            if (date == null) {
                return null;
            }
            org.dsi.ifc.cartimeunitslanguage.ClockTime now = date.getCurrentTime();
            if (now == null) {
                return null;
            }
            int hour = now.hours, minute = now.minutes, second = now.seconds;
            // 00:00:00 is also the empty ClockTime the target holds before the car sent its time: treat it as no clock
            if (!valid(hour, minute, second) || hour == 0 && minute == 0 && second == 0) {
                return null;
            }
            int format = -1;
            try {
                format = date.getConfiguredTimeFormat();   // = datapool 1643 = stock SystemService.getSystemTimeFormat()
            } catch (Throwable error) {
                format = -1;
            }
            return new int[] {hour, minute, second, format};
        } catch (Throwable error) {
            return null;
        }
    }

    private static boolean valid(int hour, int minute, int second) {
        return hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59 && second >= 0 && second <= 59;
    }

    /** Host tests only. */
    static void reset(File file) {
        flag = file;
        readAt = -1;
        arrival = false;
        reads = 0;
        testClock = null;
        testNoClock = false;
    }
}
