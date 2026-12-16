/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.cpmap.rgi;

/**
 * pmcp 2.2 (user 2026-12-16: CarPlay logs go to persistent storage, not RAM): a change log of the route-guidance
 * bridge's state next to the RAM status files (adapter-status.txt, guidance-evidence.txt, which stay as they are).
 * LiveBridge.status() (the bridge's own thread, once a second; never the HMI thread) hands over two strings:
 *  - key: states (mode, context, phone, source wired/wl/aa, error, feed fatal, guiding, lanes present, road present);
 *  - counters: failures, feed errors/recoveries, evidence rejects, not applied, source changes, route clears.
 * A changed key is one line at most every MIN_GAP_MS; counters alone at most every COUNTER_GAP_MS; in between the
 * newest state waits for the next call (coalesced). Flash wear: at most STATE_LINES state lines per WINDOW_MS; a key
 * that keeps flipping beyond that waits for the next window, whose line carries "flaps=N" (changes not written). Ids, states and counts only: never a road name, destination or
 * any other text the phone sent.
 * File /mnt/ota/pmcp/logs/pmcp-rg.log, MAX_BYTES then one older .1 (as pmcp-kombi-view.log, rg/kv KombiView): written
 * only while the log directory exists (one mkdir only when /mnt/ota/pmcp, the installer's directory, exists; checked
 * at most every GUARD_MS). Nothing here throws.
 */
public final class RgLog {
    static final String LOG = "/mnt/ota/pmcp/logs/pmcp-rg.log";
    static final int MAX_BYTES = 16384;      // one file; with the .1 at most 32 KB
    static final long GUARD_MS = 10000L;
    static final long MIN_GAP_MS = 1000L;
    static final long COUNTER_GAP_MS = 60000L;
    static final int STATE_LINES = 6;        // state lines per window
    static final long WINDOW_MS = 60000L;
    static String logPath = LOG;   // tests
    private static String lastKey, lastCounters, seenKey;
    private static long windowAt = -1L, windowLines, flaps;
    private static long lastAt = -1L, t0, size = -1L, guardUntil;
    private static boolean guardOk;
    private static String guardPath;
    static long lines;             // tests: lines written

    private RgLog() {}

    /** time: the bridge clock (rate limit; a clock reversal logs at once). */
    static synchronized void update(long time, String key, String counters) {
        try {
            if (key == null) key = "";
            if (counters == null) counters = "";
            boolean seenChange = !key.equals(seenKey);
            seenKey = key;
            // every change while the window's budget is spent counts, also one back to the last written state
            if (seenChange && windowLines >= STATE_LINES && windowAt >= 0L && time >= windowAt && time - windowAt < WINDOW_MS) flaps++;
            boolean keyChanged = !key.equals(lastKey);
            if (!keyChanged && counters.equals(lastCounters)) return;
            if (lastAt >= 0L && time >= lastAt && time - lastAt < (keyChanged ? MIN_GAP_MS : COUNTER_GAP_MS)) return;
            if (keyChanged) {
                if (windowAt < 0L || time < windowAt || time - windowAt >= WINDOW_MS) { windowAt = time; windowLines = 0L; }
                if (windowLines >= STATE_LINES) return;
                windowLines++;
            }
            lastKey = key; lastCounters = counters; lastAt = time;
            StringBuffer b = new StringBuffer(key.length() + counters.length() + 20).append(key).append(" | ").append(counters);
            if (flaps > 0L) { b.append(" flaps=").append(flaps); flaps = 0L; }
            write(b.toString());
        } catch (Throwable x) {
        }
    }

    /** Host tests only. */
    static synchronized void reset(String path) {
        logPath = path; lastKey = null; lastCounters = null; seenKey = null; lastAt = -1L; t0 = 0L; size = -1L;
        windowAt = -1L; windowLines = 0L; flaps = 0L;
        guardUntil = 0L; guardOk = false; guardPath = null; lines = 0L;
    }

    private static boolean dirReady(long now) {
        String p = logPath;
        if (p == guardPath && now < guardUntil && guardUntil - now <= GUARD_MS) return guardOk;
        if (p != guardPath) size = -1L;
        guardPath = p;
        guardUntil = now + GUARD_MS;
        guardOk = false;
        java.io.File dir = new java.io.File(p).getParentFile();
        if (dir == null) return false;
        if (!dir.isDirectory()) {
            java.io.File parent = dir.getParentFile();
            if (parent == null || !parent.isDirectory()) return false;
            dir.mkdir();
            if (!dir.isDirectory()) return false;
        }
        guardOk = true;
        return true;
    }

    private static void write(String text) {
        java.io.FileOutputStream f = null;
        try {
            long now = System.currentTimeMillis();
            if (t0 == 0L) t0 = now;
            if (!dirReady(now)) return;
            byte[] line = new StringBuffer(text.length() + 48).append("t_ms=").append(now - t0).append(" wall_ms=").append(now)
                .append(' ').append(text).append('\n').toString().getBytes("US-ASCII");
            if (size < 0L) size = new java.io.File(logPath).length();
            if (size + line.length > MAX_BYTES) {
                java.io.File cur = new java.io.File(logPath), old = new java.io.File(logPath.concat(".1"));
                old.delete();
                cur.renameTo(old);
                cur.delete();
                size = 0L;
            }
            f = new java.io.FileOutputStream(logPath, true);
            f.write(line);
            size += line.length;
            lines++;
        } catch (Throwable x) {
            guardOk = false;   // diagnostics only; look again after GUARD_MS
            size = -1L;
        } finally {
            if (f != null) try { f.close(); } catch (Throwable x) { }
        }
    }
}
