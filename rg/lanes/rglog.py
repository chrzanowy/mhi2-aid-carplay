# SPDX-License-Identifier: GPL-3.0-or-later
"""Persistent change log of the route-guidance bridge (pmcp 2.2, user 2026-12-16: CarPlay logs to persistent storage,
not RAM; rg/build.sh mode lanes-uturn-asf-m-aa-r-wl, after roadnext.py), on the staged copies only.

    rglog.py STAGED_LANE_DIR RG_LANES_DIR   -> patches the staged LiveBridge, copies RgLog.java and TestRgLog.java

  LiveBridge status() (once a second on the bridge's own thread, while the RAM directory exists) keeps writing
             adapter-status.txt and guidance-evidence.txt as before, then calls rgLog(): states (mode, context, phone,
             source wired/wl/aa, error, feed fatal, guiding, lanes present, road present) and counters (failures, feed
             errors/recoveries, evidence rejects, not applied, source changes, route clears) go to RgLog, which appends
             a line to /mnt/ota/pmcp/logs/pmcp-rg.log when they change (rate-limited, 16 KB + .1). Ids, states and counts
             only, never text the phone sent. Every error is swallowed.
Each replacement must match exactly once.
"""
import pathlib
import shutil
import sys

lane_dir, src = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])


def patch(text, old, new, what):
    if text.count(old) != 1:
        sys.exit("rglog.py: %s: expected text found %d times" % (what, text.count(old)))
    return text.replace(old, new)


for name in ("RgLog", "TestRgLog"):
    shutil.copy2(src / (name + ".java"), lane_dir / (name + ".java"))

p = lane_dir / "LiveBridge.java"
s = p.read_text()
s = patch(s, """        } catch (IOException e) { failures++; }
    }
    public void run() {""", """        } catch (IOException e) { failures++; }
        rgLog(error);
    }
    // pmcp 2.2: the persistent change log (RgLog, /mnt/ota/pmcp/logs/pmcp-rg.log): states and counts only
    void rgLog(int error) {
        try {
            LiveModel.Frame f=incoming; long t=now(); String r=root; FeedRecovery p=productionFeed;
            String src=r==null?"-":r.equals(ROOT)?"wired":r.equals(AA_ROOT)?"aa":r.equals(WlSource.ROOT)?"wl":"other";
            StringBuffer k=new StringBuffer(128);
            k.append("mode=").append(mode).append(" context=").append(context).append(" phone=").append(phone)
                .append(" src=").append(src).append(" error=").append(error).append(" feed_fatal=").append(p!=null && p.fatal?1:0)
                .append(" guiding=").append(f!=null && f.active?1:0).append(" lanes=").append(f!=null && f.lanes.length>0?1:0)
                .append(" road=").append(RoadName.current(f,t).length()>0?1:0);
            StringBuffer c=new StringBuffer(128);
            c.append("failures=").append(failures).append(" feed_errors=").append(p==null?0:p.errors)
                .append(" feed_recoveries=").append(p==null?0:p.recoveries).append(" rejected=").append(GuidanceEvidence.rejected)
                .append(" not_applied=").append(GuidanceEvidence.notApplied).append(" source_changes=").append(GuidanceEvidence.sourceChanges)
                .append(" route_clears=").append(GuidanceEvidence.sourceClears+GuidanceEvidence.destinationClears);
            RgLog.update(t,k.toString(),c.toString());
        } catch (Throwable x) { }
    }
    public void run() {""", "status -> rgLog")
p.write_text(s)
