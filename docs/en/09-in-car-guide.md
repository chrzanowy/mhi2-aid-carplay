# In-car guide: step-by-step installation (Passat B8, MHI2 MU1161, AID 791)

Installer version: **`pmcp-2.2.3-mu1161-791-…`** (the suffix is the build time, YYYYMMDDHHMM, e.g. `pmcp-2.2.3-mu1161-791-202611291244`; it is the first line of
`BUILD-MANIFEST.txt` and is shown in `PMCP_INSTRUKCJA.txt` on card 1 and at the top of the green menu screen).
All green menu labels are in English (since v1.4), quoted below exactly as on the screen.

Everything is done in **one visit to the car**:

```
card 1:  1. Install all  →  restart  →  test  →  works from now on
         (Android Auto is part of 1; see 13-android-auto-guide.md)
```

Main screen of the release card (GEM → `=>M.I.B.<=`):

1. "1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)"
2. "2. Status (read-only)": one line each for CarPlay, wireless CarPlay, Android Auto, the Java packages, the MOST
   bridge and route guidance, then `Problems: none` or the problems (details: `pmcp_advanced` → `diagnostics` →
   "Status details (read-only)")
3. "3. Remove everything (back to factory files)"
4. "4. Delete saved logs: CarPlay and Android Auto (after the log card copied them)"

There is no trial start and nothing to confirm. What you install stays installed at once. Then restart.
(Experimental cards, whose version contains "-exp-", still use the old trial start with Confirm. This guide is for release cards.)

Below them is `pmcp_advanced` (diagnostics including "Status details (read-only)", "Check card and unit (read-only)", saving logs, single features on/off
including the optional `sl` package, "Bridge status (read-only)", "Teardown shim: off/on", Android Auto details).
Since 2.2.1 the install also adds a small library to the factory `dio_manager` so unplugging the CarPlay cable ends
cleanly (no black screen). If CarPlay misbehaves after unplugging: `pmcp_advanced` → `diagnostics` → "Teardown shim: off
(dio_manager without pmcp-teardown.so; from the next unit start)", then restart; "Teardown shim: on (default; from the
next unit start)" brings it back. "3. Remove everything (back to factory files)" also removes it.

## Cards

| Card | Label | What it does | Note |
|---|---|---|---|
| **1 – install** | `INSTALL` | M.I.B. 3.6.0 + the installer, everything from the green menu, one action at a time | nothing starts by itself |
| **2 – rescue** | `RESCUE - DO NOT INSERT` | when inserted, the unit enters update mode **by itself** and undoes the Java changes | emergencies only; keep it out of the slot |

Both cards are made with the copy helper from the release zip (`README-FIRST.txt`). Always **only one card in the unit**,
always slot **SD1**.

## Rules for every step

- Power: battery charger/booster, or the engine running (outdoors). Ignition ON.
- **Do not interrupt** an action in the green menu (no "Back", do not pull the card) until the result is on the screen.
- Every action ends with a `PMCP_..._OK` line (good) or `PMCP_FAIL ...` (nothing was changed, or it was rolled back). On `FAIL`
  do not press anything else; take a photo of the screen.
- The SD card is read-only in the green menu, so the installer keeps each button's result on the unit
  (`/mnt/persist/pmcp/gem.log`, about 64 KB; the log card copies it; read-only buttons only add their output to it). **Photograph the result of every action.**
- Entering the green menu: hold **MENU for ~10 s** → `=>M.I.B.<=` (our main buttons are shown directly, no extra clicks). The header must show the version
  of your build (`pmcp-2.2.3-mu1161-791-…`); a different version = stop.
- "Restart" = **hold the volume knob for ~10 s** (the unit switches off and boots again). Switching the car off and on
  again right away is not a restart (the unit has not gone to sleep yet).

---

## Step 1. Install all

1. Insert **card 1**. Green menu → `=>M.I.B.<=` (our main buttons are shown directly).
2. **"1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)"**.
   It first removes any earlier install (back to the verified factory files; on a factory unit there is nothing to remove),
   then installs fresh: the map (`map-square-kf10`, 30 frames per second with an IDR (keyframe) every 10 frames, with our own
   MOST bridge pmcp-most), the route guidance system, the Java packages nai, np, rg, zoom, dn, ui, and Android Auto.
   It ends with **`PMCP_INSTALL_ALL_OK`**. On any other firmware the installer stops and changes nothing.
3. Restart (knob ~10 s).

(`map-square-kf10` is the default layout: the mathsls fork's layout, map only, closer to square; as chosen in the car tests of
2026-11-29. After the install VW shows the manoeuvre, ETA and distance natively.)

If anything is unclear before or after, `pmcp_advanced` → `diagnostics` has read-only buttons that change nothing:
**"Check card and unit (read-only)"** (takes a few seconds, hashes are computed by the unit's factory `sha1sum`), **"Diagnostics (read-only,
photograph the screen)"** (the unit's state), "Start timeline" (seconds from unit start to CarPlay, MOST, navigation),
"RG last maneuver" (what the iPhone last sent for guidance and which VW arrow the strict mapping gives; where it says main 0
the guidance package may still show a fallback arrow, e.g. at the start of a route or at a roundabout) and "Navigation
diagnostics" (why the VW navigation does not start).

## Step 2. Restart and test

The Java packages change how the head unit screen starts. Nothing needs to be confirmed: the set loads at every start.

1. Restart (knob ~10 s).
2. Connect the iPhone (CarPlay), open Apple Maps or Google Maps and **start guidance to a destination**. Switch the AID view to
   navigation/map. AID controls in this car (right side of the steering wheel): **view buttons** (cluster layout), **OK**
   between them, **up/down** next to them (cluster tabs/menu). The left side of the wheel is for driver assistance.
   Select the **Navigation** tab (up/down), then step through the layouts with the view buttons: the CarPlay map appears in
   the small centre dial and in the large full-width layout.
3. Check:
   - the unit starts normally (screen, radio, menus), **CarPlay connects** (wired; plug/unplug once) and the CarPlay map is on the AID,
     with nothing running under the VW dials and bars;
   - lanes: at a junction with lanes, the VW lane display on the AID (lane guidance must be on in the VW settings and sent by
     the phone app); a U-turn lane shows its own arrow;
   - route guidance details: an arrow right at the start of the route, the distance bar counting down before a manoeuvre,
     the current street name, and the roundabout symbol with the exit direction at roundabout turns;
   - guidance in Apple Maps: the CarPlay map **stays** on the AID (NavActiveIgnore); time and distance to destination on the
     VW bar and in the left dial; the turn arrow and the distance to the manoeuvre (the arrow appears once the car moves).
     Google Maps shows the same; Waze only with its beta version, the public one does not send this data
     ([table per app](../../README.md#carplay-navigation-apps-on-the-aid));
   - CarPlay music (Spotify/Apple Music): title and artist in the AID media view;
   - map view on the AID: a **short** press of the up/down arrow on the wheel zooms in/out (holding does nothing);
   - day/night: after a start in daylight with the lights off (not AUTO) the AID map is light; with the lights on, dark;
   - Android Auto, if you use it: connect the Android phone (cable) in this start as well, start a route in Google Maps
     ([13-android-auto-guide.md](13-android-auto-guide.md)).
4. Everything works → nothing to confirm, you are done. **"2. Status (read-only)"** shows `CP: ... - OK`, the Java packages and `Problems: none`.
5. Something is wrong or the screen stays black → restart (knob ~10 s). If it still does not work:
   **"3. Remove everything (back to factory files)"**, then restart. To find out which feature is the problem, enable them one at a
   time ([advanced](#advanced-one-feature-at-a-time)). Black screen or a restart loop: the rescue card (card 2, see below).

**If the AID shows no picture:**
1. On the iPhone: Settings → General → CarPlay → this car → **"Forget This Car"**, reconnect.
2. Still nothing: the map layout buttons were removed from the menu as not useful (only the default
   `map-square-kf10` is installed). Report the problem with "Diagnostics" and the logs (layouts:
   [AID frame map](../aid-frame-map.html)).

The worst outcome of a failed install is no CarPlay picture: the green menu with "3. Remove everything (back to factory files)"
always works.

## Updating from an earlier version

From any earlier release (tested from v1.9.0) it is the same as a new install:

1. Make **card 1 from this release** and insert it.
2. **"1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)"**
   → `PMCP_INSTALL_ALL_OK`. It removes the earlier install first (back to the verified factory files) and installs this
   release's versions of everything, so nothing else needs to be pressed.
3. Restart (knob ~10 s). Check that CarPlay connects, then the arrows (also right at the start of a route),
   lanes, the distance bar and the street name. With Android Auto: connect the phone in this start as well.
4. Nothing to confirm.
5. Make a **new card 2** (copy helper option 2) when coming from v1.0-v1.3: rescue cards made before v1.4 do not restore the v1.4 iAP2 driver.

The package `sl` and its speed-limit mode are not kept by "Install all" (`sl` is optional): to use it again, turn it on in
`pmcp_advanced` → `features` ("On sl", see below) and set the mode again.

Android Auto in the car, and how to remove it: [13-android-auto-guide.md](13-android-auto-guide.md).

---

# Emergency: card 2 (rescue)

Only if the screen stays black or keeps restarting and the knob does not help:

1. Insert **card 2** into SD1 and wait (up to ~60 s). The unit enters update mode by itself and may restart several times.
   On the question in the update menu → **Continue**. Do not pull the card while it updates.
2. When the unit is back on its normal screen → remove card 2. The Java part and the route guidance system are undone
   (factory `lsd.sh`, our JARs removed, `/mnt/persist/pmcp/DISABLED`, factory iAP2 driver and `iap2.cfg`); the map stays.
3. Card 1 → "3. Remove everything (back to factory files)" if you want the map gone as well.
4. M.I.B. disarms card 2 after use (`Swdlautorun.txt` → `_Swdlautorun.txt`), so it cannot loop. Re-arm it on a computer:
   copy helper, option **3** (it also shows the result: `PMCP_RESCUE_LOG.txt`, `RESULT=OK`, ending with
   `=== PMCP RESCUE end ===`; a card made before v1.4 writes `PMCP_RATUNEK_LOG.txt` with `WYNIK=OK`).

Optional: card 2 can be tested once on a working unit before step 1. On a unit without our files it changes nothing of
ours (M.I.B. 3.6.0 is installed again on the way). Re-arm it afterwards with option 3.

# Rollback and failures

| Situation | What to do |
|---|---|
| No picture on the AID | iPhone: "Forget This Car", reconnect; then report it with "Diagnostics" and logs (step 2) |
| Black screen / boot logo looping after the install | knob ~10 s; if it stays, **card 2** (emergency above) |
| A feature misbehaves | "3. Remove everything (back to factory files)", restart, then enable features one at a time ([advanced](#advanced-one-feature-at-a-time)) |
| CarPlay does not connect after the install | `pmcp_advanced` → `features` → "Route guidance system off (factory iAP2 driver and iap2.cfg)", restart |
| Black screen that the knob does not fix | **card 2** (emergency above), then card 1 → "3. Remove everything (back to factory files)" |
| Roll back everything | "3. Remove everything (back to factory files)" → `PMCP_RESTORE_OK` → restart (factory unit) |
| Start again with this card (an older or unknown install, or something mixed) | "1. Install all: ..." removes everything first and installs fresh → `PMCP_INSTALL_ALL_OK` → restart; turn `sl` and its speed-limit mode on again afterwards if you use them |
| Any `PMCP_FAIL` or anything unclear | do not press anything else, photograph the screen, "Diagnostics" (read-only) |

The only allowed firmware update is the official K4525. Never cross-flash firmware from another model.

---

# Advanced: one feature at a time

Instead of the features in "1. Install all", they can be enabled one by one in **`pmcp_advanced` → `features`**. Every "On ..."
makes a new set that stays installed at once → restart → test. "Off ..." goes back to the set without that package. After a restart
"Status" shows which set is in use.

1. **"On nai: AID map stays while the iPhone navigates (NavActiveIgnore)"**.
   Check: guidance in Apple Maps, the CarPlay map stays on the AID.
2. **"On np: CarPlay song title and artist on the AID"**.
3. Route guidance, two parts:
   - **"Route guidance system on (iAP2 driver, iap2.cfg, reader)"** (not Java) → restart → check **only that
     CarPlay connects**. If not: **"Route guidance system off (factory iAP2 driver and iap2.cfg)"**, restart, and skip
     the next item.
   - **"On rg: route guidance: arrows, lanes, distance bar, street, ETA (needs Route guidance system)"**.
   - From an earlier card: there are no separate buttons; main **"1. Install all: ..."** removes the earlier card's driver, reader and
     Java packages and installs this card's (then restart).
4. **"On zoom: CarPlay map zoom with the steering wheel arrows"**. Watch whether it gets in the way of the cluster menu
   (same arrows).
5. **"On dn: CarPlay map day/night on the AID (sent again after start)"**.
   The key case (reported by another 791 owner, omonob #51): car outdoors in daylight, lights off (not AUTO) → start → the
   map must be light. Without this package the map stays dark until the lights are switched on.
6. Optional, only here ("1. Install all" does not install it): **"On sl: native VW map speed limit in the AID road text (optional,
   output off until enabled)"**, see [16-native-speed-limits.md](16-native-speed-limits.md).

`diagnostics` has the log button for support: **"CP save log: copy this start's CarPlay log to the unit (for
the log card)"**. After the log card (card 3) copied the logs, delete them on the main screen with **"4. Delete saved logs:
CarPlay and Android Auto (after the log card copied them)"**.

If the AID map drops back to the VW map for a few seconds about 46 s after a start, press "CP save log" shortly after
it came back: the log then holds the supervisor's copy of the bridge that ended (`last-bridge.log`). A line
`MOST write failed: Not enough memory` there means the factory video encoder took the AID video channel during the start
(the cause tomasz-twardzicki found on MU1367).

## Cheat sheet

```
INSTALL:    card 1 → 1. Install all (PMCP_INSTALL_ALL_OK) → restart → test → done
UPDATE:     new card 1 → 1. Install all → restart
            → make a new card 2 (from v1.0-v1.3)
FAILURE:    something does not work → 3. Remove everything → restart;   black screen or restart loop → card 2
RESCUE:     after using card 2: copy helper option 3 on a computer re-arms it
```
