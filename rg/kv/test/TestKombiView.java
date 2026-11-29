/* SPDX-License-Identifier: GPL-3.0-or-later. Host test of com.pmcp.kv.KombiView (A166). */
package com.pmcp.kv;

public final class TestKombiView {
    static int fails;
    static void check(boolean ok, String what) { System.out.println((ok ? "ok    " : "FAILED ") + what); if (!ok) fails++; }

    static String read(String p) throws Exception {
        java.io.File f = new java.io.File(p);
        if (!f.exists()) return "";
        byte[] b = new byte[(int) f.length()];
        java.io.FileInputStream in = new java.io.FileInputStream(f);
        try { int n = 0; while (n < b.length) { int k = in.read(b, n, b.length - n); if (k < 0) break; n += k; } } finally { in.close(); }
        return new String(b);
    }

    public static void main(String[] a) throws Exception {
        String p = a[0];
        KombiView.logPath = p;
        check(KombiView.mapShown() == -1, "nothing reported yet: unknown");
        KombiView.onDataRate(2, 1);
        check(KombiView.mapShown() == -1, "data rate alone does not decide (A167)");
        KombiView.onMapVisibility(1);
        check(KombiView.mapShown() == 1, "1110045 visible: map shown");
        KombiView.onDataRate(0, 1);
        check(KombiView.mapShown() == 1, "data rate 0 does not change it");
        KombiView.onMapVisibility(0);
        check(KombiView.mapShown() == 0, "1110045 invisible: no map");
        KombiView.onDataRate(1, 1);
        KombiView.onMapVisibility(1);
        KombiView.onRgTypeSetGet(new de.vw.mib.bap.mqbab2.generated.navsd.serializer.ActiveRgType_SetGet());
        KombiView.onRgTypeSetGet("not an entity");
        String s = read(p);
        check(s.indexOf("data_rate=2 valid=1 | rate=2 visible=-1") >= 0, "data rate line with the state");
        check(s.indexOf("map_visible_1110045=1 | rate=2 visible=1") >= 0, "1110045 line");
        check(s.indexOf("activergtype_request=0") >= 0 && s.indexOf("activergtype_request_unreadable") >= 0, "ActiveRgType lines");
        for (int i = 0; i < 400; i++) KombiView.onDataRate(i % 3, 1);
        java.io.File fc = new java.io.File(p), fo = new java.io.File(p + ".1");
        check(fo.length() > KombiView.MAX_BYTES - 200 && fo.length() <= KombiView.MAX_BYTES && fc.length() <= KombiView.MAX_BYTES
            && fc.length() + fo.length() <= 32768, "rotation at " + KombiView.MAX_BYTES + " bytes (" + fo.length() + "/" + fc.length() + ")");
        String last = read(p + ".1");
        check(last.endsWith("\n") && last.startsWith("t_ms="), "rotated file holds whole lines");
        // a file of an earlier start counts: its size is read back, so the cap holds across starts
        java.io.File dir = new java.io.File(fc.getParentFile(), "pmcp-kv-test-" + System.nanoTime());
        java.io.File logs = new java.io.File(dir, "logs");
        dir.mkdir();
        logs.mkdir();
        String q = new java.io.File(logs, "kv.log").getPath();
        java.io.FileOutputStream w = new java.io.FileOutputStream(q);
        w.write(new byte[KombiView.MAX_BYTES - 10]);
        w.close();
        KombiView.logPath = q;
        KombiView.onMapVisibility(1);
        check(new java.io.File(q + ".1").length() == KombiView.MAX_BYTES - 10 && read(q).startsWith("t_ms="),
            "file of an earlier start: size read back, rotated before it passes the cap");
        // the logs directory is made only when its parent exists (/mnt/ota/pmcp from the installer)
        new java.io.File(q).delete(); new java.io.File(q + ".1").delete(); logs.delete();
        KombiView.logPath = new String(q);   // a new path object: the directory check runs again (else cached 10 s)
        KombiView.onMapVisibility(0);
        check(logs.isDirectory() && read(q).indexOf("map_visible_1110045=0") >= 0, "missing logs directory: made under an existing parent");
        java.io.File gone = new java.io.File(dir, "no-pmcp");
        KombiView.logPath = new java.io.File(new java.io.File(gone, "logs"), "kv.log").getPath();
        KombiView.onMapVisibility(1);
        check(!gone.exists(), "parent missing (no /mnt/ota/pmcp): nothing created, nothing written");
        check(KombiView.mapShown() == 1, "unwritable log: state still kept, nothing thrown");
        new java.io.File(q).delete(); logs.delete(); dir.delete();
        System.out.println(fails == 0 ? "KOMBI_VIEW_PASS" : "KOMBI_VIEW_FAIL " + fails);
        if (fails != 0) System.exit(1);
    }
}
