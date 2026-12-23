/* pmcp issue #12: a partial 0x5202 refresh keeps the arrow of the same maneuver; arrow lines in pmcp-rg.log
 * (rg/lanes/sticky.py, RgLog.arrow). Host and factory-J9 tests, synthetic strings only. SPDX-License-Identifier: GPL-3.0-or-later */
package com.cpmap.rgi;

import java.io.*;
import de.vw.mib.bap.mqbab2.generated.navsd.serializer.*;

public final class TestSticky {
    static int checks;
    static void check(boolean yes,String why){checks++;if(!yes)throw new RuntimeException(why);}
    static final int NONE=Integer.MIN_VALUE;
    /** 0x5202 with index and optionally type, road, side, junction, exit angle. */
    static byte[] man(int index,int type,String road,int side,int junction,int angle)throws Exception{
        byte[] b=TestRoadNext.maneuver(index,null);
        if(type!=NONE)b=TestLanes.join(b,TestLanes.tlv(3,new byte[]{(byte)type}));
        if(road!=null)b=TestLanes.join(b,TestLanes.tlv(4,TestRoadNext.bytes(road)));
        if(side!=NONE)b=TestLanes.join(b,TestLanes.tlv(8,new byte[]{(byte)side}));
        if(junction!=NONE)b=TestLanes.join(b,TestLanes.tlv(9,new byte[]{(byte)junction}));
        if(angle!=NONE)b=TestLanes.join(b,TestLanes.tlv(11,TestLanes.u16(angle&0xffff)));
        return b;
    }
    static byte[] partial(int index,String road)throws Exception{return man(index,NONE,road,NONE,NONE,NONE);}
    static LiveModel.Frame next(TestLanes.Feed feed,int id,byte[] b)throws Exception{feed.add(id,b);return feed.read();}
    static boolean arrow(LiveModel.Frame f,int main,int direction){return f.main==main&&f.direction==direction&&!LiveBridge.placeholder(f);}

    static void model()throws Exception{
        LiveBridge.phone=2;
        TestLanes.Feed feed=new TestLanes.Feed();
        feed.add(0x5201,TestRoadNext.route(new int[]{10,20},"Main Street"));
        LiveModel.Frame f=next(feed,0x5202,man(10,1,"Left Road",0,0,-90));
        check(arrow(f,13,64)&&f.nextRoad.equals("Left Road")&&f.index==10&&!f.kept&&f.partials==0,"full left turn");
        // the reported case: road right, type left out
        f=next(feed,0x5202,partial(10,"Left Road"));
        check(arrow(f,13,64)&&f.maneuverType==1&&f.nextRoad.equals("Left Road"),"refresh with road, without type: still left");
        check(f.kept&&f.partials==1&&f.partialsKept==1,"counted as kept");
        f=next(feed,0x5202,partial(10,null));
        check(arrow(f,13,64)&&f.kept&&f.nextRoad.equals("Left Road")&&f.partialsKept==2,"second refresh in a row: still left");
        // a carried key wins: a new type is a complete message, nothing old is mixed in
        f=next(feed,0x5202,man(10,2,null,0,0,NONE));
        check(arrow(f,13,192)&&!f.kept,"new type replaces the arrow");
        f=next(feed,0x5202,man(10,20,null,0,0,-30));check(arrow(f,13,32),"slight left from the angle");
        f=next(feed,0x5202,man(10,20,null,0,0,NONE));check(arrow(f,13,64)&&!f.kept,"typed message without angle: no old angle");
        // roundabout: side, junction and angle are needed too; a carried angle wins over the kept one
        f=next(feed,0x5202,man(10,29,"Ring",0,1,-90));check(f.main==21&&f.direction==64,"roundabout exit left");
        f=next(feed,0x5202,partial(10,null));check(arrow(f,21,64)&&f.kept,"roundabout refresh keeps side, junction, angle");
        f=next(feed,0x5202,man(10,NONE,null,NONE,NONE,90));check(arrow(f,21,192)&&f.kept,"refresh with only a new angle");
        // look-ahead records keep theirs before they become the head
        next(feed,0x5202,man(20,2,"Right Road",0,0,90));next(feed,0x5202,partial(20,null));
        f=next(feed,0x5201,TestRoadNext.route(new int[]{20,30},null));
        check(arrow(f,13,192)&&f.nextRoad.equals("Right Road")&&f.index==20,"look-ahead maneuver, refreshed, then head");
        // never from another index
        f=next(feed,0x5201,TestRoadNext.route(new int[]{30},null));f=next(feed,0x5202,partial(30,"Third Road"));
        check(f.maneuverType==-1&&LiveBridge.placeholder(f)&&!f.kept,"new index without a type: unknown, as before");
        // a passed maneuver's index used again for another maneuver: no old arrow, no old road
        f=next(feed,0x5201,TestRoadNext.route(new int[]{20},null));f=next(feed,0x5202,partial(20,null));
        check(f.maneuverType==-1&&!f.kept&&f.nextRoad.equals(""),"reused index: nothing of the passed maneuver");
        f=next(feed,0x5202,man(20,1,"New Left",0,0,-90));f=next(feed,0x5202,partial(20,null));
        check(arrow(f,13,64)&&f.kept&&f.nextRoad.equals("New Left"),"reused index with its own type: kept again");
        // a repeated route update with the same head does not retire it
        f=next(feed,0x5201,TestRoadNext.route(new int[]{20,40},null));f=next(feed,0x5202,partial(20,null));
        check(arrow(f,13,64)&&f.kept,"same head again: record stays");
        // reroute and route end drop everything
        next(feed,0x5201,TestLanes.join(TestLanes.tlv(0,TestLanes.u16(16)),TestLanes.tlv(1,new byte[]{5})));
        next(feed,0x5201,TestRoadNext.route(new int[]{20},null));f=next(feed,0x5202,partial(20,null));
        check(f.main==9&&!f.kept,"reroute: calculating symbol, nothing kept");
        f=next(feed,0x5201,TestLanes.join(TestRoadNext.route(new int[]{20},null),TestLanes.tlv(10,new byte[]{0,0,1,0})));
        check(f.maneuverType==-1&&LiveBridge.placeholder(f)&&!f.kept,"after the reroute: no old arrow");
        next(feed,0x5202,man(20,1,"X",0,0,-90));
        next(feed,0x5201,TestLanes.join(TestLanes.tlv(0,TestLanes.u16(16)),TestLanes.tlv(1,new byte[]{0})));
        next(feed,0x5201,TestRoadNext.route(new int[]{20},null));f=next(feed,0x5202,partial(20,null));
        check(f.maneuverType==-1&&!f.kept,"route end: no old arrow");
    }

    /** The BAP descriptor the cockpit gets, over the real bridge. */
    static void descriptor()throws Exception{
        TestLive.installMocks();LiveBridge.phone=2;
        TestLanes.Feed feed=new TestLanes.Feed();
        feed.add(0x5201,TestRoadNext.route(new int[]{10},"Main Street"));next(feed,0x5202,man(10,1,"Left Road",0,0,-90));
        LiveModel.Frame f=next(feed,0x5202,partial(10,"Left Road"));
        TestLive.clock=f.changed;LiveBridge b=TestLive.bridge();b.incoming=f;b.journalAt=TestLive.clock;b.tick(TestLive.clock);
        ManeuverDescriptor_Status out=new ManeuverDescriptor_Status();
        check(LiveBridge.descriptor(out)&&out.maneuver_1.mainElement==13&&out.maneuver_1.direction==64,"cockpit gets the left arrow after a partial refresh");
    }

    static void log(File base)throws Exception{
        String s0;File log=TestRgLog.fresh(base,"arrow");RgLog.reset(log.getPath());
        RgLog.arrow(1000,"arrow=off","");check(RgLog.arrows==0,"no line before the first arrow");
        RgLog.arrow(2000,"arrow=13/64","m=300");RgLog.arrow(3000,"arrow=13/64","m=200");
        check(RgLog.arrows==1&&TestRgLog.read(log).endsWith("arrow=13/64 | m=300\n"),"one line per arrow; distance alone is no change");
        RgLog.arrow(3500,"arrow=2/0","m=1");RgLog.arrow(3800,"arrow=13/64","m=1");RgLog.arrow(4500,"arrow=off","");
        check(RgLog.arrows==3&&TestRgLog.read(log).endsWith("arrow=off skipped=1\n"),"off after an arrow; the change within a second is counted");
        for(int i=0;i<60;i++)RgLog.arrow(10000+i*1000,(i%2==0)?"arrow=1":"arrow=2","");
        check(RgLog.arrows<=2*RgLog.ARROW_LINES+2,"flapping arrow within the budget ("+RgLog.arrows+")");
        RgLog.arrow(200000,"arrow=3","");s0=TestRgLog.read(log);
        check(TestRgLog.count(s0," skipped=")>=2&&s0.endsWith("arrow=3\n"),"unwritten changes counted once per window, then plain lines");
        // the state line keeps its own budget and rate
        long n=RgLog.lines;RgLog.update(200100,"mode=1","c=0");check(RgLog.lines==n+1,"state line right after an arrow line");

        // through the bridge: numbers only
        log=TestRgLog.fresh(base,"bridge");RgLog.reset(log.getPath());
        File ram=new File(base,"ram-"+System.currentTimeMillis());ram.mkdirs();
        LiveBridge b=LiveBridge.INSTANCE;b.root=ram.getPath();LiveBridge.phone=2;RoadNameMode.reset(new File(base,"no-flag"));
        TestLanes.Feed feed=new TestLanes.Feed();
        feed.add(0x5201,TestRoadNext.route(new int[]{10},"Main Street"));next(feed,0x5202,man(10,1,"Left Road",0,0,-90));
        LiveModel.Frame f=next(feed,0x5202,partial(10,null));TestLive.clock=f.laneAt;b.incoming=f;b.status(0,0);
        String s=TestRgLog.read(log);
        check(s.indexOf("arrow=13/64 type=1 index=10 placeholder=0 kept=1 ")>0&&s.indexOf(" next_road=1 shows_next=0 | m=")>0&&s.indexOf(" partial=1 partial_kept=1")>0,"kept arrow line: "+s);
        feed=new TestLanes.Feed();feed.add(0x5201,TestRoadNext.route(new int[]{11},null));f=next(feed,0x5202,partial(11,"Left Road"));
        TestLive.clock+=2000;b.incoming=f;b.status(0,0);s=TestRgLog.read(log);
        check(s.indexOf("arrow=2/0 type=-1 index=11 placeholder=1 kept=0 distance=0 next_road=1")>0,"placeholder line: "+s);
        check(s.indexOf("Street")<0&&s.indexOf("Left")<0&&s.indexOf("Road")<0,"no road names in the log");
        b.incoming=null;b.root=LiveBridge.ROOT;
    }

    public static void main(String[] a)throws Exception{
        File base=new File(a.length>0?a[0]:"sticky-test");base.mkdirs();RgLog.reset(new File(base,"none/logs/x.log").getPath());
        model();descriptor();log(base);
        System.out.println("STICKY_PASS checks="+checks);
    }
}
