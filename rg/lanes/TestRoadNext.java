/* pmcp issue #12: "Road name on AID" = Current road / Next road (rg/lanes/roadnext.py, RoadNameMode).
 * Host and factory-J9 tests, synthetic strings only. SPDX-License-Identifier: GPL-3.0-or-later */
package com.cpmap.rgi;

import java.io.*;

public final class TestRoadNext {
    static int checks;
    static void check(boolean yes,String why){checks++;if(!yes)throw new RuntimeException(why);}
    static byte[] bytes(String s)throws Exception{return s.getBytes("UTF-8");}
    static final byte[] ACTIVE=TestLanes.join(TestLanes.tlv(0,TestLanes.u16(16)),TestLanes.tlv(1,new byte[]{1}));
    /** Active route 0x5201 with maneuver order and optionally the current road (key 3). */
    static byte[] route(int[] order,String road)throws Exception{
        byte[] list=new byte[0];for(int i=0;i<order.length;i++)list=TestLanes.join(list,TestLanes.u16(order[i]));
        byte[] b=TestLanes.join(ACTIVE,TestLanes.tlv(13,list));
        return road==null?b:TestLanes.join(b,TestLanes.tlv(3,bytes(road)));
    }
    /** Maneuver 0x5202 with index and optionally its road (key 4). */
    static byte[] maneuver(int index,String road)throws Exception{
        byte[] b=TestLanes.join(TestLanes.tlv(0,TestLanes.u16(16)),TestLanes.tlv(1,TestLanes.u16(index)));
        return road==null?b:TestLanes.join(b,TestLanes.tlv(4,bytes(road)));
    }
    static File dir;
    static File flagOn()throws Exception{File f=new File(dir,"ROAD_NAME_NEXT");new FileOutputStream(f).close();RoadNameMode.reset(f);return f;}
    static File flagOff(){File f=new File(dir,"ROAD_NAME_NEXT");f.delete();RoadNameMode.reset(f);return f;}

    static void model()throws Exception{
        LiveBridge.phone=2;
        TestLanes.Feed feed=new TestLanes.Feed();
        feed.add(0x5201,route(new int[]{10,20},"Main Street"));feed.add(0x5202,maneuver(10,"Next Avenue"));
        feed.add(0x5202,maneuver(20,"Third Road"));LiveModel.Frame f=feed.read();long t=f.changed;
        check(f.active&&f.currentRoad.equals("Main Street")&&f.nextRoad.equals("Next Avenue"),"frame carries both roads");
        flagOff();
        check(RoadName.shown(f,t).equals("Main Street")&&RoadName.shown(f,t).equals(RoadName.current(f,t)),"no flag: current road (as before)");
        flagOn();
        check(RoadName.shown(f,t).equals("Next Avenue"),"flag: next road");
        check(RoadName.current(f,t).equals("Main Street"),"current() itself unchanged");
        check(RoadName.shown(f,f.laneAt+LiveModel.HOLD_MS-1).equals("Next Avenue"),"next road within the route lease");
        check(RoadName.shown(f,f.laneAt+LiveModel.HOLD_MS+1000).equals(""),"stale route: empty, like current");
        check(RoadName.shown(f,f.laneAt-1).equals(""),"clock reversal: empty");
        // the head moves on: the next maneuver's road follows, the current road stays the phone's
        feed.add(0x5201,route(new int[]{20},null));f=feed.read();t=f.changed;
        check(f.nextRoad.equals("Third Road")&&RoadName.shown(f,t).equals("Third Road"),"head advanced: its road");
        // a refresh of the same maneuver without key 4 (lane/distance only) is a delta: its road stays
        feed.add(0x5202,maneuver(20,null));f=feed.read();t=f.changed;
        check(f.nextRoad.equals("Third Road")&&RoadName.shown(f,t).equals("Third Road"),"refresh without key 4 keeps the road");
        feed.add(0x5202,maneuver(20,null));f=feed.read();
        check(f.nextRoad.equals("Third Road"),"second refresh without key 4 keeps the road");
        // an explicit empty key 4 clears it: fallback to the current road
        feed.add(0x5202,maneuver(20,""));f=feed.read();t=f.changed;
        check(f.nextRoad.equals("")&&RoadName.shown(f,t).equals("Main Street"),"explicit empty maneuver road: current road");
        feed.add(0x5202,maneuver(20,null));f=feed.read();
        check(f.nextRoad.equals(""),"after an explicit empty, a refresh keeps it empty");
        feed.add(0x5202,maneuver(20,"Third Road"));f=feed.read();
        check(f.nextRoad.equals("Third Road"),"a new key 4 restores the road");
        // a new head index without key 4: no road of its own (never the old maneuver's), fallback current
        feed.add(0x5201,route(new int[]{30},null));feed.add(0x5202,maneuver(30,null));f=feed.read();t=f.changed;
        check(f.nextRoad.equals("")&&RoadName.shown(f,t).equals("Main Street"),"new index without key 4: current road");
        // reroute: no maneuver, current road kept; the old maneuver roads are dropped
        feed.add(0x5202,maneuver(30,"Fourth Road"));f=feed.read();check(f.nextRoad.equals("Fourth Road"),"head 30 road");
        feed.add(0x5201,TestLanes.join(TestLanes.tlv(0,TestLanes.u16(16)),TestLanes.tlv(1,new byte[]{5})));f=feed.read();
        check(f.nextRoad.equals("")&&RoadName.shown(f,f.changed).equals(RoadName.current(f,f.changed)),"reroute: current road");
        feed.add(0x5201,route(new int[]{30},null));feed.add(0x5202,maneuver(30,null));f=feed.read();
        check(f.nextRoad.equals("")&&RoadName.shown(f,f.changed).equals(RoadName.current(f,f.changed)),"reroute cleared the sticky road");
        // route end clears too
        feed.add(0x5202,maneuver(30,"Fifth Road"));feed.read();
        feed.add(0x5201,TestLanes.join(TestLanes.tlv(0,TestLanes.u16(16)),TestLanes.tlv(1,new byte[]{0})));feed.read();
        feed.add(0x5201,route(new int[]{30},null));feed.add(0x5202,maneuver(30,null));f=feed.read();
        check(f.nextRoad.equals(""),"route end cleared the sticky road");
        // no current road from the phone: the passed maneuver's road, then the next road with the flag
        feed=new TestLanes.Feed();
        feed.add(0x5201,route(new int[]{10,20},null));feed.add(0x5202,maneuver(10,"Passed Road"));feed.add(0x5202,maneuver(20,null));
        f=feed.read();t=f.changed;
        check(f.currentRoad.equals("")&&RoadName.shown(f,t).equals("Passed Road"),"flag: the head maneuver's road is shown (maneuver 10, not yet passed)");
        feed.add(0x5201,route(new int[]{20},null));f=feed.read();t=f.changed;
        check(f.currentRoad.equals("Passed Road")&&f.nextRoad.equals("")&&RoadName.shown(f,t).equals("Passed Road"),"next unknown: passed road");
        // nothing known: empty
        feed=new TestLanes.Feed();feed.add(0x5201,route(new int[]{10},null));feed.add(0x5202,maneuver(10,null));f=feed.read();
        check(RoadName.shown(f,f.changed).equals(""),"no road at all: empty");
        check(RoadName.shown(null,1).equals(""),"no frame: empty");
        // Android Auto: always the current road, the flag is not even read
        feed=new TestLanes.Feed();
        feed.add(0x5201,route(new int[]{10},"AA Street"));feed.add(0x5202,maneuver(10,"AA Next"));f=feed.read();
        LiveBridge.phone=3;long reads=RoadNameMode.reads;
        check(RoadName.shown(f,f.changed).equals(RoadName.current(f,f.changed))&&RoadNameMode.reads==reads,"Android Auto: current road, no flag read");
        LiveBridge.phone=2;
        check(RoadName.shown(f,f.changed).equals("AA Next"),"CarPlay again: next road");
        // without the flag: identical to current() over a whole sequence
        flagOff();
        feed=new TestLanes.Feed();
        String[] roads={"A",null,"","B",null};
        for(int i=0;i<roads.length;i++){
            feed.add(0x5201,route(new int[]{10+i,11+i},roads[i]));feed.add(0x5202,maneuver(10+i,"M"+i));f=feed.read();
            for(long dt=-1;dt<=LiveModel.HOLD_MS+1;dt+=LiveModel.HOLD_MS/3)
                check(RoadName.shown(f,f.changed+dt).equals(RoadName.current(f,f.changed+dt)),"no flag: same as current");
        }
    }

    static void flag()throws Exception{
        RoadNameMode.reset(null);check(!RoadNameMode.next(0),"read error (null): current");
        File sub=new File(dir,"as-dir");sub.mkdir();RoadNameMode.reset(sub);check(!RoadNameMode.next(0),"a directory is not the flag");
        RoadNameMode.reset(new File(dir,"missing/ROAD_NAME_NEXT"));check(!RoadNameMode.next(0),"missing parent: current");
        RoadNameMode.reset(new File("\0bad"));check(!RoadNameMode.next(0),"invalid path: current");
        check(RoadNameMode.FLAG.equals("/mnt/persist/pmcp/ROAD_NAME_NEXT"),"flag path");
        // read rate: at most once per second, cached in between, a clock reversal reads again
        File f=flagOn();long t=50000;
        for(int i=0;i<1000;i++)check(RoadNameMode.next(t+i),"cached on");
        check(RoadNameMode.reads==1,"one read per second, got "+RoadNameMode.reads);
        f.delete();
        check(RoadNameMode.next(t+999)&&RoadNameMode.reads==1,"change seen only after the period");
        check(!RoadNameMode.next(t+1000)&&RoadNameMode.reads==2,"second read after one second");
        new FileOutputStream(f).close();
        check(RoadNameMode.next(t+5)&&RoadNameMode.reads==3,"clock reversal reads again");
        flagOff();
    }

    static void integration()throws Exception{
        TestLive.installMocks();TestLive.sent.clear();LiveBridge.phone=2;flagOff();
        TestLanes.Feed feed=new TestLanes.Feed();
        feed.add(0x5201,route(new int[]{10},"Factory Road"));feed.add(0x5202,maneuver(10,"Factory Next"));LiveModel.Frame f=feed.read();
        TestLive.clock=f.changed;LiveBridge b=TestLive.bridge();b.incoming=f;b.journalAt=TestLive.clock;b.tick(TestLive.clock);
        check(b.owned&&TestRoad.factory().turnToInfo.toString().equals("Factory Road"),"factory stage: current road without the flag");
        File on=flagOn();
        int sent=TestLive.sent.size();TestLive.clock+=250;b.journalAt=TestLive.clock;b.tick(TestLive.clock);
        check(TestLive.sent.size()>sent&&TestRoad.factory().turnToInfo.toString().equals("Factory Next"),"flag set: next road published at once (first read)");
        on.delete();
        sent=TestLive.sent.size();TestLive.clock+=250;b.journalAt=TestLive.clock;b.tick(TestLive.clock);
        check(TestLive.sent.size()==sent,"within the second: cached, no traffic");
        TestLive.clock+=1000;b.journalAt=TestLive.clock;b.tick(TestLive.clock);
        check(TestLive.sent.size()>sent&&TestRoad.factory().turnToInfo.toString().equals("Factory Road"),"flag removed: current road again");
    }

    public static void main(String[] args)throws Exception{
        dir=new File(System.getProperty("java.io.tmpdir"),"pmcp-roadnext-"+System.currentTimeMillis());
        if(!dir.mkdirs())throw new IOException("temp dir");
        try{model();flag();integration();}
        finally{new File(dir,"ROAD_NAME_NEXT").delete();new File(dir,"as-dir").delete();dir.delete();}
        System.out.println("ROAD_NEXT_PASS checks="+checks);
    }
}
