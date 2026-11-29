/* SPDX-License-Identifier: GPL-3.0-or-later */
package com.pmcp.kv;

/**
 * Which view the AID shows (A165/A166: AA 1.1 shows road, lanes, distance and ETA only while the AID does not show the
 * map, because Google Maps draws them in the map picture). Three stock entry points call in (rg/patcher/PatchKombiView,
 * every call guarded):
 *   ChangeDataRate.dsiKOMOGfxStreamSinkUpdateDataRate(rate, valid)  MOST stream-sink data rate from the cluster:
 *                                                                    0 off, 1 reduced, 2 full (= map view, inferred)
 *   MapViewerKombiNotifierModel.notifyKombiMapVisible/Invisible     datapool 1110045 as the VW map viewer reports it
 *   ActiveRgType.setGetProperty(entity)                              the cluster's own ActiveRgType request
 * Each call is one line in /mnt/ota/pmcp/logs/pmcp-kombi-view.log (16 KB, then .1), so a drive shows which of them
 * follows the driver's view switches. Log rules (user, 2026-11-28; same as the bridge's pmcp_log_guard.h): written only
 * while the log directory exists (made with one mkdir only when /mnt/ota/pmcp, the installer's directory, exists);
 * this J9 has no free-space call (no File.getUsableSpace), so instead of the 1 MB free check the file and its .1 are
 * capped at 32 KB together, also across starts (the size is read back from the file). Nothing here throws; J9 CDC 1.1
 * API only (StringBuffer, no StringBuilder).
 * Drive of 2026-11-11 (A167): 1110045 follows every view switch; the data rate stays 2 (once 1 for 36 s) and is only
 * re-sent about 1 s before a switch. So mapShown() is 1110045; rg's AA 1.1 gate (rg/lanes/aa11.py) reads it.
 */
public final class KombiView {
    static final String LOG = "/mnt/ota/pmcp/logs/pmcp-kombi-view.log";
    static final int MAX_BYTES = 16384;      // one file; with the .1 at most 32 KB
    static final long GUARD_MS = 10000L;     // directory check cached this long
    private static volatile int rate = -1, rateValid = -1, visible = -1, rgRequest = -1;
    private static long t0;
    private static long size = -1L, guardUntil;
    private static boolean guardOk;
    private static String guardPath;
    static String logPath = LOG;   // tests

    private KombiView() {}

    public static void onDataRate(int r, int valid) {
        rate = r; rateValid = valid;
        log("data_rate", r, valid);
    }

    public static void onMapVisibility(int v) {
        visible = v;
        log("map_visible_1110045", v, -1);
    }

    public static void onRgTypeSetGet(Object entity) {
        try {
            int t = ((de.vw.mib.bap.mqbab2.generated.navsd.serializer.ActiveRgType_SetGet) entity).rgtype;
            rgRequest = t;
            log("activergtype_request", t, -1);
        } catch (Throwable x) {
            log("activergtype_request_unreadable", -1, -1);
        }
    }

    /** 1 = the AID shows the map (1110045 visible), 0 = it does not, -1 = not reported yet. */
    public static int mapShown() {
        int v = visible;
        return v < 0 ? -1 : (v != 0 ? 1 : 0);
    }

    public static int dataRate() { return rate; }
    public static int mapVisibility() { return visible; }
    public static int rgTypeRequest() { return rgRequest; }

    /** true = the log's directory exists now (made with one mkdir only when its parent exists); cached GUARD_MS. */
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

    static synchronized void log(String what, int a, int b) {
        java.io.FileOutputStream f = null;
        try {
            long now = System.currentTimeMillis();
            if (t0 == 0L) t0 = now;
            if (!dirReady(now)) return;
            StringBuffer s = new StringBuffer(96);
            s.append("t_ms=").append(now - t0).append(" wall_ms=").append(now).append(' ').append(what).append('=').append(a);
            if (b != -1) s.append(" valid=").append(b);
            s.append(" | rate=").append(rate).append(" visible=").append(visible).append(" rg_request=").append(rgRequest);
            s.append('\n');
            byte[] line = s.toString().getBytes();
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
        } catch (Throwable x) {
            guardOk = false;   // diagnostics only; look again after GUARD_MS
            size = -1L;
        } finally {
            if (f != null) try { f.close(); } catch (Throwable x) { }
        }
    }
}
