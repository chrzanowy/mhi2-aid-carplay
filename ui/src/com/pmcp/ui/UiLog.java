/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.ui;

import java.io.File;
import java.io.FileOutputStream;

/**
 * Diagnostic log /mnt/ota/pmcp/logs/pmcp-ui.log (16 KB, then .1). Log rules (user, 2026-11-28; same as the bridge's
 * pmcp_log_guard.h): written only while the log directory exists (made with one mkdir only when /mnt/ota/pmcp, the
 * installer's directory, exists); this J9 has no free-space call (no File.getUsableSpace), so instead of the 1 MB free
 * check the file and its .1 are capped at 32 KB together, also across starts (the size is read back from the file).
 * Never throws.
 */
final class UiLog {
    static final int MAX_BYTES = 16384;      // one file; with the .1 at most 32 KB
    static final long GUARD_MS = 10000L;     // directory check cached this long
    static String path = "/mnt/ota/pmcp/logs/pmcp-ui.log";
    private static long size = -1L;
    private static long guardUntil;
    private static boolean guardOk;
    private static String guardPath;

    private UiLog() {
    }

    /** true = the log's directory exists now (made with one mkdir only when its parent exists); cached GUARD_MS. */
    private static boolean dirReady(long now) {
        String p = path;
        if (p == guardPath && now < guardUntil && guardUntil - now <= GUARD_MS) {
            return guardOk;
        }
        if (p != guardPath) {
            size = -1L;
        }
        guardPath = p;
        guardUntil = now + GUARD_MS;
        guardOk = false;
        File dir = new File(p).getParentFile();
        if (dir == null) {
            return false;
        }
        if (!dir.isDirectory()) {
            File parent = dir.getParentFile();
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

    static synchronized void log(String line) {
        FileOutputStream out = null;
        try {
            if (!dirReady(System.currentTimeMillis())) {
                return;
            }
            byte[] bytes = new StringBuffer(line).append('\n').toString().getBytes("UTF-8");
            if (bytes.length > MAX_BYTES) {
                return;
            }
            if (size < 0L) {
                size = new File(path).length();
            }
            if (size + bytes.length > MAX_BYTES) {
                File cur = new File(path);
                File old = new File(path.concat(".1"));
                old.delete();
                cur.renameTo(old);
                cur.delete();
                size = 0L;
            }
            out = new FileOutputStream(path, true);
            out.write(bytes);
            size += bytes.length;
        } catch (Throwable ignored) {
            guardOk = false;   // diagnostics only; look again after GUARD_MS
            size = -1L;
        } finally {
            if (out != null) {
                try {
                    out.close();
                } catch (Throwable ignored) {
                    // diagnostics only
                }
            }
        }
    }

    static void log(String event, String detail) {
        log(new StringBuffer(event).append(' ').append(detail).toString());
    }

    static void log(String event, Throwable error) {
        log(new StringBuffer(event).append(' ').append(String.valueOf(error)).toString());
    }
}
