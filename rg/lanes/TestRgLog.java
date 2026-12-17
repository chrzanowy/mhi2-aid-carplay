/* pmcp 2.2: the route-guidance change log (rg/lanes/rglog.py, RgLog). Host and factory-J9 tests, synthetic strings
 * only. SPDX-License-Identifier: GPL-3.0-or-later */
package com.cpmap.rgi;

import java.io.*;

public final class TestRgLog {
    static int checks;
    static void check(boolean yes,String why){checks++;if(!yes)throw new RuntimeException(why);}
    static String read(File f)throws Exception{
        if(!f.isFile())return "";
        byte[] b=new byte[(int)f.length()];DataInputStream in=new DataInputStream(new FileInputStream(f));
        try{in.readFully(b);}finally{in.close();}
        return new String(b,"US-ASCII");
    }
    static int count(String s,String part){int n=0,i=0;while((i=s.indexOf(part,i))>=0){n++;i+=part.length();}return n;}
    static File fresh(File base,String name){
        File d=new File(base,name);File l=new File(d,"logs");
        File[] old=l.listFiles();if(old!=null)for(int i=0;i<old.length;i++)old[i].delete();
        l.delete();d.mkdirs();
        return new File(l,"pmcp-rg.log");
    }

    public static void main(String[] a)throws Exception{
        File base=new File(a.length>0?a[0]:"rglog-test");base.mkdirs();

        // change -> one line; the logs directory is made once its parent (/mnt/ota/pmcp on the unit) exists
        File log=fresh(base,"basic");RgLog.reset(log.getPath());
        RgLog.update(1000,"mode=1 src=wired","failures=0");
        String s=read(log);
        check(RgLog.lines==1 && count(s,"\n")==1 && s.indexOf("mode=1 src=wired | failures=0")>0 && s.startsWith("t_ms="),"first state: one line");
        // no change -> no line
        RgLog.update(3000,"mode=1 src=wired","failures=0");
        check(RgLog.lines==1,"same state: no line");
        // key change: at most one line per MIN_GAP_MS, the newest state follows on the next call (coalesced)
        RgLog.update(3500,"mode=1 src=wl","failures=0");
        check(RgLog.lines==2,"key change: line");
        RgLog.update(3800,"mode=1 src=aa","failures=0");
        check(RgLog.lines==2,"second key change within a second: waits");
        RgLog.update(4600,"mode=1 src=aa","failures=0");
        s=read(log);
        check(RgLog.lines==3 && s.indexOf("src=aa | failures=0")>0,"waiting state written on the next call");
        // counters alone: at most every COUNTER_GAP_MS
        RgLog.update(5600,"mode=1 src=aa","failures=1");
        check(RgLog.lines==3,"counter change within a minute: waits");
        RgLog.update(4600+RgLog.COUNTER_GAP_MS,"mode=1 src=aa","failures=2");
        check(RgLog.lines==4 && read(log).indexOf("failures=2")>0,"counter change after a minute: line with the newest counters");
        // a clock reversal logs at once
        RgLog.update(10,"mode=0 src=aa","failures=2");
        check(RgLog.lines==5,"clock reversal: line");
        // null strings never throw
        RgLog.update(5000000,null,null);
        check(RgLog.lines==6,"null key and counters: logged as empty");

        // cap: 16 KB, then one older .1; never more than 32 KB together
        log=fresh(base,"cap");RgLog.reset(log.getPath());
        StringBuffer pad=new StringBuffer();for(int i=0;i<150;i++)pad.append('x');
        long step=RgLog.WINDOW_MS/RgLog.STATE_LINES;   // within the state-line budget
        for(int i=0;i<600;i++)RgLog.update(i*step,"n="+i+" "+pad,"c=0");
        File old=new File(log.getPath()+".1");
        check(log.length()<=RgLog.MAX_BYTES && old.isFile() && old.length()<=RgLog.MAX_BYTES,"rotation: file and .1 each at most 16 KB");
        check(read(log).indexOf("n=599 ")>0 && read(old).indexOf("n=599 ")<0,"newest line in the current file");
        check(RgLog.lines==600,"every change written across rotations");

        // flash wear: a key flipping every second writes at most STATE_LINES lines per window, then one line per window
        // with the number of changes not written
        log=fresh(base,"flaps");RgLog.reset(log.getPath());
        for(int i=0;i<=180;i++)RgLog.update(1000+i*RgLog.MIN_GAP_MS,(i%2==0)?"error=0":"error=1","c=0");
        s=read(log);
        check(RgLog.lines>=RgLog.STATE_LINES && RgLog.lines<=3*(RgLog.STATE_LINES+1),"flapping key: lines within the budget ("+RgLog.lines+")");
        check(count(s,"\n")==RgLog.lines && s.indexOf(" flaps=")>0,"suppressed changes counted in flaps=");
        int at=s.indexOf(" flaps=");int end=s.indexOf('\n',at);
        long n=Long.parseLong(s.substring(at+7,end).trim());
        check(n>=RgLog.WINDOW_MS/RgLog.MIN_GAP_MS-2*RgLog.STATE_LINES,"flaps= counts the changes of a window ("+n+")");
        RgLog.update(1000+200*RgLog.MIN_GAP_MS,"error=2","c=0");
        check(read(log).endsWith("error=2 | c=0\n"),"flaps reported once, then plain lines again");
        RgLog.update(1000+300*RgLog.MIN_GAP_MS,"error=3","c=0");
        check(read(log).endsWith("error=3 | c=0\n") && RgLog.lines>0,"steady changes after flapping: plain line");

        // no log directory and no parent: nothing written, nothing made
        File none=new File(new File(base,"absent-"+System.currentTimeMillis()),"logs/pmcp-rg.log");
        RgLog.reset(none.getPath());
        RgLog.update(1000,"mode=1","c=0");
        check(RgLog.lines==0 && !none.getParentFile().getParentFile().exists(),"missing parent: nothing written or made");

        // write error (the log path is a directory): swallowed, nothing written
        File dirAsLog=fresh(base,"error");dirAsLog.mkdirs();
        RgLog.reset(dirAsLog.getPath());
        RgLog.update(1000,"mode=1","c=0");
        RgLog.update(3000,"mode=2","c=0");
        check(RgLog.lines==0,"I/O error swallowed");

        // the bridge: status() on its normal path (the RAM status file is written) logs states and counts, never the
        // phone's text; road=1 follows the road field
        log=fresh(base,"bridge");RgLog.reset(log.getPath());
        TestLive.installMocks();
        File ram=new File(base,"ram-"+System.currentTimeMillis());ram.mkdirs();
        LiveBridge b=LiveBridge.INSTANCE;b.root=ram.getPath();
        LiveBridge.phone=2;
        TestLanes.Feed feed=new TestLanes.Feed();
        feed.add(0x5201,TestRoadNext.route(new int[]{10,20},"Main Street"));feed.add(0x5202,TestRoadNext.maneuver(10,"Next Avenue"));
        LiveModel.Frame f=feed.read();
        TestLive.clock=f.laneAt;            // the bridge clock: the frame is fresh
        b.incoming=f;
        b.status(0,0);
        String st=read(new File(ram,"adapter-status.txt"));
        check(st.indexOf(" road_present=1 ")>0,"normal path: RAM status file written ("+st.length()+" B)");
        s=read(log);
        check(RgLog.lines==1 && s.indexOf(" phone=2 ")>0 && s.indexOf(" src=other ")>0 && s.indexOf(" guiding=1 ")>0 && s.indexOf(" road=1 ")>0,"bridge line: states, road=1");
        check(s.indexOf("feed_errors=")>0 && s.indexOf("route_clears=")>0,"bridge line: counters");
        check(s.indexOf("Main Street")<0 && s.indexOf("Next Avenue")<0 && s.indexOf("Street")<0 && s.indexOf("Avenue")<0,"no road names");
        b.status(0,0);
        check(RgLog.lines==1,"unchanged bridge state: no second line");
        // the same route without the road field: road=0 (after the one-second gap)
        TestLanes.Feed bare=new TestLanes.Feed();
        bare.add(0x5201,TestRoadNext.route(new int[]{10,20},null));bare.add(0x5202,TestRoadNext.maneuver(10,null));
        LiveModel.Frame g=bare.read();
        b.incoming=g;TestLive.clock=Math.max(g.laneAt,TestLive.clock+RgLog.MIN_GAP_MS);
        check(RoadName.current(g,TestLive.clock).length()==0,"fixture: no road in the second frame");
        b.status(0,0);
        s=read(log);
        check(RgLog.lines==2 && s.endsWith("\n") && s.substring(s.lastIndexOf('\n',s.length()-2)).indexOf(" road=0 ")>0,"road field gone: road=0");
        check(read(new File(ram,"adapter-status.txt")).indexOf(" road_present=0 ")>0,"RAM status file follows (road_present=0)");
        b.incoming=null;
        TestLive.clock+=200;
        b.status(0,0);
        check(RgLog.lines==2,"guiding off within a second: waits");
        TestLive.clock+=1000;
        b.status(0,0);
        s=read(log);
        check(RgLog.lines==3 && s.indexOf(" guiding=0 ")>0,"guiding off: next line");
        check(s.indexOf("Street")<0 && s.indexOf("Avenue")<0,"still no road names");
        b.root=LiveBridge.ROOT;
        System.out.println("RG_LOG_PASS checks="+checks);
    }
}
