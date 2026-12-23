# Package E: native route guidance (package `rg`, port of tomasz-twardzicki MU1427 v1.2.0 to MU1161)

[Polska wersja: README.pl.md](README.pl.md)

Status: **works in the car (MU1161 + AID 791, October 2026): ETA, distance to destination and the manoeuvre arrow (once the car moves);
lanes with U-turn lanes since v1.3.0 (2026-10-31); in v1.4 also the arrow at the start of a route, the street name and the
distance bar before the manoeuvre (car test 2026-11-04).** Author of the solution: tomasz-twardzicki (GPL-3.0-or-later),
decoder and iAP2 maneuver type names after luka-dev; maneuver table of the fallbacks: harman-f; map base: omonob.
Sources: `upstream/tomasz` @ `024dd159` (MU1427), `7925a83` (MU1367 v1.4.0 lanes), `1d69473` (MU1367 v1.4.3),
`d20527f` (MU1367 v1.4.4), `MU1367-v1.4.5` / `MU1367-v1.4.6` (`6610cbb`, `d680311`).

Since v1.4 there is **one** route guidance Java package, `rg`. Since v1.7.0 it is built with
`rg/build.sh <profile> <lsd.jar> <dir> lanes-uturn-asf-m-aa-r` (v1.5.0-v1.6.0: `lanes-uturn-asf-m-aa`, v1.4.x: `lanes-uturn-asf-m`).
It holds everything below: the MU1427 port, his lanes, our U-turn lanes, his distance bar / street name / feed recovery,
the maneuver fallbacks, the quiet-route hold and (v1.5.0, `rg/lanes/aa.py`) the VW arrows from Android Auto: while an
Android Auto phone is connected (connection type 3) it reads the AA hook's mailbox `/ramdisk/pmcp-aa-rg`, and a quiet
route is held 10 s instead of 180 s (the hook repeats the route every 2.5 s while Google Maps navigates); with CarPlay
or no phone it behaves exactly like the v1.4.3 `rg` (the same test suites with the same results, plus `TestAa`).
The v1.3 packages `rg` (no lanes) and `rglu` are gone; `java-update` (main menu 4) replaces them, v1.4.x's `rg`, the
experimental cards' `rg-aa` and `rglua`, `rgluasf`, `rgluasfa`, `rgluasfm`, `rgluasfma` by this `rg` (on the unit `pmcp-rg-<sha8>.jar`; v1.7.x `pmcp-guidance7.jar`; v1.5.0-v1.6.0: `pmcp-guidance4.jar`).

What it gives on the AID:
- arrows and distance to the manoeuvre in the "arrows" view and on the HUD (also at the start of a route and at roundabout
  turns, see the fallbacks below);
- distance and time to destination on the bar above the map;
- native VW lane guidance, including U-turn lanes (when the phone app sends lanes and lane guidance is on in the VW);
- the VW distance bar (countdown bargraph) before a manoeuvre and the current street name.

## Components

| File | Origin | SHA-256 | Where on the unit |
|---|---|---|---|
| `ipod-drvr-iap2.so` (743,272 B) | Tomasz's patch chain on **our** driver (`76926bde…`, 743,196 B, shipped in v1.0-v1.3) + our log gate (`rg/driver/`) | `519ea3c5…` | `/mnt/app/armle/lib/dll/` |
| `iap2.cfg` (6,079 B) | **our** factory one + his `[ident]` | `c61407d9…b491` | `/mnt/system/etc/mm/` |
| `rgi-observer` (13,552 B) | our reader `pmcp-r1` (`rg/reader/reader.c`, derived from his `release/reader.c`), prebuilt in `rg/reader/prebuilt/` | `3166df9b…` | `/mnt/app/carplaymaps/rg/` |
| `pmcp-guidance.jar` (47,817 B) | `pmcp-rg.jar` of `rg/build.sh … lanes-uturn-asf-m`: his `PatchLive` on **our** NavSD classes + his helpers and features, our edits, then our `patcher/GuardLive.java` (every `LiveBridge` call guarded) | `13ca11c4…` | `/mnt/app/eso/hmi/lsd/jars/` |

Up to v1.3 the reader was Tomasz's prebuilt `rgi-observer` (16,606 B, `b683cef7…`) and the JAR was `pmcp-rg.jar`
(`717fb53c…`, no lanes) or `pmcp-rglu.jar` (`72ab7221…`, lanes + U-turn lanes). Without a mode `rg/build.sh` still gives
the base `717fb53c` byte for byte.

## Evidence of compatibility

1. **Driver:** our factory `ipod-drvr-iap2.so` (`7149a3e7…`), after substituting the usage block from MU1427 (0xae3f0–0xae48f:
   DATE, version `61.1`/`61.4`, TAGID, debuglink CRC), has **exactly** the hash of the factory MU1427 driver (`0ac13f43…`).
   So the code is byte for byte the same.
2. Tomasz's chain (`patch-driver.py` → `patch-publication.py` → `patch-activation.py`, clang ARM + pyelftools 0.31) on this
   file reproduces his released driver `3760797a…` **bit for bit**.
3. Our result = his result with our usage block. Differences from our stock: ELF program header (0x94–0xb1),
   6 hooks (0x63f0, 0x909c, 0x9260, 0xe138, 0x10ba8, 0x133a0), appended code (3,271 B). Checked automatically in `build.sh`.
4. **JAR:** 5 of the 6 MU1161 NavSD classes = MU1427 byte for byte, `LaneGuidance` = MU1427 + one serialization fix (the hook at the method
   entry fits). `PatchLive` passed all its assertions, and his `TestLive` on our classes: **123 assertions OK** (same as for him).
5. **Reader** (Tomasz's binary, v1.0-v1.3): imports only `libc.so.3`. All 43 strong imports are in the K4525 libc (`485e2a50…`, taken from `mifs-stage1` K4525).
   The 3 weak ones (`_Jv_RegisterClasses`, `__register_frame_info`, `__deregister_frame_info`) are compiler startup code.
   We do not have the MU1161 libc (backup without stage1); it ran on the unit from v1.0 on.

## Installation (GEM buttons)

Button "1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)" on the main screen does
all of this. Single steps in `pmcp_advanced` → `features`:

1. "Route guidance system on (iAP2 driver, iap2.cfg, reader)": saves the factory driver and cfg in `carplaymaps/rollback/`
   (hash), replaces the driver and cfg (remount `/mnt/app` and `/mnt/system`), installs the reader, and finally the marker
   `rg/SYSTEM_ON`. Does not touch the HMI; worst case: a problem with CarPlay/iPod, which "Route guidance system off
   (factory iAP2 driver and iap2.cfg)" or "5. Remove everything (back to factory files)" undoes.
2. "On rg: route guidance: arrows, lanes, distance bar, street, ETA (needs Route guidance system)": the JAR through the
   Java mechanism with a trial start.
3. Updating from an earlier card: main "1. Install all" (it removes everything first, then installs this card's versions) does it; there are no separate buttons. The `rg-update` action replaces
   only the v1.0-v1.3 driver `76926bde…` and Tomasz's reader `b683cef7…` (staged and hashed, factory copies kept;
   "Status" shows "Route guidance system: old" before). The `java-update` action makes one new set in which `rg`, `rglu` or an experimental variant becomes this `rg` (new JAR file name,
   so the old set stays intact until `HMI_BOOT` switches; one trial start, then "2. Confirm").
4. The reader starts in the background from our `lsd.sh` block, only when `SYSTEM_ON` is present and the Java set loads
   (with Tomasz's arguments: `start-live /dev/ipod0/rgi-events /ramdisk/carplay-route-guidance`).

## Differences from Tomasz and things to do

- Time format: like Tomasz, the AID shows the remaining time by default (a design decision: it does not depend on the
  phone's time zone). The arrival time on photo `IMG_1083` (18:42) is the factory VW navigation, not our path. Since the
  RC after 2.2.1 the settings row "Time on AID" = Arrival time (`/mnt/persist/pmcp/AID_TIME_ARRIVAL`, rg/lanes/eta.py,
  `AidTimeMode.java`) sends `timeInfoType` 1 with the arrival in car time: the head unit's clock (HMI date target, the
  object behind the stock `ASLTimeAndDateServiceTarget`) plus the phone's remaining seconds, nearest minute, wrapped past
  midnight; 12/24 h as the stock `setTimeInfo` (system time format). No car clock = remaining time. CarPlay only.
- His installer accepts only MU1427. Ours is our own (pmcp), with hashes instead of sizes alone.
- His reader stops for good when the driver read hangs; ours does not (reader `pmcp-r1` below).
- Speed limit: iAP2 route guidance carries no numeric speed limit (research by
  [maxim-smirnov/mhi2-carplay-cluster](https://github.com/maxim-smirnov/mhi2-carplay-cluster) on iOS 26.6/27), so there
  is nothing to pass to the VW cluster.

## Native VW lane guidance with U-turn lanes (since v1.3.0)

Port of Tomasz's lane guidance from MU1367 v1.4.0 (`upstream/tomasz` @ `7925a83`, works in his car). The files `rg/lanes/stage.py`,
`LaneData.java` and `TestLanes.java` are copied unchanged and pinned by hash. `apply_lanes.py` runs his `stage.guidance()`
on the same pinned bridge sources as the base; the bridge sources at `7925a83` are byte for byte the same as at `024dd159`.

- Data: iAP2 RouteGuidanceLaneGuidanceInformation `0x5204` (already in our `iap2.cfg` and reader).
- To the AID through the factory `LaneGuidance.computeFullLaneGuidanceList`: two `getLaneGuidance` calls -> `laneIterator`,
  `getRouteGuidanceState` -> `descriptorRouteState`, `isSetupLaneGuidanceActive` -> `lanesVisible` (the patcher checks 2/1/1;
  our class has the same layout). Factory window of 6 lanes, the "lane guidance" setting in the VW menu keeps working.
- `GuardLive ... lanes`: 6 guarded calls in `LaneGuidance`; on a helper error `laneIterator` and `lanesVisible`
  fall back to the factory `getLaneGuidance()` / `isSetupLaneGuidanceActive()`.
- U-turn lanes: Tomasz's lane table has no U-turn arrow. `rg/lanes/uturn.py` (on the staged copies, his files stay unchanged)
  maps a U-turn lane to the VW lane symbols 114 (left) and 146 (right) and adds the matching cases to `TestLanes`.
  Checked in the car (MU1161 + AID 791, 2026-10-31): the U-turn lane shows with its own arrow.
- Lanes show only when the phone app sends them and lane guidance is enabled in the VW.

## Distance bar, street name and feed recovery (v1.4)

Three features of tomasz-twardzicki's MU1367 v1.4.3 (`upstream/tomasz` @ `1d69473`, `MU1367/integration/src/guidance`), put
by `rg/lanes/asf.py` as counted edits onto our lanes + U-turn sources:
- **a**: the native VW distance bar (bargraph) before a manoeuvre (`ArrowProgress`): 200 m window, 2000 m for motorway exits
  (iAP2 types 8/22/23), only for the factory `verifiedBapBargraphSetting` mains.
- **s**: the current street in the VW turn-to field (`RoadName`, a 7th patched NavSD class `TurnToInfo`, guarded like the
  others: on an error the factory text).
- **f**: `FeedRecovery`: a mailbox read error no longer stops guidance until the next start; retry after 1 s from a fresh
  baseline, first failure in `failure-first.txt` (max. 768 B).
- Not taken from v1.4.3: placeholder arrow, new lane encoding, LaneEvidence, ownership diagnostics.
- Tests: his TestArrow / TestRoad / TestRecovery (copied unchanged, pinned), besides TestLive and TestLanes.

## Maneuver fallbacks (v1.4)

`rg/lanes/maneuvers.py`. Tomasz's `LiveModel.map()` shows no arrow when iOS leaves out a field (exit angle, junction type,
driving side); the most visible case is the start of a route (type 11 without an angle), where the first arrow appeared
only at the second maneuver. Everything the strict map already maps stays exactly the same; only its "no arrow" results
(main 0) are filled from harman-f/mhi2_altscreen_carplay `MibrRgiManeuvers.java` (git `c01bbdc`, Skoda MU1440, same VW
BAP main elements, GPL-3.0): start of route / ferry exit without angle -> straight, turns without junction type -> the
type's own direction, missing driving side -> right-hand traffic, ramps without angle -> slight to the traffic side
(right-hand traffic assumed when the side is missing: the car drives in Poland). A turn type at a roundabout (junction 1)
becomes the roundabout symbol with that exit direction instead of a plain turn. Highway change (51) and roundabout exits
28-46 without an angle stay empty (no guessing). The distance bar also shows on these fallback arrows. Test:
`TestManeuvers` (every type x junction x side x angle sample: strict results unchanged, only VW mains in use; fallbacks;
end-to-end start of route). Tomasz's `TestLive vectors` harness compares against his strict mapping and is expected to
differ on this JAR. The GEM button "RG last maneuver" shows the strict mapping; where it says main 0 the `rg` package may
still show a fallback arrow.

## Reroute, placeholder arrow, U-turn side, Apple Maps names (v1.7.0, MU1367 v1.4.5/v1.4.6)

`rg/lanes/v146.py` (build mode `lanes-uturn-asf-m-aa-r`, after `aa.py`) ports the CarPlay guidance fixes of
tomasz-twardzicki's MU1367 v1.4.5 (tag `MU1367-v1.4.5`, Java of v1.4.5-e `6610cbb`) and v1.4.6 (tag `MU1367-v1.4.6`,
Java of v1.4.6-e `d680311`) as counted edits on our sources. His `GuidanceEvidence.java` and tests (`TestReroute`,
`TestSourceName`, `TestUturnSide`, `TestPlaceholder`, `TestQuietQnx`) are copied unchanged into `rg/lanes/v146/` and
pinned. Not vehicle-tested upstream (his notes: "no vehicle result") nor here yet.

**Since v1.7.0, Android Auto 1.1 (audit A171):** in mode `lanes-uturn-asf-m-aa-r` the build also runs `rg/lanes/aa11.py`
(after `v146.py`). The AA hook now sends Google Maps' road name, lanes and destination distance / time; LiveBridge
publishes them with Android Auto only while `com.pmcp.kv.KombiView.mapShown()` is 0, i.e. the AID does not show the AA
map (datapool 1110045, which followed every view switch on the 2026-11-11 drive; an unknown view hides them). Hidden:
TurnToInfo empty, no lanes, DistanceToDestination / TimeToDestination invalid; the arrow and the distance to the turn
stay. A view change re-sends the four functions at the next 250 ms tick. LiveBridge compiles against KombiView, which
the AA block packages into the same jar. Test: `rg/lanes/TestAa11.java` (`AA11_PASS`). Card file `pmcp-rg-<sha8>.jar` (v1.7.x: `pmcp-guidance7.jar`).

- **Reroute.** A reroute arrives as route states 1, 5, 0, 3, 1 within about half a second, then the new list starts at a
  start-of-route step with 0 m. Before, that was a new trip: distance, bar, street and arrival were lost. Now the VW
  "calculating route" symbol (`CALC_ROUTE`, main element 9) shows and distance, bar, street and arrival keep their values
  until the phone reports a real distance again. After the phone is back to guiding (state 1) that wait is at most 20 s
  or 5 s of phone silence, and then the held distance is dropped (pmcp: our start-of-route arrow would otherwise show
  the old route's distance). A phone that stays in state 3/5 is held like any quiet route, up to 180 s (`HOLD_MS`, as
  in Tomasz's code). A stop inside a reroute ends
  guidance 1.5 s later. Route end, a new destination, another app, disconnect and VW navigation still clear at once.
- **Placeholder arrow.** An active route without any manoeuvre yet shows the straight `DIRECTION_TO_DESTINATION` arrow
  (main element 2) without a distance. Our difference: only when no manoeuvre is known at all, and not with Android Auto.
  A known manoeuvre that neither the strict map nor our fallbacks map stays empty (highway change, roundabout exit
  without angle), and the start of a route keeps our straight turn arrow with its distance (`maneuvers.py`).
- **U-turn side.** A lane at exactly 180° has no side: it stays the left U-turn (114) unless the phone says left-hand
  traffic (then 146). The main U-turn arrow at exactly ±180° follows the driving side when the phone sends one; in
  right-hand traffic that is now the left U-turn arrow (before: right for +180). Not for Android Auto: our AA hook
  signs the U-turn angle itself (−180 left, +180 right) and always sends side 0, so its arrow is unchanged.
- **Apple Maps names.** Some phones alternate "Apple Maps" and a translated name (Polish: "Mapy Apple") within one route.
  Each change was taken as another app and cleared the stored manoeuvres and lanes, which Apple Maps does not resend.
  Names containing the word "Apple" are now the same app. `guidance-evidence.txt` adds `route_clears source=…
  destination=…` and a bounded `source_flips` log (time, route state, what the message carried; never any text).
- Tests: his five tests above on our JAR (`TestReroute`: two lines expect our start-of-route straight arrow instead of
  his empty one; `TestArrow`/`TestRoad` with his v1.4.5 changes) and `TestPmcp146` for our differences (Android Auto
  U-turn sign, no placeholder for a known manoeuvre or with Android Auto, old lanes gone in a reroute).

## Road name on AID: current or next road (2.2, issue #12)

`rg/lanes/roadnext.py` (mode `-wl`, after `wl.py`) on the staged sources, with `RoadNameMode.java` and `TestRoadNext.java`:
- The settings page row "Road name on AID" (package `ui`) writes `/mnt/persist/pmcp/ROAD_NAME_NEXT` for **Next road**
  and removes it for **Current road** (the default). `RoadNameMode` looks at the file at most once per second (cached in
  between, a clock reversal reads again); any error counts as "current".
- Next road = the road of the upcoming (head) manoeuvre, iAP2 0x5202 key 4 (the field `passedRoad()` already reads for
  passed manoeuvres), with the same route lease as the current road. If that manoeuvre has no road (or the route is
  being recalculated) the field falls back to the current road as before (0x5201 key 3, else the road of a manoeuvre
  proven passed), else it stays empty. As for the 0x5201 road, an omitted key 4 is unchanged state: a refresh of
  the same manoeuvre index without key 4 keeps its road, a present key 4 (also empty) replaces it, a new index starts
  empty, and a reroute, route end or source change drops it.
- Without the file `RoadName.shown()` is exactly `RoadName.current()`, so the output is the same as before. Android
  Auto (connection 3) always shows the current road and the flag is not read (its hook sends no manoeuvre road).
- `adapter-status.txt` keeps `road_present` of the current road. Tests: `TestRoadNext` (model, flag errors, read rate,
  the real patched factory stage), all earlier suites unchanged.

## Persistent change log (2.2)

`rg/lanes/rglog.py` (mode `-wl`, after `roadnext.py`) with `RgLog.java` and `TestRgLog.java`: once a second
`LiveBridge.status()` (the bridge's own thread) still writes `adapter-status.txt` and `guidance-evidence.txt` to RAM,
then hands its states (mode, context, phone, source wired/wl/aa, error, feed fatal, guiding, lanes present, road
present) and counters (failures, feed errors/recoveries, evidence rejects, not applied, source changes, route clears)
to `RgLog`. A changed state is one line in `/mnt/ota/pmcp/logs/pmcp-rg.log` at most once a second, counters alone at
most once a minute (coalesced), at most 6 state lines a minute (a key that keeps flipping is counted as `flaps=N` on the next window's line), 16 KB then one older `.1`, only while the log directory exists (as
`pmcp-kombi-view.log`). States and counts only: never a road name, destination or other text from the phone. Every
error is swallowed. `cp-log-save` adds it to the CarPlay log; the log card copies the directory; "Delete saved logs"
empties it; restore removes it.

## Partial maneuver refreshes (issue #12, 2026-12-23)

`rg/lanes/sticky.py` (mode `-wl`, after `eta.py`) with `TestSticky.java`:
- A 0x5202 without the type (key 3) is a partial refresh: for the same maneuver index it keeps type, driving side,
  junction type and exit angle (keys 3, 8, 9, 11), as the road (key 4) already did. Before, the road stayed and the
  arrow became the straight placeholder. A key the refresh carries wins; a message with a type is complete.
- Indexes can be reused: once the head has moved on, the passed record hands on nothing, also no road (idea:
  tomasz-twardzicki, MU1367 v1.6.6-e `LiveModel`).
- `pmcp-rg.log` gets one `arrow=<main>/<direction>` line per change of the shown arrow, at most one a second and 12 a
  minute (`skipped=N` = changes not written): maneuver type, index, `placeholder`, `kept`, whether distance and next road
  are there, metres and the number of partial refreshes. Numbers only. A straight arrow with `placeholder=0` came from the
  phone; with `placeholder=1` the type was never sent.
- The JAR manifest now holds only the build id: Java refuses a whole JAR whose manifest has a line above 512 bytes.

## iAP2 driver log gate (v1.4, `rg/driver/`)

Tomasz's B2 hook logs every received route guidance message byte by byte to `/dev/shmem/iap2.log`, on the iAP2 receive
thread, always. `rg/driver/log-gate.S` (76 bytes, assembled bytes committed as `rg/driver/log-gate.bin`, pinned) is
appended to the injected segment by `patch-log-gate.py`, which moves one branch: the log now runs only when the file
`/dev/shmem/pmcp-rgi-debug` exists (default off). Every other byte of the driver stays identical (checked). Result
`519ea3c5…` (743,272 B). No Docker or QNX toolchain is needed; `PMCP_GATE_REBUILD=1` reassembles the bytes in Docker
(`rg/driver/build-gate.sh`) and must give the same bytes.

## Reader `pmcp-r1` (v1.4, `rg/reader/`)

Tomasz's prebuilt reader (`b683cef7…`) ended for good 1.5 s after the driver read stopped delivering data, so guidance
stayed dead until the next unit start. `rg/reader/reader.c` (GPL, derived from his `reader.c`; worker, snapshot
validation and the RGM1 mailbox format unchanged) adds a supervisor: when the worker's read hangs it writes one
"invalid" record after 1 s, kills the worker after 10 s and starts a new one with a growing delay, and never exits for
good. A file lock (`reader.lock`) keeps a second reader off the same directory. The binary is committed as
`rg/reader/prebuilt/rgi-observer` (`3166df9b…`, 13,552 B); `rg/reader/build.sh` rebuilds it in Docker (optional).

