# SPDX-License-Identifier: GPL-3.0-or-later
"""Time on AID: "Remaining time" / "Arrival time" (next RC after pmcp 2.2.1; rg/build.sh mode lanes-uturn-asf-m-aa-r-wl,
after rglog.py), on the staged copies only.

    eta.py STAGED_LANE_DIR RG_LANES_DIR   -> patches the staged LiveBridge, copies AidTimeMode.java and TestAidTime.java

  LiveBridge destinationTime(): with the flag /mnt/persist/pmcp/AID_TIME_ARRIVAL (AidTimeMode, read at most once per
             second, any error = remaining time), a valid CarPlay route (wired or Wi-Fi) and a readable car clock, the
             cluster gets timeInfoType 1 (arrival) with the arrival hour/minute in car time and the stock 12/24 h flag.
             Otherwise, and always for Android Auto (phone 3), the remaining time exactly as before. Without the flag
             the output is the same as before.
  LiveBridge tick(): refreshes TimeToDestination when the shown arrival changes (car clock minute, flag on/off).
Each replacement must match exactly once.
"""
import pathlib
import shutil
import sys

lane_dir, src = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])


def patch(text, old, new, what):
    if text.count(old) != 1:
        sys.exit("eta.py: %s: expected text found %d times" % (what, text.count(old)))
    return text.replace(old, new)


for name in ("AidTimeMode", "TestAidTime"):
    shutil.copy2(src / (name + ".java"), lane_dir / (name + ".java"))

p = lane_dir / "LiveBridge.java"
s = p.read_text()
s = patch(s, """        int minutes=valid?(f.remainingSeconds+59)/60:0;
        // Remaining duration, not an assumed epoch/timezone for phone ETA.
        out.timeInfo.timeInfoType=0; out.timeInfo.navigationTimeFormat=0;
        out.timeInfo.hour=minutes/60; out.timeInfo.minute=minutes%60;
""", """        int minutes=valid?(f.remainingSeconds+59)/60:0;
        // pmcp "Time on AID" = "Arrival time" (AidTimeMode): car clock + remaining seconds, CarPlay only; any failure
        // falls through to the remaining time below
        int[] arrival=valid && phone!=3?AidTimeMode.arrivalTime(f.remainingSeconds,now()):null;
        if (arrival!=null) {
            out.timeInfo.timeInfoType=1; out.timeInfo.navigationTimeFormat=arrival[2];
            out.timeInfo.hour=arrival[0]; out.timeInfo.minute=arrival[1];
        } else {
        // Remaining duration, not an assumed epoch/timezone for phone ETA.
        out.timeInfo.timeInfoType=0; out.timeInfo.navigationTimeFormat=0;
        out.timeInfo.hour=minutes/60; out.timeInfo.minute=minutes%60;
        }
""", "destinationTime")
# LiveBridge.tick re-sends a function only on frame/view/road changes; the arrival also moves with the car clock and the
# flag (also at a standstill with an unchanged frame): track the shown arrival like publishedRoad and refresh
# TimeToDestination (bit 32) when it changes. Without the flag the key stays -1 = no extra refresh, output unchanged.
s = patch(s, """    String publishedRoad="";
""", """    String publishedRoad="";
    int publishedArrival=-1;
""", "publishedArrival field")
s = patch(s, """            if(!road.equals(publishedRoad)){publishedRoad=road;refreshPending|=64;}
""", """            if(!road.equals(publishedRoad)){publishedRoad=road;refreshPending|=64;}
            int arrival=AidTimeMode.key(frame.active && frame.remainingSeconds>=0 && hide==0 && phone!=3
                ?AidTimeMode.arrivalTime(frame.remainingSeconds,time):null);
            if(arrival!=publishedArrival){publishedArrival=arrival;refreshPending|=32;}
""", "tick arrival refresh")
p.write_text(s)
