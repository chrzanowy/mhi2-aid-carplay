/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.np;

/**
 * Android Auto track events, one line each, in /mnt/ota/pmcp/logs/pmcp-aa-np.log (16 KB, then .1), so that "AA save
 * log" shows whether the stock DSI tells us when an Android Auto session ends (review A176: the AA title is not cleared
 * between sessions). Only lengths and flags, never the title / artist / album text. Log rules (user, 2026-11-28; same
 * as the bridge's pmcp_log_guard.h): written only while the log directory exists (made with one mkdir only when
 * /mnt/ota/pmcp, the installer's directory, exists); this J9 has no free-space call (no File.getUsableSpace), so
 * instead of the 1 MB free check the file and its .1 are capped at 32 KB together, also across starts (the size is
 * read back from the file). Nothing here throws. Java 1.2 clean: StringBuffer, no string concatenation.
 */
final class NpLog {
    static final String LOG = "/mnt/ota/pmcp/logs/pmcp-aa-np.log";
    static final int MAX_BYTES = 16384;      // one file; with the .1 at most 32 KB
    static final long GUARD_MS = 10000L;     // directory check cached this long
    static String logPath = LOG;   // tests
    private static long t0;
    private static long size = -1L;
    private static long guardUntil;
    private static boolean guardOk;
    private static String guardPath;

    private NpLog() {
    }

    /** true = the log's directory exists now (made with one mkdir only when its parent exists); cached GUARD_MS. */
    private static boolean dirReady(long now) {
        String p = logPath;
        if (p == guardPath && now < guardUntil && guardUntil - now <= GUARD_MS) {
            return guardOk;
        }
        if (p != guardPath) {
            size = -1L;
        }
        guardPath = p;
        guardUntil = now + GUARD_MS;
        guardOk = false;
        java.io.File dir = new java.io.File(p).getParentFile();
        if (dir == null) {
            return false;
        }
        if (!dir.isDirectory()) {
            java.io.File parent = dir.getParentFile();
            if (parent == null || !parent.isDirectory()) {
                return false;
            }
            dir.mkdir();
            if (!dir.isDirectory()) {
                return false;
            }
        }
        guardOk = true;
        return true;
    }

    /** event name and up to three numbers (-1 = left out). */
    static synchronized void log(String what, int a, int b, int c) {
        java.io.FileOutputStream f = null;
        try {
            long now = System.currentTimeMillis();
            if (t0 == 0L) {
                t0 = now;
            }
            if (!dirReady(now)) {
                return;
            }
            StringBuffer s = new StringBuffer(80);
            s.append("t_ms=").append(now - t0).append(' ').append(what);
            if (a != -1) {
                s.append(' ').append(a);
            }
            if (b != -1) {
                s.append(' ').append(b);
            }
            if (c != -1) {
                s.append(' ').append(c);
            }
            s.append('\n');
            byte[] line = s.toString().getBytes();
            if (size < 0L) {
                size = new java.io.File(logPath).length();
            }
            if (size + line.length > MAX_BYTES) {
                java.io.File cur = new java.io.File(logPath);
                java.io.File old = new java.io.File(logPath.concat(".1"));
                old.delete();
                cur.renameTo(old);
                cur.delete();
                size = 0L;
            }
            f = new java.io.FileOutputStream(logPath, true);
            f.write(line);
            size += line.length;
        } catch (Throwable x) {
            guardOk = false;   // diagnostics only; look again after GUARD_MS
            size = -1L;
        } finally {
            if (f != null) {
                try {
                    f.close();
                } catch (Throwable x) {
                    // ignore
                }
            }
        }
    }
}
