# SPDX-License-Identifier: GPL-3.0-or-later
"""Partial maneuver refreshes keep the arrow, and the arrow is logged (issue #12, vitor-uraeus 2026-12-22: the next road
was right while the arrow pointed straight ahead); rg/build.sh mode -wl, after eta.py, on the staged copies only.

    sticky.py STAGED_LANE_DIR RG_LANES_DIR   -> patches the staged LiveModel/LiveBridge, copies TestSticky.java

  LiveModel  a 0x5202 without the maneuver type (key 3) is a partial refresh: for the SAME maneuver index it keeps type,
             driving side, junction type and exit angle (keys 3, 8, 9, 11) of the stored record, as roadnext.py already did
             for the road (key 4). Before, only the road was kept, the type was unknown and the straight placeholder arrow
             showed. A key the refresh carries wins. A message WITH a type is complete: nothing is kept, so a missing angle
             never comes from another maneuver type.
             Indexes can be reused: a record whose maneuver was the head and is passed is "retired" and hands on nothing
             (also no road). Idea: tomasz-twardzicki MU1367 v1.6.6-e LiveModel (road text only there), GPL-3.0-or-later.
             Every cache reset (reroute, route end, source change) drops the records, as before.
  LiveBridge rgLog() also hands the shown arrow to RgLog.arrow(): one "arrow ..." line in pmcp-rg.log per change.
Each replacement must match exactly once.
"""
import pathlib
import shutil
import sys

lane_dir, src = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])


def patch(text, old, new, what):
    if text.count(old) != 1:
        sys.exit("sticky.py: %s: expected text found %d times" % (what, text.count(old)))
    return text.replace(old, new)


shutil.copy2(src / "TestSticky.java", lane_dir / "TestSticky.java")

p = lane_dir / "LiveModel.java"
s = p.read_text()
s = patch(s, "        String road=\"\";\n",
          "        String road=\"\";\n"
          "        /** pmcp #12: kept = type taken over from the stored record; retired = was the head and is passed. */\n"
          "        boolean kept, retired;\n", "Message fields")
s = patch(s, "            else if(cache[slot]!=null && cache[slot].v[1]==m.v[1] && cache[slot].road!=null)m.road=cache[slot].road;\n",
          "            else if(cache[slot]!=null && cache[slot].v[1]==m.v[1] && !cache[slot].retired && cache[slot].road!=null)m.road=cache[slot].road;\n"
          "            keep(m,cache[slot]);\n", "partial refresh")
s = patch(s, "    private boolean apply(Message m) {\n",
          "    // pmcp #12: type, side, junction, angle: what map() draws the arrow from\n"
          "    private static final int[] ARROW_KEYS={3,8,9,11};\n"
          "    /** 0x5202 messages without a type, and those of them that kept the stored type (pmcp-rg.log). */\n"
          "    long partials, partialsKept;\n"
          "    private void keep(Message m,Message old) {\n"
          "        if(m.has[3])return;\n"
          "        partials++;\n"
          "        if(old==null || old.v[1]!=m.v[1] || old.retired || !old.has[3])return;\n"
          "        for(int i=0;i<ARROW_KEYS.length;i++){\n"
          "            int k=ARROW_KEYS[i];\n"
          "            if(!m.has[k] && old.has[k]){m.has[k]=true;m.v[k]=old.v[k];}\n"
          "        }\n"
          "        m.kept=true;partialsKept++;\n"
          "    }\n"
          "    /** The head moved on: its record is used up; a later maneuver with the same index is another one. */\n"
          "    private void retire(int before) {\n"
          "        if(before<0 || before==head())return;\n"
          "        for(int i=0;i<cache.length;i++)if(cache[i]!=null && cache[i].v[1]==before)cache[i].retired=true;\n"
          "    }\n"
          "    private boolean apply(Message m) {\n", "keep/retire")
s = patch(s, "if (m.has[13]) order=m.order;", "if (m.has[13]) {int before=head();order=m.order;retire(before);}", "head change")
s = patch(s, "        public final int maneuverType;\n",
          "        public final int maneuverType;\n"
          "        /** pmcp #12, for pmcp-rg.log only: head index, type kept over a partial refresh, partial counters. */\n"
          "        int index=-1; boolean kept; long partials, partialsKept;\n", "Frame log fields")
i = s.index("        return new Frame((guiding(state) || rerouting) && changed>=0,")
j = s.index("\n", i)
line = s[i:j]
s = s[:i] + line.replace("        return new Frame(", "        Frame f=new Frame(", 1) + """
        Message h=rerouting?null:current();
        f.index=h==null?-1:(int)h.v[1];f.kept=h!=null && h.kept;f.partials=partials;f.partialsKept=partialsKept;
        return f;""" + s[j:]
p.write_text(s)

p = lane_dir / "LiveBridge.java"
s = p.read_text()
s = patch(s, "            RgLog.update(t,k.toString(),c.toString());\n",
          "            RgLog.arrow(t,arrowKey(f,t),f==null?\"\":new StringBuffer(48).append(\"m=\").append(f.meters)\n"
          "                .append(\" partial=\").append(f.partials).append(\" partial_kept=\").append(f.partialsKept).toString());\n"
          "            RgLog.update(t,k.toString(),c.toString());\n",
          "rgLog arrow")
s = patch(s, "    void rgLog(int error) {\n",
          "    /** pmcp #12: the arrow as descriptor() sends it: numbers only, never a road name. \"arrow=off\" without guidance. */\n"
          "    static String arrowKey(LiveModel.Frame f,long t) {\n"
          "        if(f==null || !f.active)return \"arrow=off\";\n"
          "        boolean p=placeholder(f);\n"
          "        return new StringBuffer(112).append(\"arrow=\").append(p?2:f.main).append('/').append(p?0:f.direction)\n"
          "            .append(\" type=\").append(f.maneuverType).append(\" index=\").append(f.index)\n"
          "            .append(\" placeholder=\").append(p?1:0).append(\" kept=\").append(f.kept?1:0)\n"
          "            .append(\" distance=\").append(f.validDistance && !p?1:0)\n"
          "            .append(\" next_road=\").append(f.nextRoad.length()>0?1:0)\n"
          "            .append(\" shows_next=\").append(f.nextRoad.length()>0 && phone!=3 && RoadNameMode.next(t)?1:0).toString();\n"
          "    }\n"
          "    void rgLog(int error) {\n", "arrowKey")
p.write_text(s)
