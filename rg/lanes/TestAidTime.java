/* pmcp "Time on AID" = Remaining time / Arrival time (rg/lanes/eta.py, AidTimeMode).
 * Host-only test with TestLive's factory mocks, synthetic values only. SPDX-License-Identifier: GPL-3.0-or-later */
package com.cpmap.rgi;

import de.vw.mib.bap.mqbab2.generated.navsd.serializer.*;
import java.io.*;

public final class TestAidTime {
    static int checks;
    static void check(boolean yes,String why){checks++;if(!yes)throw new RuntimeException(why);}
    static File dir;
    static File flagOn()throws Exception{File f=new File(dir,"AID_TIME_ARRIVAL");new FileOutputStream(f).close();AidTimeMode.reset(f);return f;}
    static File flagOff(){File f=new File(dir,"AID_TIME_ARRIVAL");f.delete();AidTimeMode.reset(f);return f;}

    static LiveBridge bridge(int connection,int seconds)throws Exception{
        TestLive.installMocks();TestLive.connection=connection;
        LiveBridge b=TestLive.bridge();LiveBridge.factoryContext();
        TestLive.clock+=250;long t=TestLive.clock;
        LaneData[] lanes={new LaneData(0,0,0,"")};
        b.incoming=new LiveModel.Frame(true,13,192,150,12000,seconds,2,t,1,lanes,t,"Road",t,2);
        b.journalAt=t;b.tick(t);
        return b;
    }
    static TimeToDestination_Status time(){
        TimeToDestination_Status td=new TimeToDestination_Status();
        check(LiveBridge.destinationTime(td),"destinationTime handled");
        return td;
    }
    static boolean remaining(TimeToDestination_Status td,int hour,int minute){
        return td.timeInfo.timeInfoType==0 && td.timeInfo.navigationTimeFormat==0 && td.timeInfo.hour==hour
            && td.timeInfo.minute==minute && td.validityInformation.timeInfo_HourIsValid && td.validityInformation.timeInfo_MinuteIsValid;
    }
    static boolean arrival(TimeToDestination_Status td,int hour,int minute,int format){
        return td.timeInfo.timeInfoType==1 && td.timeInfo.navigationTimeFormat==format && td.timeInfo.hour==hour
            && td.timeInfo.minute==minute && td.validityInformation.timeInfo_HourIsValid && td.validityInformation.timeInfo_MinuteIsValid
            && !td.validityInformation.timeInfo_DayIsAvailableToBeDisplayed;
    }

    static void output()throws Exception{
        // 1 h 14 min 30 s remaining: remaining time shows 1:15 (rounded up, as before)
        bridge(2,4470);
        flagOff();
        check(remaining(time(),1,15),"no flag: remaining time 1:15 (as before)");
        flagOn();AidTimeMode.testClock=new int[]{18,20,10,0};
        // 18:20:10 + 1:14:30 = 19:34:40 -> nearest minute 19:35; system format 0 -> navigationTimeFormat 1 (stock)
        check(arrival(time(),19,35,1),"flag: arrival 19:35 in car time, stock 12/24 h flag 1");
        AidTimeMode.reset(new File(dir,"AID_TIME_ARRIVAL"));AidTimeMode.testClock=new int[]{18,20,10,1};
        check(arrival(time(),19,35,0),"system format 1: navigationTimeFormat 0");
        AidTimeMode.reset(new File(dir,"AID_TIME_ARRIVAL"));AidTimeMode.testClock=new int[]{18,20,10,-1};
        check(arrival(time(),19,35,0),"format unreadable: navigationTimeFormat 0 (stock default)");
        // rounding: below half a minute down
        AidTimeMode.reset(new File(dir,"AID_TIME_ARRIVAL"));AidTimeMode.testClock=new int[]{18,20,0,0};
        check(arrival(time(),19,35,1),"18:20:00 + 1:14:30 = 19:34:30: half a minute rounds up to 19:35");
        AidTimeMode.reset(new File(dir,"AID_TIME_ARRIVAL"));AidTimeMode.testClock=new int[]{18,19,59,0};
        check(arrival(time(),19,34,1),"18:19:59 + 1:14:30 = 19:34:29: rounds down to 19:34");
    }

    static void midnight()throws Exception{
        // 23:50:00 + 25 min = 00:15 the next day
        bridge(2,1500);flagOn();AidTimeMode.testClock=new int[]{23,50,0,0};
        check(arrival(time(),0,15,1),"past midnight: 00:15");
        // 22:00 + 30 h (over a day) wraps to the hour of day
        bridge(2,30*3600);flagOn();AidTimeMode.testClock=new int[]{22,0,0,0};
        check(arrival(time(),4,0,1),"over a day: hour of day 04:00");
        // 23:59:45 + 0 s rounds to 00:00
        bridge(2,0);flagOn();AidTimeMode.testClock=new int[]{23,59,45,0};
        check(arrival(time(),0,0,1),"23:59:45 rounds to 00:00");
    }

    static void fallback()throws Exception{
        bridge(2,4470);flagOn();
        AidTimeMode.testNoClock=true;
        check(remaining(time(),1,15),"no car clock: remaining time");
        AidTimeMode.reset(new File(dir,"AID_TIME_ARRIVAL"));
        // the real HMI date target is not running on the host: service missing -> remaining time
        check(AidTimeMode.carClock()==null,"host: HMI date target missing");
        check(remaining(time(),1,15),"service missing: remaining time");
        AidTimeMode.testClock=new int[]{24,0,0,0};
        check(remaining(time(),1,15),"bad clock hour: remaining time");
        AidTimeMode.testClock=new int[]{12,60,0,0};
        check(remaining(time(),1,15),"bad clock minute: remaining time");
        // no remaining time from the phone: invalid as before, no arrival
        bridge(2,-1);flagOn();AidTimeMode.testClock=new int[]{18,0,0,0};
        TimeToDestination_Status td=time();
        check(td.timeInfo.timeInfoType==0 && !td.validityInformation.timeInfo_MinuteIsValid && !td.validityInformation.timeInfo_HourIsValid,
            "no remaining seconds: invalid remaining time, no arrival");
        check(AidTimeMode.arrivalTime(-1,0)==null,"negative remaining: null");
        // Android Auto (TestAa11's setup): never the arrival, the flag is not even read
        TestLive.installMocks();
        LiveBridge b=TestLive.bridge();String root=b.root;
        TestLive.connection=3;TestLive.setupLane=true;
        check(LiveBridge.factoryContext()==0 && LiveBridge.phone==3,"AA connection");
        b.root=LiveBridge.AA_ROOT;
        TestLive.clock+=250;long t=TestLive.clock;
        LaneData[] lanes={new LaneData(0,0,0,"")};
        b.incoming=new LiveModel.Frame(true,13,192,150,12000,4470,2,t,1,lanes,t,"Road",t,2);
        b.journalAt=t;b.tick(t);
        com.pmcp.kv.KombiView.onMapVisibility(0);
        TestLive.clock+=250;b.journalAt=TestLive.clock;b.tick(TestLive.clock);
        flagOn();AidTimeMode.testClock=new int[]{18,0,0,0};
        long reads=AidTimeMode.reads;
        td=time();
        check(remaining(td,1,15) && AidTimeMode.reads==reads,"Android Auto: remaining time 1:15, flag not read");
        TestLive.connection=2;TestLive.setupLane=false;b.root=root;
    }

    static void flag()throws Exception{
        AidTimeMode.reset(null);check(!AidTimeMode.arrival(0),"read error (null): remaining");
        File sub=new File(dir,"as-dir");sub.mkdir();AidTimeMode.reset(sub);check(!AidTimeMode.arrival(0),"a directory is not the flag");
        AidTimeMode.reset(new File(dir,"missing/AID_TIME_ARRIVAL"));check(!AidTimeMode.arrival(0),"missing parent: remaining");
        AidTimeMode.reset(new File("\0bad"));check(!AidTimeMode.arrival(0),"invalid path: remaining");
        check(AidTimeMode.FLAG.equals("/mnt/persist/pmcp/AID_TIME_ARRIVAL"),"flag path");
        File f=flagOn();long t=50000;
        for(int i=0;i<1000;i++)check(AidTimeMode.arrival(t+i),"cached on");
        check(AidTimeMode.reads==1,"one read per second");
        f.delete();
        check(AidTimeMode.arrival(t+999)&&AidTimeMode.reads==1,"change seen only after the period");
        check(!AidTimeMode.arrival(t+1000)&&AidTimeMode.reads==2,"second read after one second");
        new FileOutputStream(f).close();
        check(AidTimeMode.arrival(t+5)&&AidTimeMode.reads==3,"clock reversal reads again");
        flagOff();
    }

    static void sameWithoutFlag()throws Exception{
        int[] secs={0,59,60,61,899,3599,3600,4470,86399,359940};
        for(int i=0;i<secs.length;i++){
            bridge(2,secs[i]);flagOff();AidTimeMode.testClock=new int[]{18,20,10,0};
            int m=(secs[i]+59)/60;
            check(remaining(time(),m/60,m%60),"no flag: remaining time unchanged for "+secs[i]+" s");
        }
    }

    public static void main(String[] args)throws Exception{
        dir=new File(System.getProperty("java.io.tmpdir"),"pmcp-aidtime-"+System.currentTimeMillis());
        if(!dir.mkdirs())throw new IOException("temp dir");
        try{output();midnight();fallback();flag();sameWithoutFlag();}
        finally{new File(dir,"AID_TIME_ARRIVAL").delete();new File(dir,"as-dir").delete();dir.delete();}
        System.out.println("AID_TIME_PASS checks="+checks);
    }
}
