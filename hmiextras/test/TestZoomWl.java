// SPDX-License-Identifier: GPL-3.0-or-later
package com.pmcp.zoom;

import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;

/** Host test: one press -> "zoom-in" on 7032 and "zoom in" on 57344; a failing 57344 send keeps 7032; release/repeat silent. */
public class TestZoomWl {
    static int fails;
    static void check(boolean ok, String what) { System.out.println((ok ? "ok   " : "FAIL ") + what); if (!ok) fails++; }
    static String recv(DatagramSocket s, int ms) throws Exception {
        byte[] b = new byte[64];
        DatagramPacket p = new DatagramPacket(b, b.length);
        s.setSoTimeout(ms);
        try { s.receive(p); } catch (java.net.SocketTimeoutException e) { return null; }
        return new String(b, 0, p.getLength(), "US-ASCII");
    }
    public static void main(String[] a) throws Exception {
        InetAddress lo = InetAddress.getByName("127.0.0.1");
        DatagramSocket core = new DatagramSocket(ZoomHook.PORT, lo);
        DatagramSocket wl = new DatagramSocket(ZoomHook.WL_PORT, lo);
        ZoomHook.onKey2(4, 38, 1, 0, 1);
        check("zoom-in".equals(recv(core, 2000)), "press up -> zoom-in on 7032");
        check("zoom in".equals(recv(wl, 2000)), "press up -> zoom in on 57344");
        check(recv(core, 400) == null && recv(wl, 400) == null, "exactly one datagram each");
        ZoomHook.onKey2(4, 38, 1, 0, 1);   // repeat
        ZoomHook.onKey2(4, 38, 3, 0, 1);
        ZoomHook.onKey2(4, 38, 0, 0, 1);   // release
        check(recv(core, 500) == null && recv(wl, 500) == null, "repeat/release send nothing");
        ZoomHook.onKey2(4, 39, 1, 0, 1);
        check("zoom-out".equals(recv(core, 2000)) && "zoom out".equals(recv(wl, 2000)), "press down -> zoom-out / zoom out");
        ZoomHook.onKey2(4, 39, 0, 0, 1);
        // failing 57344 send (invalid port): 7032 still delivered, nothing escapes, later sends still work
        ZoomHook.wlPort = -1;
        ZoomHook.onKey2(4, 38, 1, 0, 1);
        check("zoom-in".equals(recv(core, 2000)), "57344 send fails -> 7032 still delivered");
        ZoomHook.onKey2(4, 38, 0, 0, 1);
        ZoomHook.wlPort = ZoomHook.WL_PORT;
        ZoomHook.onKey2(4, 39, 1, 0, 1);
        check("zoom-out".equals(recv(core, 2000)) && "zoom out".equals(recv(wl, 2000)), "recovers after the failure");
        ZoomHook.onKey2(4, 39, 0, 0, 1);
        // failing 7032 send: 57344 still delivered
        ZoomHook.corePort = -1;
        ZoomHook.onKey2(4, 38, 1, 0, 1);
        check("zoom in".equals(recv(wl, 2000)), "7032 send fails -> 57344 still delivered");
        System.out.println(fails == 0 ? "ALL OK" : "FAILED " + fails);
        System.exit(fails);
    }
}
