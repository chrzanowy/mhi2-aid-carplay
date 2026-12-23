# pmcp installer: CarPlay map on the AID, MU1161 / 791

Status: **tested in the car (October 2026; v1.4 route guidance November 2026).** Code: [`installer/`](../../installer/).
The SD build is made by `installer/build_sd.py` (the output directory holds `BUILD-MANIFEST.txt` with the hash of every file;
the version shown in GEM is `pmcp-2.2.2-mu1161-791-<build time YYYYMMDDHHMM>`, e.g. `pmcp-2.2.2-mu1161-791-202611291244`; the suffix is the
local build time, not a hash). The install card is assembled by `installer/build_card_install.py`, the rescue card by
`installer/build_rescue.py`.

**Firmware profiles (since v1.7.1).** Everything the installer knows about the unit firmware is data in
`profiles/<ID>/`: `profile.json` (train, MU, the pinned stock files, the `lsd.jxe`/`lsd.jar` hashes, the packages)
(since A251 there is no `history.json`: the installer keeps no list of earlier cards' files). `install.sh` picks the profile from
the backup's `version.txt` (train and MU must match exactly one profile; today only `MU1161`) and stops otherwise;
`./install.sh --check-backup` only identifies the profile and checks the backup. `build_sd.py` takes it from
`PMCP_PROFILE` (default `MU1161`). The MU1161 cards are byte-identical to v1.7.0 apart from the build id.

## Packages (built together, installed in batches from M.I.B. buttons)

| Package | What it changes | Status |
|---|---|---|
| 0 Rescue card | nothing on the unit (separate card from `installer/build_rescue.py`) | tested in the car (`RESULT=OK`; until v1.3 `WYNIK=OK`) |
| A CarPlay video + `core.so` variants | `dio_manager` → wrapper, `/mnt/app/carplaymaps` | works |
| B Java mechanism + NavActiveIgnore | one fixed block in `lsd.sh` + JAR | works; part of main-screen button "1. Install all" (no unlock needed since v1.2.0) |
| C iPhone map parameters in the URL | `core.so` only (variant `url-map-hybrid`, `showSpeedLimit=yes`) | in the menu; the parameter shows nothing on this unit |
| D Track title and artist | JAR `pmcp-np.jar` (`HsmTarget` + `CurrentStationInfo`) | works ([`nowplaying/`](../../nowplaying/)) |
| E Native guidance (port of Tomasz's work) | "Route guidance system" (iAP2 driver with log gate, `iap2.cfg`, reader `pmcp-r1`) + one JAR `pmcp-guidance.jar` (package `rg`: arrows, lanes, distance bar, street, ETA, maneuver fallbacks) | works ([`rg/`](../../rg/)) |
| F Steering-wheel zoom | JAR `pmcp-zoom.jar` (hook in `DSIKeyPanelDispatcher`, short press only) | works ([`hmiextras/`](../../hmiextras/)) |
| G Day/night for the AID map | JAR `pmcp-dn.jar` (hooks in `ASLHandler`) | works ([`hmiextras/`](../../hmiextras/)) |

**Stage A does not touch the HMI** (Java): the worst outcome is no CarPlay/AA, while GEM and "5. Remove everything" still work.

**Everything Java goes through one block in `lsd.sh`** (before J9 starts, nothing after it), with a trial boot:
- the block reads a single file: `/mnt/app/carplaymaps/HMI_BOOT` = `SET_ID JAR JAR …` (id = `name-8 chars of sha` joined with `+`).
  `pmcp.sh` replaces it with a single `mv`, so after a power loss the boot sees either the old or the new set, never a mix;
- a new set loads **once** as a trial (`/mnt/persist/pmcp/trial.<ID>`);
- it becomes permanent **only when "2. Confirm" (`confirm`) is pressed in GEM during that trial boot**. On every boot `lsd.sh` first
  deletes and then writes `/mnt/persist/pmcp/last-boot` (`set=<ID> use=trial|yes|no`); `confirm` (for the Java set; `java-confirm` alone does the same) requires `use=trial` for the
  current id, no `ok.<ID>` and no `DISABLED`. A stock boot after a failed trial therefore cannot confirm a broken set;
- **there is no automatic confirmation**. A running J9 process does not prove a working HMI;
- without confirmation **every following boot (e.g. a reset with the knob) is stock**; to try again: "3. Try again" (repeat
  trial boot);
- **in update mode (`RUN_MODE=swdl`) the block does nothing** (the stock `lsd.sh` starts the HMI in that mode too, with a copy of
  `jars/` in `/ramdisk`). The rescue card therefore always meets a stock HMI;
- `/mnt/persist/pmcp/DISABLED` (set by the rescue card) disables the block completely.

Coming back to the car before the unit goes to sleep is not a new boot. Only a run of `lsd.sh` counts (cold start, reset, restart
after installing). `boot.log` in `/mnt/persist/pmcp` shows what happened; "Status" in GEM also shows `last-boot`.

## What it installs

The omonob/mathsls layout on MU1161:

| Item | Source | SHA-256 |
|---|---|---|
| `altscreen-most-bridge` | mathsls MU1161 profile (= ours with the diasdio fix) | `fed7dce4…44f4` |
| `carplay-cluster-supervisor` | mathsls (fix `/ramdisk` → `/dev/null`) | `8e6ac3a8…7569` |
| `libcarplay-security-bridge.so`, `carplay-pairing-helper`, `libCarPlayPairingCore.so` | mathsls = omonob | `1cef6a39…`, `ffb7d4df…`, `90c348f9…` |
| `dio_manager.wrapper.sh` | mathsls (logs to `/dev/null`) | `8c12f697…633d` |
| `core.so` | one of 5 variants (below) | in `BUILD-MANIFEST.txt` |
| `lsd.sh` (stage B+) | generated on the host from the stock file: stock + one pmcp block before `export LD_PRELOAD` / `$J9` | `LSD_JAVA` in the manifest |
| Java JARs (stage B+) | our builds (`NavActiveIgnore.jar`, `pmcp-np.jar`, `pmcp-guidance.jar` (package `rg`), `pmcp-zoom.jar`, `pmcp-dn.jar`) | in `BUILD-MANIFEST.txt` |
| route guidance system | iAP2 driver `519ea3c5…` (743,272 B), `iap2.cfg` `c61407d9…`, reader `rgi-observer` `3166df9b…` (13,552 B), see [`rg/`](../../rg/) | in `BUILD-MANIFEST.txt` |

The current `core.so` and JAR hashes are in the manifest that `installer/build_sd.py` generates for each build.

Left out on purpose: mathsls's `libcardshim.so` (`zoomFactor` 1.5, display `properties`/`uid`). The `map-square` variant therefore
takes only mathsls's safe-area layout, not their whole configuration.

`core.so` variants (`switch` changes only this file, then restart, no "2. Confirm"), all built by `build_core.py`, all 240×144 mm.
AID map scale (no settings page row: the iPhone ignores it; `/mnt/persist/pmcp/AID_SCALE_CP` 90 / 80): the installed
variant also has `core-aid90.so` (267×160 mm) and `core-aid80.so` (300×180 mm), verified by hash when written, with
`AID_SCALE_SET` (variant, SHA-1 and size of each copy) and `FEATURES` (`features aid-scale`, the settings page's marker).
The `dio_manager` wrapper loads a copy from the next phone connection on when the copy is there, `AID_SCALE_SET` names
the variant in `VARIANT` and the size matches; anything else loads `core.so`. `switch` stages and checks the new variant's
copies before anything changes, and `AID_SCALE_SET`/`FEATURES` are removed while `core.so` changes. `switch` to the
variant already installed answers `SWITCH_ALREADY_<variant>` and changes nothing: missing copies (an install of an earlier
card) are added by "1. Install all" (main menu 2, `map-install`).
Safe area = x / y / width / height on the 800×480 stream:

| Variant | URL | Safe area | Description |
|---|---|---|---|
| `map-clean` | `maps:/car/instrumentcluster/map` | 200 / 108 / 400 / 296 | Map only, VW shows guidance natively |
| `card-clean` | `maps:/car/instrumentcluster` | 200 / 108 / 400 / 296 | with the iPhone's manoeuvre card |
| `url-map-hybrid` | `…/map?showSpeedLimit=yes` | 200 / 108 / 400 / 296 | speed-limit parameter (no visible effect) |
| `map-clean-l40` | `maps:/car/instrumentcluster/map` | 160 / 108 / 400 / 296 | shifted 40 columns to the left |
| `map-square` | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | mathsls's MU1161 layout, closer to square, 30 fps (default until v1.2.0) |
| `map-square-fps40` | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | `map-square` at 40 fps, an IDR every 5 frames (the base core's value, as mathsls); default from v1.3.0 until 2.0.0 |
| **`map-square-kf10`** | `maps:/car/instrumentcluster/map` | 240 / 60 / 320 / 340 | **default (main button) since 2.0.0**: `map-square` at 30 fps with an IDR every 10 frames, with our own MOST bridge pmcp-most. The car tests of 2026-11-29 (visit 5) chose it over the cable; the artefacts seen at an IDR every 30 frames came from a wireless dongle |

## Fail-closed gates (what must match before anything is written)

1. **Hashing self test** on the unit: the factory `/net/rcc/usr/bin/sha1sum`, run locally on MMX (where GEM scripts run), must
   compute the correct SHA-1 of `selftest.bin`. The manifest stays SHA-256; `build_sd.py` adds a SHA-256 → SHA-1 map (`HASHMAP`) to
   `pmcp.sh` for every manifest file and every factory file that is checked. No entry in the map means refusal.
   (SHA-256 in `gawk` was dropped: the "C" locale on QNX is multibyte, only `C-TRADITIONAL` worked, and it ran at about
   10–20 KB/s. With `sha1sum` actions take seconds.)
2. **Payload on the SD card:** hash and size of every file equal to the manifest embedded in `pmcp.sh`. The loop runs over the
   manifest inside the script itself (no temporary file), so a read-only card cannot skip the check.
3. **Firmware:** `lsd.jxe` = 55,830,309 bytes (MU1161).
4. **Unit state:**
   - `STOCK`: no `/mnt/app/carplaymaps`, no navigation/control JARs, `lsd.sh`, `dio_manager`, `gal`, iAP2 driver and `iap2.cfg` stock.
     `install` is allowed only in this state. A leftover `.carplaymaps-old-*` from an interrupted `restore` does not block it
     (`install` cleans it up).
   - `VIDEO` (stage A): wrapper active, stock `lsd.sh`, none of our JARs.
   - `JAVA` (stage B+): as `VIDEO`, plus the block in `lsd.sh` and a consistent JAR set (each with its manifest hash, `HMI_BOOT`
     matching exactly). Since A251 the installer knows only the factory files and its own current files: a set may hold
     another JAR of ours for one of this card's packages (a plain `pmcp-*.jar`, another date); then `java-on` and
     `java-off` refuse (`JAVA_SET_HAS_OLD_PACKAGES_RUN_JAVA_UPDATE_FIRST`) until `java-update` (4) replaces it in place,
     and "Status" shows "packages whose JAR is not this card's: …". An `lsd.sh` that is neither factory nor this card's is
     replaced the same way. This card's JAR file names carry their content's date (`pmcp-<package>-<YYYYMMDDHHMM>.jar`,
     `NavActiveIgnore.jar` keeps its fixed name; the set id is `<package>-<date>` joined by `+`), so new content always
     gets a new file name. Anything else in the set (a package name this card does not have, a JAR outside `pmcp-*.jar`,
     other content under this card's file name, a damaged JAR) makes the Java part mixed (`PARTIAL`): 4 resets it with the
     verified factory files, then installs.
   - Route guidance system (`RGSYS`, shown by "Status"): `off`, `on`, `old` (on, with the verified factory copies, but the
     driver, `iap2.cfg` and/or reader is not this card's, whatever it is; `rg-update` replaces them) or `unknown`.
   - `PARTIAL`: an interrupted action or files of a version this card does not support, stock copies intact. Allowed:
     `restore`, `rg-system-off`, and the main-screen repairs of the part that is mixed: 2 / `map-install` (map files:
     `restore`, then install), 3 / `aa-install` (Android Auto files: `aa_off`, then install), 4 / `features-reset` (route
     guidance or Java files: back to the verified factory files, then 4 installs).
   - `UNKNOWN`: anything else, e.g. another mod or a modified `lsd.sh`; "Check card and unit" names the condition.
     A known mod (mathsls 1.2.2 / omonob plaintext `carplaymaps`, NavActiveIgnore from MQB Toolbox, M.I.B. or
     MacsInSpace, MQB Toolbox's `HMI_JXE` line) is taken over by "1. Install all" in one press: every factory file from
     the unit itself (the file, a copy the mod left, or `lsd.sh` without exactly the known mod lines), each checked by
     hash; the mod's files are moved, never deleted, to `/mnt/app/pmcp-foreign/<YYYYMMDDHHMM>/`; then the normal
     install. "Remove everything" does the same, then stops at the factory files (user decision 2026-12-21);
     after a takeover it lists what was moved, where, and how to get the mod back (install it again with its own tool). An interrupted takeover is `PARTIAL`
     and finished by pressing 1 (or Remove everything) again (in the same quarantine folder); every other button except
     the read-only ones refuses it. Anything not verifiable
     (unknown mod, unknown edit, no factory copy, our install mixed with another mod): **everything is refused**, nothing
     is written, and "Check another mod (read-only)" (diagnostics) shows the reason (`PMCP_TAKEOVER_REFUSED=<code>`).
     The quarantine folder holds `MANIFEST.txt` (path, SHA-1 and size of every file) and `MOVED.txt`; the mod's CarPlay
     helpers are stopped before its folder moves (restart afterwards, and "Forget This Car" on the iPhone: the mod's
     pairings are in the quarantine). Known limit: `mm-ipod`, `gal.json`, `smartphone_integrator.json` and the `pf*.conf`
     files are not pinned, so a hook another mod hid there survives the takeover.
   - Android Auto (`AASYS`, since v1.5.0, shown by "Status"): `off`, `on` (this card's set), `old` (a whole set of an
     earlier card, whatever its version: our wrapper, the verified factory `gal` copy, `libdmdt_flush.so` and a well-formed
     `AA_BOOT`, since A188 without a list of hashes; "1. Install all" / `aa-install` updates it in place) or `unknown`
     (a malformed `AA_BOOT`, missing files, an interrupted removal: the unit state is then `PARTIAL`; `aa-install` removes it first, as
     `aa-remove` does, then installs this card's set). Button 4 never changes it (it stops with
     `FEATURES_NEED_ANDROID_AUTO_REPLACED_FIRST_PRESS_3` while it is `unknown`). `aa-remove` ("AA remove", also the first step of `restore`) writes only
     on a pmcp install and only when `gal` is factory or `carplaymaps/aa/gal.real` has the factory hash: the factory `gal`
     is staged from that copy, verified and moved in, then the AA files and markers go. Running it again finishes an
     interrupted run.
5. **Every staged copy** is hashed before the swap; `chmod` is checked, `dio_manager` must be executable. Right before the swap the
   installer checks again that `lsd.sh` and `dio_manager` are still stock.
6. **After the swap** the state must be the expected one and `core.so` must have the expected hash. Otherwise automatic rollback.
7. **Flush to disk:** `sync` on MMX (`on -f mmx sync`), because the files live there; an RCC `sync` is not needed.

Swap order:
- stage A: old trial markers removed → `carplaymaps` directory → `dio_manager`;
- `java-on`: JAR → `HMI_BOOT` (new id = new trial boot) → `lsd.sh` (only for the first package);
- `java-off`: `HMI_BOOT` → JAR removed; for the last package: stock `lsd.sh` first, then JAR and `HMI_BOOT`;
- `restore`: `lsd.sh` → `dio_manager` → JARs → route guidance system → trial markers → `carplaymaps` moved with one `mv` to
  `.carplaymaps-old-<pid>`, and only then `rm -rf`.
- route guidance system (`rg-system-on`): `/mnt/system` goes back to read-only after the write;
- `rg-update`: this card's driver, `iap2.cfg` and reader staged and hashed → reader stopped → `mv` each that is not this
  card's; `SYSTEM_ON` and the factory copies stay (way back: `rg-system-off`).
  Running it again after an interruption finishes the job;
- `java-update`: new JARs (this card's file names, the content date) → `HMI_BOOT` (new set id = new
  trial boot) → the old JARs removed. Until `HMI_BOOT` switches, the old set stays intact.

**Power-loss test** (`installer/test/fault_inject.sh`): for every action of the chain
install → java-on nai → java-on np → rg-system-on → java-on rg → switch → java-off np → java-off rg → rg-system-off → java-off nai → restore
the script is killed before the 1st, 2nd, 3rd … command that changes the unit. For each point: a simulated **next boot** (the
`lsd.sh` block from the killed tree) must not load, without a trial, a set the user has not confirmed; the state must be
STOCK/VIDEO/JAVA/PARTIAL, and `restore` (or install+restore from STOCK) must give the stock tree.

## Use in the car: GEM buttons

Requires: M.I.B. installed ([01-mib-install-backup.md](01-mib-install-backup.md)) and an **install card** built by
`installer/build_card_install.py`: a complete card = the untouched `MIB_V3.6.0.zip` tree (autorun disarmed, `_Swdlautorun.txt`) +
the SD build from `installer/build_sd.py` (`pmcp/`, `esd/Launcher-sda0.esd`), assembled with
`python3 -I installer/build_card_install.py <SD build> <card dir>` (every build file is checked against `BUILD-MANIFEST.txt`; it
refuses an armed autorun or rescue-card files). Hashes of all files: `PMCP_CARD_MANIFEST.txt`, instructions:
`PMCP_INSTRUKCJA.txt`. You copy **the whole content** of the directory to an empty card (FAT32) instead of adding `pmcp/` to an
M.I.B. card by hand.

How it works: in GEM the unit has a symlink `engdefs/z_Launcher-sda0.esd` → **the menu file on the card**
(`/net/mmx/fs/sda0/esd/Launcher-sda0.esd`, created once by M.I.B. when it was installed). Since v2.0.0 that file on our
card is our own menu only: its `=>M.I.B.<=` screen (same name and place, so the unit's link still finds it) holds our
main buttons and `pmcp_advanced`; none of M.I.B.'s screens or files are on the card. Nothing changes on the unit.

1. On the computer: copy the whole content of the install card directory to an empty card (card root).
   Check the version in the header of the pmcp screen in GEM: it must match the first line of `BUILD-MANIFEST.txt`.
2. In the car: GEM → `=>M.I.B.<=` (the menu is slim: the card has no M.I.B. files, and this screen shows our main buttons
   directly, with no extra clicks). Main screen of the release card (English):
   - "1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)":
     removes any earlier install first (back to the verified factory files; on a factory unit there is nothing to remove),
     then installs fresh: the map (`map-square-kf10`, 30 fps, an IDR every 10 frames, our bridge pmcp-most), the route
     guidance system (iAP2 driver, `iap2.cfg`, reader), the Java packages nai, np, rg, zoom, dn, ui (one set, one trial
     boot) and Android Auto. It ends with `PMCP_INSTALL_ALL_OK`. Updating from any earlier release (tested from v1.9.0) is
     just this button, a restart and "2. Confirm". The optional `sl` package and its speed-limit mode are not kept by it
     (turn `sl` on again in `pmcp_advanced` → `features` if wanted);
   - "2. Confirm: everything works (in the first start after 1)" → `confirm` (`PMCP_CONFIRM_OK`): one confirm for
     the Java set's trial boot and the Android Auto trial (the first AA connection in the start after 1); when
     only one is in its trial it confirms that one and says why the other is not (e.g. "connect the phone first, then 2
     again");
   - "3. Try again: the next start is a new trial" → `retry` (both trials, whichever is not confirmed);
   - "4. Status (read-only)" (`status`): short, one line per part — `CP: <version> - OK`, `WL: <version> - running`,
     `AA: <set id> - on`, `Java: <packages in load order> - confirmed|trial`, `Bridge: pmcp-most - OK`,
     `Route guidance: on|off` — then `Problems: none` or one line per problem (e.g. `rg: not this card's (1. Install
     all)`, `unused JAR: ...`, `WL: not running`, a `PARTIAL`/`UNKNOWN` state with its short reason). It does not
     run WL's own status (that is on WL's screen);
   - "5. Remove everything (back to factory files)" → `restore`;
   - "6. Delete saved logs: CarPlay and Android Auto (after the log card copied them)" (`log-clear`), the only delete
     button: the AA and CarPlay logs, the recorded phone video, a half-written AA switch file, `boot.log` and
     `boot.log.1`, the older half of `gem.log`; the AA switches and every install marker stay;
   - sub-screen `pmcp_advanced` ("Advanced" on the screen, below 6) with three sub-screens:
     `diagnostics` (read-only and log buttons only): first "Status details (read-only)" (`status-details`, every
     card: everything the Status showed up to 2.2.2 — the version of every file, each JAR, `lsd.sh`, the bridge set,
     iAP2 driver, `gal`, the register, the card's packages, the unit state, trial markers and the boot log; at most 48
     characters per line, without WL's status); on experimental cards next "Flags and settings (read-only): every
     feature flag and config value on the unit" (`flags`, see "Flags and settings" below), "Check another mod (read-only): what 1. Install all would take over" (`takeover-check`, every card), "Check card and unit (read-only)" (`verify`), "Diagnostics (read-only, photograph the screen)" (works even when `pmcp.sh` stops at its
     self test), "Start timeline: …", "RG last maneuver: …" (what the iPhone sent and which VW arrow the strict mapping
     gives; where it shows main 0 the `rg` package may still show a fallback arrow), "Navigation diagnostics: …", "CP save
     log: copy this start's CarPlay log to the unit (for the log card)" (`cp-log-save`) and "Speed limit status: …";
     `features` (single features on/off; the first start after a change is a trial): "Route guidance system on (iAP2 driver, iap2.cfg,
     reader)", "Route guidance system off (factory iAP2 driver and iap2.cfg)", then "On …" and "Off …" for each package
     (nai, np, rg, zoom, dn, and the optional `sl`, which only this screen installs). The `rg-update` and `java-update`
     actions have no button: "1. Install all" replaces an earlier card's driver, reader and Java packages; both actions
     still exist on the command line. There are
     no map layout buttons either (only the default `map-square-kf10` is installed; `pmcp.sh
     switch <variant>` and `install <variant>` remain on the command line);
     `aa_advanced` (Android Auto details): "AA Confirm: AA works (only in the start of the AA trial; 2 does the same)", "AA Try again: the next
     AA connection is a new trial", "AA status and stream analysis (read-only)", "AA save log: …", "AA remove (factory Android Auto back)". Experimental cards (not releases) add their experimental
     Android Auto software only on this screen.
     `diagnostics` ends with "Bridge status (read-only)" and "Teardown shim: off/on" (see "Own MOST bridge" below). Experimental cards keep the old part buttons
     (Check, Install CarPlay, Install Android Auto, Install additional features, Reinstall) on the main screen.
   No action needs an unlock file (until v1.1.0 the Java and route guidance actions needed `pmcp/ODBLOKUJ_ETAP_B`).
3. The result is on the GEM screen. The SD card is read-only in GEM (even `mount -uw` fails), so the log cannot be written to the
   card. Every button's output therefore goes to the unit: `/mnt/persist/pmcp/gem.log` (at most ~2 x 32 KB, the older half in
   `gem.log.1`; only once pmcp has made `/mnt/persist/pmcp`); the log card copies it, "6. Delete saved logs" empties it,
   "Remove everything" removes it. Read-only buttons change nothing installed; their output is appended to gem.log too. When
   nothing is writable: `PMCP_WARN=NO_LOG_WRITABLE`, the action carries on.
   **Photograph the screen.** If the card is writable, the log also goes to `/pmcp/log/pmcp-<action>-<pid>.log`.

All labels are in English (since v1.4) and plain ASCII.

Order (one visit to the car):
1. "1. Install all" (see above), expected `PMCP_INSTALL_ALL_OK`, then a full restart (hold the volume knob ~10 s). If the AID shows
   no CarPlay picture: on the iPhone, Settings → General → CarPlay → the car → "Forget This Car", and reconnect (the iPhone
   remembers the car's old displays). The map layout buttons were removed from the menu (only the default `map-square-kf10` is
   installed).
2. That first start is the trial boot: check the HMI and the features (with Android Auto: connect the phone) → **in the same
   boot** "2. Confirm" → restart. Without confirmation the next boot is stock.
3. Rollback: "5. Remove everything (back to factory files)" and restart.

Updating from any earlier release (tested from v1.9.0): "1. Install all", restart (trial boot), "2. Confirm" in that boot (or
"Save: everything works" on the settings page). Make a new rescue card too when coming from v1.0-v1.3 (see below).
The rescue card is for emergencies after Confirm; testing it first is optional. The read-only check ("Check card and unit
(read-only)", `PMCP_VERIFY_OK state=STOCK` on a factory unit) is in `pmcp_advanced` → `diagnostics`.

Step-by-step guide for the car: [09-in-car-guide.md](09-in-car-guide.md).

## Own MOST bridge (pmcp-most), default since v2.0

Every MU1161 card (A227; until v1.9.0 experimental cards only). Background: `bridge/README.md`, `docs 23`. Confirmed in
the car on 2026-11-22 (A222) with an experimental card: CarPlay over the cable and over wireless (WL), no dropped frames,
the MOST channel back to the VW map after the phone left. Still open before the release: a cold start and the cable
unplug test without the WL receiver.

- Payload: `PMCP_MOST` = our bridge, `PMCP_MOST_SUP` = our MOST supervisor (prebuilt and pinned in `bridge/prebuilt/`,
  so `install.sh` needs no QNX toolchain) and `PMCP_MOST_WRAPPER` = `installer/pmcp-most/dio_manager.wrapper.sh`,
  mathsls's `dio_manager.wrapper.sh` unchanged plus one block before the `exec`: it writes the MOST contract owner
  `v=1 src=wired pid=<its pid> gen=<previous+1, 0 skipped> since_ms=0 kind=proxy` and `wired.session`
  (`v=1 state=start gen=<same> pid=<same> ts_ms=0 reason=start`) to `/ramdisk/most-src/` (tmp + rename). The `exec`
  keeps the pid, so the owner lives as long as dio_manager. Since the release after 2.2.1 pmcp-most is the only bridge:
  mathsls's bridge, supervisor and wrapper are no longer on the card (its CarPlay pairing files stay).
- "1. Install all" on a factory unit installs pmcp-most, its wrapper and our supervisor (at the paths the wrappers
  use: `carplaymaps/altscreen-most-bridge`, `carplaymaps/carplay-cluster-supervisor`), with verified copies of the three
  files in `carplaymaps/bridge/`.
- An install of an earlier card with mathsls's bridge (any card up to 2.2.1, with or without the choice "Bridge:
  mathsls") is still recognised (`pmcp.sh` knows the three mathsls files by hash only, constants `OLD_MATHSLS_*`): the
  map part counts as installed, "4. Status" and "Bridge status (read-only)" name the mathsls files, and the main
  button 2 (experimental cards) or "1. Install all" puts the pmcp-most set in place, says that mathsls's bridge is not on
  this card any more, and removes the leftovers (`carplaymaps/dio_manager.wrapper.sh`, `carplaymaps/bridge/mathsls`,
  `carplaymaps/bridge/carplay-cluster-supervisor.mathsls`, the choice markers `/mnt/persist/pmcp/most-bridge` and
  `most-sup`). A user who chose mathsls gets pmcp-most. Then restart (the wrapper is read once per unit start).
- GEM `pmcp_advanced` → `diagnostics`: "Bridge status (read-only)" (`pmcp.sh bridge-status`): the active bridge with its
  sha8, the wrapper, the teardown shim, the supervisor, leftovers of mathsls's bridge and this start's bridge status
  (`/ramdisk/most-src/consumer`). There is no bridge switch any more; a set that is not this card's is repaired by
  "1. Install all" (or 2 on experimental cards).
- Teardown shim (`pmcp-teardown.so`, every card since 2.2.1): "Teardown shim: off (dio_manager without pmcp-teardown.so;
  from the next unit start)" and "Teardown shim: on (default; from the next unit start)" on the `diagnostics` screen of
  every card, release cards too (`pmcp.sh teardown off|on`, flag `/mnt/persist/pmcp/TEARDOWN_SHIM_OFF`).
- The VW encoder keeps its factory MOST path: the supervisor takes the channel from it and gives it back with `dmdt`.
  The encoder path through our link (`dm-path`) stays on experimental cards only (A226).
- CarPlay logs live in `/mnt/ota/pmcp/logs` (`bridge.log`, `events.log`, `sup.log`, `diag.log`, `launcher.log`), at most
  512 KB, and nothing is written below 1 MB free; there are no logs in `/ramdisk`. "CP save log" copies them (and
  `most-src/owner`, `wired.session`, `wireless.session`, `isotx2`, `consumer`); "6. Delete saved logs" empties them.
- Android Auto writes to MOST itself (feeder, "direct"); the output choice through the CarPlay bridge is gone, and main
  menu 3 drops a `PMCP_AA_OUTPUT` line an earlier card left in `/mnt/persist/pmcp/aa-extra.conf`.
- "5. Remove everything" removes it all (carplaymaps, the markers); the tree is the factory one again.
- Power loss during 2 or 1 over an earlier card's mathsls install: the supervisor's path always holds one of the two
  verified bridges, `carplay-cluster-supervisor` one of the two verified supervisors, dio_manager one of the two verified
  wrappers (`fault_inject.sh`, `PMCP_FAULT_SCOPE=bridge`); the same button again finishes it.
- Tests: `run_tests.sh` section [57] (default install, an earlier card's mathsls install with and without the choice,
  leftovers, teardown buttons, wrapper lines, CarPlay log, restore exact).

## Packages and the joint experimental card (2.2.2)

- **Packages.** Every card installs a list of packages (`installer/packages.json` for CP, AA and the wl JAR, plus WL's own
  `wlcp/package.json`). `build_sd.py` checks the descriptors and writes one `PKG` line per package into `pmcp.sh`;
  the card also gets them in `PMCP_PACKAGES.txt` (listed in `PMCP_CARD_MANIFEST.txt`, whose lines stay `SHA SIZE PATH`). "1. Install all" removes everything, then installs the packages of that list in order;
  the build refuses a list that does not give the same steps as before.
- **Register.** `carplaymaps/INSTALLED` holds one line per package that was installed (`id version card=...`). "Status
  details" shows it on every card. "Remove everything" removes it with `carplaymaps`.
- **Single packages.** Experimental cards have the action `pmcp.sh pkg-install <id>`. There is no button for it yet.
  It checks the package's files on the card and refuses on a factory unit. It also refuses when a required package is
  missing from the register, e.g. `ui` needs `rg` 202612172334 or newer. Java packages change the set with one rename.
  `pkg-install map` always installs the main map layout (`map-square-kf10`), like "1. Install all".
- **WL in the register.** The WL screen's own buttons (install, uninstall) do not write `INSTALLED`. Its `wl` line shows
  only this installer's last WL step. After a failed WL step the line reads `wl unsure failed=...`. "Status" shows WL's
  version and whether it runs (`wlcpd`'s pid file); WL's full status is on WL's own screen.
- **Joint experimental card.** Build with `PMCP_WL_CARD_TREE=<WL card tree>`. WL's `wlcp/`, `WLCP_CARD_MANIFEST.txt` and
  `WLCP_README.txt` are copied byte for byte. The build refuses the tree when:
  - its version is not the pinned WL bundle's;
  - its `wlcp/` files differ from the bundle's;
  - its `wl-screen.json` or `package.json` is invalid.

  WL's buttons appear on the screen "WL" (=>M.I.B.<= -> WL), rendered from `wlcp/menu/wl-screen.json`. "1. Install all",
  "Remove everything" and the log-clear button also run the card's `wlcp/wlcp.sh`, as on a release card.
  `card1_swap.py` and `verify_card.py` check both manifests.

## Flags and settings

Everything CarPlay (CP) and Android Auto (AA) code reads as a switch or setting on the unit. Paths without a directory
are in `/mnt/persist/pmcp`. A flag file works by being there: its content does not matter. "Remove everything" and
"1. Install all" remove the whole of `/mnt/persist/pmcp`, which puts every item here back to its default. Only
"1. Install all" then writes four settings page choices back: `AID_MAP_OFF`, `AID_TIME_ARRIVAL`, `ROAD_NAME_NEXT` and a
valid `AID_SCALE_AA` (a line `PMCP_SETTING_KEPT` each; a failed write is `PMCP_SETTING_NOT_KEPT`, not a failed install; an
install that stops before the map is in place loses them).

An experimental card shows them with GEM `pmcp_advanced` → `diagnostics` → "Flags and settings (read-only): every
feature flag and config value on the unit" (`pmcp.sh flags`). The button has no list of its own. Each package installs
a flag list (`FLAGS 1`, generated at build time from the same tables its code uses) and the button reads them at fixed
paths: CP `carplaymaps/FLAGS` (`installer/cp_flags.py`, on every card, Install all and main menu 2 put it there), AA
`carplaymaps/aa/FLAGS` (`aa/unit/FLAGS`, installed with the AA set, also when the set stays; not part of the set id,
no trial) and WL `/mnt/app/wlcp/bt/FLAGS` (WL's card). Per package it prints a header (`CP:`, `AA:` plus the AA set id,
`WL:`), its version, then one line per item, `NAME: on|off|<value> (default <d>)`, cut to 48 characters; then, for each
directory a list names (`dir`), the files in it that no list names (names only), and `PMCP_FLAGS_OK`. An item that two
lists name is shown once. A package without its list says `no flag list (older install)`, a list of another format
`flag list unreadable`. It changes nothing on the unit. Values: only the keys a list names, only short plain words or
numbers, never a key that looks like an address, key, SSID, serial or name; unknown files by name only. The tables
below are the inventory (CP's list follows them; AA's list replaces the AA rows' hand-kept view: its own conf keys).

**CarPlay**

| Name | Path, kind | Default | What it does | Set by | Cards |
|---|---|---|---|---|---|
| `MAP_LAYOUT` | `/mnt/app/carplaymaps/VARIANT`, file content | `map-square-kf10` | which map layout (`core.so`) is installed | "1. Install all" (`map-install`), the keyframe A/B buttons on experimental cards (`switch`) | all; A/B buttons exp only |
| `DISABLED` | flag file | off | the rescue card's switch-off: the `lsd.sh` block loads none of our JARs, the MOST supervisor and the AA hook stay off | rescue card; "Try again", "1. Install all" and `java-on` remove it | all |
| `TEARDOWN_SHIM_OFF` | flag file | off | the dio_manager wrapper does not preload `pmcp-teardown.so`, from the next unit start | GEM diagnostics "Teardown shim: off/on" | all with the shim |
| `DM_PATH` | `/mnt/system/etc/eso/production/displaymanager.json` | `factory` | the VW encoder's MOST device path: `factory` or `pmcp` (our link `/dev/pmcp-isoTX2`), from the next unit start | GEM experimental "VW encoder: …" (`dm-path`) | exp |

**Android Auto**

| Name | Path, kind | Default | What it does | Set by | Cards |
|---|---|---|---|---|---|
| `AA_DISABLED` | flag file | off | the gal wrapper starts the factory gal (no hook, no AID map for AA) | nobody (by hand only); AA remove deletes it | all |
| `PMCP_AA_CAPTURE_S` | `aa-extra.conf`, key=value `0`/`60` | 0 | the feeder records the first N s of the phone video to `aa-stream.h264` at each AA connection | GEM experimental "AA record" (`aa-capture`) | exp |
| `PMCP_AA_SEC_REASSERT` | `aa-extra.conf`, key=value `0`/`3` | 0 | the AA hook gives the cluster its focus again after the main screen changes (reverse camera test) | GEM experimental "AA cluster re-grant" (`aa-regrant`) | exp |
| `PMCP_AA_KEEPALIVE_MS` | `aa-extra.conf`, key=value `0`/`1000` | 1000 (feeder default) | "nothing changed" pictures while the phone sends nothing, so the AID keeps the map | GEM experimental "AA map keep-alive" (`aa-keepalive`) | exp |
| feeder settings | `/mnt/app/carplaymaps/aa/feeder.conf`, key=value | card's values | `PMCP_AA_MODE`, `PMCP_AA_SETTLE_MS`, `PMCP_AA_SYNC_HOLD_MS`, `PMCP_AA_SYNC_REPEAT_MS` (fixed, hash-checked) | installed with the AA set | all with AA |
| gal hook settings | `/mnt/app/carplaymaps/aa/gal-hook.conf`, key=value | card's values | the `GAL_` keys of the MacsInSpace hook: protocol 1.7, cluster stream 800x480, insets, `GAL_PMCP_RG` (fixed, hash-checked) | installed with the AA set | all with AA |

**Settings page** (App-Connect → Settings → AID navigation configuration, package `ui`; applies at once, no card)

| Name | Path, kind | Default | What it does | Read by | Cards |
|---|---|---|---|---|---|
| `AID_MAP_OFF` | flag file | off | "Navigation map on AID: Off": the supervisor never takes the AID channel (gives it back at once); AA feeder v23 the same | `pmcp-most-sup` (every 0.5 s), `aa-most-feeder` | all |
| `AID_TIME_ARRIVAL` | flag file | off | "Time on AID": arrival time instead of remaining time (CarPlay) | `rg` (at most once a second) | all |
| `ROAD_NAME_NEXT` | flag file | off | "Road name on AID": the next manoeuvre's road instead of the current one (CarPlay) | `rg` (at most once a second) | all |
| `AID_SCALE_CP` | file content `100`/`90`/`80` (one line) | 100 (no file; anything else = 100) | no settings page row since 2026-12-23 (the iPhone ignores it): the physical display size sent to the phone, 240x144 mm * 100/percent (90 = 267x160 mm, 80 = 300x180 mm): more map, smaller labels; from the next phone connection | wireless: `airplayd` of a WL build whose `wlcp/bt/FLAGS` has `feature|aid-scale`; wired: `core.so` (later) | all |
| `AID_SCALE_AA` | file content `100`/`90`/`80` (one line) | 100 (no file; anything else = 100) | "AID map scale (Android Auto)": the cluster stream's DPI 138 * percent/100 (90 = 124, 80 = 110); from the next phone connection | gal hook g4 (`7e1c0eba`, at each gal start) | all with AA |
| `native-speedlimit-mode` | file content `off`/`turnto`/`street` | `off` (no file) | the native VW speed limit (package `sl`); also `pmcp.sh speedlimit-mode`; the rescue card removes it | `sl` | all with `sl` |
| `pmcp-ui-off (RAM)` | `/ramdisk/pmcp-ui-off`, flag file | off | the settings page stays factory until the next unit start | `ui` | all (by hand only) |

**Obsolete** (features that were removed; the installer still knows these files, and "1. Install all" removes them)

| Name | What it was |
|---|---|
| `most-bridge`, `most-sup` (+ `.pmcp-new`) | the bridge and supervisor choice (mathsls / pmcp-most) of the cards up to 2.2.1 |
| `aa-capture` | the AA 1.7 navigation capture marker of earlier cards: `pmcp.sh` removes it and never writes it, but the gal wrapper would still act on it once |
| `PMCP_AA_OUTPUT=` in `aa-extra.conf` | the AA output choice (direct / ring), removed 2026-12-17; feeder v24 ignores it |
| mathsls bridge files | `carplaymaps/dio_manager.wrapper.sh`, `carplaymaps/bridge/mathsls`, `carplaymaps/bridge/carplay-cluster-supervisor.mathsls` |

**Bookkeeping (not settings)**: `ok.*`, `trial.*`, `aa-ok.*`, `aa-trial.*` (trial markers), `last-boot`, `boot.log(.1)`,
`gem.log(.1)`, `aa-stream.h264*` (recorded phone video), `wifi-test.log(.1)`, `*.pmcp-new` (staging copies), and in
`/mnt/app/carplaymaps`: `HMI_BOOT`, `aa/AA_BOOT`, `INSTALLED`, `PMCP_VERSION`. `pmcp.sh flags` only counts them;
"Status details" lists them.

## Host tests

`installer/test/run_tests.sh SD_BUILD mksh ksh` (with `PMCP_RESCUE_SD=<rescue card>`): the unit's file tree from the backup (real
`lsd.sh`, `dio_manager`, `jars`, iAP2 driver, `iap2.cfg`; `lsd.jxe` as a file of the right size), shells `mksh` (pdksh family, like
QNX) and `ksh` (ksh93). The exit status is the number of failed checks. They cover, among other things:

- `verify` writes nothing; a wrong variant, a corrupted payload byte (also with an unwritable log directory), a corrupted self test,
  a wrong `lsd.jxe` size, a modified `lsd.sh` and a foreign mod are refused with no change to the tree;
- the full chain install → Java packages (1, 2 and 5 at once) → route guidance system → switch → restore gives a tree **byte-identical** to stock;
- **trial boot on the real `lsd.sh` block** combined with `pmcp.sh`: trial → unconfirmed boot is stock → "2. Confirm" refused →
  retry → a boot in `swdl` mode loads nothing and deletes `last-boot` → confirmation only during the trial boot → a confirmed set
  always loads → `DISABLED` disables and blocks confirmation;
- the patched `lsd.sh` = stock + one block (checked with `diff`);
- leftovers (`.carplaymaps-new-*`, `.carplaymaps-old-*`, `*.pmcp-*`, old `ok.*` markers) are cleaned up by `install`; an
  interrupted `restore` (directory already moved) does not block the tool;
- rescue card: a healthy unit is unchanged; a `JAVA` unit → stock `lsd.sh`, JARs removed, `DISABLED`; a unit with the route
  guidance system → stock driver and `iap2.cfg`, `SYSTEM_ON` and `last-boot` removed; no backup copy or no `lsd.sh` → an honest
  `RESULT=UNSURE`;
- GEM menu: number of scripts = number of menu entries, syntax, allowed actions, main button = `map-square-kf10`, the version with build
  id identical in `pmcp.sh`, the menu and `BUILD-MANIFEST`.

`installer/test/fault_inject.sh SD_BUILD mksh`: the power-loss test (above).

What the host tests do not cover: QNX paths (`on -f mmx`, `mount`, `slay`, `/net/mmx` path translation) and the factory `sha1sum`
are skipped in test mode (the host computes SHA-1 with `shasum -a 1`); file permissions are not part of the `snapshot`; the
`Swdlautorun` → `stuff.sh` chain is tested on the script only. These parts were checked in the car.

## Rescue card (package 0)

A separate card (`installer/build_rescue.py`, instructions in `PMCP_RESCUE_README.txt` on the card). An armed `Swdlautorun.txt` →
the unit enters update mode by itself (`RUN_MODE=swdl`; our block loads nothing then) → M.I.B. 3.6.0 `stuff.sh` →
`pmcp-rescue/pmcp-rescue.sh`:
- stock `lsd.sh` from `/mnt/app/carplaymaps/rollback/`;
- our JARs removed;
- `/mnt/persist/pmcp/DISABLED`, `last-boot` removed;
- route guidance system: stock iAP2 driver and `iap2.cfg` from the backup copies (selected by size; our driver sizes known:
  743,196 B for v1.0-v1.3 and 743,272 B for v1.4), `SYSTEM_ON` removed.

The video (stage A) stays; "5. Remove everything" in GEM cleans up the rest afterwards. On a healthy unit without pmcp the script changes
nothing and only writes the log `PMCP_RESCUE_LOG.txt` (`=== PMCP RESCUE start ===` … `RESULT=OK` or `RESULT=UNSURE` …
`=== PMCP RESCUE end ===`). The M.I.B. autorun in P4512 update mode works without any HMI interaction (checked in the car).

Until v1.3 the card was in Polish (`pmcp-ratunek/`, `PMCP_RATUNEK_LOG.txt`, `WYNIK=OK` / `WYNIK=NIEPEWNY`); the copy helpers
read both log names. A rescue card made before v1.4 still works on a unit with the v1.3 driver, but it does **not**
restore the v1.4 driver (it only knows 743,196 B): after updating to v1.4, make a new rescue card (copy helper option 2).

After use M.I.B. disarms the card (`Swdlautorun.txt` → `_Swdlautorun.txt`) so it cannot loop. Re-arming is done on a
computer (copy helper option 3, or renaming the file by hand). Since v1.2.0 the installer no longer requires a rescue test
before the Java actions; it is recommended, not enforced.

## Safeguards for starting J9 with our JARs

Classes are version 46, references are checked against the unit's `java/*` classes (RefCheck), and every call from stock code is
guarded (tools in [`buildtools/`](../../buildtools/)). The scripts use the ksh constructs of the mathsls installer (backticks,
`while read`, heredoc, `case`, `read` with redirection). Fallback if something goes wrong: the trial boot with manual confirmation,
then the rescue card. Black screen during a trial boot (before "2. Confirm"): hold the volume knob for 10 s; the next boot runs without our JARs.
