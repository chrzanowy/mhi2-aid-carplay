# SPDX-License-Identifier: GPL-3.0-or-later
"""Road name on AID: "Current road" / "Next road" (issue #12, pmcp 2.2; rg/build.sh mode lanes-uturn-asf-m-aa-r-wl,
after wl.py), on the staged copies only.

    roadnext.py STAGED_LANE_DIR RG_LANES_DIR   -> patches the staged LiveModel/RoadName/LiveBridge,
                                                  copies RoadNameMode.java and TestRoadNext.java

  LiveModel  Frame.nextRoad: the road of the upcoming (head) maneuver, iAP2 0x5202 key 4 (the same field passedRoad()
             reads for passed maneuvers); "" while rerouting, without a current maneuver, or when the text is invalid.
             Delta rule as for the 0x5201 road: a refresh of the same maneuver index without key 4 keeps its road, a
             present key 4 (also empty) replaces it, a new index starts empty; cache resets drop it.
  RoadName   shown(f,time): with the flag /mnt/persist/pmcp/ROAD_NAME_NEXT (RoadNameMode, read at most once per second,
             any error = current) and a fresh active route, nextRoad when it is not empty; otherwise current(f,time)
             unchanged (0x5201 key 3, else the road of a maneuver proven passed, else ""). Android Auto (phone 3) always
             gets current(): its hook sends no maneuver road.
  LiveBridge the two turn-to call sites (refresh check and the factory stage) use shown(); the adapter status keeps
             current(). Without the flag the output is the same as before.
Each replacement must match exactly once.
"""
import pathlib
import shutil
import sys

lane_dir, src = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])


def patch(text, old, new, what):
    if text.count(old) != 1:
        sys.exit("roadnext.py: %s: expected text found %d times" % (what, text.count(old)))
    return text.replace(old, new)


for name in ("RoadNameMode", "TestRoadNext"):
    shutil.copy2(src / (name + ".java"), lane_dir / (name + ".java"))

p = lane_dir / "LiveModel.java"
s = p.read_text()
s = patch(s, "        public final int maneuverType;\n",
          "        public final int maneuverType;\n"
          "        /** pmcp #12: the road of the upcoming maneuver (0x5202 key 4), \"\" when unknown. */\n"
          "        public final String nextRoad;\n", "Frame field")
s = patch(s, """        Frame(boolean a,int m,int d,int distance,int remaining,int seconds,long p,long c,long e,LaneData[] values,long at,String road,long roadTime,int kind) {
            maneuverType=kind;""", """        Frame(boolean a,int m,int d,int distance,int remaining,int seconds,long p,long c,long e,LaneData[] values,long at,String road,long roadTime,int kind) {
            this(a,m,d,distance,remaining,seconds,p,c,e,values,at,road,roadTime,kind,"");
        }
        Frame(boolean a,int m,int d,int distance,int remaining,int seconds,long p,long c,long e,LaneData[] values,long at,String road,long roadTime,int kind,String next) {
            nextRoad=next==null?"":next;
            maneuverType=kind;""", "Frame constructor")
s = patch(s, "routeStatusAt,currentRoad,roadAt,rerouting?reroutingType:maneuverType());",
          "routeStatusAt,currentRoad,roadAt,rerouting?reroutingType:maneuverType(),rerouting?\"\":nextRoad());",
          "frame()")
s = patch(s, "        boolean[] has = new boolean[21];\n",
          "        boolean[] has = new boolean[21];\n"
          "        /** pmcp #12: this maneuver's road (key 4), kept over a refresh of the same index without key 4. */\n"
          "        String road=\"\";\n", "Message.road")
# 0x5202 deltas: an omitted key 4 is unchanged state for the SAME maneuver index (as the 0x5201 road); a present key
# (also empty) replaces it; a new index starts empty. Every cache reset (reroute, route end, source change) drops it.
s = patch(s, "            cache[slot]=m; ages[slot]=++age;\n",
          "            if(m.has[4]){try{m.road=RoadName.decode(m.raw[4]);}catch(Throwable t){m.road=\"\";}}\n"
          "            else if(cache[slot]!=null && cache[slot].v[1]==m.v[1] && cache[slot].road!=null)m.road=cache[slot].road;\n"
          "            cache[slot]=m; ages[slot]=++age;\n", "sticky maneuver road")
s = patch(s, "    private int maneuverType(){",
          "    // pmcp #12: the road of the upcoming (head) maneuver; \"\" when there is none or its text is invalid\n"
          "    private String nextRoad(){Message m=current();return m==null || m.road==null?\"\":m.road;}\n"
          "    private int maneuverType(){", "nextRoad()")
p.write_text(s)

p = lane_dir / "RoadName.java"
s = p.read_text()
s = patch(s, """            && f.currentRoad!=null?f.currentRoad:"";
    }
}
""", """            && f.currentRoad!=null?f.currentRoad:"";
    }
    // pmcp #12: the settings page row "Road name on AID" = "Next road" (RoadNameMode): the road of the upcoming
    // maneuver while the route context is fresh (same lease as current()); otherwise, and always for Android Auto,
    // current() unchanged. Without the flag this is exactly current().
    static String shown(LiveModel.Frame f,long time){
        String road=current(f,time);
        if(f==null || LiveBridge.phone==3 || !RoadNameMode.next(time))return road;
        return f.active && f.laneAt>=0 && time>=f.laneAt && time-f.laneAt<LiveBridge.hold()
            && f.nextRoad!=null && f.nextRoad.length()>0?f.nextRoad:road;
    }
}
""", "RoadName.shown")
p.write_text(s)

p = lane_dir / "LiveBridge.java"
s = p.read_text()
s = patch(s, 'String road=SpeedLimitText.preview(hide==1?"":RoadName.current(frame,time));',
          'String road=SpeedLimitText.preview(hide==1?"":RoadName.shown(frame,time));', "refresh road")
s = patch(s, 'out.turnToInfo.setContent(SpeedLimitText.apply(aaMapHides()?"":RoadName.current(f,now())));',
          'out.turnToInfo.setContent(SpeedLimitText.apply(aaMapHides()?"":RoadName.shown(f,now())));', "turnTo")
p.write_text(s)
