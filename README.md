# mhi2-aid-carplay

CarPlay and Android Auto on the AID: the phone's map and native VW route guidance on the Active Info Display (AID,
virtual cockpit) of a **VW Passat B8 (MY2018)** with a **Discover Pro MHI2** head unit: **MU1161**, train
`MHI2_ER_VWG13_P4512`, AID part 791.

[Polska wersja: README.pl.md](README.pl.md)

![CarPlay map with native VW guidance on the AID](docs/img/aid-carplay-2026-10/IMG_1127.jpg)

This repository holds only what is specific to this head unit. It builds on the work of the projects listed under
[Credits](#credits). The general MHI2 CarPlay-on-cluster work lives there.

> **Warning.** This modifies the infotainment of a car. It has been run on exactly one car: MU1161 + AID 791, firmware
> P4512. Every installer step checks file hashes and stops on any mismatch, but you use this at your own risk. Never
> cross-flash firmware to make it fit. Not affiliated with Volkswagen, Harman or Apple.

## Wireless CarPlay (MU1161)

Native wireless CarPlay on the same head unit, without a dongle: our own receiver runs on the unit (Bluetooth start, the
unit's Wi-Fi hotspot, an AirPlay receiver for the screen, audio and the AID map). Separate project, GPL-3.0:
**[chrzanowy/mhi2-wireless-carplay](https://github.com/chrzanowy/mhi2-wireless-carplay)**. Since v2.1.0 the release
card installs it with everything else (one "1. Install all" for the AID map, Android Auto and wireless CarPlay; the
bundle version of each release is in the [CHANGELOG](CHANGELOG.md)). Tested in one car (MU1161, AID 791); known issues in the
[CHANGELOG](CHANGELOG.md).

## What works (tested in the car, October and November 2026)

| Feature | Status |
|---|---|
| CarPlay map video on the AID (Apple Maps, Google Maps), big and small dial layouts | works |
| Own MOST bridge pmcp-most with its MOST supervisor (default from v2.0, the only bridge since the next release after 2.2.1; mathsls's bridge is no longer on the card) | in the car since 2026-11-22 (cable and wireless); cold start still to be tried ([details](docs/en/07-installer.md#own-most-bridge-pmcp-most-default-since-v20)) |
| NavActiveIgnore: the head unit no longer stops or blocks phone navigation | works |
| Native VW guidance from the iPhone: distance and time to destination on the VW bar and in the left dial | works |
| Native turn arrow and distance to the manoeuvre (appears once the car moves) | works |
| Arrow at the start of a route and at roundabout turns (fallback where the strict mapping gives none) | works |
| Distance bar before the manoeuvre (VW countdown bargraph) and the current street name | works |
| Native VW lane guidance, including U-turn lanes (when the phone app sends lanes) | works |
| Reroute keeps distance, bar, street and arrival with the VW "calculating route" symbol; Apple Maps with a Polish phone keeps its arrows and lanes (tomasz-twardzicki MU1367 v1.4.5/v1.4.6) | new, not yet tried in the car ([details](rg/README.md#reroute-placeholder-arrow-u-turn-side-apple-maps-names-v161-mu1367-v145v146)) |
| Guidance feed survives a stuck iAP2 driver read (the reader restarts its worker instead of ending) | in the car since 2026-11-03; recovery tested on the host |
| Map zoom with the steering-wheel arrows | works |
| Track title and artist on the AID (CarPlay; Android Auto since v1.7.0) | works |
| Day/night switching of the cluster map | works |
| Speed limit from the phone (`showSpeedLimit=yes`) | shows nothing on this unit |
| Android Auto 1.1 (since v1.7.0; 1.0 in v1.6.0, 0.1 open alpha in v1.5.x): Google Maps picture on the AID through pmcp's own MOST writer, VW arrows from Google Maps; road name, lanes and destination while the AID does not show the Android Auto map | works (limits: [Android Auto](#android-auto-on-the-aid-android-auto-11)) |
| Settings page on the unit (v1.5.1, package `ui`): App-Connect > Settings > AID navigation configuration; "Save: everything works" confirms a trial start without the SD card | new in v1.5.1, [details](ui/README.md) |
| Optional (v1.4.1, package `sl`; mode buttons fixed in v1.4.2 by amjad-alarori, mode set on the settings page since v1.5.1): the car's own VW map speed limit in front of the street name, or a trial in CurrentPositionInfo | 50 → 70 km/h confirmed on an e-Golf (AID 795A); not yet tried on AID 791. [Details](docs/en/16-native-speed-limits.md) |

iAP2 route guidance carries no numeric speed limit (research by
[maxim-smirnov/mhi2-carplay-cluster](https://github.com/maxim-smirnov/mhi2-carplay-cluster) on iOS 26.6/27);
`showSpeedLimit=yes` only asks the phone to draw a sign into the video, and no sign was seen on this unit.

### CarPlay navigation apps on the AID

What each app shows on the AID with this project. It depends on what the app sends to the car, not only on us.

| | Apple Maps | Google Maps | Waze beta (TestFlight, December 2026) | Waze, public version |
|---|---|---|---|---|
| App's map on the AID | yes | yes | yes | yes |
| Time and distance to the destination (VW bar, left dial) | yes | yes | yes | no |
| Road name (VW bar, right dial) | yes | yes | yes | no |
| Turn arrow and distance to the manoeuvre (right dial) | yes | yes | yes | no |
| VW lane guidance | yes | yes | not checked yet | no |
| Map zoom with the steering-wheel arrows | yes | yes | **no** | not checked |

- The Waze beta column is from one short test in the car on 2026-12-23. Roundabouts are not checked yet: without an exit
  angle from the app they get no arrow.
- The public Waze sends no route guidance over CarPlay (last checked in this car in November 2026), so there is nothing to
  show. The Waze beta does, and needed no change on our side.
- The zoom command is the same for every app; the Waze beta does not react to it.

![Waze beta on the AID: time and distance to the destination, road name and a right turn in 800 m](docs/img/aid-carplay-2026-12/IMG_1622.jpg)

*Waze beta over CarPlay (2026-12-23): the map is drawn by Waze, everything in the bar and in the dials is native VW guidance.*

![Map without active navigation](docs/img/aid-carplay-2026-10/IMG_1102.jpg)

v1.4 in the car (2026-11-04), Apple Maps with native VW guidance: the street name in the top bar and in the right dial,
the turn arrow with the VW distance bar counting down to the maneuver, time and distance to the destination, and VW lane
guidance (second photo). The speed-limit sign at the top comes from the car itself (VW traffic sign recognition and
navigation data), not from the phone.

| | |
|---|---|
| ![Turn arrow with the distance bar at 40 m and the street name](docs/img/aid-carplay-2026-11/IMG_1283.jpg) | ![Lane guidance and a turn arrow at 20 m](docs/img/aid-carplay-2026-11/IMG_1287.jpg) |

More photos and an interactive model of the AID frame (where the video lands on the panel for each variant):
[`docs/aid-frame-map.html`](docs/aid-frame-map.html), photos in [`docs/img/`](docs/img/).

## Components

| Directory | What it builds | Lands on the unit |
|---|---|---|
| [`patches/mu1161/`](patches/mu1161/) | `core.so` variants of the CarPlay cluster stream (safe area, URL, frame rate, key frames, physical size) from one hash-pinned base | `core.so` |
| [`navactiveignore/`](navactiveignore/) | NavActiveIgnore built from the unit's own HMI classes | Java (HMI) |
| [`rg/`](rg/) | Native route guidance (one package `rg`): port of tomasz-twardzicki's MU1427 solution to MU1161 (iAP2 RouteGuidance → BAP) with his lanes, distance bar and street name, our U-turn lanes and maneuver fallbacks, our iAP2 log gate and reader | Java, iAP2 driver, `iap2.cfg`, reader |
| [`nowplaying/`](nowplaying/) | CarPlay track title and artist on the cluster | Java (HMI) |
| [`hmiextras/`](hmiextras/) | Steering-wheel zoom and day/night resend for the cluster map | Java (HMI) |
| [`aa/`](aa/) | Android Auto on the AID: `gal` wrapper, MacsInSpace's hook (pinned, no SD-card paths), our MOST feeder | `gal` wrapper, files in `carplaymaps/aa/` |
| [`speedlimit/`](speedlimit/) | Optional native VW map speed limit in the cluster's navigation text | Java (HMI), saved opt-in setting |
| [`ui/`](ui/) | Settings page in the factory App-Connect settings: trial start Save, speed-limit mode | Java (HMI) |
| [`installer/`](installer/) | SD-card installer run from the M.I.B. GEM menu, the rescue card, host tests | nothing by itself |
| [`buildtools/`](buildtools/) | Host checks: try/catch guard around every hook call, J9 CDC API check | nothing |
| [`scripts/`](scripts/) | Read-only firmware readers (QNX6, IFS, LZOZ, JXE → JAR), SD-card tester | nothing |
| [`firmware/`](firmware/) | Hashes and notes for the official K4525 update (the only allowed firmware) | nothing |

### Settings page on the unit (`ui`)

App-Connect > Settings > **AID navigation configuration** (installed by "1. Install all"). Two rows:
- **Changes**: "Save: everything works" confirms a trial start like GEM "2. Confirm" (experimental cards; a release card has no trial), without the SD card.
- **Speed limit**: Off / Before street name / Street name (trial), applies within a second (needs `sl`; "Before street
  name" also `rg`).

Details and limits: [ui/README.md](ui/README.md).

### Map layout variants

The layout buttons were removed from the GEM menu as not useful: only the default `map-square-kf10` is installed. The other variants stay in the repo (and on the card's payload) and may return later.

The stream is 800×480 and lies 1:1 on the AID panel. Safe area values are x / y / width / height.

| Variant | URL | Safe area | Notes |
|---|---|---|---|
| `map-clean` | `maps:/car/instrumentcluster/map` | 200 / 108 / 400 / 296 | map only, VW shows guidance natively |
| `card-clean` | `maps:/car/instrumentcluster` | 200 / 108 / 400 / 296 | with the iPhone's manoeuvre card |
| `url-map-hybrid` | `…/map?showSpeedLimit=yes` | 200 / 108 / 400 / 296 | speed-limit parameter (no effect seen) |
| `map-clean-l40` | `maps:/car/instrumentcluster/map` | 160 / 108 / 400 / 296 | 40 columns to the left |
| `map-square` | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | mathsls's MU1161 layout, closer to square; best after a longer drive; 30 fps |
| `map-square-fps40` | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | `map-square` at 40 fps, an IDR every 5 frames (as mathsls; the former default) |
| `map-square-kf10` (default) | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | `map-square` at 30 fps with an IDR every 10 frames, with our own MOST bridge pmcp-most; chosen in the car tests of 2026-11-29 |

All variants declare a physical size of 240×144 mm. Switching a variant swaps one file (`core.so`) and needs a restart.

## Download and install

**[Download the latest release](https://github.com/chrzanowy/mhi2-aid-carplay/releases/latest)**: the file
`mhi2-aid-carplay-cards-<build id>.zip`. It holds both SD cards ready to use. No programs to install, Windows or Mac.

1. Unpack the zip and open `README-FIRST.txt`. It walks you through everything in plain English.
2. Double-click `Copy-to-SD-Windows.bat` (Windows) or `Copy-to-SD-macOS.command` (Mac). It copies a card onto an
   **empty** FAT32 SD card, checks every file and ejects the card. It never formats a card or deletes anything.
   Make card 1 (install) and card 2 (rescue, for emergencies).
3. In the car, one visit, card 1 only (part 2 of `README-FIRST.txt`, details: [in-car guide](docs/en/09-in-car-guide.md)):
   GEM → `=>M.I.B.<=` → **"1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)"**
   → restart (hold the volume knob about 10 s) → done. There is no trial start and nothing to confirm. If something does
   not work: "3. Remove everything (back to factory files)", then restart.
   Card 2 is only for an emergency (black screen or a restart loop). After use it disarms itself; the copy helper's option 3 re-arms it.

Button 1 first removes any earlier install (back to the verified factory files; on a factory unit there is nothing to remove),
then installs fresh: the map (`map-square-kf10`, 30 fps, an IDR every 10 frames, our own bridge pmcp-most), the route guidance
system, the Java packages nai, np, rg, zoom, dn, ui, and Android Auto. It ends with `PMCP_INSTALL_ALL_OK`.

**Updating from any earlier release (tested from v1.9.0):** the same two steps: card 1 of this release, "1. Install all", restart.
Nothing else is needed. The package `sl` and its speed-limit mode are not kept by "Install all" (`sl` is optional):
to use it again, turn it on in `pmcp_advanced` → features. Make a new card 2 as well when coming from v1.0-v1.3: rescue cards made
before v1.4 do not restore the v1.4 iAP2 driver.

The other main buttons of the release card: "2. Status (read-only)", "3. Remove everything (back to factory files)",
"4. Delete saved logs: CarPlay and Android Auto (after the log card copied them)".
Below them is `pmcp_advanced`: diagnostics (including "Check card and unit (read-only)"), saving logs, single features on/off
(including the optional `sl` package), "Bridge status (read-only)", "Teardown shim: off/on" and Android Auto details.

Before you start you need [M.I.B. installed on the unit and a backup](docs/en/01-mib-install-backup.md). The installer
on the card checks every file of your head unit first. On any other firmware it stops and changes nothing.

Check the download against `SHA256SUMS.txt` from the same release if you want to be sure it is complete.

## Build the cards yourself (advanced)

Instead of the ready-made cards, you can build them from your own unit's M.I.B. backup (macOS; Linux works for
building). The result is byte-identical to the release.

```sh
mkdir ~/mhi2-workspace && cd ~/mhi2-workspace
git clone https://github.com/chrzanowy/mhi2-aid-carplay.git
cd mhi2-aid-carplay
./install.sh                # or double-click Install-macOS.command in Finder
```

`install.sh` goes through 11 numbered steps. Each one says what it does and why, and shows every command it runs:
it checks your computer and your backup (train `MHI2_ER_VWG13_P4512` / MU1161, every file by SHA-256), downloads the
pinned sources, builds and tests everything (including power loss at every write step), builds the two card folders
and can write them to SD cards. On any mismatch it stops and says what to do. The full log is in
`logs/install-<date>.log`. `python3 -I release/make_release.py build dist` then packs the release zip.
The update tests from earlier releases need those releases' cards, which are not in the repo: without them they are
skipped and named in the log ("skip earlier card … not present"); every other test runs.

## Installer

The installer runs from the GEM (engineering) menu of [M.I.B.](https://github.com/Mr-MIBonk/M.I.B._More-Incredible-Bash)
on an SD card. Design rules:

- **Fail-closed.** Every file on the unit and on the card is checked by exact hash and size before anything is
  written. Unknown state means no change.
- Files are staged, verified and swapped in, and the stock files are backed up first. "3. Remove everything (back to factory files)" is
  always available.
- **No trial boot on release cards** (since v2.1.0): "1. Install all" (or "On ..." for one package in
  `pmcp_advanced`) stays at once. If something does not work, "3. Remove everything" brings the factory files back;
  on a black screen, the rescue card. Experimental cards keep the trial boot and "2. Confirm".
- A separate **rescue card** (`installer/build_rescue.py`) autostarts in update mode and restores the stock HMI
  without needing GEM.
- Host tests (`installer/test/run_tests.sh`, `fault_inject.sh`) run the installer against a copy of the unit's file
  tree under `mksh` and `ksh`. They include power loss at every write step.

Step-by-step guide for the car: [`docs/en/09-in-car-guide.md`](docs/en/09-in-car-guide.md).
Installer design: [`docs/en/07-installer.md`](docs/en/07-installer.md).

## Building

This repository (the source) ships **no binaries** and nothing from Volkswagen firmware. Every build reads its inputs from a
workspace next to this repository and checks each input by SHA-256:

```
workspace/
  mhi2-aid-carplay/        this repository
  upstream/                clones of the projects below, at the pinned commits
  backup/MU1161/           M.I.B. backup of your unit (or set PMCP_BACKUP)
  archives/                M.I.B. 3.6.0 GEM menu, converted lsd.jar of your unit
```

| Input | Source | Pinned |
|---|---|---|
| base `core.so` (MU1102/791 profile, sha256 `00b48a8f…`) | omonob payload as shipped in M.I.B. | commit `3a2526a3` |
| route guidance, patch sites | tomasz-twardzicki/MHI2-Carplay-Maps | commit `024dd159` (MU1427), `7925a83` (lanes), `1d69473` (distance bar, street, feed recovery), tags `MU1367-v1.4.5`/`MU1367-v1.4.6` (reroute, U-turn side, Apple Maps names) |
| maneuver table for the arrow fallbacks | harman-f/mhi2_altscreen_carplay (`MibrRgiManeuvers.java`) | commit `c01bbdc` |
| MU1161/791 reference payload | mathsls/MHI2-Carplay-Maps | commit `cdd576b0` |
| JXE → JAR converter | luka-dev/jxe2jar | commit `9eeb45bb` |
| GEM menu (`Launcher-sda0.esd`) | M.I.B. 3.6.0 release zip | sha256 `4bfc6e72…` |
| HMI classes, iAP2 driver | your own unit (M.I.B. backup) | sha256 per file |
| host tools | ASM 9.7 (Java builds), pyelftools 0.31 in `upstream/tools/venv-elftools` (`rg/`), gawk 3.1.5 in `upstream/tools/` (tests) | ASM jars by sha256 |

Build order: `navactiveignore/`, `nowplaying/`, `hmiextras/`, `rg/` (`build.sh` in each; needs JDK 11+ and ASM 9.7 in
`$ASM_DIR`), then `patches/mu1161/build_core.py`, `installer/build_sd.py`, `installer/build_card_install.py` and
`installer/build_rescue.py`. Run Python with `python3 -I`. If any input differs from the pinned hash, the build stops.

## Documentation

English in [`docs/en/`](docs/en/), Polish in [`docs/pl/`](docs/pl/):

| Topic | English | Polish |
|---|---|---|
| Installing M.I.B. and backing up the unit (do this first) | [01-mib-install-backup](docs/en/01-mib-install-backup.md) | [01-mib-instalacja-backup](docs/pl/01-mib-instalacja-backup.md) |
| HMI analysis: map stream, AID size detection, CarPlay and guidance classes | [04-lsd-jxe-decompilation](docs/en/04-lsd-jxe-decompilation.md) | [04-lsd-jxe-dekompilacja](docs/pl/04-lsd-jxe-dekompilacja.md) |
| Installer design | [07-installer](docs/en/07-installer.md) | [07-instalator](docs/pl/07-instalator.md) |
| Audit: AID fast start (tried, failed, why the AID needed a bus sleep) | [14-fast-start-audit](docs/en/14-fast-start-audit.md) | [14-audyt-szybki-start](docs/pl/14-audyt-szybki-start.md) |
| Step-by-step guide in the car | [09-in-car-guide](docs/en/09-in-car-guide.md) | [09-tutorial-w-aucie](docs/pl/09-tutorial-w-aucie.md) |
| Android Auto in the car: install, confirm, what to photograph, removal | [13-android-auto-guide](docs/en/13-android-auto-guide.md) | [13-instrukcja-android-auto](docs/pl/13-instrukcja-android-auto.md) |
| Interactive AID frame model | [aid-frame-map.html](docs/aid-frame-map.html) | [aid-frame-map.pl.html](docs/aid-frame-map.pl.html) |
| Architecture: what is replaced, intercepted and left alone (picture, guidance, HMI, Android Auto) | [architecture.html](docs/architecture.html) | — |
| What changed in each release | [CHANGELOG.md](CHANGELOG.md) | — |

The component directories have an English `README.md` and a Polish `README.pl.md`.

## Android Auto on the AID (Android Auto 1.1)

The same card also brings Android Auto to the AID: the Google Maps picture from an Android phone, over the head unit's
own MOST path (no extra adapter), and the native VW arrows from Google Maps. Android Auto 1.0 (v1.6.0) was the first
stable version: pmcp writes the picture to the AID itself (direct); v1.5.x had the 0.1 open alpha over the CarPlay bridge.
Android Auto 1.1 (v1.7.0) adds the rest of the VW guidance and the song title.

![Android Auto in the car: Google Maps from an Android phone on the AID, a left turn in 400 m](docs/img/aa-cluster.jpg)

*Android Auto in the car (2026-11): the Google Maps picture from an Android phone on the AID.*

What works (tested in the car, Samsung Galaxy A16 with Android 16):
- the Google Maps picture on the AID, also when switching from CarPlay to Android Auto without a restart;
- VW arrows with distance from Google Maps manoeuvres, shown by the same route guidance package `rg` as for CarPlay;
- since 1.1: the road name, the lanes, the distance and the time to the destination from Google Maps, as with CarPlay,
  but only while the AID does not show the Android Auto map. Google Maps draws them in its own picture, so with the map
  on the AID ours stay hidden; in the AID's other views (trip computer, consumption, media) they show next to the VW
  arrow. Switching the view switches them within a quarter of a second;
- since 1.1: the song title, artist and album from the phone on the AID (package `np`, as with CarPlay);
- no frame lost and no MOST error over several drives; the picture follows the phone with about 0.1 s of decoder lead.

| ![Android Auto, AID trip view: road name, four lanes, a straight arrow at 20 m, 7 min and 2.6 km to the destination](docs/img/aa-2026-11/IMG_1389.jpg) | ![The same moment with the Android Auto map on the AID: Google Maps draws the lanes, road and arrival itself, ours are hidden](docs/img/aa-2026-11/IMG_1390.jpg) |
|---|---|
| *Android Auto 1.1, AID without the map: VW arrow, road name, lanes, time and distance to the destination.* | *Seconds later with the Android Auto map on the AID: only the VW arrow and its distance stay.* |

![Android Auto song title and artist on the AID](docs/img/aa-2026-11/IMG_1385.jpg)

*The song from Android Auto on the AID (1.1), with the time and distance to the destination in the left dial.*

Output: the feeder writes the map to MOST itself (pmcp's MOST writer). The fallback through the CarPlay bridge of
earlier releases is gone, and so is its switch; "1. Install all" drops a choice an earlier card saved.

Limits:
- the v1.8.0 known issue (the AID lost the Android Auto map after the phone sent no picture for about 15-18 s, for
  example after a long time on another main screen) is fixed in v1.9.0 by feeder v17; should the AID still show its
  loading screen, plug the phone in again;
- the stream starts about 5 s after the phone connects;
- no VW arrow at the very first step of a route;
- the road name is what Google Maps sends as the road: at some steps that is its direction text ("towards …") or the
  instruction itself, in the phone's language. It is shown as sent;
- the time to the destination is rounded up to the next minute (as for CarPlay), so it can be one minute more than
  Google Maps shows.

Install: Android Auto is part of "1. Install all".
1. GEM → `=>M.I.B.<=` → **"1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)"**.
   It replaces Android Auto of earlier releases and of earlier experimental cards.
2. Restart (hold the volume knob about 10 s), connect the Android phone (cable), start a route in Google Maps. Nothing to confirm.

Remove: `pmcp_advanced` → `aa_advanced` → "AA remove (factory Android Auto back)", or "3. Remove everything (back to
factory files)" on the main screen. Both put the factory Android Auto receiver (`gal`) back, only from a copy with the
factory hash.

Step by step, and what to photograph if something goes wrong: [docs/en/13-android-auto-guide.md](docs/en/13-android-auto-guide.md).
How it works (MacsInSpace's `gal` hook, our feeder, the trial start): [aa/README.md](aa/README.md).

## Credits

This project would not exist without:

- **[omonob/MHI2-Carplay-Maps](https://github.com/omonob/MHI2-Carplay-Maps)**: the original CarPlay map on the MHI2
  virtual cockpit. Its `core.so` (MU1102/791 profile) is the base that every variant here patches.
- **[Mr-MIBonk/M.I.B.](https://github.com/Mr-MIBonk/M.I.B._More-Incredible-Bash)**: the GEM toolbox the installer runs
  from, the unit backup, and the distribution of the omonob payload.
- **[tomasz-twardzicki/MHI2-Carplay-Maps](https://github.com/tomasz-twardzicki/MHI2-Carplay-Maps)**: the `core.so` patch
  sites (frame rate, key frames, URL, safe area), NavActiveIgnore classes, and the native route guidance solution
  (driver patch chain, HMI bridge, RGI reader) that `rg/` ports to MU1161: MU1427 v1.2.0 (arrows, distance, ETA, the
  strict maneuver mapping `LiveModel.map`), MU1367 v1.4.0 lane guidance, and MU1367 v1.4.3 distance bar, street name and
  feed recovery, the MU1367 v1.4.4 quiet-route hold for Apple Maps (v1.4.3), and the MU1367 v1.4.5/v1.4.6 reroute
  handling, placeholder arrow, U-turn side and Apple Maps name fixes (v1.7.0).
- **[mathsls/MHI2-Carplay-Maps](https://github.com/mathsls/MHI2-Carplay-Maps)**: the first MU1161 + AID 791 build. The
  physical-size sites and the layout used by `map-square` come from it.
- **[ZzYunOvO/MHI2-Carplay-Maps](https://github.com/ZzYunOvO/MHI2-Carplay-Maps)**: the toolbox that the mathsls and
  tomasz-twardzicki forks build on.
- **diasdio** and **ramasauskas**: key-frame and safe-area height fixes, the AUSAFE queue fix in the MOST bridge.
- **harman-f**: cluster URL query parameters (`showETA`, `maneuverLayout`, `showSpeedLimit`), and the iAP2 → VW BAP
  maneuver table of [mhi2_altscreen_carplay](https://github.com/harman-f/mhi2_altscreen_carplay)
  (`MibrRgiManeuvers.java`, commit `c01bbdc`, GPL-3.0) used by the arrow fallbacks in `rg/`.
- **[luka-dev](https://github.com/luka-dev/jxe2jar)**: jxe2jar, the RGI decoder and the iAP2 maneuver type names; the idea behind the dio_manager teardown shim (mib2q-carplay-rgi, `shutdown()` without `close()` on teardown).
- **[amjad-alarori](https://github.com/amjad-alarori)**: the optional native VW speed-limit package `speedlimit/` (PR #3):
  the `DSITrafficRegulation` hook, the limit filter and its installer actions and tests; the fix for the mode buttons
  on the unit (PR #5, v1.4.2).
- **maxim-smirnov**: documentation of the LZOZ container format, and the research showing that iAP2 route guidance
  carries no speed limit ([mhi2-carplay-cluster](https://github.com/maxim-smirnov/mhi2-carplay-cluster)).
- **[MacsInSpace/mib-cluster-map](https://github.com/MacsInSpace/mib-cluster-map)**: the `gal` hook that Android Auto
  on the AID builds on (commit `07361db`, built in `aa/hook/` without SD-card paths): the second "cluster" display
  offered to the phone and the hand-off of its H.264 stream.
- **MacsInSpace**: the "Forget this car" tip when the cluster gets no picture.
- The **MQB Toolbox** community: the original NavActiveIgnore idea.
- **[chrzanowy/mhi2-wireless-carplay](https://github.com/chrzanowy/mhi2-wireless-carplay)** (GPL-3.0): the wireless
  CarPlay bundle on the release card; its own credits and third-party notices are on the card in `pmcp/notice/wl/`.

Files that adapt code from these projects name their source and commit in the header or README.

## License

GPL-3.0-or-later, see [LICENSE](LICENSE). It is the same license as the omonob, tomasz-twardzicki and mathsls projects
this builds on.
