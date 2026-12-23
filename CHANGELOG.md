# Changelog

All releases are for one combination only: VW Passat B8 (MY2018), Discover Pro MHI2 **MU1161**, train
`MHI2_ER_VWG13_P4512`, AID part 791. Installer versions are `pmcp-<x.y.z>-mu1161-791-<build id>`.

## v2.2.3 (2026-12-23)

Everything since v2.2.2, with the pre-releases v2.2.3-rc.1 to rc.3. The content was tried in the car on 2026-12-23 with an
experimental card. Update: "1. Install all" over any earlier release.

Known limits:
- After a lost wireless session CarPlay may stay away until the car is tapped in the iPhone's Bluetooth settings.
- The AID map can be distorted for a moment when the view changes in Apple Maps, by cable and wireless. Not new, not fixed.
- Taking over another mod was never tried in a car, only on the computer.
- Wireless CarPlay is not installed when another mod changed how the unit starts Bluetooth; "1. Install all" says so and
  installs the rest.

- **Waze beta (iPhone, December 2026) shows native VW guidance on the AID**: time and distance to the destination, road name,
  turn arrow and distance to the manoeuvre, seen in the car on 2026-12-23 without any change on our side. The public Waze does
  not send this data yet. The zoom arrows do nothing in Waze. Table per app: README, "CarPlay navigation apps on the AID".

- **Maneuver arrow no longer falls back to "straight" next to the right road name** (issue #12). When the phone refreshes
  a maneuver without repeating its type, type, driving side, junction and exit angle of that same maneuver are kept,
  as the road name already was. Nothing is taken over from a maneuver that is already passed, even if the phone uses its
  number again (idea: tomasz-twardzicki, MU1367 v1.6.6-e). CarPlay, wired and wireless. Whether this was the cause of the report
  is not proven yet, so the shown arrow is now logged: `arrow=` lines in `pmcp-rg.log` (symbol, maneuver type, placeholder,
  kept; numbers only, never a road name). `pmcp-rg` 202612230940.

- **Another CarPlay map mod on the unit is taken over by "1. Install all" in one press** (issue #16). Known mods:
  mathsls 1.2.2 / omonob CarPlay Maps VC (plaintext `carplaymaps`), NavActiveIgnore from MQB Toolbox, M.I.B. or
  MacsInSpace, and MQB Toolbox's `HMI_JXE` line. No need to uninstall the other mod first or to clean anything by hand.
  Every factory file comes from the unit itself (the file, a copy the mod left, or `lsd.sh` without exactly the known
  mod lines) and must have the factory hash; no VW file is on the card. The mod's files are moved, never deleted, to
  `/mnt/app/pmcp-foreign/<date>/` (with `MANIFEST.txt`: path, SHA-1, size of every file). An unknown mod, an unknown
  change or no verified factory copy: nothing is changed and the reason is shown. On the release card
  "3. Remove everything" also takes over a known foreign mod, then stops at the factory files (user decision); it
  lists what was moved, where, and how to get the mod back (install it again with its own tool). After a takeover of
  mathsls: restart the unit and "Forget This Car" on the iPhone (its pairings are in the quarantine). Known limit:
  `mm-ipod`, `gal.json`, `smartphone_integrator.json` and `pf*.conf` are not checked.
- **New button "Check another mod (read-only)"** on `pmcp_advanced` → `diagnostics` (every card): what 1. Install all
  would take over (the mod found, the source of each factory file, the files to move) or why it refuses.
  "Check card and unit" now names what makes a unit `UNKNOWN` (e.g. `carplaymaps without PMCP_VERSION (mathsls?)`).

- **Wireless CarPlay** (bundle `202612231936`):
  - Navigation prompts lower CarPlay music instead of pausing it (confirmed with Waze and Apple Maps; Google Maps pauses the
    music itself, by cable too). The car's own sources are still muted for the prompt, as before.
  - The first wireless connection after a start works at the first try (seen in the car on every start tried).
  - Every wireless session starts with the music paused: press play.
  - Wireless CarPlay no longer stays off after the unit's Bluetooth chip was reset (not confirmed in a car).
  - A phone that stops answering is noticed after 15 s and the broken session ends, never during a call (not confirmed in a car).
  - The install removes once an old `DNSMASQ_AUTH_OFF` switch file, also one set by hand.
  - WL works without any knowledge of this project; the installer writes the two files it reads (AID map size, rescue switch).
- **Rescue card: make card 2 again from this release.** The new script also switches off a wireless CarPlay that was installed
  on its own or stayed after a removal, and says `OK` only when the switch is really there.

- **Short "Status".** The main-screen Status shows one line per part (`CP`, `WL`, `AA`, `Java`, `Bridge`,
  `Route guidance`) with its state, then `Problems: none` or one line per real problem (e.g. `rg: not this card's`,
  an unused JAR, `WL: not running`). It no longer runs WL's own status (WL's screen has it).
- **New button "Status details (read-only)"** on `pmcp_advanced` → `diagnostics` (every card, release too): everything
  the Status showed up to 2.2.2 (each file's version, each JAR, the register, trial markers, the boot log), at most 48
  characters per line.
- **New button "Flags and settings (read-only)"** on `pmcp_advanced` → `diagnostics`, experimental cards only: every
  feature flag and config value of CarPlay and Android Auto on the unit with its default (settings page switches, AA
  switches, teardown shim, VW encoder path, map layout, the AA set's fixed settings), leftovers of removed features,
  and the names of unknown files in `/mnt/persist/pmcp`. Read-only; never shows WL's files or anything that could be an
  address, serial, key or SSID. The full table is in the installer docs, section "Flags and settings".
- **"1. Install all" keeps the settings page's choices**: Android Auto map scale, time on AID, road name on AID and the
  AID map switched off. Until now an update put them back to the defaults. The speed limit (its package is not part of
  Install all), diagnostic switches and trial/confirm markers still go. "Remove everything" removes all of them.
- **Settings page: "AID map scale (Android Auto)": 100% (default) / 90% / 80%.** A lower percent shows more map with
  smaller labels on the AID. The page writes `/mnt/persist/pmcp/AID_SCALE_AA`, read by gal hook g4 (`7e1c0eba`, also insets
  per step) from the next phone connection. Confirmed in the car on 2026-12-23. "Status details" and the experimental
  "Flags and settings" show the value and the DPI (invalid content = 100%). There is no such setting for CarPlay: the
  iPhone keeps its own scale on the cluster whatever display size it is told (car test 2026-12-23, wired and wireless).
- **"Flags and settings" reads the packages' flag lists.** No hand-kept list in the button any more: CarPlay, Android
  Auto and wireless CarPlay each install a flag list (`FLAGS 1`: CP `carplaymaps/FLAGS` from `installer/cp_flags.py`,
  AA `carplaymaps/aa/FLAGS` from the AA package 202612202332, WL `wlcp/bt/FLAGS`), and the experimental button shows
  every item of every installed list (an older install without one: "no flag list"). Every card installs CP's and AA's
  lists (Install all, main menu 2 and 3; the AA list also when the AA set stays, without a trial); only experimental
  cards read them. `AID_SCALE_AA`: only "100"/"90"/"80" with LF or CRLF count (a trailing tab or
  other character = invalid, as in the AA hook).

## v2.2.2 (2026-12-20)

Tested by the user in the car on 2026-12-20 with the joint experimental card of this content.
Everything since v2.2.1 (pre-releases v2.2.2-rc.1 and rc.2 included):

- **Settings page: "Time on AID": Remaining time (default) / Arrival time.** Arrival time is computed in the car's
  time (the head unit's clock plus the phone's remaining time), so it does not depend on the phone's time zone; 12/24 h
  follows the radio. CarPlay only (wired and wireless). `pmcp-rg` 202612172334, `pmcp-ui` 202612182142.
- **Wireless CarPlay: navigation prompts are heard over music** (#11): the phone's duck/unduck requests reach the
  radio through `airplayd` and the `wl` JAR; as with the cable, the radio pauses the music briefly for the prompt
  (confirmed in the car). WL bundle `202612201429`, source: tag `wl-202612201429` of mhi2-wireless-carplay.
- **Wireless CarPlay: faster first connection.** When an AirPlay session ends before the phone starts streaming, the
  phone is asked again to start CarPlay (after 1.5 s); `airplayd` reads the MFi certificate ahead while waiting.
- **Wireless CarPlay: the radio's hotspot DHCP server (dnsmasq) stays as the factory starts it.** The "authoritative"
  dnsmasq of v2.2.2-rc.1 is off by default: WL sets `DNSMASQ_AUTH_OFF` on every install. The RC rescue button "WL
  dnsmasq authoritative off" of v2.2.2-rc.1 is therefore gone.
- **"Status" fits the GEM screen.** Every line is at most 48 characters (GEM does not wrap), one fact per line, and the
  first block lists the versions on the unit: CarPlay, WL, Android Auto, each Java package in load order, `lsd.sh`,
  the MOST bridge, iAP2 driver and `gal`.
- **Packages and the register `INSTALLED`.** "1. Install all" installs the card's package list (the same steps as
  before; a test compares the result). "Status" shows which packages, in which versions, a card installed.
- **Joint experimental card** (experimental only): the CarPlay installer and the WL project's card on one SD card.
  WL's buttons are on the screen "WL"; "1. Install all" installs wireless CarPlay too.
- **pmcp-most is the only MOST bridge.** mathsls's bridge, its supervisor and its `dio_manager` wrapper are no longer
  on the card, and the "Bridge: pmcp-most" / "Bridge: mathsls" buttons are gone ("Bridge status (read-only)" stays).
  An install of an earlier card with mathsls's bridge is still recognised: "1. Install all" puts pmcp-most in place
  and removes mathsls's leftover copies. mathsls's CarPlay pairing files stay; credit for them and for the wrapper
  that ours is based on is unchanged.
- **No Android Auto output choice.** The feeder writes the map to MOST itself; the "AA output" buttons and
  `pmcp.sh aa-output` are gone. A saved `PMCP_AA_OUTPUT` line is dropped when Android Auto is installed.
- **"Teardown shim: off/on" on every card**, release cards too (`pmcp_advanced` > `diagnostics`).
- "Remove everything" on a card with wireless CarPlay refuses before taking WL off when CarPlay or Android Auto
  could not be removed (nothing changes).

## v2.2.2-rc.1 (pre-release, 2026-12-18)

For testers. Not yet tested in the car as a whole (the parts below say what was).

- **Settings page: new row "Time on AID": Remaining time (default, as before) / Arrival time.** Arrival time is computed
  in the car's time (the head unit's clock plus the phone's remaining time), not taken from the phone, so it does not
  depend on the phone's time zone; 12/24 h follows the radio's setting. Without a car clock the AID keeps the remaining
  time. CarPlay only (wired and wireless); Android Auto unchanged. Applies within a second. `pmcp-rg` 202612172334,
  `pmcp-ui` 202612172335 (Arrival time needs this rg; the row blocks it with an older one).
- **Wireless CarPlay (WL bundle `202612172351`, source: tag `wl-202612172351` of mhi2-wireless-carplay), faster
  first connection:**
  - when an AirPlay session ends before the phone starts streaming, wlcpd asks the phone again to start CarPlay
    (after 1.5 s) instead of waiting; no extra join request while a session is offered or running;
  - airplayd reads the MFi certificate ahead while waiting for a phone;
  - the radio's hotspot DHCP server (dnsmasq) answers at once ("authoritative") so a phone that rejoins after a radio
    restart gets its address without the ~9 s wait (once per radio start, in its first 2 minutes; leases kept);
  - two riskier changes ship switched off (ending a session the phone left before streaming early; skipping the
    channel uptime rule).
  Reviewed (supervisor for the dnsmasq part); not car-tested yet.
- **RC rescue button (diagnostics): "WL dnsmasq authoritative off (sets DNSMASQ_AUTH_OFF; acts from the next
  restart)".** If wireless CarPlay stops connecting with this RC, press it and restart the radio: dnsmasq stays as the
  factory starts it. Runs this card's `wlcp.sh switch dnsmasq-auth off`. RC only: the next stable drops the button and
  the flag.

## v2.2.1 (2026-12-17)

Tested by the author in the car on the same content (experimental card, 2026-12-17): cable unplug, wireless reconnect
with music, steering-wheel zoom wired and wireless, Next road, day/night over wireless, automatic logs. Not yet
exercised in the car: the Bluetooth restart path of WL (only after a Bluetooth crash).

- **Unplugging the CarPlay cable no longer leaves a black screen or a slow disconnect.** A small library
  (`pmcp-teardown.so`, `dio-teardown/`) is preloaded into the factory `dio_manager` by our wrapper: when the cable goes,
  it wakes the CarPlay map socket that `dio_manager` was waiting on, so `dio_manager` ends by itself within the factory
  stop time instead of being killed. Confirmed in the car (three unplugs, clean exit each time). If it ever causes
  trouble: "3. Remove everything (back to factory files)", then install the previous release's card 1 if needed.
  Experimental cards also have "Teardown shim: off/on" buttons.
- **Wireless CarPlay (WL bundle `202612172109`, source: tag `wl-202612172109` of mhi2-wireless-carplay):**
  - music no longer goes silent when the car reconnects the phone's Bluetooth audio during a wireless session: the
    phone's Bluetooth audio (A2DP) is dropped while the wireless session lives (#11);
  - day/night follows the car's light sensor during the session and switches live with the lights (before, the
    radio's fixed setting could keep CarPlay in day mode);
  - **the radio's own Wi-Fi client is switched off while wireless CarPlay runs** (the radio's hotspot is used for the
    phone; a Wi-Fi network the radio itself joined is disconnected meanwhile);
  - if the radio's Bluetooth stack crashes, WL starts again with it (up to 3 times per radio start) instead of
    staying off until the next restart.
- **Settings page: "Android Auto output" row removed.** The choice still works through `pmcp.sh aa-output`; a saved
  value keeps applying. `pmcp-ui` 202612172049.

Also in this release (first published as v2.2.1-rc.1):

- **Wireless CarPlay (WL bundle `202612170035`):** the event channel no longer stalls behind stale commands and a lost
  channel ends the session so the phone reconnects (touch and AID map freezing, #11); media sound is asked for again
  after a phone call-style stream such as a WhatsApp voice message (#11); steering-wheel zoom (#13).
- **Steering-wheel zoom also over wireless CarPlay** (#13): each zoom key press also sends `zoom in` / `zoom out` to the
  wireless CarPlay daemon (127.0.0.1:57344), besides the existing wired command. Needs a WL bundle that knows
  "zoom in/out". `pmcp-zoom` 202612162358.

- **Route guidance keeps a persistent change log.** `pmcp-rg` also writes its state changes (source wired/wireless/AA,
  guiding on/off, lanes and road present, reader errors and recoveries, rejected messages) to
  `/mnt/ota/pmcp/logs/pmcp-rg.log` (16 KB + one older file; at most a line a second and six state lines a minute, then a count of further changes; states and counts only, no road
  names), so they survive a restart and reach the log card without "CP save log". The RAM status files stay as they
  are. `pmcp-rg` 202612170017.

- **CarPlay logs are saved by themselves.** During every cable CarPlay session the pmcp-most dio_manager wrapper writes
  the short-lived state that only "CP save log" kept before (route guidance status, MOST contract files, supervisor
  diagnostics, speed limit state) to `cp-auto.txt` in the log root `/mnt/ota/pmcp/logs`: a minute after the session
  starts, then every 5 minutes, when it ends and when dio_manager exits. The last 3 sessions are kept (`cp-auto.txt`,
  `.1`, `.2`), at most 24 KB each. The log card copies them with the rest of the log root; "Delete saved logs" deletes
  them. "CP save log" still works.

## v2.2.0 (2026-12-16)

Tested by a user on v2.2.0-rc.1: Next road (#12), wireless CarPlay connects.

- **Experimental cards no longer install wireless CarPlay.** They carry only the `wl` JAR from the WL bundle (installed
  by "1. Install all" like the other Java packages) and never run WL's installer: Install all, Remove everything,
  Delete saved logs and Status leave WL alone, and the WL diagnostics buttons are gone from the experimental screen. On
  test units WL is installed, updated and removed by the WL project's own test card. Release cards are unchanged.
- **"Road name on AID" on the settings page** (issue #12): *Current road* (default, as before) or *Next road*. Next
  road shows the road of the upcoming manoeuvre in the AID turn-to field, as on the CarPlay screen; when the phone sends
  none for that manoeuvre, the current road as before, else nothing. Applies within a second, no card. CarPlay only
  (Android Auto keeps the current road). The page now has five rows and scrolls so its note line stays visible.
  `pmcp-rg` and `pmcp-ui` 202612152319.
- **Experimental cards: dio_manager teardown shim (not yet car-tested).** A small preload, `pmcp-teardown.so`
  (source in `dio-teardown/`), is meant to wake `core.so`'s AID map stream reader when the CarPlay session ends, so
  `dio_manager` ends within the factory 3 s after the cable is unplugged instead of being killed (black screen).
  Experimental cards install it with the pmcp-most bridge set to `/mnt/app/carplaymaps/pmcp-teardown.so`; the pmcp-most
  wrapper loads it first. "Teardown shim: off" / "on" on the experimental screen switch it (file
  `/mnt/persist/pmcp/TEARDOWN_SHIM_OFF`, from the next unit start). Release cards do not carry it. Its log
  `dio-teardown.log` is in the CarPlay log. Idea from luka-dev/mib2q-carplay-rgi (`shutdown()` without `close()` on
  teardown); no code copied.

## v2.1.1 (2026-12-14)

Installer version `pmcp-2.1.1-mu1161-791-<build time YYYYMMDDHHMM>`. Hotfix, one change:

- **Wireless CarPlay: sound and microphone on by default** (issue #10, reported by vitor-uraeus). A fresh install from
  v2.1.0 switched on only the picture, so music, calls and Siri had no sound over wireless CarPlay, and the release card
  has no button to switch them on. Now a new install switches sound and microphone on, and an install over an earlier
  one does it once per unit (a later manual switch-off is kept). WL bundle 202612142230; the `wl` JAR and every other
  file are the v2.1.0 ones. Update: run "1. Install all" from the v2.1.1 card.

## v2.1.0 (2026-12-13)

Installer version `pmcp-2.1.0-mu1161-791-<build time YYYYMMDDHHMM>`. Tested in the car on 2026-12-11/13 with
experimental cards of this tree (cable, Wi-Fi). Highlights:

- **No trial start and no Confirm:** "1. Install all" installs for good; the release card's main menu is 1. Install
  all, 2. Status, 3. Remove everything, 4. Delete saved logs. An install of v2.0.0 or v1.9.0 is replaced the same way.
- **Settings page scrolls** (App-Connect > Settings > AID navigation configuration): more than six rows scroll by
  touch, in a copy of the factory settings list.
- **"Navigation map on AID" switch:** Off takes the phone's map off the AID at once (CarPlay and Android Auto), On
  brings it back, with no restart and no card.
- **Logs on the eMMC only:** the HMI's Java logs moved from `/ramdisk` to `/mnt/ota/pmcp/logs`; `events.log` keeps a
  summary of every drive.
- **Wireless CarPlay without a dongle, in the same "1. Install all":** the card carries the WL bundle `202612121212`
  of [chrzanowy/mhi2-wireless-carplay](https://github.com/chrzanowy/mhi2-wireless-carplay) (tag `wl-202612121212`):
  the receiver on the unit (installed by WL's own `wlcp.sh`) and the HMI hook `wl` (`2f359f4e…`: WL settings page,
  paired phones, one CarPlay consent entry, automatic reconnect). "3. Remove everything" and "4. Delete saved
  logs" cover it too.
- **One log card for CarPlay, Android Auto and wireless CarPlay** (`installer/build_logcard.py`).

Known issues:

- After the cable is unplugged, the factory `dio_manager` sometimes hangs while it closes the session; the factory
  SmartPhoneIntegrator ends it after a few seconds (black screen for about 5 to 10 s, then the radio again).
- When CarPlay starts within the first minute after the radio starts, the AID map pauses for about 2.5 s once (the
  factory encoder takes the MOST channel and our bridge takes it back).
- The first CarPlay session after pairing a phone can show short pauses of the AID map while it connects.
- Wireless CarPlay: day/night does not follow the car yet (the phone starts in day mode); the Bluetooth return
  after airplane mode is not tested yet.

### Details (experimental cards before this release)

- **Settings page scrolls** (ui `202612121049`): rows live in a copy of the factory settings list and scroll by touch
  when there are more than six; extension API 2 (`Page2`: up to 24 rows and 16 choices). An API 1 extension keeps
  its limits. Experimental cards: wl `202612120943` (`1707c23a…`) uses API 2 for the paired phones and the whole
  CarPlay consent list, keeps one consent entry for wireless CarPlay (fixed device address) and sends night mode
  from the start. wl `202612121212` (`2f359f4e…`) adds a Bluetooth reconnect trace to its log and makes the last wireless
  CarPlay phone the preferred Bluetooth reconnect device (switches `BT_TRACE_OFF`, `BT_PRIO_OFF`).
- **Experimental cards: wl `202612120021`** (`97286b26…`): the wireless CarPlay hook adds the phone to the factory
  list of known CarPlay devices once, so the "new device" question does not come back after every restart; the WL
  settings show that list (read-only, "CarPlay consent list").
- **Experimental cards: "2. Confirm" needs no trial start and no phone connection first** (user decision): press it
  right after "1. Install all" or later; the sets then load on every start.
- **dio_manager exit log** (`dio-exit.log` in the log root, 16 KB + .1): after `carplay0` goes away, the thread states
  of `dio_manager` once a second until it ends (the black screen after unplugging the cable).
- **No trial start and no Confirm on release cards** (user decision): "1. Install all" stays at once, and so does a
  single package switched on or off in `pmcp_advanced`. The installer marks the new Java set and Android Auto set as
  confirmed before `PMCP_INSTALL_ALL_OK`. If something does not work, "3. Remove everything" brings the factory files
  back; on a black screen, the rescue card. Main menu of a release card: 1. Install all, 2. Status, 3. Remove
  everything, 4. Delete saved logs. Experimental cards keep the trial start, "2. Confirm" and "3. Try again".
- **"Navigation map on AID" switch on the settings page** (App-Connect > Settings): On / Off (factory picture). Off
  takes the phone's map off the AID at once, with no restart and no card: our MOST supervisor gives the channel back and
  takes nothing while the switch is Off (`/mnt/persist/pmcp/AID_MAP_OFF`, read every 0.5 s); On brings the map back with
  the next stream. The row works when our supervisor runs or the Android Auto feeder reads the switch (v23). Supervisor
  `687711e3…`, ui `202612091156` (`37947f43…`).
- **Android Auto follows "Navigation map on AID":** with the switch Off the AA map is not put on the AID (or is
  given back at once, exactly as at the end of a session); On again brings it back from the phone's next full picture
  (at once in the first 3 minutes after the radio starts, later within the phone's IDR interval, 1 to 5 minutes). New AA set
  (experimental cards: one trial start, then "2. Confirm"). Feeder `2b28911f…` (202612091900).
- **"1. Install all" checks once:** one installer run checks the card (every payload file) and the unit's self test
  once, then removes the earlier install and installs every step in the same run, instead of starting the installer
  again for each step. Files copied to the unit are still checked before and after each write.
- **Experimental cards have the same main menu and default as release cards** ("1. Install all", `map-square-kf10`);
  their "Install all" also installs `wl`. Risky extras (keyframe A/B every 5 or 30 frames, VW encoder path, MOST
  supervisor, AA tests) stay on the `experimental` screen.
- **The HMI's Java logs moved to the eMMC too:** rg's `pmcp-kombi-view.log`, np's `pmcp-aa-np.log` and the settings
  page's `pmcp-ui.log` are now in `/mnt/ota/pmcp/logs` (16 KB + `.1` each, written only while that directory exists),
  no longer in `/ramdisk`; "CP save log" and "AA save log" copy them from there, "Delete saved logs" deletes them.
- **A drive's numbers survive in `events.log`:** pmcp-most's `exit` event now ends with a session summary (`keys`,
  `dur_ms`, `fps` = frames × 1000 / dur_ms and `key_int` = frames / keys, both with one decimal, `aus_late`,
  `aus_tight`, `lag_ms_max`, `pts_gap_small`, `write_us_max`, `slow_writes`), and a `summary` event repeats it every
  10 minutes for a run that ends without `exit`; `bridge.log` keeps only about 30 minutes of metrics. pmcp-most
  `9459148f`.
- **Experimental cards: wl `202611292008`** (was `202611282351`): the phone's OEM-icon request is only logged, and
  wl watches Bluetooth device deletes read-only (kill switch `/mnt/persist/wlcp/BT_DELETE_WATCH_OFF`). Install WL card
  `wlcp-202611292008` first or together.

- **Settings page extension point (API 1):** `pmcp-ui` now has package `com.pmcp.ui.ext` (MenuExtension, MenuHost,
  Entry, Page, Row, ChoiceListener, Pages). Another package can add one entry next to ours in App-Connect → Settings
  and one page with up to 6 rows drawn with our native rows and popup (lookup by name `com.wlcp.hmi.SettingsEntry`).
  Every call into it is guarded: one error turns it off until the next start, and our page stays. `Pages.open(id)`
  opens it from elsewhere while the setup view is built.

## v2.0.0 (2026-11-29)

Installer version `pmcp-2.0.0-mu1161-791-<build time YYYYMMDDHHMM>`. Tested in the car on 2026-11-28/29 (visit 5) with
experimental cards of this tree (cable, Wi-Fi and Android Auto). Highlights:

- **Our own MOST bridge pmcp-most is the default** (mathsls stays as the fallback button in `diagnostics`).
- **The map runs at 30 fps with an IDR every 10 frames:** "1. Install all" installs `map-square-kf10`;
  `map-square-fps40` (the earlier default) stays on the card.
- **One installer:** the main screen has "1. Install all" (it removes any earlier install first, back to the verified
  factory files, then installs the map, route guidance, the extras and Android Auto fresh; one trial start, then
  "2. Confirm"), "3. Try again", "4. Status", "5. Remove everything" and "6. Delete saved logs". `sl` stays optional
  (`pmcp_advanced` → `features`). An install of any earlier release (tested from v1.9.0) is replaced the same way.
- **Slim card:** the card carries no M.I.B. files; GEM's `=>M.I.B.<=` screen shows our main buttons directly.
- **The installer knows only factory files and its own,** overwrites anything else in its places, and a layout switch
  or "Remove everything" no longer restarts CarPlay.
- **Logs on the eMMC:** CarPlay and Android Auto logs in `/mnt/ota/pmcp/logs` (bounded, nothing written below 1 MB
  free), none in `/ramdisk`; versions and JARs are named by date.

The wireless CarPlay HMI hook `wl` is not part of this release (experimental cards only).

Credits: the `core.so` base and the fallback bridge come from mathsls's fork of omonob's carplay_maps_vc; the bridge's
thread priority follows tomasz-twardzicki's MU1367 v1.5.3; route guidance keeps Tomasz's port (see earlier releases).

### Details (experimental cards before this release)

- **CarPlay logs survive a restart and never fill a disk:** the bridge (`bridge.log`, `events.log`), the MOST
  supervisor (`sup.log`) and the pmcp-most dio_manager wrapper (`launcher.log`) write to one directory,
  `/mnt/ota/pmcp/logs`, instead of `/ramdisk`; at most 352 KB in all, nothing is written while that partition has less
  than 1 MB free, and the directory is made only when the installer's `/mnt/ota/pmcp` exists. New `diag.log` from the
  supervisor: free space of `/mnt/persist`, the log root and `/ramdisk`, free memory and the pids of dio_manager,
  mm-ipod, the pairing helper and the bridge, sampled every 30 s, a line on every change. pmcp-most `5b952bdf`,
  supervisor `e02d6078`.
- **The installer knows only factory files and its own:** no list of earlier cards' files any more (`history.json`,
  `LSD_KNOWN`, `RG_KNOWN`, `MOST_KNOWN`, the renamed rg packages are gone). Any file in one of our places that is
  neither factory nor this card's is overwritten with this card's by the button for that part: 2 the map (bridge,
  supervisor, wrapper), 3 Android Auto, 4 route guidance (driver, `iap2.cfg`, reader) and the Java set (other JARs of
  ours, an `lsd.sh` that is not this card's). Verified factory copies are still required before anything is replaced,
  and another mod's install is still refused (A251).
- **Java JARs are named by date:** `pmcp-<package>-<YYYYMMDDHHMM>.jar` (the date of the JAR's content) instead of the
  first 8 hex of its hash; the Java set shown by "Status" reads e.g. `wl-202611282152` (A251). A unit with a set of an
  earlier card gets this card's set from 4 (one trial start, then 5. Confirm).
- **30 fps on experimental cards:** main menu 2 installs `map-square` (at most 30 fps, an IDR every 5 frames); the A/B
  buttons offer 30 fps with an IDR every 10 or 30 frames (new `map-square-kf30`, about one per second at full motion).
  Since v2.0.0 release cards install `map-square-kf10` (30 fps, an IDR every 10 frames) (A251).
- **Versions are dates:** a build is named after its local build time, `pmcp-<x.y.z>-…-YYYYMMDDHHMM` (e.g.
  `202611282146`), and GEM shows that date instead of a hash (A251).
- **Main menu 2 no longer removes everything:** a CarPlay map file that is neither this card's nor factory (an earlier
  card's bridge, wrapper or supervisor, an interrupted action) is overwritten with this card's; Android Auto, route
  guidance and the additional features stay. Only verified copies of the factory files are required first (A251; the
  card of 2026-11-28 removed AA and the Java set because it did not know the previous bridge).
- **Late frames are counted:** pmcp-most estimates how far its MOST writes fall behind the line rate and counts the
  frames that reach the AID after their presentation time (`aus_late`, `aus_tight`, `lag_ms_max`, `pts_gap_small` in
  its metrics, a `late-aus` event in `events.log`), to find the artifacts at a keyframe every 30 frames (A251).
- **Wireless CarPlay HMI hook `wl` (experimental cards only):** wl never takes the screen from the car (notifications,
  driving profile, navigation prompts keep it); when the car's own use ends, CarPlay comes back instead of a black
  screen (at most 3 times a minute). Hands-free drop on unplug is in but off unless `/mnt/persist/wlcp/HFP_DROP_ON`
  exists (A250/A251). wl `202611282351` (was `7d2562cc`; `f8a84c89` withdrawn); its log is on `/mnt/ota/wlcp/logs`.
- **Route guidance (arrows, ETA) on the AID with CarPlay over Wi-Fi:** the `rg` package now also reads the WL
  receiver's mailbox `/ramdisk/pmcp-wl-rg` (same format as the cable reader), only while a Wi-Fi session owns the MOST
  map (owner `src=wireless`, live, session of the same generation); the cable always wins, Android Auto is unchanged.
  Needs the WL receiver that writes the mailbox (A248). rg `ad5798b8` (was `2f244229`).
- **No more map artifacts on the AID after zooming (fewer keyframes, e.g. every 10 or 30 frames):** a zoom sends
  large frames that fill the MOST channel; when the queue emptied again the bridge moved the timestamps back in one
  100 ms jump, so the next frames got timestamps 0.01 ms apart, the AID dropped them and the picture stayed broken
  until the next keyframe (about 1 s at every 30 frames). Now the timestamps move back by at most 2 ms per frame, and
  frames read together keep the phone's spacing. Found with a model of the AID decoder in the car simulator (A249).
  Bridge `70f18b16` (was `93bad193`).
- **CarPlay over Wi-Fi without the cable gets the cluster map:** the MOST supervisor now starts at every unit start
  (the pmcp `lsd.sh` block runs our verified copy with `--boot`; it only runs when the active supervisor is ours, never
  in update mode or with `DISABLED`) and makes the ring when it is missing. Before, only the `dio_manager` wrapper
  started it, i.e. only a cable connection: a Wi-Fi producer waited for the ring and the supervisor waited for the Wi-Fi
  owner, so the map never came (A247). Binary `fbc73f07` (was `a545d5b1`).
- **VW encoder MOST path (MOST supervisor stage 5, experimental cards only):** the factory VW encoder (`displaymanager`)
  reads its MOST channel path from `displaymanager.json` once at start and checks it with `access()` before every open:
  a missing path means no open attempt at all (today it retries the busy channel about 20 times a second, starting and
  stopping its hardware encoder each time). GEM `experimental`: "VW encoder: MOST through our link (from the next unit
  start)" points it at `/dev/pmcp-isoTX2`; "VW encoder: factory MOST path (default, from the next unit start)" puts the
  factory file back; "VW encoder link: remove (this start only; test)" / "... make again (this start only)" and
  "VW encoder: MOST path, link, its log lines and open files (read-only, saved for the log card)" (`logs/dm-diag-N.txt`,
  copied by the log card, deleted by main menu 9). Needs this card's Java set. **Every card:** the lsd.sh block makes the
  link `/dev/pmcp-isoTX2` → `/dev/mlb/isoTX2` at every start (unused while the encoder has its factory path; a new
  `lsd.sh`, so main menu 4 brings a new Java set with one trial start), and "8. Remove everything", the last "Java off",
  main menu 4's reset and the rescue card put the factory `displaymanager.json` back (from the verified copy) before any
  factory `lsd.sh`. Before using an older card (v1.8.0 or earlier) on a unit with the link path, press "VW encoder:
  factory MOST path" first. Analysis: `docs 23`, `build/displaymanager-20261120/REPORT.md`.
- **Own MOST bridge, switchable (experimental cards only):** the pmcp-most build of the CarPlay MOST bridge (`bridge/`)
  ships next to mathsls's bridge. GEM `pmcp_advanced` → `experimental` (new screen, experimental cards only): "Bridge: use pmcp-most (experimental, new MOST bridge; from the
  next phone connection)" and "Bridge: use mathsls (default MOST bridge; from the next phone connection)"; no card
  confirm, the mathsls supervisor starts the chosen binary at the next phone connection. With pmcp-most the dio_manager
  wrapper also writes the MOST contract owner (`src=wired kind=proxy`) and `wired.session` (from the next unit start).
  "7. Status" shows the active bridge and its sha8; "CP save log" adds the bridge log and the contract files. Default and
  "8. Remove everything" unchanged. Release cards: no change (same `pmcp.sh` and build id).
  "Bridge status: which bridge, owner, last lines of its log (read-only)" (`pmcp.sh bridge-status`) shows the bridge
  lines of status, this start's owner and `wired.session` and the last 15 lines of the bridge log. "AA record" moved
  from `aa_advanced` to `experimental` too; `aa_advanced` has the release card's buttons only.
  Details: docs/en/07-installer.md, "Experimental: own MOST bridge".
- **pmcp-most logging for the car (stage 1c, binary 8c104a06):** the bridge's log no longer gets an `avcC ready` line
  before every IDR (only when the avcC changes), which had rotated the 64 KB log in about two minutes. A new event
  file `/ramdisk/pmcp-most/events.log` is never rotated (64 KB, ends with `events-full`). It keeps every rare event
  of this start with `boot_ms`/`up_ms`: MOST open, error and reclaim, latency reset with the queue size, IDR request
  and resume, frame gaps of 250 ms and more, owner cut, exit. "CP save log" and "Bridge status" include it. The
  consumer status reports the full QNX pid (MOST contract v1.2).
- **One MOST output code for CarPlay and Android Auto (pmcp-most stage 2, binary 175eee71):** the experimental cards'
  pmcp-most is now `bridge/src/pmcp_most_lib.c`. It reads the same AltScreen ring, contract and event files as stage 1c,
  and builds the TS and writes isoTX2 with Android Auto's MOST library (`aa/most` ts_mux + most_writer, used as it is).
  Over 2048 queued packets or after a gap in the phone's frame chain, no frame is queued until the next keyframe and
  the backlog drains (nothing is cut). The PTS is set when the frame's first packet is built. The ENOMEM reclaim after
  boot works as before. While Android Auto holds the MOST channel (its guardian's pid file), the bridge does not open
  it and exits; the event file gets `most-busy`. The Android Auto feeder is unchanged.
- **pmcp-most stage 2: thread priority 14, rotated event file (binary 93bad193):** the bridge's reader and MOST writer
  threads run at priority 14 instead of the inherited 10 (only raised, logged), so a CPU peak with the reverse camera
  does not starve the bridge (after tomasz-twardzicki MU1367 v1.5.3). `events.log` is now rotated like the bridge's
  log (`events.log.1`, both together at most 64 KB) instead of stopping at 64 KB; "CP save log" includes both files.

### Details (release-candidate before this release)

- **Own MOST bridge pmcp-most is the default (v2.0 candidate, A227):** every MU1161 card carries pmcp-most, our MOST
  supervisor and the pmcp-most dio_manager wrapper (prebuilt and pinned in `bridge/prebuilt/`, so `install.sh` needs no
  QNX toolchain). "2. Install CarPlay" installs them; on an earlier card's install (mathsls) it puts them in place
  (restart). "Bridge: mathsls (fallback; from the next phone connection)" in `pmcp_advanced` → `diagnostics` goes back
  (bridge, wrapper and mathsls's supervisor), "Bridge: pmcp-most (default, ...)" forward, "Bridge status (read-only)"
  shows it; 2 and 10 keep the choice. The VW encoder keeps its factory MOST path (dm-path stays experimental, A226).
  "CP save log" includes the bridge and supervisor logs on every card. Confirmed in the car on 2026-11-22 with an
  experimental card (cable and wireless, the VW map back after the phone left); a cold start and the cable unplug test
  without the WL receiver are still open.
- **Android Auto logs on the eMMC, not in RAM (A254-AA):** the AA logs (the last three feeder session summaries, the
  session lines, the gal hook log and the raw navigation dump) are now kept in `/mnt/ota/pmcp/logs/aa`, at most ~64 KB,
  and nothing is written there with less than 1 MB free. The gal hook writes its log once a second from its own
  thread, so Android Auto never waits for the flash. The AA stream capture (GEM button) is at most 1 MB. New AA set:
  one trial start, then "5. Confirm". Feeder `daadab82…` (202611282307), gal hook `8cf95553…`, gal wrapper changed (user OK for this).
- **Android Auto texts in English, version as a date (A253-AA):** the AA feeder's status file, its events and
  errors, and the AA route guidance status (`pmcp-aa-rg.txt`) are now in English; the feeder status header shows the
  version as a date, `PMCP AA FEEDER 202611282223 (v21)`. Nothing else changes. New AA set: one trial start, then
  "5. Confirm". Feeder `cd510e8d…` (was `9f6ea69e…`), gal hook `ec819273…` (was `c92a4c3e…`).
- **Android Auto feeder v20 (no broken picture after a timing correction; replay memory only while needed):** when the
  feeder pulled the picture timing back, the next pictures could get almost the same time stamp, and the AID throws such
  pictures away: a damaged map until the phone's next full picture. Pictures are now always at least 2 ms apart. The
  replay memory of v19 is 8 MB (4 MB filled up after ~105 s with a phone that rarely sends a full picture) and is only
  kept in the first 3 minutes after the radio starts, when it can be needed; after that it is given back. Host tests
  added. New AA set: one trial start, then "5. Confirm". Feeder `9f6ea69e…` (was `48d6fc56…`).
- **Android Auto feeder v19 (clean picture after the channel is taken back at boot):** in the first 3 minutes after the
  radio starts, the factory encoder can take the cluster's MOST channel; the feeder takes it back (since v15), but the
  AID could then show a damaged map until the phone's next full picture, a minute or more. The feeder now keeps the
  phone's pictures since the last full one and sends them again after taking the channel back, so the AID shows the
  phone's own picture within a second or two. Found by the car simulator; host test added. New AA set: one trial start,
  then "5. Confirm". Feeder `48d6fc56…` (was `b574ffe9…`).
- **Android Auto feeder v18 (MOST given back when gal dies in the first second):** if the AA feeder was killed right
  after it had taken the MOST channel and before the picture started, nobody gave the channel back: the AID stayed black
  until the next phone session. The feeder's guardian now starts before the channel is taken, so it always gives it
  back. Found by the car simulator; host test added. New AA set: one trial start, then "5. Confirm". Feeder `b574ffe9…`
  (was `7a578e1a…`).
- **Main menu 4 and 10: steps with nothing to do are no longer shown as PMCP_FAIL:** an already-done step
  (`*_ALREADY_*`) prints "(nothing to do, skipped)" only; before, every such step printed a `PMCP_FAIL=…ALREADY…` line
  although the whole button succeeded.
- **MOST supervisor (experimental cards): `ln` is `/bin/ln`:** MU1161 has no `/proc/boot/ln` (in the car the link step
  ended with status 127); a missing `ln` is logged as `dm-link-make-failed no-ln` and the giveback goes on. Binary
  `a545d5b1` (was `5abcab20`).

## v1.9.0 (2026-11-22)

Installer version `pmcp-0.9.0-mu1161-791-<build id>`. Tested in the car on 2026-11-22 with an experimental card of this
tree (0f0b4875): CarPlay with route guidance and Android Auto on the AID, the Java set and the AA set confirmed, the
earlier `lsd.sh` replaced in place with one trial start. The release card has none of the experimental buttons.

**Updating from v1.8.0:** 2 ("already installed"), 3 if you use Android Auto (feeder v17 in place, the chosen output
stays), 4 (the route guidance JAR and `lsd.sh` in place); then restart (trial start), connect the phone and 5 in that
start.

- **Route guidance accepts display component 1 as well as 16:** the iAP2 route-guidance messages are no longer dropped
  when the phone addresses them to component 1 (reported for wireless CarPlay); other components are still dropped.
  Cable CarPlay (component 16) is unchanged. `rg` JAR `2f244229…` (was `308714b2…`).
- **Earlier `lsd.sh` replaced in place:** the installer now knows the `lsd.sh` of v1.4.2-v1.8.0 (history `lsd_known`); an
  earlier one with a consistent Java set counts as installed ("7. Status" names it) and "4. Install additional features"
  replaces it in place, with one trial start. The new `lsd.sh` block also tries to make the link `/dev/pmcp-isoTX2` →
  `/dev/mlb/isoTX2` at every start (preparation for a later MOST release; nothing uses it, the VW encoder keeps its
  factory path; in the car the link is not created yet, which changes nothing for this release).
  "8. Remove everything", the last "Java off", main menu 4's reset and the rescue card put the factory
  `displaymanager.json` back from the verified copy (no change on units where it was never changed).
- **Android Auto feeder v17 (map lost on the instrument cluster):** standing still, the phone sends the cluster picture
  only when it changes and can stay silent for 18 s; after about 15 s without a frame the cluster dropped the AA map and
  kept retrying every 5 s until the phone was plugged in again (the known issue of v1.8.0). The feeder now gives the
  cluster a "nothing changed" picture every second while the phone is silent (an exact copy of the last picture; the
  phone's later pictures are renumbered to follow it). Experimental cards: "AA map keep-alive while the phone sends nothing: on (default)" / "AA map
  keep-alive: off (test only)". New AA set: one trial start, then "5. Confirm". Feeder `7a578e1a…` (was `58ded602…`).

## v1.8.0 (2026-11-20)

Installer version `pmcp-0.8.0-mu1161-791-<build id>`. Tested in the car on 2026-11-20 with an experimental card of this
tree (fc73b3b5): CarPlay and Android Auto on the AID, reverse gear three times with each, a cold start.

**Updating from v1.7.x:** 2 ("already installed"), 3 if you use Android Auto (new AA set in place, the chosen output
stays), 4 (the Java packages move to their new file names in place); then restart (trial start), connect the phone and
5 in that start.

**Known issue (Android Auto):** when the phone sends no picture for about 18 s (it does that, for example, during a long
time on another main screen), the AID can lose the Android Auto map and keep switching it off and on; it comes back when
the phone is reconnected. A fix (the feeder keeps the picture alive while the phone is silent) is being tested for the
next release.

- **Android Auto feeder v16 (reverse gear):** the feeder raises itself to priority 14 (above the VW navigation threads,
  below the MOST driver), so a reverse camera that takes the CPU no longer starves the cluster stream on our side; it
  also claims the MOST video channel in `/ramdisk/most-src/isotx2` while it holds it, so the CarPlay bridge never opens
  the channel under it. "AA save log" now adds the unit's system log (without the factory encoder's open/close lines),
  so a reverse-camera event can be seen next to the AA stream. New AA set: one trial start, then "5. Confirm".
- **Android Auto hook: reverse-gear experiment (experimental cards only).** The car logs show that when the reverse camera
  (or a VW screen) takes the main screen, the phone often slows the cluster picture to a few frames per second or stops
  it for seconds, while our side is idle. A new switch on GEM `experimental`, "AA cluster re-grant after the main screen
  changes (reverse camera test): on", makes the hook give the cluster display its focus once more after each main-screen
  change (never taking it away first). Off by default; release cards carry the same hook with the switch off. Hook
  `c92a4c3e…` (was `dedd6452…`).
- **Rescue card and log card flush the files on MMX:** both run in update mode on the RCC node, which has no `sync`
  (found in the car on 2026-11-16). They now run `on -f mmx sync`, falling back to a local `sync`. The card and the
  unit's files both live on MMX.

- **Earlier versions recognised by name, no lists (A188):** `pmcp.sh` recognises an earlier version of each of its
  Java packages by the package name (rg's earlier variants through a short `java_renamed` table) and an earlier AA set by
  our wrapper, the verified factory `gal` copy and a well-formed `AA_BOOT`. The hash lists of earlier JARs and AA sets
  (`JAVA_OLD`, `AA_OLD`) are gone from `history.json` and the card; main menu 3 and 4 update any earlier version of ours
  in place, and anything that is not ours (a name no package has, a JAR outside `pmcp-*.jar`, other content under this
  card's file name) is still reset with the verified factory files. The iAP2 driver list (`rg_known`, factory file
  location) stays.
- **JAR file names carry their content:** this card's JARs are `pmcp-<package>-<sha8>.jar` (`NavActiveIgnore.jar` stays),
  so new content always gets a new file name; the build refuses any other name. Main menu 4 moves an installed set to
  these names once (one trial start), keeping the packages, `sl` and its mode.
- **"10. Reinstall" on the main screen:** remove everything, then this card's versions of what was on (map layout, route
  guidance system, the same Java packages, Android Auto and its output). The plan is read before anything changes; a
  speed-limit mode is set again after "5. Confirm".
- **Advanced menu cleaned up:** `pmcp_advanced` now has `diagnostics` (checks, CarPlay log, speed limit
  status: read-only and logs only), a new `features` (route guidance system on/off and every package on/off) and
  `aa_advanced`. The map layout screen (`carplay_advanced`) is gone: only the default layout `map-square-fps40` is offered
  by "2. Install CarPlay"; the other layouts stay in the repository and on the card ("10. Reinstall" keeps an installed
  one, `pmcp.sh switch` still works). "Route guidance system update" and "Java update" are gone (main menu 4 and 10 do
  it). "Diagnostics" lost its "0." and the outdated hints ("below 9", "Android Auto 0.1") are fixed.
- **Tests: update tests only from the last two releases (v1.6.0, v1.7.1).** Every other earlier version is made from this
  card in the test (`old_java`, synthetic AA sets, `fx:java-old` in the power-loss chains), so no earlier experimental
  card is needed. About half the installer test runs.
- **Android Auto hook: review fixes (no visible change):** the route guidance part of the hook now writes its files
  (`latest.bin`, the raw navigation dump, the status) with its lock released, so gal's message thread never waits for a
  file; a raw-dump line no longer rewrites `latest.bin`; repeated 0x8006 messages are recognised over the whole message,
  not its first 1 KB. Host tests for a road name over 200 bytes (cut at a UTF-8 boundary) and more than 16 lanes. Hook
  `dedd6452…` (v1.7.x: `cbf2e388…`); main menu 3 brings it, the AA output stays.
- **Android Auto title: event log:** the now-playing package writes Android Auto track events to
  `/ramdisk/pmcp-aa-np.log` (valid flag, title length, whether the cluster shows our title, DSI callbacks; never the
  title text), and "AA save log" copies it into the AA log. Purpose: find out whether the radio reports the end of an AA
  session before the AA title is cleared between sessions. np `ab2b27e8…` (file `pmcp-np-ab2b27e8.jar`, see the
  JAR names below); main menu 4 replaces v1.7.x's `pmcp-np2.jar` in place, without resetting the other features. RAM only, so nothing new for the log card or
  "9. Delete saved logs".
- **"CP save log" includes the AID view log:** the saved CarPlay log now also carries `pmcp-kombi-view.log(.1)` (which view
  the AID showed and when), as the Android Auto log already did. No new file: the log card and "9. Delete saved logs" are
  unchanged.
- **Same GEM menu on every firmware profile (generic, no effect on MU1161):** `build_sd.py` keeps the buttons of
  packages a profile does not have; they answer "not yet supported ... Nothing was changed" (`#@@NOAA_` / `#@@UNSUP_`
  template blocks, resolved at build time; the MU1161 card has none of it). `make_release.py` gets a beta-package path
  for a non-MU1161 profile (adds the log card; needs the beta docs).
- **Copy helpers offer card 3 when the package has it:** option 4 (macOS `.command`, Windows `copy-to-sd.ps1`) makes the
  log card from a `card3-logs` folder; shown only if the folder is there.
- **One button deletes the saved logs:** "9. Delete saved logs: CarPlay and Android Auto (after the log card copied
  them)" on the GEM main screen (`log-clear`; `aa-log-clear` stays as the older name). It replaces the two delete
  buttons in `features_advanced` and `aa_advanced`. It deletes the AA and CarPlay logs, the recorded phone video, a
  half-written AA switch file, `boot.log` and the older half of `gem.log`; the chosen AA output and the install markers
  stay. "Logs full" messages point to it.
- **`boot.log` is bounded:** lsd.sh appends a line at every start and never trimmed it, on the small `/mnt/persist`
  (8 MB, shared with the unit's own settings). Every button now keeps it at ~2 x 16 KB (`boot.log.1` = the older half,
  like `gem.log`); "CP save log" and the log card copy both halves.
- **Wi-Fi test log:** the log card copies `wifi-test.log` (and `.log.1`) left by the experimental Wi-Fi card
  (`pmcp-wifi-test.txt`), and "9. Delete saved logs" deletes them.

## v1.7.1 (2026-11-13)

Installer version `pmcp-0.7.1-mu1161-791-<build id>`. **Nothing changes in the car:** the cards put the same files on
the unit as v1.7.0 (byte-identical apart from the build id), so updating from v1.7.0 is optional and 2, 3 and 4 answer
"already installed" / "nothing changed". Tested in the car on 2026-11-13 with an experimental card of this installer.

- **Firmware profiles:** the facts about the unit firmware (train, MU, pinned stock files, `lsd.jxe` / `lsd.jar` hashes,
  packages, files of earlier cards) moved from the code into `profiles/MU1161/` (`profile.json`, `history.json`), read and
  strictly validated by `scripts/profile.py`. This prepares ports to other firmware (the MU1418 beta is built on it).
- `install.sh` identifies the profile from the backup's `version.txt` (train and MU must match exactly one profile),
  stops on a backup with several `version.txt` files, and has `--check-backup` (identify and check only).
- `build_sd.py` takes `PMCP_PROFILE` (default `MU1161`); every package `build.sh` takes the profile id as its first
  argument; `rg/build.sh` and the driver gate patch take their pins from the profile.
- Tests: profile section (validation, detection, refused mutations), `installer/test/compare_cards.py` (cards of a
  refactor must be byte-identical apart from the build id), update test from the v1.7.0 card and the experimental
  cards f0b878e0 and 3403e8c5 ([55]: 2, 3 and 4 change no file; the experimental Wi-Fi buttons are not on this card).

## v1.7.0 (2026-11-12)

Installer version `pmcp-0.7.0-mu1161-791-<build id>`. v1.6.0 stays available as the previous stable release
(Android Auto 1.0) if you need to go back.

**Android Auto 1.1** (tested in the car on 2026-11-12 with experimental card 9c0c4493, Samsung Galaxy A16, Android 16;
this release ships the same files):

- **Road name, lanes, distance and time to the destination** from Google Maps on the cluster, as with CarPlay, but only
  while the AID does not show the Android Auto map: Google Maps draws them in its own picture, so with the map on the
  AID ours stay hidden and the AID shows them in its other views (trip computer, consumption, media) next to the VW
  arrow. The VW arrow and its distance stay in every view, as in 1.0. The AID's view comes from the HMI's own "cockpit
  map visible" signal (datapool 1110045), which followed every view switch in the car; a switch re-sends the values
  within 250 ms.
  - AA hook (`aa/hook/pmcp_rg.c`): the road name (`road_info`), the lanes and the destination's distance / time from
    Google Maps' navigation messages go into the rg mailbox as the iAP2 keys CarPlay uses (field numbers from kkrvch's
    mib-std2-kombibridge, confirmed by the raw dump). A road name that is not valid UTF-8 is sent empty. The road name
    is shown as Google Maps sends it (at some steps its direction text or the instruction, in the phone's language).
  - rg (`rg/lanes/aa11.py`, `pmcp-guidance7.jar`): the gate, with `com.pmcp.kv.KombiView` reading the AID's view.
- **Song title, artist and album** on the AID for Android Auto too (`pmcp-np2.jar`): the stock Android Auto target never
  subscribes to the phone's now-playing data; a fourth hook adds our own listener, as for CarPlay.
- **Feeder v15:** if the factory video encoder takes the AID video channel in the first 3 minutes after the radio
  starts, the feeder takes it back (at most 3 times) and sends the last key frame again, instead of leaving the AID
  without the map until the phone is reconnected. Reported on MU1367 by tomasz-twardzicki (v1.5.1-e).
- **Diagnostics:** the AA hook writes the raw navigation messages to `/ramdisk/pmcp-aa-rg-raw.txt` (rotated; it holds
  road names and the destination address, in RAM only until "AA save log"; read a saved AA log before posting it), rg writes which view the AID shows to `/ramdisk/pmcp-kombi-view.log`; "AA save log" copies both.
- **Update:** main menu 4 replaces `rg` (`pmcp-guidance4.jar`/`5`/`6` → `pmcp-guidance7.jar`) and `np` (`pmcp-np.jar` →
  `pmcp-np2.jar`) in place with one trial start and one confirmation; `sl`, `ui` and the speed-limit mode stay. Main menu
  3 brings Android Auto 1.0 (v1.6.0) and the experimental sets in place to 1.1 and keeps the chosen AA output. A unit
  with experimental card 9c0c4493 already has this release's files: 3 and 4 change nothing. Host tests [46], new [51]
  (experimental card b542b2d4) and [52] (9c0c4493).

CarPlay route guidance fixes from tomasz-twardzicki's MU1367 v1.4.5 and v1.4.6 (package `rg`, `rg/lanes/v146.py`,
build mode `lanes-uturn-asf-m-aa-r`). In the car since 2026-11-12 with experimental card 9c0c4493 (the same
`pmcp-guidance7.jar`): no problem found, though not every fix came up on that drive.

- **Reroute.** When the phone recalculates the route (route states 1, 5, 0, 3, 1, then a start step at 0 m), the AID
  shows the VW "calculating route" symbol and keeps the distance, the distance bar, the street and the arrival data until
  the phone reports a real distance again. Once the phone is back to guiding, that wait is at most 20 s or 5 s without
  a phone message; then the new route's arrow shows without the old distance. While the phone stays in "calculating"
  (states 3/5) without going back to guiding, the symbol is held like any quiet route, up to 180 s. Before, every
  reroute looked like a new trip and the countdown started over. A stop during a reroute ends guidance 1.5 s later; route end, a new
  destination, another app, disconnect and VW navigation still end it at once.
- **Apple Maps on a Polish phone.** Apple Maps can alternate its name ("Apple Maps" / "Mapy Apple") within one route.
  Each change was taken as another app and cleared the stored manoeuvres and lanes, so arrows and lanes came back only a
  few turns later. Names containing the word "Apple" are now the same app. `guidance-evidence.txt` (in the CarPlay log
  and "RG last maneuver") adds `route_clears` and `source_flips` (no road or destination text).
- **U-turn arrow side.** A U-turn at exactly 180° carries no side. The main arrow now follows the driving side the phone
  sends (right-hand traffic: left U-turn, matching the U-turn lane), and a 180° lane becomes the right U-turn only in
  left-hand traffic. Android Auto arrows are unchanged (our hook sends the side in the angle's sign).
- **Placeholder arrow.** An active CarPlay route without any manoeuvre yet shows the straight VW "direction to
  destination" arrow (no distance) instead of an empty arrow field. Our start-of-route and roundabout fallbacks stay as
  they were; a known manoeuvre we do not map (highway change, roundabout exit without angle) stays empty.
- **CarPlay log** (GEM "CP save log") also saves the first 200 lines of the supervisor's copy of the last exited map
  bridge and supervisor run (`/ramdisk/carplaymaps-diagnostics/last-bridge.log`, `last-supervisor.log`), to see whether
  the map drop about 46 s after start is the bridge's "MOST write failed: Not enough memory" that Tomasz found on MU1367.
- **Update:** main menu 4 replaces `rg` in place (`pmcp-guidance4.jar` → `pmcp-guidance7.jar`, see Android Auto 1.1) with one trial start and
  one confirmation; `sl`, `ui`, the speed-limit mode and Android Auto stay. Host tests: [48] v1.5.1, [49] v1.5.0 and new [50] v1.6.0
  units.
- **Fix (since v1.6.0): "AA status" on the unit printed "tr: cannot execute"** and an empty "AA switches" line: the
  unit has no `tr`. The line now comes from `awk`. The installer tests replace `tr` and `cut` like `printf` (PR #5) and
  fail when any run of `pmcp.sh` calls a command the unit does not have. The CarPlay log line "installed:" is now
  "map stream installed by card:": it names the card that last wrote the map stream, which may be older than the card
  in the slot.
- **Not taken:** compressed album artwork; his map stream default of 27 fps (our core runs the car-tested 40 fps with an
  IDR every 5 frames, `map-square-fps40`; 30 fps is `map-square`); the v1.5.1-e boot-time MOST reclaim (a rebuilt
  bridge; we ship mathsls' MU1161 bridge binary).

### Credits for this release

- **tomasz-twardzicki** (MHI2-Carplay-Maps, GPL-3.0): reroute handling and placeholder arrow (MU1367 v1.4.5,
  `6610cbb`), U-turn side and Apple Maps names with their evidence fields (MU1367 v1.4.6, `d680311`), and the tests
  `TestReroute`, `TestSourceName`, `TestUturnSide`, `TestPlaceholder`, `TestQuietQnx`.

## v1.6.0 (2026-11-11)

Installer version `pmcp-0.6.0-mu1161-791-<build id>`. v1.5.1 stays available as the previous stable release (Android
Auto 0.1 over the CarPlay bridge) if you need to go back.

**Android Auto 1.0**: the first stable Android Auto on the AID (no longer alpha). The picture goes to the AID through
pmcp's own MOST writer instead of the CarPlay bridge; the bridge stays as a fallback output.

- **Own MOST output (direct) by default.** Feeder v14 (`aa/feeder`): it writes the stream to the AID video channel itself
  (TS mux + MOST writer in `aa/most`), no frame pacing and no bridge queue in between. Tested in the car over several
  drives (up to 20 min per session) with no MOST error, no frame lost and no held ACK. The decoder's lead is kept at
  about 80-130 ms; the start hold is 1.5 s instead of 3 s.
- **Output switch on the settings page:** App-Connect > Settings > AID navigation configuration > "Android Auto
  output": "pmcp MOST writer (default)" or "CarPlay bridge (fallback)". Active when this card's Android Auto set is on;
  it writes the same line as GEM and applies at the next phone connection.
- **Settings page in a new file (`pmcp-ui2.jar`).** From v1.5.1, main menu 4 replaces the v1.5.1 page in place and
  keeps `sl` and its speed-limit mode (an update test from a v1.5.1 unit is in the host tests).
- **Output switch without a trial.** GEM `aa_advanced`: "AA output: pmcp MOST writer (default, from the next
  connection)" and "AA output: CarPlay bridge (fallback, from the next connection)". The switch is one line in
  `/mnt/persist/pmcp/aa-extra.conf` (`PMCP_AA_OUTPUT=direct|ring`); it changes no file of the set and no confirmation,
  so no restart and no 5 are needed. Feeder v14 takes only `direct` or `ring` from that line; any other value is ignored
  and the set's default (direct) applies.
- **Main menu 3 updates every earlier Android Auto in place**: the v1.5.0/v1.5.1 set (feeder v10), and the experimental
  sets of earlier cards (feeders v11, v12, v13). The first connection afterwards is a trial (5 or "Save" on the page).
  The output the user chose (direct or bridge) is kept across such an update; a recording switch is not.
- **3 no longer waits for 4** when only the Java part is of a version this card does not support and is plainly ours
  (lsd.sh ours or factory, every JAR of the set present, ours by name or known to this card). Android Auto never touches
  the Java part; 4 replaces it as before. Anything else still stops with "press 4, then 3".
- **GEM button log on the unit.** The SD card is read-only in GEM, so every pmcp button's output now also goes to
  `/mnt/persist/pmcp/gem.log` (at most ~2 x 32 KB). The log card copies it. Read-only buttons ("1. Check", "7. Status",
  AA status) still change nothing installed; their output is appended to gem.log too (only once pmcp made
  `/mnt/persist/pmcp`).
- **"AA delete saved logs"** deletes everything pmcp saved for the log card (AA and CarPlay logs, the recorded phone
  video, the boot log, the button log); with nothing to delete it answers OK instead of a FAIL.
- **"AA save log"** also saves the feeder's full status of the last 3 sessions of that start, so a lost picture can be
  read after the phone was plugged in again.
- Experimental cards (`pmcp-...-exp-...`, built from the same tree with `PMCP_BUILD_EXPERIMENTAL=1`) carry the same
  Android Auto set plus "AA record" (60 s of the phone's video for the log card).

Known issue: after leaving Android Auto on the main screen and coming back, the phone may slow down the picture for the
AID and, rarely, stop it (the AID shows its loading screen). Plugging the phone in again brings it back. The same
happened with the CarPlay bridge; the cause is on the phone's side of the protocol and is still being looked at.

## v1.5.1 (2026-11-10)

A new GEM menu (one button per part, stable versions only) and a settings page on the unit. Installer version
`pmcp-0.5.1-mu1161-791-<build id>`. Android Auto stays 0.1, as in v1.5.0.

- **Settings page on the unit: App-Connect > Settings > "AID navigation configuration"** (package `ui`,
  `pmcp-ui.jar`). It uses the factory look (native rows, drop-down list, touch, back button) and has two rows:
  - **Changes**: shows whether this start is a trial, e.g. "Not saved (trial start)", "Not saved (restart
    first)", "Saved", "Android Auto not saved", "Android Auto: connect the phone", "Off (rescue card)".
  - **Speed limit**: Off / Before street name / Street name (trial). It writes the same file as
    `pmcp.sh speedlimit-mode` (`/mnt/persist/pmcp/native-speedlimit-mode`), under the same lock and rules: `sl` in a
    confirmed, running Java set; "Before street name" also needs `rg`. The change applies within about a second, no
    restart.
- **"Save: everything works" on the unit, no SD card needed.** It does the same as GEM "5. Confirm", during a trial
  start only:
  - CarPlay features: the set's trial marker exists and this start is its trial (`last-boot` "set=SET use=trial").
  - Android Auto: its trial marker and this start's RAM marker exist.
  - Never after the rescue card.
  - Without Save (or 5), the next start loads none of our JARs, as before.
- **Speed-limit mode moved from GEM to the page.** The three GEM mode buttons are gone. "Speed limit status: mode and
  native VW limit data (read-only)" stays in `features_advanced`; `pmcp.sh speedlimit-mode` stays for the command line.
- **"4. Install additional features: route guidance, zoom, day/night, song title, settings page (needs 2)" now also
  installs `ui`.** "On ui" / "Off ui" are in `features_advanced`. `sl` stays optional.
- **Known limits of `ui`:**
  - MU1161 with the 1280x640 VW skin only; on any other view size the page stays factory and logs why.
  - If a trial start is not saved, the next start is factory HMI (no JARs), so the page is not there. Use GEM
    "6. Try again: the next start is a new trial".
  - Save cannot check the card, the firmware or the installed files (GEM 5 can). It relies on the trial running in
    this start.
  - The marker file is synced, its directory is not: a power cut right after Save can lose it. The next start is then
    factory, which is the safe side.
  - Cards v1.5.0 and older see a Java set with `ui` as PARTIAL and change nothing. Press "Off ui" first, or use a card
    of v1.5.1 or later.
  - Off switch for one start: `/ramdisk/pmcp-ui-off`. Log: `/ramdisk/pmcp-ui.log`. A lifecycle error in the
    App-Connect settings view turns the page off until the next start.

### New GEM menu

- **Main screen `pmcp_stream_map_aid`** (was `pmcp_CarPlay_AID`): "1. Check card and unit", "2. Install CarPlay",
  "3. Install Android Auto", "4. Install additional features", "5. Confirm", "6. Try again", "7. Status",
  "8. Remove everything", then `pmcp_advanced`.
  - 2, 3 and 4 each update their own part and replace a version this card does not support:
    - 3: an Android Auto set of another card (e.g. an experimental one) is removed first. This needs a factory `gal`
      copy with the factory hash; without one nothing is written.
    - 4: route guidance or Java files this card does not know (an unknown package, the state the rescue card leaves)
      go back to the verified factory files first, then this card's set is installed. 4 no longer touches the map.
    - 2: switches to the main layout; when the map files are mixed it removes everything, then installs the map.
    - Every one checks this card's files and the factory copies it needs before it writes anything. With unsupported
      Android Auto files and unsupported Java files at once, 3 asks for 4 first; 4 then resets the Java files and asks
      for 3.
  - "5. Confirm" confirms the CarPlay features and Android Auto, whichever is in its trial; "6. Try again" covers both.
    After the rescue card, 6 gives every set a new trial, also a set that was confirmed before.
- "8. Remove everything" also removes `pmcp-*.jar` files listed by a Java set this card does not know.
- **`pmcp_advanced`** with `features_advanced` (diagnostics, logs, speed limit, route guidance system, single
  packages), `carplay_advanced` (map layouts) and `aa_advanced` (Android Auto confirm, try again, status, logs,
  remove). Android Auto is installed only from the main screen.
- **CarPlay log:** "CP save log" keeps this start's supervisor log, route guidance status and boot log for the log
  card (card 3), which now copies CarPlay logs too. "Delete saved logs" removes AA and CarPlay logs.
- **Updating from v1.5.0:**
  1. On the new card, press "2. Install CarPlay …" (usually "already installed"), "3. Install Android Auto …" if you
     use it, then "4. Install additional features …" (it adds `ui` and keeps what is current).
  2. Restart the unit (volume knob ~10 s).
  3. In that trial start, GEM "5. Confirm: everything works (in the first start after 3 or 4)", or on the unit
     App-Connect > Settings > AID navigation configuration > Changes > "Save: everything works".
  - Speed-limit users: the saved mode stays; change it on the page from now on.
  - From v1.4.x: the same three buttons, restart, then 5 or Save.
- Tests: new host tests [32]–[39] for the main menu; the power-loss chain covers 2, 3 and 4 over unsupported versions
  and checks that pressing the same button again finishes an interrupted run.
- **Installer tests run about twice as fast:** the full pre-release set takes ~15 min instead of 30–40, with the same
  checks.
  - The shells (ksh, mksh) run in parallel in one run, each in its own work dir.
  - The power-loss test runs the chain once and keeps the tree before each action, then runs the kill cases in
    parallel workers; in full mode it cross-checks the kept trees against a replay.
  - One `shasum` per tree snapshot. `PMCP_FAULT_QUICK=1` gives a short daily run.

## v1.5.0 (2026-11-07)

Android Auto on the AID, as a separate feature next to CarPlay. Installer version `pmcp-0.5.0-mu1161-791-<build id>`.

- **Android Auto 0.1 (open alpha).** The Google Maps picture from an Android phone on the AID, over the head unit's own
  MOST path, and the native VW arrows from Google Maps. Car-tested with a Samsung Galaxy A16 (Android 16).
  - Feeder v10: start sync (the AID is ready before the phone's first key frame), pacing at 6 Mbit/s with a 20 ms gap
    and no bursts into the video ring, no focus cycle when the bridge asks for a key frame (it broke the phone's
    session).
  - Every new Android Auto set runs once as a trial and stays only after "AA 2. Confirm", like the Java packages. The
    rescue card switches it off too.
  - The VW arrow, bar and street name end 10 s after Google Maps goes quiet (Maps closed or crashed without ending the
    route); before, they stayed up to 60 s. CarPlay keeps its 180 s quiet-route hold.
  - Known limits of 0.1:
    - the stream starts about 5 s after the phone connects; now and then the picture starts dark until the phone's
      next key frame;
    - no VW arrow at the very first step of a route; destination distance and arrival time stay in the Google Maps
      picture;
    - the rescue card's `DISABLED` marker is shared by Android Auto and the Java packages: button 3 (or any Java on /
      update) removes it and so switches an Android Auto hook the rescue card had switched off back on ("AA remove"
      keeps it off);
    - "AA save log" can answer `AA_LOG_COPY_SHORT` during an active Android Auto session: unplug the phone and save
      again in the same start;
    - `guidance-evidence.txt` counts Android Auto and CarPlay messages together.
- **Its own GEM screen.** `pmcp_android_auto` is on the main screen (not under Advanced), with "AA 1. Android Auto on",
  "AA 2. Confirm", "AA 3. Try again", status, log save/clear and "AA remove". Button 3 neither installs nor removes
  Android Auto; "Remove everything" still removes it and puts the factory `gal` back.
- **One `rg` with the Android Auto arrows.** `rg` (`pmcp-guidance4.jar`) now also reads the Android Auto hook's
  manoeuvres while an Android phone is connected. With CarPlay or no phone it behaves exactly like the v1.4.3 `rg`:
  every rg test suite gives the same results, and a new check proves it reads nothing of Android Auto then. During a
  switch between CarPlay and Android Auto nothing of the previous source is shown. The separate package `rg-aa` of the
  experimental cards is gone.
- **Upgrade paths (button 3, one trial start, one Confirm).**
  - v1.4.x: `rg` (`pmcp-guidance.jar`, `pmcp-guidance2.jar`, `pmcp-guidance3.jar`) → `pmcp-guidance4.jar`.
  - Experimental cards (`rg-aa` in `pmcp-guidance-aa.jar` or `pmcp-guidance-aa2.jar`) → `rg`; their Android Auto stays
    as it is. "AA 1" then brings an earlier Android Auto set up to date (status "old" → "on"); the set of the
    experimental card b2bcbbe3 is already this card's. An earlier set that differs only in its feeder settings (card
    030b7df2, 2 Mbit/s) has the same set id: "AA 1" drops its confirmation, so the new settings get a trial start.
  - An Android Auto set this card does not know (status "unknown"): button 3 stops and asks for "AA remove" on the
    Android Auto screen first; the unit state message says the same instead of "run restore".
- **Docs.** README: CarPlay and Android Auto on the AID, with an Android Auto section and photo. In-car guide:
  [docs/en/13-android-auto-guide.md](docs/en/13-android-auto-guide.md) /
  [docs/pl/13-instrukcja-android-auto.md](docs/pl/13-instrukcja-android-auto.md).
- **Tests:** upgrades from v1.4.2, v1.4.3-style units and the experimental cards f2a7ceb5, 84472aa9 and b2bcbbe3; button
  3 on a unit without Android Auto creates no Android Auto file; power loss during java-update on an Android Auto unit;
  a confirmed 030b7df2 set gets a trial after "AA 1".
- **`install.sh` tests without earlier cards (fix, broken since v1.4.0).** The host tests stopped with "earlier cards
  missing" (exit 99) unless the cards of earlier releases were on the computer, so step 9 of `install.sh` failed for
  everyone who did not pass `--skip-host-tests`. The update tests that need an earlier card are now skipped and named
  ("skip earlier card … not present"); every other test still runs. Release builds are tested with all earlier cards
  (`PMCP_REQUIRE_OLD_CARDS=1`).
- **Card 3 (logs)** for Android Auto problem reports: how to build it (`installer/build_logcard.py`) is in the Android
  Auto guide and README-FIRST; it is not made by `install.sh`.

### Credits for this release

- **[MacsInSpace/mib-cluster-map](https://github.com/MacsInSpace/mib-cluster-map)**: the `gal` hook Android Auto on
  the AID builds on (commit `07361db`, built without SD-card paths, `aa/hook/`).

## v1.4.3 (2026-11-07)

Source release only: no card zip. The v1.4.2 cards stay the download; to use v1.4.3, build it with `install.sh`.
The quiet-route hold has host tests but has not been tried in a car with AID 791 yet. The next release with cards
is v1.5.0.

Apple Maps guidance no longer drops out after 5 s without a new message. Port of tomasz-twardzicki's MU1367 v1.4.4.

- **Quiet-route hold (package `rg`, `rg/lanes/hold.py`).** Apple Maps sends only changes and does not resend
  maneuvers. The reader's 5-second STALE record used to reset the route and every output expired 5 s after the last
  message. After a quiet stretch the arrow came back as a placeholder and the lanes were missing until the next
  maneuver. Now an active route, its arrow, distance bar, lanes and street name are held for up to 180 s of phone
  silence. The route still ends at once on:
  - route end from the phone;
  - CarPlay disconnect;
  - a new reader session;
  - the reader's "invalid" record;
  - VW navigation taking over.
- **One bad message no longer blocks the rest.** A message that fails validation is dropped on its own instead of
  blocking the whole 16-message window. An unreadable route update clears the route.
- **Diagnostics.** `guidance-evidence.txt` (Tomasz's `GuidanceEvidence.java`, at most 4 KiB) records message counts,
  quiet gaps, rejected message shapes (keys and sizes only, never road text) and the phone app's name. "RG last
  maneuver" shows it together with `adapter-status.txt`, and explains a STALE mailbox instead of "unknown format".
- **Unchanged:** our reader `pmcp-r1` and the iAP2 driver (same hashes as v1.4.0-v1.4.2). Only the Java side is ported.
- **Known limit:** if a phone app stops guiding without sending a route end while CarPlay stays connected, the last
  arrow can stay up to 180 s (as in Tomasz's v1.4.4).
- **Update:** button 3 replaces `rg` (`pmcp-guidance2.jar` → `pmcp-guidance3.jar`) with one trial start and one
  Confirm. `sl` and the speed-limit mode stay.
- **Tests:** Tomasz's v1.4.4 tests on our sources (`TestQuietHold`). New `TestHoldPmcp` checks that disconnect, a new
  session, an invalid record and a route end still clear a held route, and that a rejected maneuver message keeps it.
  New: v1.4.2 → v1.4.3 update test; rglast with the evidence file and a STALE mailbox.
- **Experimental cards on v1.4.3:** button 3 also replaces the Android Auto guidance package of the experimental
  v1.4.3 cards (`pmcp-guidance-aa2.jar` → `pmcp-guidance3.jar`), after taking Android Auto off, as before. Test [26].

## v1.4.2 (2026-11)

Fix for the speed-limit modes of v1.4.1, from amjad-alarori's PR #5.

- **Speed-limit mode works on the unit.** The GEM shell on MU1161 has no `printf`, so in v1.4.1 every "Speed limit: …"
  mode button stopped with `printf: cannot execute` and `SPEEDLIMIT_MODE_STAGE_FAILED`, and the mode was not saved.
  The mode file is now written with `echo` (the mode is always `off`, `street` or `turnto`). Found and confirmed in a
  car by amjad-alarori.
- **Tests:** every test run of `pmcp.sh` (`run_tests.sh`, `fault_inject.sh`) now has `printf` replaced by a stand-in
  that fails like the unit (`installer/test/no_printf.inc`). The v1.4.1 card fails 15 checks this way; v1.4.2 passes.
- **Update from v1.4.1:** nothing to change on the unit. The JARs, the driver, the reader and the rescue card are the
  same as v1.4.1; use the v1.4.2 card 1 for the speed-limit buttons. From v1.4.0 or earlier: button 3, as before.

## v1.4.1 (2026-11)

Optional native VW speed limit on the AID, from amjad-alarori's PR #3, adapted to v1.4.

- **Package `sl`** (`speedlimit/`, by amjad-alarori). It reads the car's own speed limit (VW navigation map data,
  `DSITrafficRegulation`), not the phone's. It is not part of button 3: install it with "On sl: …", then Confirm. In
  `pmcp_advanced`:
  - "Speed limit: in front of the street name (top bar and dial; needs sl and rg)": `Limit 50 km/h | <street>` in the
    field that `rg` fills with the iPhone's street name. The AID shows that field in the top bar and in the right dial.
  - "Speed limit TRIAL: in CurrentPositionInfo only (photograph where it shows)": the limit only in the NavSD
    CurrentPositionInfo street, to find out where AID 791 shows that field.
  - "Speed limit: off (street name as before)" and "Speed limit status: …" (read-only).

  The mode is kept across starts; a new install of `sl` starts with it off; "Remove everything" and "Off sl" clear it.
- **`rg` and `sl` together.** Both packages used to replace the factory `TurnToInfo` class, and only one of two such
  JARs can load. `sl` no longer touches that class. `rg` asks `sl` for the prefix by name
  (`rg/lanes/SpeedLimitText.java`), so `rg` alone behaves exactly as in v1.4.0. The text is cut to the factory 75-byte
  budget without splitting a letter. The build refuses two packages with the same class.
- **Update from v1.4.0:** button 3 replaces v1.4.0's `rg` (`pmcp-guidance.jar` → `pmcp-guidance2.jar`) with one trial
  start and one Confirm. The driver and the reader are unchanged.
- The mode is cleared when it can no longer show or should not come back by itself: "Off rg" resets the "in front of
  the street name" mode, and the rescue card removes the mode (make a new rescue card for v1.4.1). On the unit the
  package file is `pmcp-sl2.jar`. A unit that ran PR #3's own card: "Remove everything" first.
- The speed-limit lock is taken only by mode and package changes; a lock left by a killed script never blocks Confirm,
  Try again or Remove everything. In the CurrentPositionInfo trial the text is also cut to 75 bytes.
- Tests:
  - host tests of the prefix without `sl`, with a stand-in and with the real `sl` JAR (also in `install.sh`);
  - a v1.4.0 → v1.4.1 scenario;
  - `sl` in the power-loss chain, including both modes.

### Credits for this release

- **amjad-alarori**: the speed-limit package, its installer actions and its tests (commit `4f71f38`, his authorship
  kept).

## v1.4.0 "rg-main" (2026-11)

One route guidance package with everything that works in the car, a more robust route guidance reader and iAP2
driver, and the whole installer in English. Updating from v1.0–v1.3 needs only button 3 and one Confirm.

### Route guidance

- **One Java package `rg`** replaces `rg` and `rglu`. It carries:
  - the native VW arrow, distance to the manoeuvre, distance and time to destination (tomasz-twardzicki's MU1427 v1.2.0
    port);
  - native VW lane guidance (Tomasz's MU1367 v1.4.0) with VW U-turn lane symbols 114/146 (`rg/lanes/uturn.py`);
  - the native **distance bar** before the manoeuvre, the **current street name**, and faster recovery of the feed after
    a read error (Tomasz's MU1367 v1.4.3, `rg/lanes/asf.py`);
  - **maneuver fallbacks** (`rg/lanes/maneuvers.py`). They apply only where Tomasz's strict mapping gives no arrow
    because iOS left a field out:
    - an arrow right at the **start of the route**;
    - **roundabout turns** (the roundabout symbol with the exit direction);
    - U-turns, ramps and destination left/right without an angle.

    The table comes from harman-f's MibrRgiManeuvers (Skoda MU1440, same VW BAP elements). Exits 28–46 without an angle
    get no arrow; the exit number is not guessed. The full rule table is at the top of
    [`rg/lanes/maneuvers.py`](rg/lanes/maneuvers.py); host test `TestManeuvers` (48,826 checks; every arrow it
    gives is one the strict mapping can also give).
  - Car-tested 2026-11-04: start arrow, street name and distance bar.
- **Reader `rgi-observer` pmcp-r1** (`rg/reader/reader.c`, derived from Tomasz's `release/reader.c`). The old reader ended
  for good when the iAP2 driver did not answer for 1.5 s, and the arrows were then gone until the next unit start. Now:
  - after 1 s without data the supervisor writes one "invalid" record, so no stale arrow stays on screen;
  - after 10 s it kills the stuck worker and starts a new one with a growing delay;
  - it never ends by itself;
  - a file lock keeps a second reader out;
  - `status.txt` counts restarts, timeouts and kills.

  A prebuilt binary is in the repository (`rg/reader/prebuilt/`, sha256 `3166df9b…`), so `install.sh` still needs no
  Docker; `rg/reader/build.sh` rebuilds it with the QNX 6.5 toolchain. Host test: `rg/reader/test_reader.py`.
- **iAP2 driver with a log gate** (`rg/driver/`, sha256 `519ea3c5…`). Tomasz's driver patch logs every route guidance
  message byte by byte into `/dev/shmem/iap2.log`. That log now runs only while `/dev/shmem/pmcp-rgi-debug` exists; it
  is off by default. The 76 bytes of the gate are in the repository (`rg/driver/log-gate.bin`, built from
  `log-gate.S`). The patch checks every word it changes. Emulation test: `rg/driver/test_log_gate.py`.

### Installer

- **Everything in English:**
  - GEM labels and screen names: `pmcp_advanced`, `pmcp_other_layouts`, `pmcp_switch_layout`, `pmcp_packages`;
  - the package buttons start with the package name (`On rg: …`);
  - status messages and the rescue card.
- **Button 3 updates earlier installs.** It runs, in order:
  1. `rg-update`: the v1.0–v1.3 driver and reader are replaced in place, the factory copies are kept;
  2. `java-update`: `rg`/`rglu` of v1.2–v1.3 and the experimental `rglua`, `rgluasf`, `rgluasfa`, `rgluasfm`,
     `rgluasfma` become `rg`;
  3. the main map;
  4. the route guidance system;
  5. every package.

  It gives one new Java set, one trial start and one Confirm. Earlier files are recognised by SHA-256 and size only;
  anything else stays `PARTIAL` or `UNKNOWN` and is not touched. The new `rg` JAR has a file name no earlier card used,
  so an interrupted update never leaves an unconfirmed JAR under a confirmed set.
- New status values:
  - `Route guidance system: old`: an earlier card's driver or reader;
  - `packages of an earlier card: …`.
- **Android Auto from the experimental branch is not part of this release, but this card can always take it off**
  (`aa-remove`: "Remove experimental Android Auto", also the first step of button 3 and of "Remove everything"):
  - it writes only on a pmcp install and only from a factory `gal` copy with the factory hash;
  - running it again finishes an interrupted run.

  Until it is off, every other action reports `UNKNOWN` and changes nothing.
- **Rescue card in English:**
  - renamed files: `pmcp-rescue/pmcp-rescue.sh`, `PMCP_RESCUE_README.txt`, `PMCP_RESCUE_LOG.txt`;
  - log results `RESULT=OK` / `RESULT=UNSURE`;
  - it restores both driver sizes, 743196 (v1.0–v1.3) and 743272 (v1.4);
  - a rescue card made before v1.4 does not restore the v1.4 driver, so make a new one.

  The copy helpers read both log names.
- `RG last maneuver` notes that it shows the strict mapping; the `rg` package may still draw a fallback arrow there.
- Tests:
  - `run_tests.sh`: the real v1.3.0 card and the last experimental card run against the simulated unit (v1.3.0 → v1.4
    with button 3, rgluasfm → rg, experimental Android Auto taken off by aa-remove / button 3 / restore, a bad factory
    `gal` copy refused, a modified old JAR not trusted, an interrupted `java-update` finished by running it again, exact
    factory tree after every restore);
  - `fault_inject.sh`: the power-loss chain starts from a v1.3.0 install and goes through `rg-update`, `java-update`,
    and `aa-remove` and `restore` on a unit with experimental Android Auto; Android Auto is never left without a
    factory `gal`.
- JAR files of ours that the boot list does not name (left by an interrupted update) are never loaded. Status lists
  them, and `java-update` and `restore` remove them.

### Not in this release

- Speed limit from the phone as a number: the iAP2 route guidance messages carry none, according to maxim-smirnov's
  research on iOS 26.6 and 27. `showSpeedLimit=yes` (variant `url-map-hybrid`) only asks the phone to draw a sign in the
  video, and none was seen on this unit.
- Android Auto, AID fast start and cluster day/night experiments stay on branch `experimental`.

### Credits for this release

- **tomasz-twardzicki** (MHI2-Carplay-Maps, GPL-3.0), for:
  - the route guidance this package is built on: the MU1427 port and its strict iAP2 → VW maneuver mapping
    (`LiveModel.map`);
  - lane guidance (MU1367 v1.4.0);
  - the distance bar, street name and feed recovery (MU1367 v1.4.3);
  - the reader that pmcp-r1 is derived from;
  - the iAP2 driver patch.

  His v1.4.2 took our U-turn lane symbols back upstream.
- **harman-f** (mhi2_altscreen_carplay, GPL-3.0, `MibrRgiManeuvers.java` @ `c01bbdc`): the maneuver table behind the
  fallbacks.
- **luka-dev**: iAP2 route guidance decoding and maneuver type names.
- **maxim-smirnov** (mhi2-carplay-cluster): speed-limit research.

## v1.3.0 (2026-10-31)

- Route guidance with native VW lane guidance and U-turn lanes (package `rglu`: Tomasz's MU1367 lanes plus VW lane symbols
  114/146), confirmed in the car.
- Main map `map-square-fps40` (map-square at 40 fps, as mathsls).
- Button 3 "Install all features or update" brings an earlier install to the card's set with one trial start and one
  Confirm.
- Read-only buttons: start timeline, RG last maneuver, navigation diagnostics.
- Docs: AID fast start audit (nothing of it shipped).

## v1.2.0 (2026-10-27)

- One visit to the car: 1. Check → 2. Install map → restart → 3. Install all features → restart (trial) → 4. Confirm.
- Features are no longer locked behind the rescue card; the trial start and the rescue card remain.
- Copy helper option 3 re-arms the rescue card and shows the result of its last run.

## v1.1.0 (2026-10-27)

- Simplified main GEM screen; single packages and map layouts under `pmcp_advanced`.
- "Install all features": every package in one set, one trial start, one Confirm.

## v1.0.0 (2026-10-27)

- Ready-made SD cards (install card and rescue card), copy helpers for Windows and macOS, `make_release.py`.
- `install.sh` builds both cards from your own M.I.B. backup.
- `map-square` as the default layout.

## Initial version (2026-10-24)

- Installer, `core.so` layout variants, NavActiveIgnore, native route guidance port, now playing, steering-wheel zoom
  and day/night for MU1161 + AID 791. Builds on omonob, M.I.B., tomasz-twardzicki and mathsls (see README).
