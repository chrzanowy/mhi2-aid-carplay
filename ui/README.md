# CarPlay settings page in the head unit menu (package `ui`)

This Java package adds an entry **AID navigation configuration** to App-Connect > Settings on the head unit
(MU1161, the 1280x640 VW skin). The entry opens a page that uses the factory look, with native rows, drop-down lists,
touch input and a back button. Main menu *1. Install all* installs it.

| Row | Choices | What it changes |
|---|---|---|
| Changes | Save: everything works | During a trial start (the first start after a change from the card), the same as GEM *2. Confirm*: the Java set (`ok.SET`) and/or the Android Auto set (`aa-ok.SET`) now load on every start. Without it, the next restart loads none of our JARs (lsd.sh; not the previously saved set). No SD card needed. |
| Speed limit | Off / Before street name / Street name (trial) | `/mnt/persist/pmcp/native-speedlimit-mode`, the same file and bytes as the GEM buttons (`pmcp.sh speedlimit-mode off\|turnto\|street`). Package `sl` reads it within about a second. |
| Road name on AID | Current road (default) / Next road | Next road writes `/mnt/persist/pmcp/ROAD_NAME_NEXT` (staged as `.pmcp-new`, synced, renamed, read back), Current road removes it. Package `rg` reads it within about a second (CarPlay only; Android Auto keeps the current road): the road of the upcoming manoeuvre, else the current road, else empty. *Next road* needs `rg` dated 202612152307 or later in the Java set (an older rg ignores the file, so the row blocks it). Since 2.2 (issue #12); with five rows our own page scrolls so the note line stays visible under the rows. |
| Time on AID | Remaining time (default) / Arrival time | Arrival time writes `/mnt/persist/pmcp/AID_TIME_ARRIVAL` (staged as `.pmcp-new`, synced, renamed, read back), Remaining time removes it. Package `rg` reads it within about a second (CarPlay only; Android Auto unchanged): the arrival in car time (head-unit clock + the phone's remaining time, 12/24 h as the radio), no car clock = remaining time. *Arrival time* needs `rg` dated 202612172334 or later in the Java set (the row blocks it with an older rg). Since the RC after 2.2.1; five rows again, the page scrolls. |
| AID map scale (Android Auto) (the CarPlay row was removed on 2026-12-23: the iPhone ignores the declared physical size, wired and wireless; its file and readers are described here because they are still in place) | 100% (default) / 90% / 80% | How much map the phone draws for the AID: lower = more map, smaller labels. Writes `/mnt/persist/pmcp/AID_SCALE_CP` (one file for wired AND wireless CarPlay) or `/mnt/persist/pmcp/AID_SCALE_AA` (staged as `.pmcp-new`, synced, renamed, read back): exactly one line `100`, `90` or `80` (100% writes `100`). Readers: missing file or any other content (also `70`, dropped as too small) = 100. CarPlay: physical size = 240x144 mm * 100/percent (90 = 267x160 mm, 80 = 300x180 mm); Android Auto: `GAL_SECONDARY_DPI` = 138 * percent/100 rounded (90 = 124, 80 = 110). Applies from the next phone connection (wireless may need the next unit start). Readers known to the row: Android Auto = gal hook g4 `7e1c0eba` (`AidScaleSetting.AA_SCALE_HOOKS`, matched on the hook part of the AA set id `gamma-HOOK-FEEDER-CONF`; append later hooks); wireless CarPlay = `/mnt/app/wlcp/bt/FLAGS` with the header line `FLAGS 1` and a line `feature|aid-scale`; wired CarPlay = `/mnt/app/carplaymaps/FEATURES` with a line `features ...` that names `aid-scale` (written by the CP installer with the verified `core.so` copies for 90/80 %). The CarPlay row has a reader when wired or wireless has one. The rows are never blocked, so an experimental card can write the file; without a known reader the note says "takes effect once supported". Six rows, the page scrolls. |

The page applies the same rules as GEM. *Off* is always allowed. The other two need package `sl` in a confirmed Java
set that is running in this boot, and *Before street name* also needs `rg`. A choice that is not allowed shows the
reason under the row. While a GEM action holds the lock `/ramdisk/pmcp-speedlimit.lock`, the page writes nothing.

*Save* follows `pmcp.sh` (`java_confirm_try`, `aa_confirm_try`): only in the start that is the trial (lsd.sh wrote
`last-boot` "set=SET use=trial" in this start; for Android Auto the RAM marker of this start), never after the rescue
card. Unlike GEM it cannot check the card, the firmware or the installed files; it relies on the trial that is running.

Planned rows (later, they need changes in `core.so`): map layout, fps, IDR.

## How it works

- A copy of the factory class `de.vw.mib.view.internal.AbstractViewHandler` (MU1161, sha256 `7afadc2e…`, the same file
  as in MU1367) has five extra calls into `com.pmcp.ui.MenuHook`:

  | Method | Point | Call |
  |---|---|---|
  | `init(boolean)` | start, before the factory `View.init` | `attach` |
  | `activate()` | end | `refresh` |
  | `deinit()` | end | `detach` |
  | `destroy()` | end | `detach` |
  | `fatalError()` | start | `failure` |

  Each call is wrapped in `catch (Throwable)` ([`buildtools/Guard.java`](../buildtools/Guard.java)), so nothing
  from these hooks can reach the HMI, not even a missing class. The other way in is the factory calling our code:
  the button listeners and the list's clone factory. Each of them catches every `Throwable` as well; when our entry
  clone fails, the list gets a factory clone of the factory entry instead and the page is off from the next start. The build compares every method with the factory
  one ([`patcher/TestMenuHookPatch.java`](patcher/TestMenuHookPatch.java)).
- `attach` runs at the start of `init` rather than at the end of `setup`. The factory can run `deinit` and then `init`
  again without a new `setup`, and the entry must come back in that case too.
- `attach` acts only on the view `SMI_SETUP_MAIN` on a 1280x640 canvas. It finds every factory widget it needs by
  targetId before it changes anything. If any of them is missing, or the canvas is a different size, the view stays
  factory and the reason is written to the log.
- The page is made of clones of factory widgets from the same view, with their own controllers. The factory widgets
  are not changed. Only three things change: the setup list gets one more entry, the view gets the page and the popup,
  and the list gets a clone factory that also knows our entry. `detach` puts back the original arrays and factory, one
  step at a time.
- Rows (ours and an extension's) are static items of a scrolling list: a shallow clone of the factory setup list, the
  same arrangement as the drop-down popup. Up to 6 rows nothing scrolls and the page looks as before; with more rows
  (up to 24) the list scrolls by touch, the factory scroll bar is shown next to it, and a popup with more than 6 items
  (up to 16) scrolls the same way. The rotary knob does not reach the page yet. Details, research and what a car test
  must check: [`SCROLLING.md`](SCROLLING.md) (prototype, host-tested only).
- Extension point (`com.pmcp.ui.ext`, used by WL): API 1 (one entry, one page of up to 6 rows, popups of up to 6
  items) and API 2 (`MenuHost.API_2`, `Page2`: up to 24 rows and 16 items, `reveal(Row)`). API 2 only adds; an API 1
  extension keeps its limits and behaviour. The build runs the tests with the WL stub compiled against the frozen API 1
  interfaces (`test/api1`).
- Log: `/mnt/ota/pmcp/logs/pmcp-ui.log` (16 KB, then `.1`; written only while that directory exists, made only when
  `/mnt/ota/pmcp` exists; "CP save log" copies it, "Delete saved logs" deletes it). It also records how long `attach` took (`ATTACH_MS`).
- Off switch for the current boot: create `/ramdisk/pmcp-ui-off` (RAM, gone at the next unit start). A lifecycle
  error reported for the App-Connect view (factory `fatalError`, which only logs and goes on) sets this switch. The
  page stays in the tree until that view's next `deinit` or `destroy`, whose end hook detaches it as usual, so the
  factory teardown still finds our clone factory and widgets. From then on the view is factory until the next start.
- The mode file is written as `.pmcp-new`, synced, renamed over the file and read back. Unlike `pmcp.sh`, there is no
  file-system `sync` after the rename, so a power cut right after a change can bring back the previous mode.
- A save holds the lock `/ramdisk/pmcp-speedlimit.lock` across the `fsync`, on the HMI thread (milliseconds). If the
  HMI dies inside that window, the lock stays until the next unit start, and until then GEM speed-limit and package
  actions, also "1. Install all" (features-reset takes the same lock), answer `SPEEDLIMIT_LOCK_BUSY`. A unit restart clears it.
- The page checks fewer things than `pmcp.sh`: it cannot see the card or the firmware and does not compute the unit
  state; it relies on the Java set that is confirmed and running in this boot.
- **Going back to a card without `ui`:** a card with the new GEM menu (main screen `=>M.I.B.<=`) replaces a
  Java set it does not know with *1. Install all*, so nothing is needed first. Older cards (v1.5.0
  and earlier) see such a set as PARTIAL and change nothing (fail-closed): press *Off ui* on the `ui` card first, or
  only *Remove everything* helps there (installer test [40]).
- To remove the package for good, use *Off ui* in GEM `features`. All Java packages also have the usual
  safety net: the trial boot plus *2. Confirm*, and the rescue card.

## Build

```sh
ASM_DIR=/path/to/asm-9.7 ui/build.sh MU1161 <converted MU1161 lsd.jar> <fresh dir>
```

The build checks the hash of every input. It then runs these steps:

1. patches and diff-tests the hook class;
2. writes `pmcp-ui.jar` with fixed timestamps, so the bytes are the same every time;
3. checks every reference against the unit's own class library (RefCheck) and verifies the bytecode;
4. runs the host tests, which use real factory widget classes (services are stubbed), with the API 1 extension stub
   compiled against the frozen API 1 interfaces;
5. runs the hook class without the helper classes and checks that every lifecycle method still finishes.

## Credits

The page technique is from omonob's
[MHI2-Carplay-Maps](https://github.com/omonob/MHI2-Carplay-Maps) `src/vc-menu`: `IndependentMenuViewBridge` and
`BuildNativeHook` (GPL-3.0). `SettingsPage.java` is a reduced port of that bridge. Tomasz Twardzicki's MU1367
`settings-v2` showed that the hook on `AbstractViewHandler` alone is enough.
