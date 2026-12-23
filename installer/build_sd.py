#!/usr/bin/env python3
"""Assemble the pmcp tree for the M.I.B. SD card (SD#2) from pinned inputs. Host tool, read-only on inputs.

  [PMCP_PROFILE=MU1161] python3 -I build_sd.py OUT_DIR

PMCP_PROFILE (default MU1161) names the firmware profile: profiles/<ID>/profile.json holds the facts about the unit
(stock file pins, jxe size, backup folder, packages). No list of earlier cards' files (A251). The pins of this tool's own build results (PAYLOAD) stay below, per profile.
Every input is checked against its SHA-256 and size before use; the output must not exist yet.
The patched lsd.sh is generated here from the verified factory file, so the unit only copies
a file whose hash is known in advance. Output: OUT_DIR/pmcp/... (installer, payload, one script per GEM button in pmcp/menu/) and
OUT_DIR/esd/Launcher-sda0.esd (our GEM menu only: the =>M.I.B.<= screen with our buttons, A251),
plus OUT_DIR/BUILD-MANIFEST.txt with every output hash.
"""
import hashlib
import importlib.util
import json
import os
import pathlib
import re
import shutil
import sys
import time

HERE = pathlib.Path(__file__).resolve().parent


def sha256_of(data):
    return hashlib.sha256(data).hexdigest()


REPO = HERE.parent.parent  # workspace: upstream/, backup/, archives/ next to this project
PROJ = HERE.parent         # this project (any folder name)


def _load_profile_module():
    # scripts/profile.py shares its name with a stdlib module, so load it by path (python3 -I has no script dir on sys.path)
    spec = importlib.util.spec_from_file_location("pmcp_fwprofile", PROJ / "scripts/profile.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


fwprofile = _load_profile_module()
PROFILE_ID = os.environ.get("PMCP_PROFILE", "MU1161")
FW = fwprofile.load(PROFILE_ID)               # facts about this unit firmware (exits on a malformed profile)
# release v1.9.0: Android Auto feeder v17 (AA map keep-alive), rg component 1, earlier lsd.sh replaced in place
PMCP_BASE_VERSION = "pmcp-2.2.2-" + FW["version_tag"]
# Experimental card from the same tree (PMCP_BUILD_EXPERIMENTAL=1): "-exp-" in the version, plus the diagnostics buttons
# (AA record; the teardown shim switches are on every card since 2026-12-17). Same payload otherwise, so it never forces
# another set.
if os.environ.get("PMCP_BUILD_EXPERIMENTAL") == "1":
    PMCP_BASE_VERSION = "pmcp-2.2.2-exp-" + FW["version_tag"]
IS_EXP = "-exp-" in PMCP_BASE_VERSION
# the medium's path in the generated launcher (menu/*.sh, the esd file); pmcp.sh itself finds its files from its own path
MEDIA_ROOT = "/net/mmx/fs/sda0"
PMCP_VERSION = None   # PMCP_BASE_VERSION + "-" + build time YYYYMMDDHHMM (set in main; A251, user: dates, not hashes)
PMCP_CONTENT_ID = None   # first 8 hex of payload manifest, pmcp.sh and menu: same content, same id (build log only)

# M.I.B. backup of the unit (folder named after the unit; every file read from it is pinned by sha256 below)
BACKUP_ROOT = pathlib.Path(os.environ.get("PMCP_BACKUP", REPO / "backup" / FW["backup_dir"]))
BACKUP = BACKUP_ROOT / FW["appimg"]
SYSTEM = BACKUP_ROOT / FW["system"]
MATHSLS = REPO / "upstream/mathsls" / FW["mathsls_payload"]  # pinned commit: profile mathsls_commit (CarPlay pairing files)
TUNING = PROJ / "build" / FW["version_tag"] / "tuning"
# The GEM menu file. The unit links engdefs/z_Launcher-sda0.esd to esd/Launcher-sda0.esd on the card (made when M.I.B.
# was first used), so the file on the card is the whole menu. A251 (user 2026-11-28): only our menu; the screen keeps
# M.I.B.'s name and place (=>M.I.B.<= under GEM main, as the unit knows it) and holds our main buttons directly; none of
# M.I.B.'s screens or files are on the card any more.
MIB_SCREEN = "=>M.I.B.<="
# Java packages (stage B+): name -> GEM label. Each needs a "JAR_<name>" entry in PAYLOAD and a date in JAR_DATES.
# JAR_DATES (A251, user 2026-11-28: dates, not hashes): the date of each JAR's content, YYYYMMDDHHMM (Europe/Warsaw; for
# the pins before A251 the commit that introduced the pin). It is the JAR's file name (pmcp-<package>-<date>.jar) and its
# part of the Java set id (<package>-<date>), so new content always gets a new date: change the date with the pin.
JAR_DATES = {"nai": "202610241919", "np": "202611291603", "rg": "202612230940", "zoom": "202612162358",
             "dn": "202610241919", "sl": "202611041257", "ui": "202612231825", "wl": "202612121212"}
JAVA_PACKAGES_ALL = [("nai", "nai: AID map stays while the iPhone navigates (NavActiveIgnore)"),
                      ("np", "np: CarPlay song title and artist on the AID"),
                      ("rg", "rg: route guidance: arrows, lanes, distance bar, street, ETA (needs Route guidance system)"),
                      ("zoom", "zoom: CarPlay map zoom with the steering wheel arrows"),
                      ("dn", "dn: CarPlay map day/night on the AID (sent again after start)"),
                      # optional (not in button 3), output off until enabled with speedlimit-mode
                      ("sl", "sl: native VW map speed limit in the AID road text (optional, output off until enabled)"),
                      # in main 4: the settings page in App-Connect settings, also "Save" for a trial start (ui/README.md)
                      ("ui", "ui: AID navigation configuration in App-Connect settings, saves trial starts without the card")]
# Experimental cards only: the wireless CarPlay HMI hook of the WL project (separate private repo; the JAR is pinned
# here and lives outside git, build/wl-<sha8>/pmcp-wl.jar). Not in main menu 4; inactive without a WL session file.
# WL commit 01ecebe (A251): replaces one factory class, the SI HsmTarget; new classes only in com.wlcp.hmi. Run-time
# identity check of the factory classes it relies on (com/wlcp/hmi/Identity): on a mismatch wl stays off for that start.
# User rule 2026-11-28: wl never takes the screen (while the car holds it every updateMode reports the car's side); it only
# gives CarPlay back after the car's own use ends (untake/unborrow, showui at most 3 per 60 s). f8a84c89 withdrawn.
# HFP drop off unless /mnt/persist/wlcp/HFP_DROP_ON. wl 202611282351 (WL a222057): hmi.log on /mnt/ota/wlcp/logs, only
# while the WL guard (card WLTEST) marks enough free space.
# wl 202611292008 (WL ba55a76): OEM icon requestUI only logged; read-only DSIBluetooth interceptors (always return true)
# and bt-trusted/bt-deleted publisher, kill switch /mnt/persist/wlcp/BT_DELETE_WATCH_OFF. Needs WLTEST wlcp-202611292008.
# wl 202612042043 (WL 3c9aea0: paired phones list incl. Bluetooth-only): WL settings page through pmcp-ui extension point API 1 (needs ui 202612041948), OEM
# icon -> factory oemAppSelected + airplayd "modes screen take user" (the phone gives the screen back); BT delete-all zero
# address. pmcp-ui Pages.request (SMI setup switch) stays unused by wl for now.
# wl 202612120021 (WL e02a127): seeds the factory SI consent list (last-connected devices, method 4) once per phone and
# HMI run, so the "new device" popup does not return after every restart; off with /mnt/persist/wlcp/SI_SEED_OFF.
# WL settings: read-only page "CarPlay consent list" (last row of "Paired phones").
# wl 202612120943 (WL 218975c): API 2 pages when pmcp-ui has com.pmcp.ui.ext.Page2 (Paired phones up to 24 rows, the
# whole consent list; with an API 1 pmcp-ui as before); one fixed SI device address 02:57:4C:43:50:01 whose consent
# entry is added or repaired before each session (no "new device" question per phone); night mode sent at service
# start (needs the WLTEST airplayd that keeps "night" without a session; harmless without it).
# wl 202612121212 (WL 27c6d97): as 202612120943 plus a read-only Bluetooth reconnect trace in hmi.log (" | btrc ";
# off with /mnt/persist/wlcp/BT_TRACE_OFF) and the session phone set as the priorised reconnect device 5 s after a
# live WL session (off with BT_PRIO_OFF).
WL_JAR_PIN = ("build/wl-2f359f4e/pmcp-wl.jar", "2f359f4e46b32fa564673eb5908b4c96aa59fc973b2e8916e9286897f5a37f9d", 92207)
# The WL bundle (docs 33 §2.1; user 2026-12-09: one installer for CP + AA + WL, WL in "1. Install all"): one tar from the
# WL project with its sub-installer wlcp/ (wlcp.sh + payload), the wl JAR and NOTICE texts, format and checks in
# installer/wl_bundle.py. When pinned it replaces WL_JAR_PIN on every card (release too): JAR_wl and its date come from
# the bundle, wlcp/ goes to pmcp/payload/wlcp/ as it is (pmcp.sh runs wlcp.sh only after checking it against this card's
# manifest, key WL_SH; wlcp.sh checks its own payload), NOTICE/ to pmcp/notice/wl/. None = no WL bundle handed over yet.
# v2.1.0 (user 2026-12-13): WL bundle 202612121212 (WL adeb1c9 = public ec2b0e5, tag wl-202612121212): the car-tested
# WLTEST tree wlcp-202612121212 and the wl JAR 2f359f4e (same as WL_JAR_PIN).
# v2.1.1 (user 2026-12-14, hotfix for issue #10 only): WL bundle 202612142230 (WL e276df0 = adeb1c9 + eccbd84 + tests):
# the v2.1.0 content plus sound and mic on (AUDIO_ON, MIC_ON) for a new install and once per unit for any install without
# /mnt/persist/wlcp/MEDIA_DEFAULTS_2. Differs from 202612121212 only in wlcp/wlcp.sh, MANIFEST and NOTICE/WL-SOURCE.txt;
# the wl JAR (2f359f4e) and every binary and config are the v2.1.0 ones.
# RC (user 2026-12-13, exp/RC only, not car-tested): WL bundle 202612132216 (WL 40d6995): wl JAR 202612132216
# (81583db6, day/night from the factory DayNightService) and airplayd f9ea5a2c (quieter log); wlcp.sh logic unchanged.
# RC (user 2026-12-14, not car-tested): WL bundle 202612142223 (WL 1f35b63 = 40d6995 + dab4e77 + 1f35b63, local in
# WL): issue #10, a new install and the first install without /mnt/persist/wlcp/MEDIA_DEFAULTS_2 switch sound and mic on
# (AUDIO_ON, MIC_ON) once per unit; wlcpd.conf ident_dup_params = no (iAP2 identification without repeated transport
# sub-parameters, iOS 27 "CarPlay Ultra" prompt, after luka-dev 5de7216). wl JAR unchanged (81583db6).
# RC (user 2026-12-15, not car-tested): WL bundle 202612152339 (WL e41972e, local in WL) = 202612142223 + issue #11:
# when the stored phone is not connected, the only connected device not known to lack iAP2 is tried as the iAP2 phone
# and stored once its iAP2 channel opens (first pairing, phone change); bridge library 672139f5; wl JAR unchanged (81583db6).
# 2.2.1-rc.1 (user 2026-12-17): WL bundle 202612170035 (WL aa26533) = 202612152339 + event channel fixes (stale
# commands give way to newer ones, lost channel ends the session), audio grant re-asked on a new stream (wl JAR
# e39de2a9), airplayd fc97bb24 with the "zoom in"/"zoom out" command (#13). Not car-tested.
# RC (local, user 2026-12-17 via WL, not car-tested): WL bundle 202612171439 (WL 03efafb, local in WL) = 202612170035 +
# wl JAR a7acaa47 (Java review fixes: touch latency, audio grant, day/night retry); release wlcp tree: guard switches
# the radio's Wi-Fi client off while WL runs, media/display/metadata switches removed (always on); airplayd unchanged.
# 2.2.1 (user 2026-12-17, car-tested 2026-12-17 except the btstack restart path): WL bundle 202612172109 (WL c82fd1c,
# public tag wl-202612172109) = 202612171439 + wl JAR fb6fe9bc (#11: the session phone's Bluetooth audio
# (A2DP) dropped while a wireless session lives; day/night from the car's DisplayDayNightDesign), airplayd sends the
# appearance update on a night change in a session, guard reads the time-stamped wpa_cli output, btstack wrapper
# allows up to 3 hooked starts per unit start.
# 2.2.2-rc.1 (user 2026-12-17, not car-tested): WL bundle 202612172351 (WL 2893e61, tag wl-202612172351) =
# 202612172109 + faster first connection (wlcpd re-sends CarPlayStartSession after a session without RECORD, no join
# re-send while a session is offered/up, airplayd MFi certificate prefetch), guard makes the hotspot dnsmasq
# authoritative (default ON, rescue switch dnsmasq-auth); wl JAR unchanged (fb6fe9bc).
# 2.2.2-rc.2 (user 2026-12-18, not car-tested): WL bundle 202612182203 (WL 3ac2086, tag wl-202612182203 after the
# user's "tak") = 202612172351 + nav-prompt ducking (#11: airplayd relays duckAudio/unduckAudio to the wl JAR over
# UDP 57345; needs BOTH the new airplayd and the new JAR b99ee5f5) + card-side wl-screen.json / package.json.
# 2.2.2 stable (user 2026-12-20): WL bundle 202612201429 (WL dd47dda, tag wl-202612201429 after the user's "tak") =
# 202612182203 (ducking confirmed in the car 2026-12-20) + every WL install creates DNSMASQ_AUTH_OFF (dnsmasq-auth off by
# default; car logs showed two dnsmasq processes); JAR b99ee5f5, airplayd and wlcpd byte-identical to 202612182203.
# next RC (user 2026-12-21, not car-tested): WL bundle 202612210013 (WL 0eb940e, private archive) = 202612201429 +
# soft ducking (CarPlay music lowered by airplayd, car source = factory relay) + airplayd reads AID_SCALE_CP (/info alt
# physical size) + generic flag list /mnt/app/wlcp/bt/FLAGS (feature|aid-scale); JAR b99ee5f5 and wlcpd unchanged.
# 2026-12-21: 202612210013 withdrawn before any card (soft ducking read the phone's duck volume in dB as linear: music
# almost silent). Replaced by 202612210951 (WL 7607ab5): dB fix (airplayd c6cc2d29) + WL screen buttons "WL ducking:
# soft / factory / off" (airplayd-tune.conf duck_mode, from the next airplayd start); JAR b99ee5f5 and wlcpd unchanged.
# 2026-12-23: WL 202612231010 (WL b925f99, common-clock) for the EXP card car test only, NOT for a release: 202612221522
# (202612210951 + duck safety timer fix + WL refactor + btstack.wrapper.sh ramdisk-marker fix) with prio_main = 13.
# 2026-12-23: WL 202612231353 (WL a18ab44, generic-core), EXP card car test only, NOT for a release: the generic WL knows no
# other project; pmcp.sh writes second-screen.conf (AID map) and ext-disabled.path (rescue switch) before every wl-install.
WL_BUNDLE_PIN = ("build/wl-bundle-202612231353.tar", "1d6104a74deca543deda2b087a9dafde4523b9ee7fed5b04889d2e73a69b7d76", 1679360)
if os.environ.get("PMCP_WL_BUNDLE_OFF") == "1":   # install.sh without the WL bundle file: a card without wireless CarPlay
    WL_BUNDLE_PIN = None
elif os.environ.get("PMCP_WL_BUNDLE_PIN"):   # installer tests: "PATH SHA256 SIZE" of a test bundle
    _wp = os.environ["PMCP_WL_BUNDLE_PIN"].split()
    if len(_wp) != 3 or not _wp[2].isdigit():
        sys.exit("PMCP_WL_BUNDLE_PIN must be 'PATH SHA256 SIZE'")
    WL_BUNDLE_PIN = (_wp[0], _wp[1], int(_wp[2]))
WL_BUNDLE = None
WL_BUNDLE_SHA = ""
if WL_BUNDLE_PIN:
    _spec = importlib.util.spec_from_file_location("pmcp_wl_bundle", HERE / "wl_bundle.py")
    wl_bundle = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(wl_bundle)
    try:
        WL_BUNDLE = wl_bundle.load((PROJ / WL_BUNDLE_PIN[0]).read_bytes(), WL_BUNDLE_PIN[1], WL_BUNDLE_PIN[2])
    except (OSError, wl_bundle.BundleError) as e:
        sys.exit("WL bundle %s: %s" % (WL_BUNDLE_PIN[0], e))
    WL_BUNDLE_SHA = WL_BUNDLE_PIN[1]
    JAR_DATES["wl"] = WL_BUNDLE["version"]
    JAVA_PACKAGES_ALL.append(("wl", "wl: wireless CarPlay HMI hook (WL settings page, phones, OEM icon)"))
elif os.environ.get("PMCP_BUILD_EXPERIMENTAL") == "1" and WL_JAR_PIN:
    JAVA_PACKAGES_ALL.append(("wl", "wl: wireless CarPlay HMI hook (experimental; inactive without a WL session)"))
# only what the profile supports reaches the card, the GEM menu and the settings page
JAVA_PACKAGES = [x for x in JAVA_PACKAGES_ALL if x[0] in FW["packages"]]
# The GEM menu is the same for every profile: a package or Android Auto that the profile does not have keeps its button,
# which says "not yet supported" and changes nothing (pmcp.sh blocks NOAA / UNSUP). Empty for a profile with every package.
UNSUPPORTED = [n for n, _ in JAVA_PACKAGES_ALL if n not in FW["packages"]]
# rg = everything for route guidance in one package: Tomasz's port + his lanes, our VW U-turn lanes, his MU1367
# v1.4.3 distance bar / street name / feed recovery, the maneuver fallbacks, the quiet-route hold (v1.4.3) and, since
# v1.5.0, the VW arrows from Android Auto (rg/build.sh lanes-uturn-asf-m-aa: lanes-uturn-asf-m + rg/lanes/aa.py; with
# connection 3 it reads the AA hook's mailbox /ramdisk/pmcp-aa-rg, CarPlay unchanged) and, since v1.7.0, tomasz-twardzicki's
# MU1367 v1.4.5/v1.4.6 CarPlay guidance fixes (rg/build.sh lanes-uturn-asf-m-aa-r: + rg/lanes/v146.py: reroute with
# CALC_ROUTE, placeholder arrow, U-turn side, Apple Maps names). The rg and rglu of v1.3, v1.4.x's and v1.5.0-v1.6.0's rg
# and the experimental cards' rg-aa are gone: since A251 any JAR of ours that is not this card's is replaced by 4.
# Tried and not shipped (docs/en/14-fast-start-audit.md): day/night v2 and the cluster day/night module (no effect on
# Google Maps), AID fast start kf..kf4.
# No two packages replace the same class (checked in main).
# In-car set (chosen in the car, 2026-10-24): 1 clean map (default), 2 clean card, 3 map with showSpeedLimit (the variant the
# unit has had since 2026-10-23, name kept), 4 clean map 40 columns left. All with url-map-hybrid's area.
VARIANTS = ["map-clean", "card-clean", "url-map-hybrid", "map-clean-l40", "map-square", "map-square-fps40"]
# main GEM button: map-square (chosen 2026-10-25) at 40 fps with an IDR every 5 frames, kept after the lag test drive
# (2026-10-31: no lag difference, no artefacts; IDR every 10 gave artefacts). map-square is 30 fps.
START_VARIANT = "map-square-fps40"
# experimental cards: keyframe A/B with our bridge pmcp-most (2026-11-24, user): an IDR every 5 (START_VARIANT), 10 or 30
# frames, switched by the experimental screen (only core.so; a release card's main 2 switches it to its own default)
KF_AB = ["map-square-fps40-kf10", "map-square-fps40-kf30"]
# A251 (user 2026-11-28): experimental cards go to at most 30 fps: main 2 installs map-square (30 fps, an IDR every 5
# frames) and the A/B buttons offer 30 fps with an IDR every 10 or 30 frames (30 = about one per second at full motion).
# v2.0.0 (user 2026-11-29, after the car tests of visit 5): release cards install map-square-kf10, 30 fps with an IDR every
# 10 frames, with our bridge pmcp-most. map-square-fps40 stays on the card for a manual switch back.
# Since 2026-11-29 (user) experimental cards install the same default as release cards; their A/B buttons offer an IDR
# every 5 frames (map-square) and every 30 frames.
START_VARIANT = "map-square-kf10"
VARIANTS = VARIANTS + ["map-square-kf10"]
if IS_EXP:
    KF_AB = ["map-square", "map-square-kf30"]
    VARIANTS = VARIANTS + ["map-square-kf30"]

# Pins of the unit's factory files come from the profile: path relative to the backup's appimg folder, "@system/..." to its
# system folder. Android Auto receiver (GAL): aa-on replaces it by the AA wrapper and keeps this factory file as
# carplaymaps/aa/gal.real
STOCK = {k: ((SYSTEM / path[len("@system/"):]) if path.startswith("@system/") else (BACKUP / path), h, size)
         for k, (path, h, size) in FW["stock"].items()}

# Pins of this tool's own build results and of the vendored files, per profile (reviewed after each change; not facts about
# the unit, so they are not in profile.json). key -> (source, sha256, size, path inside payload/)
PAYLOAD_BY_PROFILE = {}
PAYLOAD_BY_PROFILE["MU1161"] = {
    # mathsls's CarPlay pairing files (GPL-3.0, credit in README). Its MOST bridge, supervisor and dio_manager wrapper
    # (BRIDGE, SUPERVISOR, WRAPPER) left the card on 2026-12-17 (user): pmcp-most below is the only bridge; pmcp.sh only
    # recognises them on an earlier card's install (OLD_MATHSLS below).
    "SEC": (MATHSLS / "common/libcarplay-security-bridge.so",
            "1cef6a3906ae781710a939246eea6c84b40545c04bdd0fd3b0871f195c7808e9", 52642, "common/libcarplay-security-bridge.so"),
    "PAIR_HELPER": (MATHSLS / "common/carplay-pairing-helper",
                    "ffb7d4df6d1e262f175276d43c8c5de7d54a63701dc3adc91d7e1b70ef7f44f7", 62527, "common/carplay-pairing-helper"),
    "PAIR_CORE": (MATHSLS / "common/libCarPlayPairingCore.so",
                  "90c348f99abcc54b5a486c8394d9a5cf0f484a4b68d91b222ffa6e96cc6e3b0d", 881665, "common/libCarPlayPairingCore.so"),
    # v2 (2026-10-22, review 2): every hook call guarded, RefCheck against the unit's java.* classes
    "JAR_nai": (PROJ / "build/nai-mu1161-v2/NavActiveIgnore.jar",
            "dbd031ecb28a2ec91c4704e133f4e2126cf1fe11498f673bc2e07fc0b1aaa7ab", 13285, "jars/NavActiveIgnore.jar"),
    # nowplaying/build.sh; since v1.7.0 (AA 1.1, A171): + Android Auto title (AndroidAutoTarget hook). A185: + the AA
    # track event log pmcp-aa-np.log (lengths and flags only; aa-log-save copies it; since 2026-11-29 in
    # /mnt/ota/pmcp/logs, 16 KB + .1, only while that directory exists; was /ramdisk, ab2b27e8). Earlier
    # cards had pmcp-np.jar (v1.x, 6b638868) and pmcp-np2.jar (v1.7.x, 1f3b0dc0); java-update replaces them by name
    "JAR_np": (PROJ / "build/np-mu1161-aa12/pmcp-np.jar",
               "8b4ce2fa4ba269857114e98304af0e6a27350f552950587541fd69323363904e", 26979, "jars/pmcp-np-202611291603.jar"),
    # rg/build.sh <lsd> <dir> lanes-uturn-asf-m-aa-r (RC's rg 70f714fb = v1.6.0's rg 4e32e7f7 plus rg/lanes/v146.py,
    # tomasz-twardzicki MU1367 v1.4.5/v1.4.6) + com.pmcp.kv.KombiView (A166: which view the AID shows,
    # pmcp-kombi-view.log) + rg/lanes/aa11.py (AA 1.1, A171: AA road name, lanes, destination only while the AID
    # does not show the AA map; KombiView.mapShown() = datapool 1110045). v1.7.x had the same file as
    # pmcp-guidance7.jar (experimental card 9c0c4493, in the car 2026-11-12, A174); earlier ones pmcp-guidance*.jar.
    # A220: + rg/lanes/component.py (route-guidance display component 1 as well as 16, wireless CarPlay); was 308714b2.
    # 2026-11-29: KombiView's log in /mnt/ota/pmcp/logs (16 KB + .1, only while that directory exists); was ad5798b8.
    # 202612152319 (2.2, issue #12): rg/lanes/roadnext.py, the settings row "Road name on AID" (Next road = the upcoming
    # maneuver's road, /mnt/persist/pmcp/ROAD_NAME_NEXT, read at most once per second; CarPlay only; the road sticks to its maneuver over
    # key-4-less refreshes); folder dated; was fd038204.
    # 202612170017 (2.2, user 2026-12-16): rg/lanes/rglog.py, the bridge's state changes also go to /mnt/ota/pmcp/logs/pmcp-rg.log
    # (16 KB + .1, states and counts only, rate-limited, at most 6 state lines a minute, then "flaps=N"; the RAM status
    # files unchanged); driver and iap2.cfg unchanged; was b6edbe0e.
    # 202612172334 (next RC after 2.2.1, user 2026-12-17): rg/lanes/eta.py, the settings row "Time on AID" (Arrival time =
    # car clock + the phone's remaining seconds, /mnt/persist/pmcp/AID_TIME_ARRIVAL, read at most once per second; CarPlay
    # only; no car clock (stock isTimeDateValid, two equal reads) = remaining time; tick re-sends the time when the shown
    # arrival changes); driver and iap2.cfg unchanged; was 050aa9af.
    # 202612230940 (issue #12, 2026-12-23): rg/lanes/sticky.py, a maneuver refresh without the type keeps the arrow of the same
    # maneuver (before: straight placeholder next to the right road); "arrow=" lines in pmcp-rg.log; short manifest (the
    # old one-line description was 13 bytes below Java's 512 limit); driver and iap2.cfg unchanged; was d9e62b82.
    "JAR_rg": (PROJ / "build/rg-mu1161-lanes-uturn-asf-m-aa-r-aa11-wl-202612230940/pmcp-rg.jar",
               "cad308f367a38827ae5b4883a039de1ac0d8c6c2a6b1fe3a49398aafeffd655f", 73468, "jars/pmcp-rg-202612230940.jar"),
    # 202612162358 (#13): also "zoom in"/"zoom out" to the wireless CarPlay daemon, 127.0.0.1:57344; folder dated; was 046f4821.
    "JAR_zoom": (PROJ / "build/extras-mu1161-v2-202612162358/pmcp-zoom.jar",
                 "acb6f777c2ad7484f2dfbba6823897d352380d4746ea360bba38fe030deff3bb", 4992, "jars/pmcp-zoom-202612162358.jar"),
    "JAR_dn": (PROJ / "build/extras-mu1161-v2-202612162358/pmcp-dn.jar",
               "aabe871e87510177a333f1a76d69015f8bdeb994fba4ad1251e1b7f2b5afbd70", 11421, "jars/pmcp-dn-202610241919.jar"),
    # Optional native-map limit reader, output is enabled separately after confirming the Java set.
    # (amjad-alarori's PR #3; since v1.4.1 without TurnToInfo, which rg owns: rg asks sl for the prefix by name). v1.4.1-v1.7.x
    # had it as pmcp-sl2.jar; the PR's own card's pmcp-sl.jar (sl with TurnToInfo) is replaced by name like any earlier sl
    "JAR_sl": (PROJ / "build/sl-mu1161/pmcp-sl.jar",
               "37b5d9488b818e4a4de58dc9541b6618de364e5a46d81439c1f3206762e5249f", 16527, "jars/pmcp-sl-202611041257.jar"),
    # Optional settings page (ui/build.sh): the factory AbstractViewHandler with five guarded hooks + com.pmcp.ui. Its
    # speed-limit row writes the same mode file as speedlimit-mode, under the same lock and rules. 2026-11-29: its log
    # pmcp-ui.log in /mnt/ota/pmcp/logs (16 KB + .1, only while that directory exists); was 5fea8d94 (/ramdisk).
    # 202612091156: row "Navigation map on AID" (AID_MAP_OFF; reader = our supervisor or AA feeder v23); was 48f178ac.
    # 202612121049: scrolling rows (factory list clone) and extension API 2 (Page2: 24 rows, 16 choices); API 1 unchanged;
    # speed-limit hint names the GEM screen "features" (was features_advanced).
    # 202612152319 (2.2, issue #12): row "Road name on AID" (Current road / Next road, ROAD_NAME_NEXT; Next needs rg >= 202612152307); our page scrolls when
    # the note would not fit under its rows (five rows); was 7b491919.
    # 202612172049: row "Android Auto output" removed from our page; four rows, no scrolling; was 860962ae.
    # 202612172335: row "Time on AID" (Remaining time / Arrival time, AID_TIME_ARRIVAL; Arrival needs rg >= 202612172334);
    # five rows again, the page scrolls; was f7b44820.
    # 202612182142: same page; the unused AaOutputSetting class is gone (source removed with the AA output choice); was
    # 67861f05.
    # 202612202323: rows "AID map scale (CarPlay)" / "AID map scale (Android Auto)" (AID_SCALE_CP / AID_SCALE_AA,
    # 100/90/80; no reader yet); seven rows, the page scrolls; was aae577a7.
    # 202612202328: the AA scale row knows its reader (gal hook g4 7e1c0eba, hook part of the AA set id), the CarPlay row
    # knows wireless by "feature|aid-scale" in wlcp/bt/FLAGS ("FLAGS 1"); wired list still empty; was e998985c.
    # 202612210012: the CarPlay row knows wired CarPlay by "features ... aid-scale" in carplaymaps/FEATURES (written by
    # pmcp.sh with the verified core.so copies); was da3de09c.
    # 202612231825: no row "AID map scale (CarPlay)" (car 2026-12-23: the iPhone ignores the physical size); six rows; was 1f17157b.
    "JAR_ui": (PROJ / "build/ui-mu1161-202612231825/pmcp-ui.jar",
               "a3b81e12ffe5d59201acf8a356814788a9a8e4740f964aa59765d20d7467da54", 50929, "jars/pmcp-ui-202612231825.jar"),
    # Tomasz's driver patch + our log gate: his RGI receive log only with /dev/shmem/pmcp-rgi-debug (rg/driver/)
    "RG_DRIVER": (PROJ / "build/rg-mu1161-lanes-uturn-asf-m-aa-r-aa11-wl-202612230940/ipod-drvr-iap2-gated.so",
                  "519ea3c5ba08427ea20d62817747af390ac7256bad447da5fcfda388d10b9ed3", 743272, "rg/ipod-drvr-iap2.so"),
    "RG_CFG": (PROJ / "build/rg-mu1161-lanes-uturn-asf-m-aa-r-aa11-wl-202612230940/iap2.cfg",
               "c61407d9c6cd0d2529afedad0c9a120d5da5a504739e273bbb3dbea1e0b9b491", 6079, "rg/iap2.cfg"),
    # rgi-observer pmcp-r1 (rg/reader/, prebuilt in the repository): a stuck driver read costs one invalid record, not the reader
    "RG_READER": (PROJ / "rg/reader/prebuilt/rgi-observer",
                  "3166df9b91119475f93043ac8c150e2641732e602161839a137a1907d4ef11df", 13552, "rg/rgi-observer"),
}
# Android Auto 0.1 (aa/README.md), one mode "gamma": MacsInSpace's gal hook (pinned commit, no SD card paths,
# aa/hook/build.sh gamma: Google Maps manoeuvres -> rg mailbox), our feeder (aa/feeder, v10: start sync + pacing without bursts) and the
# gal wrapper. Built into build/ by those scripts (docker, QNX 6.5 toolchain).
# The three QNX binaries are prebuilt in aa/prebuilt/ (built with Docker, see aa/prebuilt/README.md), so install.sh
# needs no QNX toolchain: hook g2 (A-AA24), libdmdt_flush.so (unchanged since AA 1), feeder v10 (A-AA33).
PAYLOAD_BY_PROFILE["MU1161"].update({
    "AA_WRAPPER": (PROJ / "aa/unit/gal.wrapper.sh", "23ec7f669bd944e31bbd535ddb3bb3dbe387e7c55330f9f261b6cc3688877867", 4067, "aa/gal.wrapper.sh"),
    # v1.7.0: hook g2 + raw dump of the navigation messages (/ramdisk/pmcp-aa-rg-raw.txt, A166) + road name, lanes and
    # destination into the rg mailbox (AA 1.1, A171); v1.7.0/v1.7.1 had cbf2e388 (an earlier set, "old"). Since A185: file writes
    # outside the rg mutex, the raw dump no longer rewrites latest.bin, 0x8006 dedupe over the whole message (review A176)
    "AA_HOOK": (PROJ / "aa/prebuilt/libgal_hook.so", "7e1c0eba496b734b3459e1a0e91daeba4fdbeb75238d7405671ee7a43d3fa260", 146440, "aa/libgal_hook.so"),
    "AA_DMDT_FLUSH": (PROJ / "aa/prebuilt/libdmdt_flush.so", "4e3202f0f41b5ad5a96d86ff49adbe574ce550f7b168c9a5f385069ca0e5222f", 5328, "aa/libdmdt_flush.so"),
    # AA 1.0 (A153): feeder v14 = v13 (pmcp's own MOST writer, direct) + only direct|ring taken from PMCP_AA_OUTPUT
    # v1.7.0: feeder v15 = v14 + MOST taken back when the factory encoder grabs isoTX2 early after boot (A166; in the car
    # with cards b542b2d4 and 9c0c4493)
    # v23 (A255-AA): 202612091900, the settings page switch AID_MAP_OFF (+ CP's A251 late-AU counters in aa/most)
    # v24 (A256-AA, user 2026-12-17): 202612172300, the direct output is the only one (ring output, bridge, pacing, K/C IDR
    # requests and PMCP_AA_OUTPUT removed with mathsls's bridge); was 2b28911f (v23)
    "AA_FEEDER": (PROJ / "aa/prebuilt/aa-most-feeder", "7481fd439e6b2cb45c3b309b47e770ad113f7b518d60c7bdb156840d1fdefc4d", 66096, "aa/aa-most-feeder"),
    "AA_HOOK_CONF": (PROJ / "aa/unit/gal-hook-gamma.conf", "716516eb36b50f7b7230ff36ad8057713ba2b1c97c2fd0b55afe2c8f17559173", 1839, "aa/gal-hook.conf"),
    # feeder v24: direct-only settings (start hold PMCP_AA_SYNC_HOLD_MS=1500 = v14-v23's direct hold); was 08daec96
    "AA_MODE": (PROJ / "aa/unit/feeder-gamma.conf", "40a93c80319e8508da298163a245fbfa64e493f77ac61e515ee369671d528c9f", 844, "aa/feeder.conf"),
    # AA package 202612202332 (aa/package.json): AA's flag descriptor (FLAGS 1, aa/unit/aa_flags.py) for the experimental
    # "Flags and settings (read-only)"; installed as carplaymaps/aa/FLAGS (644) with the set and on every AA install, also
    # when the set id stays (metadata: not part of the set id, no trial; a failed copy never fails the AA install)
    "AA_FLAGS": (PROJ / "aa/unit/FLAGS", "de47bd1c075a97ff51c2ce6d335adbefeb7a2f23cdf01ec983983243622cc791", 1168, "aa/FLAGS"),
})
# pmcp-most (bridge/, docs 23-wlasny-most.md): our build of the MOST bridge, every MU1161 card since v2.0 (A227); the only
# bridge since 2026-12-17 (user: mathsls's bridge, its "Bridge: mathsls" switch and most-sup removed). Prebuilt and pinned
# in bridge/prebuilt (README there), so install.sh needs no QNX toolchain. The ONE line to change after a rebuild:
# bridge/build.sh OUTDIR prints the size and sha256; copy the file to bridge/prebuilt.
# Since 2026-11-16 (A203): stage 2 (PMCP_MOST_LIB=1, src/pmcp_most_lib.c on the AA MOST output library); stage 1c was 8c104a06.
# 2026-11-18: stage 2 with thread priority 14 and the rotated event file (was 175eee71).
PMCP_MOST_PIN = ("bridge/prebuilt/altscreen-most-bridge", "9459148f171e56e6b19406e08d6b1c13744a1c31d7540686447a195447c6bfca", 43268)
# MOST supervisor v1 (stage 5, bridge/src/pmcp_most_sup.c; PMCP_MOST_SUP=1 bridge/build.sh OUTDIR, then bridge/prebuilt):
# every MU1161 card, it goes with pmcp-most
# 2026-12-09: AID_MAP_OFF (settings page "Navigation map on AID"): no takeover / immediate giveback while the file exists
# pmcp-teardown.so (dio-teardown/build.sh OUTDIR, then dio-teardown/prebuilt; idea: luka-dev/mib2q-carplay-rgi 04148b8)
PMCP_TEARDOWN_PIN = ("dio-teardown/prebuilt/pmcp-teardown.so", "997ca2cbe7d9eee77d03d90c943390d3701a93744a75aaf7bc04b2e06201c797", 10156)
PMCP_MOST_SUP_PIN = ("bridge/prebuilt/pmcp-most-sup", "687711e3ff012bd85287b4badb03846e303aadbb54c46b7822587ffe7476d021", 28856)
if PROFILE_ID == "MU1161":
    PAYLOAD_BY_PROFILE["MU1161"].update({
        "PMCP_MOST": (PROJ / PMCP_MOST_PIN[0], PMCP_MOST_PIN[1], PMCP_MOST_PIN[2], "pmcp-most/altscreen-most-bridge"),
        "PMCP_MOST_SUP": (PROJ / PMCP_MOST_SUP_PIN[0], PMCP_MOST_SUP_PIN[1], PMCP_MOST_SUP_PIN[2], "pmcp-most/pmcp-most-sup"),
        # mathsls's dio_manager wrapper (GPL-3.0, OLD_MATHSLS WRAPPER) + the contract owner block (src=wired kind=proxy,
        # wired.session);
        # 2026-11-28: launcher.log in the log root /mnt/ota/pmcp/logs (16 KB + .1), no longer in /ramdisk
        # 2026-12-12: dio exit watcher, dio-exit.log in the log root (16 KB + .1): thread states after carplay0 goes
        # 2026-12-15: preloads pmcp-teardown.so first when it is in carplaymaps and not empty (TEARDOWN_SHIM_OFF: not preloaded);
        # dio-exit.log time stamps with plain date (date +%T printed nothing on the unit)
        # 2026-12-16: automatic CarPlay snapshot cp-auto.txt (+ .1, .2) in the log root, written by the dio exit watcher
        # 2026-12-20: AID map scale: preloads core-aid90.so / core-aid80.so for AID_SCALE_CP when verified, else core.so;
        # /ramdisk/pmcp-aid-scale (in the snapshot)
        # 2026-12-21 (supervisor): no hashing at start (no /net/rcc tool), the copy's size against AID_SCALE_SET
        "PMCP_MOST_WRAPPER": (PROJ / "installer/pmcp-most/dio_manager.wrapper.sh",
                              "3e5b4f1fe9ea1edfdbd761357158d4e552b8ccbc06b95c3ad74d6b9feb66222d", 14579,
                              "pmcp-most/dio_manager.wrapper.sh"),
    })
    # the teardown shim (dio-teardown/, README there): lets dio_manager end within the factory stopTimeout after the
    # cable is unplugged; goes with the pmcp-most set to carplaymaps/pmcp-teardown.so (644). Every card since 2.2.1
    # (confirmed in the car 2026-12-17: three unplugs, action=shutdown, clean exit; user: on release cards too). The
    # "Teardown shim: off/on" buttons (flag TEARDOWN_SHIM_OFF, honoured by the wrapper) are on the diagnostics screen of
    # every card with the shim (supervisor finding F4, user 2026-12-17: the way back from it without removing
    # everything); restore removes the file with the rest of carplaymaps.
    PAYLOAD_BY_PROFILE["MU1161"]["PMCP_TEARDOWN"] = (PROJ / PMCP_TEARDOWN_PIN[0], PMCP_TEARDOWN_PIN[1],
                                                    PMCP_TEARDOWN_PIN[2], "pmcp-most/pmcp-teardown.so")
# WL_INSTALLER: this card carries WL's sub-installer (manifest key WL_SH) and runs it in Install all, Remove everything,
# log-clear and Status. Release cards only (user 2026-12-14): the experimental card takes just the wl JAR from the bundle
# and never touches WL itself; the WLTEST card (WL project) installs, updates and removes WL.
WL_INSTALLER = False
if WL_BUNDLE and PROFILE_ID == "MU1161":
    # the WL bundle's files reach the card from a private extraction (every file was checked against the pinned bundle)
    import atexit
    import tempfile
    WL_DIR = pathlib.Path(tempfile.mkdtemp(prefix="pmcp-wl-bundle-"))
    atexit.register(shutil.rmtree, WL_DIR, True)
    for _p, _d in WL_BUNDLE["files"].items():
        (WL_DIR / _p).parent.mkdir(parents=True, exist_ok=True)
        (WL_DIR / _p).write_bytes(_d)
    _f = WL_BUNDLE["files"]
    PAYLOAD_BY_PROFILE["MU1161"]["JAR_wl"] = (WL_DIR / "jar/pmcp-wl.jar", sha256_of(_f["jar/pmcp-wl.jar"]),
                                             len(_f["jar/pmcp-wl.jar"]), "jars/pmcp-wl-%s.jar" % JAR_DATES["wl"])
    if not IS_EXP:
        WL_INSTALLER = True
        PAYLOAD_BY_PROFILE["MU1161"]["WL_SH"] = (WL_DIR / "wlcp/wlcp.sh", sha256_of(_f["wlcp/wlcp.sh"]),
                                                len(_f["wlcp/wlcp.sh"]), "wlcp/wlcp.sh")
elif IS_EXP and PROFILE_ID == "MU1161":
    # the WL HMI hook (Java package wl, experimental only; see WL_JAR_PIN)
    PAYLOAD_BY_PROFILE["MU1161"]["JAR_wl"] = (PROJ / WL_JAR_PIN[0], WL_JAR_PIN[1], WL_JAR_PIN[2],
                                             "jars/pmcp-wl-%s.jar" % JAR_DATES["wl"])
# WL_JOINT (user 2026-12-18): the joint experimental card. PMCP_WL_CARD_TREE names the WL project's card tree (its
# build_card.py output); its wlcp/, WLCP_CARD_MANIFEST.txt and WLCP_README.txt go onto this card byte for byte, its screen
# (wlcp/menu/wl-screen.json) is rendered into this card's menu file (screen WL), and "1. Install all", Status, Remove
# everything and the log-clear button run the card's wlcp/wlcp.sh as a release card runs its bundled copy (WL_CARD_SH).
# Fail-closed (installer/wl_card_tree.py): the tree must be the pinned bundle's version with the bundle's wlcp/ files, and
# its package.json / wl-screen.json must be valid. Experimental builds only; the wl JAR comes from the same bundle.
_spec = importlib.util.spec_from_file_location("pmcp_cp_flags", HERE / "cp_flags.py")
cp_flags = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(cp_flags)
_spec = importlib.util.spec_from_file_location("pmcp_wl_card_tree", HERE / "wl_card_tree.py")
_wct = wl_card_tree = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wl_card_tree)
WL_JOINT = None
if os.environ.get("PMCP_WL_CARD_TREE"):
    if not IS_EXP:
        sys.exit("PMCP_WL_CARD_TREE: the joint card is an experimental card (set PMCP_BUILD_EXPERIMENTAL=1)")
    if not WL_BUNDLE or PROFILE_ID != "MU1161":
        sys.exit("PMCP_WL_CARD_TREE needs the pinned WL bundle (PMCP_WL_BUNDLE_OFF is set or another profile)")
    try:
        WL_JOINT = wl_card_tree.load(pathlib.Path(os.environ["PMCP_WL_CARD_TREE"]), WL_BUNDLE, MEDIA_ROOT)
    except (OSError, wl_card_tree.TreeError) as e:
        sys.exit("WL card tree %s: %s" % (os.environ["PMCP_WL_CARD_TREE"], e))
# Experimental AA set (AAX_FEEDER: an experimental feeder next to the stable one, pmcp.sh aa-on-exp, set id
# gamma-<hook>-<that feeder>-<hook settings>): none since AA 1.0, whose stable set has the v13/v14 feeder. pmcp.sh keeps
# the mechanism for the next experimental feeder: add the key here again (experimental builds only, own feeder file).
# A251 (user 2026-11-28): no list of earlier cards' files. pmcp.sh knows the factory files (pinned above, verified copies
# kept on the unit) and this card's files; any other file in one of our places is overwritten with this card's by the
# button for that part (2 map, 3 Android Auto, 4 route guidance and Java).
if PROFILE_ID not in PAYLOAD_BY_PROFILE:
    sys.exit("no PAYLOAD pins for profile %s in build_sd.py (PAYLOAD_BY_PROFILE)" % PROFILE_ID)
# pmcp-most is the only MOST bridge (2026-12-17): a profile needs its set
if not all(k in PAYLOAD_BY_PROFILE[PROFILE_ID] for k in ("PMCP_MOST", "PMCP_MOST_SUP", "PMCP_MOST_WRAPPER")):
    sys.exit("profile %s: no pmcp-most set (PMCP_MOST, PMCP_MOST_SUP, PMCP_MOST_WRAPPER) in build_sd.py" % PROFILE_ID)
# Recognition only (user 2026-12-17), no payload file: mathsls's MOST bridge, supervisor and dio_manager wrapper of the
# cards up to 2.2.1 (upstream/mathsls cdd576b0, the BRIDGE / SUPERVISOR / WRAPPER pins those cards had). pmcp.sh calls an
# install with them ours (OLD_MATHSLS_* constants, SHA-1 in HASHMAP), and main menu 2 / Install all replace them with the
# pmcp-most set. Key -> (sha256, sha1, size); never change these values.
OLD_MATHSLS = {
    "BRIDGE": ("fed7dce45f923384fec47861c448b753913f0561ed7e2a279860a5d13f8a44f4", "82e077e6fb8fb0f303f6683fb268f51d75d23f84", 67835),
    "SUP": ("8e6ac3a85f04c3faca4850c9f09021bdd628fa1653d718f9c3db3be9d8057569", "e21d558a01ce1f8c0dfe02ef651e8d1108fedba1", 56849),
    "WRAPPER": ("8c12f6974adf9c8c9eb746e7d033e7fb35a9605e49c31ff2129e8ba938b2633d", "330733fc374cfb63bb487e4526def2ebecffa996", 2063),
}
PAYLOAD = {k: v for k, v in PAYLOAD_BY_PROFILE[PROFILE_ID].items()
           if not (k.startswith("JAR_") and k[4:] not in FW["packages"])
           and not (k.startswith("AA_") and "aa" not in FW["packages"])
           and not (k.startswith("RG_") and "rg" not in FW["packages"])}
HAS_AA = "aa" in FW["packages"]
if FW["lsd_sh_states"] != ["stock"]:
    sys.exit("profile %s: lsd_sh_states %r is not supported by this installer yet" % (PROFILE_ID, FW["lsd_sh_states"]))

def render_template(tpl):
    """The profile-dependent parts of template/pmcp.sh.in. Lines "#@@NAME_BEGIN" ... "#@@NAME_END" are dropped with their
    content unless the profile has the feature (AA / NOAA: with / without the Android Auto package; UNSUP: some package of
    the profile is missing; EXP: experimental builds only), and the marker lines themselves are always dropped. For a profile with every package the result
    is the text the template had without these blocks."""
    import re
    on = {"AA": HAS_AA, "NOAA": not HAS_AA, "UNSUP": bool(UNSUPPORTED), "EXP": IS_EXP}
    out, skip = [], 0
    for line in tpl.split("\n"):
        m = re.match(r"^#@@([A-Z]+)_(BEGIN|END)$", line)
        if not m:
            if not skip:
                out.append(line)
            continue
        if m.group(1) not in on:
            sys.exit("template: unknown block %s" % m.group(1))
        if m.group(2) == "BEGIN":
            if skip or "open" in on:
                sys.exit("template: nested block")
            skip = 0 if on[m.group(1)] else 1
            on["open"] = m.group(1)
        else:
            if on.pop("open", None) != m.group(1):
                sys.exit("template: block %s closed wrongly" % m.group(1))
            skip = 0
    if "open" in on:
        sys.exit("template: block %s not closed" % on["open"])
    return "\n".join(out)


for name in VARIANTS:
    PAYLOAD["CORE_" + name] = (TUNING / name / "core.so", None, 75099, "core/%s/core.so" % name)

TUNING_SHA = {
    "card-narrow": "3d6b823a92a71db7a79be6e382b754cb09959e71fb1ca6092089c0c4560c9229",
    "card-wide": "d58965ee8f932e905d5c888b7cbdab04cac43a9eb8d92ef6ff629dcfba66bedf",
    "card-narrow-hi": "a1b856b42e5268d810a56ec457d8e8a32370e321dbf34b017396c97f968c5d36",
    "map-diasdio": "4e2777b2d06fec693235828ce31259230e33992a931bb6b0369545e8f9ee230f",
    "map-crop340": "281a0c989d317d66e3243c1969c4c863518ade7bf5e6595121ebef8b93afdac2",
    "map-kf30": "6b581e5bbfa16085f94f36c9bebf395d3fb5ba113098efd9e81b91c39ea91d66",
    # package C (long URLs, build_core.py 2026-10-21)
    "url-card-noeta": "e5c2f37dcf631997bb95e8f3108d3d05e9ddf397225ab3068eff5993263f3324",
    "url-card-noeta-left": "ed63c05c5fa0f6e8fefc140d9257b34aeeb028da7bb4cb06c7ee9a1c36aae5f1",
    "url-card-noeta-right": "55cf67fcd3bbf853c1862b82a26d4b7e959bfc3077f43c6222eeb11c5bd25dcb",
    "url-card-noeta-speed": "0119ed2ae2d4dd900896811ef93caa24ba047c68c7f8dc0e26c08239c7401a64",
    "url-map-speed": "e12eb877cbfcdaea8c5dc7cc21a8fe32c122b07a4c6192629a5b167b97b52393",
    # hybrid mathsls + Tomasz (Tomasz width, 240x144 mm, card below the VW bar), build_core.py 2026-10-22
    "url-card-hybrid": "22afe97e219747969301157d3736c5a60e77418975b0fea75d98648c52c6039e",
    # same card position, safe-area bottom at row 460 (h 352 above every tested blank-card value), review 3 HIGH-1
    "url-card-hybrid-tall": "e6b6dac37b0098f1ab6cf4e48bae7d5ef915c53ed1d056458151127fa8c4a07a",
    # map without card, url-card-hybrid area / bottom row 364 (in-car 2026-10-23: no card in Apple nor Google with /map)
    "url-map-hybrid": "d7236f3065509a9cc3b79b48cc727575a71486e040d33ead7f2eecb0d89e3a3e",
    "url-map-hybrid-hi": "43a9e11775e6508b3580ef9e0a80428a461bbc0b275b1d2af763380722e289c8",
    # url-map-hybrid moved left by 80 / 160 columns (Google marker right of the map-window centre, 2026-10-24)
    "url-map-hybrid-l80": "f8f65a35e1e39082cd6a22dfdf2eb51d7600e4e5cf7addb7a76f52691360c6d8",
    "url-map-hybrid-l160": "a684edd2036c7dd9780ff3ed80822f69d5f6cd41c21993266abbb32489beef7d",
    # final set: clean map / clean card / clean map 40 columns left (url-map-hybrid area), 2026-10-24
    "map-clean": "c5f4870427d6d24bf78908497beb27e4e881d64374b58c564e7395d809efe2f4",
    "card-clean": "a4054ff9f1e7175ef9365e9f51990eb4ed3c58121ccfe4a6651e039e362552ac",
    "map-clean-l40": "0dbbebb0e47826fa39f9a1c28624ee6892b275f4a99865c091e39d43e79578ac",
    # mathsls's area 240/60/320/340 (closer to square) with the clean map URL, 2026-10-24
    "map-square": "f4d83fd2e33e20513e5856da554716e1b6a055a88bf69fe928beb52fadbe8028",
    # map-square latency A/B: maxFPS 40 (base value, as mathsls) / 20 / forced IDR every 10 frames, 2026-10-25
    "map-square-fps40": "f826ff0ab78ca595ef7e0c836ba183ae28c7cb7309f2ef6966d3a0c738a99050",
    # keyframe A/B with pmcp-most (2026-11-24): fps40 with an IDR every 30 frames (only 0x4370/0x452c differ, 5 -> 30)
    "map-square-fps40-kf30": "825178d0114b4791a8bfcbe915e8d87f7a44687ca17b3ba15a1ce89c0e98b4ec",
    "map-square-fps40-kf10": "88aa23c23e0d1ec93ded4c074e8c74681f074adc56ffdbedcb5c59ef833213f9",
    "map-square-fps20": "7d3c6009f8d2613603e70d80d10ed2fb6df2744cef77a068f74f769ee091a93d",
    "map-square-kf10": "a14f5a0b0d7ebe9a7e392549120d31634bf717839325faf36a89c8f8d81e24b5",
    # A251: 30 fps with an IDR every 30 frames (only 0x4370/0x452c differ from map-square, 5 -> 30)
    "map-square-kf30": "ffad245f90810892b118a164a844c58cca5ddefc562e17d9feca02cf430d1804",
    # AID map scale (2026-12-20, build_core.py SCALES): each layout's 90 % (267x160 mm) and 80 % (300x180 mm) copy, only
    # 0x2ad0/0x2af0 differ from the layout's core.so
    "card-clean-aid80": "c33905497177191ba06635583058aedc275b27992678cbb09c089298861c1a3b",
    "card-clean-aid90": "afa6508cb9dc85c1bd24cf4e9d7c2334ec7a6a678833a31e9aa934386241b202",
    "map-clean-aid80": "4b7ae96b55823de28baf2298cc712e630335feb33affdca186d1432493806ef7",
    "map-clean-aid90": "8a8e696a3a9411fa10cae9998b440b577e90c1daf8be1b528d925d6e71e6c4ef",
    "map-clean-l40-aid80": "11bdb03ccec19050a515af93e0c4a4b2ed3fcfb11ddd0785220a2ebbc6a2011e",
    "map-clean-l40-aid90": "e7af97f25e90b951b5c0c5ec2de4482ea586928ef2c03b9be8b2ce5f9ac00c0d",
    "map-square-aid80": "2df00137e2ca89de8abe99b6d0a0304c2c523d2bc571221b31bb9f9d1f36d2c0",
    "map-square-aid90": "d5c8fc9b23f73686b1ec1293ce5569e75842529a4fa359e7dff3452e73b67415",
    "map-square-fps20-aid80": "03a6d76c2e495f1aac0db55de4b57eccfbdd4808f7bb73ace11d54dce816b837",
    "map-square-fps20-aid90": "a43a9d5355e65e2790a863a79639c2f28385a1f62f3601fbcd40ace13fda1aee",
    "map-square-fps40-aid80": "e570918de0830a35eeec55fe1ae15330f6e1fe6dd48ce0daa113c988ed1074da",
    "map-square-fps40-aid90": "abb7c969ee16ea0b79549ec8ef29115bbcc25d921bfe837224a75c84a872a164",
    "map-square-fps40-kf10-aid80": "52096ab4b91232c2cbcfa043372b974023e48d02595ff43691d24b9406c86372",
    "map-square-fps40-kf10-aid90": "9e4d801bd4a4d6e91674fda4335b6bbaad33fd6fcc4808cd13522f3da58951fa",
    "map-square-fps40-kf30-aid80": "82ac7d4296b787829d88c5cd70813499b2688c578511030f98866c7ea7abb6bc",
    "map-square-fps40-kf30-aid90": "1f69d77bbbadd2c0ebbf993f8a9563702281d263a016cd1b7e65848c6f8ac55d",
    "map-square-kf10-aid80": "baaabef094bb116917c72b04f985fc3c6012b3076e7a77a67c50a432d9bdc9c2",
    "map-square-kf10-aid90": "1b1aad677624bf301c508e792b0da9448d4aad21c2283a48fcbf653cf203f0b1",
    "map-square-kf30-aid80": "e651996588ab62ef811849a379ebf9df088c5344b2e40ffa65f00d7b479746a9",
    "map-square-kf30-aid90": "8b1c03e5620c9863a048806d3c6d547bd9b5050b0305e8bc7bbdcff026b1d5f2",
    "url-card-hybrid-aid80": "6ff38850b249eba94d0f95b5eee6c388a2def97797c03de8a972eeeb2939d25f",
    "url-card-hybrid-aid90": "29f50b193b16a384c5613dece4bf7473ca76c5d1d9aeccf5fcb321f0ed209aaa",
    "url-card-hybrid-tall-aid80": "6f9f6553d9550f6a3288f590f9800cd80d5a70613519d0c4c0c779ee7d60c1e3",
    "url-card-hybrid-tall-aid90": "d185eb585617528dd3d0e8133645c4b12539d40b8f7a90974330e010d1502f6b",
    "url-map-hybrid-aid80": "e3206390d1242d1b01878a2f9374f87ea7853e1832a14b7618ea04f5a19ca410",
    "url-map-hybrid-aid90": "64d2164cec681d65b825195497391e5ffdaa37f35ed43b6207507d2fb6db58ef",
    "url-map-hybrid-hi-aid80": "54209aae3a0a4a95404cac90527fb0ae26c175fa542db122eb7591e920366cf3",
    "url-map-hybrid-hi-aid90": "dc7eed730d5017ceb4a76cb5ce7f0fb84f88e6e15a9d444cba38fabf0471d7c6",
    "url-map-hybrid-l160-aid80": "e467151c46172fa1d859f4639f7d1fe6928b4429f62d60e06ebafba58487ec6e",
    "url-map-hybrid-l160-aid90": "d033a6d33c258edd9dfdf77ef35258669faed83946997cfe72d0a25abc26a28e",
    "url-map-hybrid-l80-aid80": "d315640b2705ab4f91b48f603bc4ecf5cd840177d75ef7f29be3fe44c79988b0",
    "url-map-hybrid-l80-aid90": "f11f2cb2e7ec7f205ce8cc055ae6610167f22023d9c9c6b36614219a882a2cb8",
}

# AID map scale for wired CarPlay (user 2026-12-20): every layout on the card comes with its 90 % and 80 % copy (keys
# AID90_<layout>, AID80_<layout>). pmcp.sh puts the installed layout's two copies next to core.so (core-aid90.so,
# core-aid80.so) with AID_SCALE_SET and FEATURES ("features aid-scale"); the dio_manager wrapper preloads the copy of
# /mnt/persist/pmcp/AID_SCALE_CP instead of core.so when everything checks out, else core.so as before.
AID_SCALES = ("90", "80")
for name in VARIANTS:
    for _p in AID_SCALES:
        _n = "%s-aid%s" % (name, _p)
        PAYLOAD["AID%s_%s" % (_p, name)] = (TUNING / _n / "core.so", TUNING_SHA[_n], 75099, "core/%s/core.so" % _n)

# Java stage (B and later): one fixed block in lsd.sh, before J9 starts. Which JARs load is read at boot from
# /mnt/app/carplaymaps/HMI_BOOT ("set-id jar jar ...", written by pmcp.sh with a single mv, so the id and the list
# always belong together). Every new set gets one trial boot (marker on /mnt/persist/pmcp); it becomes permanent only
# when the user presses "Potwierdz" in GEM during that boot (pmcp.sh java-confirm checks last-boot). There is no
# automatic confirmation: a running J9 does not prove a working HMI (review 1, findings 2 and 4).
# Never in update mode (RUN_MODE=swdl), so the rescue card always meets a factory HMI (review 1, finding 3).
# Any missing tool or unwritable marker means a factory boot. /mnt/persist/pmcp/DISABLED (rescue card) disables it.
LSD_PRE = r"""# >>> pmcp: CarPlay AID mod. Removing this block gives factory behaviour.
# MOST supervisor (stage 5, docs 23): the factory encoder's MOST path as a link in the process manager's namespace, made
# at every start (also update mode and DISABLED), before the MOST driver exists. Unused while displaymanager.json has the
# factory path; with "dm-path pmcp" (experimental cards) the encoder opens the MOST channel through this link only.
ln -Ps /dev/mlb/isoTX2 /dev/pmcp-isoTX2 2>/dev/null
PMCP_DIR=/mnt/app/carplaymaps
PMCP_P=/mnt/persist/pmcp
PMCP_JARS=""
PMCP_SET=""
PMCP_LIST=""
PMCP_USE=no
rm -f $PMCP_P/last-boot 2>/dev/null
if [ "${RUN_MODE}" != swdl ] && [ -s $PMCP_DIR/HMI_BOOT ] && [ ! -e $PMCP_P/DISABLED ] && mkdir -p $PMCP_P 2>/dev/null; then
    read PMCP_SET PMCP_LIST < $PMCP_DIR/HMI_BOOT
    if [ -n "$PMCP_SET" ] && [ -n "$PMCP_LIST" ]; then
        if [ -e "$PMCP_P/ok.$PMCP_SET" ]; then
            PMCP_USE=yes
        elif [ ! -e "$PMCP_P/trial.$PMCP_SET" ] && touch "$PMCP_P/trial.$PMCP_SET" 2>/dev/null && [ -e "$PMCP_P/trial.$PMCP_SET" ]; then
            PMCP_USE=trial
        fi
    fi
    if [ $PMCP_USE != no ]; then
        for PMCP_J in $PMCP_LIST; do
            PMCP_JARS="$PMCP_JARS${PMCP_JARS:+:}$BASE_DIR/lsd/jars/$PMCP_J"
        done
    fi
    echo "set=$PMCP_SET use=$PMCP_USE" > $PMCP_P/last-boot 2>/dev/null
    echo "boot set=$PMCP_SET use=$PMCP_USE jars=${PMCP_JARS:-none}" >> $PMCP_P/boot.log 2>/dev/null
fi
[ -n "$PMCP_JARS" ] && BOOTCLASSPATH="$BOOTCLASSPATH -Xbootclasspath/p:$PMCP_JARS"
# Route guidance reader (package E, Tomasz's rgi-observer): only with the patched driver installed by pmcp and a
# Java set loading; in the background so it can never delay the HMI start.
if [ -n "$PMCP_JARS" ] && [ -x $PMCP_DIR/rg/rgi-observer ] && [ -e $PMCP_DIR/rg/SYSTEM_ON ]; then
    ( $PMCP_DIR/rg/rgi-observer start-live /dev/ipod0/rgi-events /ramdisk/carplay-route-guidance >/dev/null 2>&1 ) &
fi
# MOST supervisor (A247): also started here, so CarPlay over Wi-Fi without the cable gets the map (it makes the ring the
# Wi-Fi producer waits for; before, only the dio_manager wrapper started it, i.e. the cable). Our verified copy runs only
# when the active supervisor is the same program, else it exits. Never in update mode or with DISABLED; in the background.
if [ "${RUN_MODE}" != swdl ] && [ ! -e $PMCP_P/DISABLED ] && [ -x $PMCP_DIR/bridge/pmcp-most-sup ]; then
    ( unset LD_PRELOAD; $PMCP_DIR/bridge/pmcp-most-sup --boot >/dev/null 2>&1 ) &
fi
# <<< pmcp"""


def sha(data):
    return hashlib.sha256(data).hexdigest()


def template_for_id(tpl):
    """The template text that goes into the build id: on a release build without the EXP blocks (markers included), so
    experimental-only code never changes a release card's id or bytes."""
    if IS_EXP:
        return tpl
    out, skip = [], False
    for line in tpl.split("\n"):
        if line == "#@@EXP_BEGIN":
            skip = True
        elif line == "#@@EXP_END":
            skip = False
        elif not skip:
            out.append(line)
    return "\n".join(out)


def read_pinned(path, want_sha, want_size, label=""):
    data = pathlib.Path(path).read_bytes()
    if len(data) != want_size or (want_sha and sha(data) != want_sha):
        sys.exit("input mismatch: %s %s size=%d sha=%s" % (label, path, len(data), sha(data)))
    return data


DM_FACTORY_DEVICE = b'"device" : "/dev/mlb/isoTX2",'
DM_PMCP_DEVICE = b'"device" : "/dev/pmcp-isoTX2",'


def patch_dm_json(stock):
    """displaymanager.json with the MOST encoder's device on our link; nothing else changes."""
    if stock.count(b"isoTX2") != 1 or stock.count(DM_FACTORY_DEVICE) != 1 or b"pmcp" in stock:
        sys.exit("displaymanager.json structure unexpected (MOST encoder device)")
    out = stock.replace(DM_FACTORY_DEVICE, DM_PMCP_DEVICE)
    assert len(out) == len(stock) + 1
    return out


def patch_lsd(stock):
    """Insert LSD_PRE before the 'export LD_PRELOAD' that precedes J9; nothing else changes."""
    text = stock.decode("ascii")
    lines = text.split("\n")
    j9 = [i for i, l in enumerate(lines) if l.lstrip().startswith("$J9 ")]
    if len(j9) != 1 or "-Xbootclasspath/p:" in text or "pmcp" in text:
        sys.exit("lsd.sh structure unexpected: J9 lines %r" % j9)
    j = j9[0]
    expect = ['export LD_PRELOAD=/lib/libecpp-ne.so.4:/mnt/app/root/lib-target/libcgdrv.so', 'info "lsd.sh J9 started" ',
              '$J9 $VMOPTIONS $BOOTCLASSPATH -jxe $HMI_JXE &', 'unset LD_PRELOAD']
    if lines[j - 2:j + 2] != expect:
        sys.exit("lsd.sh lines around J9 differ from the %s factory file: %r" % (PROFILE_ID, lines[j - 2:j + 2]))
    out = lines[:j - 2] + LSD_PRE.split("\n") + lines[j - 2:]
    return "\n".join(out).encode("ascii")


# The medium the GEM launcher reads the card from (SD1 seen from MMX). The one place that ties the card to SD: every
# generated launcher (menu/*.sh, the esd file) takes it from here; pmcp.sh and the payload find their files from their own
# path. A later USB launcher (docs 33 §2.7) changes this layer only.
# (MEDIA_ROOT is set near the top of this file: the WL card tree checks need it)


MENU_SCRIPT = """#!/bin/ksh
# pmcp GEM button: %(label)s (generated by build_sd.py)
if [ -f /net/rcc/dev/shmem/backup.mib ] || [ -f /net/rcc/dev/shmem/reboot.mib ] || [ -f /net/rcc/dev/shmem/flash.mib ]; then
    echo "M.I.B. is busy with another task, try again later."
    exit 0
fi
trap '' 2
echo "pmcp: %(label)s"
echo "Do not press Back and do not remove the SD card until PMCP_..._OK or PMCP_FAIL is shown."
/bin/ksh @MEDIA@/pmcp/pmcp.sh %(args)s
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)


# the diagnostics button runs bin/diag.sh directly: it must work even when pmcp.sh stops at its self test
DIAG_SCRIPT = """#!/bin/ksh
# pmcp GEM button: Diagnostics (generated by build_sd.py)
trap '' 2
/bin/ksh @MEDIA@/pmcp/bin/diag.sh
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)

# start timeline, read-only like the diagnostics, runs bin/timeline.sh directly
TIMELINE = "timeline"
TIMELINE_SCRIPT = """#!/bin/ksh
# pmcp GEM button: start timeline (generated by build_sd.py)
trap '' 2
/bin/ksh @MEDIA@/pmcp/bin/timeline.sh
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)

# read-only navigation diagnostics: navigation start markers in /mnt/persist, processes, system log
NAVDIAG = "navdiag"
NAVDIAG_SCRIPT = """#!/bin/ksh
# pmcp GEM button: navigation diagnostics (generated by build_sd.py)
trap '' 2
/bin/ksh @MEDIA@/pmcp/bin/navdiag.sh
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)


# last route guidance messages from the iPhone and the VW arrow they give, read-only like the diagnostics
RGLAST = "rglast"
RGLAST_SCRIPT = """#!/bin/ksh
# pmcp GEM button: route guidance, last maneuvers (generated by build_sd.py)
trap '' 2
/bin/ksh @MEDIA@/pmcp/bin/rglast.sh
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)

# Main menu 4 "Install additional features": the same pmcp.sh actions as the advanced buttons, run one after another, so all
# Java packages land in one set (one trial boot, one Confirm). Stops at the first failure; "already on" counts as done.
FEATURES_SCRIPT = """#!/bin/ksh
# pmcp GEM button: %(label)s (generated by build_sd.py)
if [ -f /net/rcc/dev/shmem/backup.mib ] || [ -f /net/rcc/dev/shmem/reboot.mib ] || [ -f /net/rcc/dev/shmem/flash.mib ]; then
    echo "M.I.B. is busy with another task, try again later."
    exit 0
fi
trap '' 2
echo "pmcp: %(label)s"
%(note)secho "Do not press Back and do not remove the SD card until PMCP_FEATURES_ON_OK or PMCP_FAIL is shown."
PMCP=@MEDIA@/pmcp/pmcp.sh
NEW=0
for A in %(actions)s; do
    echo "- ${A%%%%_*} ${A#*_}"
    OUT=`/bin/ksh $PMCP ${A%%%%_*} ${A#*_} 2>&1`
    echo "$OUT" | while read L; do case "$L" in PMCP_WARN*|PMCP_FAIL=*_ALREADY_*) ;; PMCP_*) echo "  $L" ;; esac; done
    case "$OUT" in
        *PMCP_FAIL=*_ALREADY_*) echo "  (nothing to do, skipped)" ;;
        *PMCP_FAIL=*PRESS_2*) echo "PMCP_FAIL=FEATURES_STOPPED_AT_$A"
                     echo "The CarPlay map is missing or its files are mixed: main menu, 2. Install CarPlay first, then 4 again."
                     trap 2; exit 0 ;;
        *PMCP_FAIL=*PRESS_3*|*PMCP_FAIL=*AA_REMOVE_FIRST*) echo "PMCP_FAIL=FEATURES_STOPPED_AT_$A"
                     echo "Android Auto files of a version this card does not support: main menu, 3. Install Android Auto"
                     echo "first (it replaces them), then 4 again. CarPlay and the rest stay as they are."
                     trap 2; exit 0 ;;
        *PMCP_FAIL*) echo "PMCP_FAIL=FEATURES_STOPPED_AT_$A"
                     echo "The steps before this one were done. Take a photo, then use 7. Status, or 8. Remove everything."
                     trap 2; exit 0 ;;
        *PMCP_*_OK*) NEW=1 ;;
        *) echo "PMCP_FAIL=FEATURES_NO_RESULT_FROM_$A"; trap 2; exit 0 ;;
    esac
done
if [ $NEW = 1 ]; then
    echo "PMCP_FEATURES_ON_OK"
    echo "Restart the unit (hold the volume knob ~10 s). That first start is a TRIAL."
    echo "If the map and CarPlay work: open this menu again and press 5. Confirm, in that same start."
    echo "Without Confirm the next start is the factory one again."
else
    echo "PMCP_FEATURES_ON_OK (everything was already on, nothing changed)"
fi
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)

# Main menu 10 "Reinstall" (A188, user 2026-11-15): remove everything (8), then put back this card's versions of what was
# on: the map layout, the route guidance system, the same Java packages, Android Auto with its output. The plan is read
# (read-only) before restore and kept in this script's memory. Each step is one pmcp.sh action, so an interruption leaves
# the unit factory or with the steps done so far, both states 2, 3 and 4 handle.
REINSTALL = "reinstall"
REINSTALL_SCRIPT = """#!/bin/ksh
# pmcp GEM button: %(label)s (generated by build_sd.py)
if [ -f /net/rcc/dev/shmem/backup.mib ] || [ -f /net/rcc/dev/shmem/reboot.mib ] || [ -f /net/rcc/dev/shmem/flash.mib ]; then
    echo "M.I.B. is busy with another task, try again later."
    exit 0
fi
trap '' 2
echo "pmcp: %(label)s"
echo "Do not press Back and do not remove the SD card until PMCP_REINSTALL_OK or PMCP_FAIL is shown."
PMCP=@MEDIA@/pmcp/pmcp.sh
PLAN=`/bin/ksh $PMCP reinstall-plan %(variant)s 2>&1`
echo "$PLAN" | while read L; do case "$L" in PMCP_PLAN*|PMCP_NOTE*|PMCP_FAIL*) echo "$L" ;; esac; done
case "$PLAN" in
    *PMCP_REINSTALL_PLAN_OK*) ;;
    *) echo "PMCP_FAIL=REINSTALL_NO_PLAN (nothing was changed)"; trap 2; exit 0 ;;
esac
echo "- restore"
OUT=`/bin/ksh $PMCP restore 2>&1`
echo "$OUT" | while read L; do case "$L" in PMCP_WARN*) ;; PMCP_*) echo "  $L" ;; esac; done
case "$OUT" in
    *PMCP_RESTORE_OK*) ;;
    *) echo "PMCP_FAIL=REINSTALL_STOPPED_AT_restore"
       echo "Remove everything did not finish: take a photo, then 7. Status and 8. Remove everything."
       trap 2; exit 0 ;;
esac
STEPS=`echo "$PLAN" | sed -n 's/^PMCP_PLAN //p'`
STOP=0
while read A B; do
    [ -n "$A" ] || continue
    echo "- $A $B"
    OUT=`/bin/ksh $PMCP $A $B 2>&1 </dev/null`
    echo "$OUT" | while read L; do case "$L" in PMCP_WARN*|PMCP_FAIL=*_ALREADY_*) ;; PMCP_*) echo "  $L" ;; esac; done
    case "$OUT" in
        *PMCP_FAIL=*_ALREADY_*) echo "  (nothing to do, skipped)" ;;
        *PMCP_FAIL*) echo "PMCP_FAIL=REINSTALL_STOPPED_AT_${A}_$B"
                     echo "The unit has the factory files plus the steps before this one. Take a photo; then 2, 3 or 4."
                     STOP=1; break ;;
        *PMCP_*_OK*) ;;
        *) echo "PMCP_FAIL=REINSTALL_NO_RESULT_FROM_${A}_$B"; STOP=1; break ;;
    esac
done <<EOF
$STEPS
EOF
[ $STOP = 0 ] || { trap 2; exit 0; }
echo "PMCP_REINSTALL_OK"
echo "Restart the unit (hold the volume knob ~10 s). That first start is a TRIAL."
echo "If everything works: open this menu again and press 5. Confirm, in that same start."
echo "A speed-limit mode (if one was on) is set again after the Confirm."
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)


# v2.0.0 release cards (user 2026-11-29): one installer. "1. Install all" = remove everything (back to the verified
# factory files; on a factory unit there is nothing to remove), then a fresh install of all parts: the map with our
# bridge, route guidance, the Java packages of main 4 (sl stays optional, pmcp_advanced) and Android Auto. The factory
# copies are made by the fresh install. Experimental cards: one trial start, then 2. Confirm. Release cards (user
# 2026-12-11): no trial and no Confirm, the sets are marked confirmed by the installer (pmcp.sh NO_TRIAL=1, mark_sets_ok);
# if something does not work, Remove everything (or the rescue card on a black screen).
INSTALL_ALL = "install-all"
NO_TRIAL = not IS_EXP
# button names in pmcp.sh's messages (@@B_*@@), matching menu_entries()
BUTTON_NAMES = {"@@B_MAP@@": "1. Install all", "@@B_AA@@": "1. Install all", "@@B_FEAT@@": "1. Install all",
                "@@B_CONFIRM@@": "2. Confirm", "@@B_RETRY@@": "3. Try again", "@@B_REMOVE@@": "5. Remove everything",
                "@@B_LOGS@@": "main menu 6"}
if NO_TRIAL:   # release cards: 1 Install all, 2 Status, 3 Remove everything, 4 Delete saved logs (no Confirm, no Try again)
    BUTTON_NAMES.update({"@@B_CONFIRM@@": "Confirm (experimental cards only)", "@@B_RETRY@@": "Try again (experimental cards only)",
                         "@@B_REMOVE@@": "3. Remove everything", "@@B_LOGS@@": "main menu 4"})
# The steps of 1. Install all up to 2.2.2-rc.1 (one list per card). Since 2.2.2 Install all runs the card's package
# list (PACKAGES below); this list stays only as the build-time check that the package list gives the very same steps.
INSTALL_ALL_STEPS = ["map-install " + START_VARIANT] + (["rg-system-on"] if "rg" in FW["packages"] else []) \
    + ["java-on " + n for n, _ in JAVA_PACKAGES if n != "sl"] + (["aa-install"] if HAS_AA else [])

# ---- packages (user 2026-12-18; design work/drafts-20261218/per-package-install.md) ---------------------------------
# One core for every card: pmcp.sh installs a card's packages one by one (pkg_install), 1. Install all = remove everything,
# then every package of the list marked install_all, in list order. Cards differ only by their package list and menus:
# the experimental card also has the GEM action pkg-install <id> (no button yet). Descriptors: installer/packages.json
# (CP, AA, the wl JAR) plus WL's own delegated package from wlcp/package.json (the joint card's WL tree, or the release
# card's WL bundle). pmcp.sh gets one line per package:
#   PKG <id> <kind> <version> <restart> <install_all yes|no> <requires: id or id>=YYYYMMDDHHMM, comma list, or -> <step> [arg]
#   PKGF <id> <manifest key>...   (the card files pkg_install checks first)
# Version: a Java package's JAR date, WL's wlcp version, otherwise this card's version (pmcp-...-YYYYMMDDHHMM).
PKG_KINDS = ("ours", "java", "factory", "delegated")
PKG_RESTARTS = ("unit", "hmi", "phone", "none")
PKG_STEPS = {"map-install", "rg-system-on", "java-on", "aa-install"}   # the pmcp.sh actions a package step may be


def _pkg_text_ok(t):
    return isinstance(t, str) and t != "" and all(32 <= ord(c) < 127 and c != '"' for c in t)


def load_packages():
    doc = json.loads((HERE / "packages.json").read_text())
    if doc.get("v") != 1 or set(doc) != {"v", "note", "packages"}:
        sys.exit("packages.json: version 1 with keys v, note, packages")
    keys = {"id", "provider", "kind", "label", "step", "requires", "restart", "install_all", "files"}
    out, seen = [], {}
    # the card's manifest keys: the payload plus the files main() makes (lsd.sh with our block; experimental: dm json)
    known = list(PAYLOAD) + ["LSD_JAVA", "CP_FLAGS"] + (["DM_JSON"] if IS_EXP else [])
    for p in doc["packages"]:
        if not isinstance(p, dict) or set(p) != keys:
            sys.exit("packages.json: package keys must be %s: %r" % (sorted(keys), p))
        i = p["id"]
        if not isinstance(i, str) or not re.match(r"^[a-z][a-z0-9-]*$", i) or i in seen or i == "wl":
            sys.exit("packages.json: bad or repeated id %r (wl is WL's own package)" % (i,))
        if p["kind"] not in PKG_KINDS[:3] or p["restart"] not in PKG_RESTARTS or not isinstance(p["install_all"], bool):
            sys.exit("packages.json %s: kind (ours/java/factory), restart or install_all" % i)
        if p["provider"] not in ("CP", "AA", "WL") or not _pkg_text_ok(p["label"]):
            sys.exit("packages.json %s: provider or label" % i)
        step = p["step"].replace("@START_VARIANT@", START_VARIANT).split()
        if not step or step[0] not in PKG_STEPS or len(step) > 2:
            sys.exit("packages.json %s: step %r is not one of %s" % (i, p["step"], sorted(PKG_STEPS)))
        if (p["kind"] == "java") != (step[0] == "java-on"):
            sys.exit("packages.json %s: a java package's step is java-on <name>, and only its" % i)
        # on this card when all its required files are (a * pattern needs one match), absent when none of its own are
        files, need, have = [], 0, 0
        for pat in p["files"]:
            opt = pat.endswith("?")
            pat = pat.rstrip("?")
            hit = sorted(k for k in known if (k.startswith(pat[:-1]) if pat.endswith("*") else k == pat))
            if not opt and pat != "LSD_JAVA":   # LSD_JAVA (lsd.sh with our block) is shared by map and every Java package
                need += 1
                have += 1 if hit else 0
            files += [k for k in hit if k not in files]
        if have == 0:
            continue
        if have != need:
            sys.exit("packages.json %s: only some of its files are on this card" % i)
        if p["kind"] == "java" and "JAR_" + step[1] not in files:
            sys.exit("packages.json %s: its JAR JAR_%s is not in its files" % (i, step[1]))
        req = []
        for r in p["requires"]:
            m = re.match(r"^([a-z][a-z0-9-]*)(>=(\d{12}))?$", r) if isinstance(r, str) else None
            if not m or m.group(1) not in seen:
                sys.exit("packages.json %s: requires %r: an earlier package of this card [>=YYYYMMDDHHMM]" % (i, r))
            req.append(r)
        # Java: the JAR's date; others: this card's version (pmcp-...-YYYYMMDDHHMM, the build time)
        version = JAR_DATES[step[1]] if p["kind"] == "java" else "@@CARD_VERSION@@"
        for r in req:
            if ">=" in r:
                n, v = r.split(">=")
                if seen[n]["kind"] != "java":
                    sys.exit("packages.json %s: requires %s: a version (>=) only for a Java package (a JAR date)" % (i, r))
                if seen[n]["version"] < v:
                    sys.exit("packages.json %s: requires %s, this card has %s" % (i, r, seen[n]["version"]))
        e = {"id": i, "kind": p["kind"], "version": version, "restart": p["restart"], "all": p["install_all"],
             "requires": req, "step": step, "files": files}
        seen[i] = e
        out.append(e)
    covered = {k for e in out for k in e["files"]}
    left = sorted(k for k in PAYLOAD if k not in covered and k != "WL_SH")
    if left:
        sys.exit("packages.json: card files in no package: %r" % left)
    # WL's own package (delegated): its descriptor from WL, checked against the contract pmcp.sh implements (wl_run)
    wl = WL_JOINT["package"] if WL_JOINT else None
    if WL_INSTALLER:
        try:
            _wpj = WL_BUNDLE["files"]["wlcp/package.json"]
            if not _wpj.endswith(b"\n") or b"\n" in _wpj[:-1]:
                raise ValueError("not one line")
            wl = json.loads(_wpj.decode("ascii"))
            _wct.check_package(wl, "wlcp-" + WL_BUNDLE["version"])
        except (KeyError, ValueError, UnicodeDecodeError, _wct.TreeError) as e:
            sys.exit("WL bundle: wlcp/package.json: %s" % e)
    if wl:
        out.append({"id": "wl", "kind": "delegated", "version": wl["version"], "restart": wl["restart"], "all": True,
                    "requires": [], "step": ["wl-install"], "files": ["WL_SH"] if WL_INSTALLER else []})
    # the same steps as 1. Install all up to 2.2.2-rc.1
    if [" ".join(e["step"]) for e in out if e["all"] and e["kind"] != "delegated"] != INSTALL_ALL_STEPS:
        sys.exit("package list differs from the Install all steps: %r" % [" ".join(e["step"]) for e in out if e["all"]])
    return out


def packages_text(pkgs, stamp):
    lines = []
    for e in pkgs:
        lines.append(" ".join(["PKG", e["id"], e["kind"], e["version"].replace("@@CARD_VERSION@@", stamp), e["restart"],
                               "yes" if e["all"] else "no", ",".join(e["requires"]) or "-"] + e["step"]))
    for e in pkgs:
        if e["files"]:
            lines.append(" ".join(["PKGF", e["id"]] + e["files"]))
    return "\n".join(lines)


PACKAGES = load_packages()
INSTALL_ALL_SCRIPT = """#!/bin/ksh
# pmcp GEM button: %(label)s (generated by build_sd.py)
if [ -f /net/rcc/dev/shmem/backup.mib ] || [ -f /net/rcc/dev/shmem/reboot.mib ] || [ -f /net/rcc/dev/shmem/flash.mib ]; then
    echo "M.I.B. is busy with another task, try again later."
    exit 0
fi
trap '' 2
echo "pmcp: %(label)s"
echo "Do not press Back and do not remove the SD card until PMCP_INSTALL_ALL_OK or PMCP_FAIL is shown."
PMCP=@MEDIA@/pmcp/pmcp.sh
# one pmcp.sh process: the card and the unit are checked once, then every step (pmcp.sh install-all)
/bin/ksh $PMCP install-all 2>&1 | while read L; do
    case "$L" in "- "*|PMCP_INSTALL_ALL_OK*|PMCP_FAIL*|Restart*|"If "*|"Android Auto: its"*|"Nothing after"*) echo "$L" ;; PMCP_WARN*) ;; PMCP_*) echo "  $L" ;; esac
done
trap 2
exit 0
""".replace("@MEDIA@", MEDIA_ROOT)


def menu_entries():
    # (file name, pmcp arguments, GEM label). ASCII only: GEM fonts and the esd parser are not tested with other letters.
    # Main screen (=>M.I.B.<=, A251): one button per part, stable versions only; each replaces a version this card
    # does not support. Everything else is under pmcp_advanced (diagnostics, features, aa_advanced; experimental cards:
    # experimental).
    # Screen names diagnostics and features, one line per screen on pmcp_advanced (A199, user 2026-11-15).
    # Menu cleanup (A198-AA, user 2026-11-15): no map layout screen (the layouts stay in the repo and on the card: 2 and
    # 10 use them), no RG/Java update buttons (main 4 and 10 do it), on/off of single parts on their own screen.
    top = [("verify", "verify", "1. Check card and unit (read-only)"),
           ("map-install", "map-install " + START_VARIANT, "2. Install CarPlay: the map on the AID (also repairs or updates it)"),
           ("aa-install", "aa-install", "3. Install Android Auto: Google Maps on the AID + VW arrows (needs 2)"),
           ("features-on", FEATURES, "4. Install additional features: route guidance, zoom, day/night, song title, settings page (needs 2)"),
           ("confirm", "confirm", "5. Confirm: everything works (in the first start after 3 or 4)"),
           ("retry", "retry", "6. Try again: the next start is a new trial"),
           ("status", "status", "7. Status (read-only)"),
           ("restore", "restore", "8. Remove everything (back to factory files)"),
           # the one button that deletes what pmcp saved for the log card, CarPlay and Android Auto alike (user, 2026-11-13)
           ("log-clear", "log-clear", "9. Delete saved logs: CarPlay and Android Auto (after the log card copied them)"),
           # A188 (user 2026-11-15): one button for "start again" instead of updating an install this card does not know
           ("reinstall", REINSTALL, "10. Reinstall: remove everything, then this card's versions of what was on")]
    if True:   # every card since 2026-11-29 (user): one installer; experimental extras on the experimental screen
        top = [("install-all", INSTALL_ALL, ("1. Install all: CarPlay map, route guidance, extras, Android Auto, wireless CarPlay (factory first, then everything fresh; reboot after)"
                                             if WL_INSTALLER or WL_JOINT else "1. Install all: CarPlay map, route guidance, extras, Android Auto (factory first, then everything fresh; reboot after)")),
               ("confirm", "confirm", "2. Confirm: keep everything (any time after 1, no test needed)"),
               ("retry", "retry", "3. Try again: the next start is a new trial"),
               ("status", "status", "4. Status (read-only)"),
               ("restore", "restore", "5. Remove everything (back to factory files)"),
               ("log-clear", "log-clear", "6. Delete saved logs: CarPlay and Android Auto (after the log card copied them)")]
    if NO_TRIAL:   # release cards (user 2026-12-11): no Confirm, no Try again
        top = [top[0],
               ("status", "status", "2. Status (read-only)"),
               ("restore", "restore", "3. Remove everything (back to factory files)"),
               ("log-clear", "log-clear", "4. Delete saved logs: CarPlay and Android Auto (after the log card copied them)")]
    # the full Status of up to 2.2.2 (every file's version, register, markers, boot log); main menu Status is short (user
    # 2026-12-20). Every card, release too.
    feat = [("status-details", "status-details", "Status details (read-only)"),
            ("diag", None, "Diagnostics (read-only, photograph the screen)"),
            ("timeline", TIMELINE, "Start timeline: seconds from unit start to CarPlay, MOST, navigation (read-only)"),
            ("rglast", RGLAST, "RG last maneuver: what the iPhone sent and which VW arrow it gives (read-only)"),
            ("navdiag", NAVDIAG, "Navigation diagnostics: why the VW navigation does not start (read-only)"),
            ("cp-log-save", "cp-log-save", "CP save log: copy this start's CarPlay log to the unit (for the log card)"),
            # package sl (On sl, then 5. Confirm), then one of these; the mode is kept across starts
            # the speed-limit mode is set on the unit: App-Connect > Settings > AID navigation configuration (package ui); pmcp.sh
            # speedlimit-mode stays for the tests and the command line
            ("speedlimit-status", "speedlimit-status", "Speed limit status: mode and native VW limit data (read-only)"),
            # another mod on the unit (issue #16, user 2026-12-21): what 1. Install all would take over, or why it refuses
            ("takeover-check", "takeover-check", "Check another mod (read-only): what %s would take over" % BUTTON_NAMES["@@B_MAP@@"]),
            ] + [("verify", "verify", "Check card and unit (read-only)")]
    # experimental cards (user 2026-12-20): every feature flag and config value on the unit, next to Status details
    if IS_EXP:
        feat[1:1] = [("flags", "flags", "Flags and settings (read-only): every feature flag and config value on the unit")]
    feat = [e for e in feat if not (e[0] == "speedlimit-status" and "sl" not in FW["packages"])]
    # the MOST bridge (pmcp-most, the only one since 2026-12-17: no Bridge switch; main menu 1 repairs or updates it)
    feat += [("bridge-status", "bridge-status", "Bridge status (read-only)")]
    # (the RC rescue button "WL dnsmasq authoritative off" of 2.2.2-rc.1 is gone in 2.2.2: WL sets DNSMASQ_AUTH_OFF on
    # every install itself)
    # the dio_manager teardown shim (dio-teardown/): flag file only, the wrapper reads it at the next unit start. Every card
    # with the shim (supervisor finding F4, user 2026-12-17: the way back from the shim without removing everything)
    if "PMCP_TEARDOWN" in PAYLOAD:
        feat += [("teardown-off", "teardown off", "Teardown shim: off (dio_manager without pmcp-teardown.so; from the next unit start)"),
                 ("teardown-on", "teardown on", "Teardown shim: on (default; from the next unit start)")]
    onoff = ([("rg-system-on", "rg-system-on", "Route guidance system on (iAP2 driver, iap2.cfg, reader)"),
              ("rg-system-off", "rg-system-off", "Route guidance system off (factory iAP2 driver and iap2.cfg)")]
             if "rg" in FW["packages"] else []) + \
            [("java-on-" + n, "java-on " + n, "On " + label) for n, label in JAVA_PACKAGES_ALL] + \
            [("java-off-" + n, "java-off " + n, "Off " + label) for n, label in JAVA_PACKAGES_ALL]
    aa = [e for e in AA_MENU if not (NO_TRIAL and e[0] in ("aa-confirm", "aa-retry"))]
    return top, feat, onoff, aa, EXP_MENU


# Android Auto details, screen aa_advanced. The stable set is installed by main menu 3 (aa-install); the main menu's
# 5 and 6 confirm / try again Android Auto too. Release cards keep the AA logs and status (support).
AA_MENU = [("aa-confirm", "aa-confirm", "AA Confirm: AA works (only in the start of the AA trial; 5 does the same)"),
           ("aa-retry", "aa-retry", "AA Try again: the next AA connection is a new trial"),
           ("aa-status", "aa-status", "AA status and stream analysis (read-only)"),
           ("aa-log-save", "aa-log-save", "AA save log: copy this start's AA log to the unit (for the log card)"),
           ("aa-remove", "aa-remove", "AA remove (factory Android Auto back)")]
# experimental builds only (empty on release cards): screen experimental, the map keyframe A/B, the VW encoder path, then
# the AA tests
EXP_MENU = [] if not IS_EXP else [
    # keyframe A/B (docs 28): core.so only, a full unit reboot after each; a release card's main 2 puts its default back
    ("map-kf10", "switch " + START_VARIANT, "Map keyframe A/B: 30 fps, IDR every 10 frames (default; reboot after)"),
    ("map-kf5", "switch " + KF_AB[0], "Map keyframe A/B: 30 fps, IDR every 5 frames (test; reboot after)"),
    ("map-kf30", "switch " + KF_AB[1], "Map keyframe A/B: 30 fps, IDR every 30 frames, about 1 s (test; reboot after)"),
    # MOST supervisor stage 5 (docs 23, A218): the factory VW encoder's MOST path. dm-path from the next unit start;
    # dm-link only for this start (the lsd.sh block makes the link again at every start); dm-diag read-only
    ("dm-diag", "dm-diag", "VW encoder: MOST path, link, its log lines and open files (read-only, saved for the log card)"),
    ("dm-path-pmcp", "dm-path pmcp", "VW encoder: MOST through our link (from the next unit start)"),
    ("dm-path-factory", "dm-path factory", "VW encoder: factory MOST path (default, from the next unit start)"),
    ("dm-link-drop", "dm-link drop", "VW encoder link: remove (this start only; test)"),
    ("dm-link-make", "dm-link make", "VW encoder link: make again (this start only)"),
    ("aa-capture-60", "aa-capture 60", "AA record: first 60 s of the phone video at each connection (for the log card)"),
    ("aa-capture-off", "aa-capture off", "AA record: off"),
    # A203-AA reverse-gear test: the AA hook re-grants the cluster after a main-screen focus change (aa-extra.conf)
    ("aa-regrant-on", "aa-regrant on", "AA cluster re-grant after the main screen changes (reverse camera test): on"),
    ("aa-regrant-off", "aa-regrant off", "AA cluster re-grant: off (default)"),
    # A215-AA: feeder v17 "nothing changed" pictures while the phone is silent (aa-extra.conf)
    ("aa-keepalive-on", "aa-keepalive on", "AA map keep-alive while the phone sends nothing: on (default)"),
    ("aa-keepalive-off", "aa-keepalive off", "AA map keep-alive: off (test only)")]
# (no WL buttons here since 2026-12-14: WL's diagnostics are on the WLTEST card, which owns WL on experimental units)


# main menu 4, in order: unsupported route guidance / Java files back to factory (features-reset), an earlier card's
# RG driver/reader and Java packages replaced by this card's (rg-update, java-update), the route guidance system (rg
# needs it), then every package except the optional sl (ui included: its page saves trial starts on the unit). Steps already done answer *_ALREADY_* and are skipped (shown as "(nothing to do, skipped)", not as PMCP_FAIL; A222), so the
# same button brings any earlier pmcp install to this card's set. The map (2) and Android Auto (3) are not touched.
FEATURE_NAMES = [("rg", "route guidance"), ("zoom", "zoom"), ("dn", "day/night"), ("np", "song title"), ("ui", "settings page")]
FEATURES_NOTE = "" if not UNSUPPORTED else 'echo "Not yet supported on this unit (%s), skipped: %s."\n' % (
    FW["id"], ", ".join(t for n, t in FEATURE_NAMES if n in UNSUPPORTED) or ", ".join(UNSUPPORTED))
FEATURES = ["features-reset"] + (["rg-update"] if "rg" in FW["packages"] else []) + ["java-update"] \
    + (["rg-system-on"] if "rg" in FW["packages"] else []) + ["java-on_" + n for n, _ in JAVA_PACKAGES if n not in ("sl", "wl")]


def menu_script(args, label):
    if args is None:
        return DIAG_SCRIPT
    if args is TIMELINE:
        return TIMELINE_SCRIPT
    if args is NAVDIAG:
        return NAVDIAG_SCRIPT
    if args is RGLAST:
        return RGLAST_SCRIPT
    if args is INSTALL_ALL:
        return INSTALL_ALL_SCRIPT % dict(label=label)
    if args is REINSTALL:
        return REINSTALL_SCRIPT % dict(label=label, variant=START_VARIANT)
    if args is FEATURES:
        return FEATURES_SCRIPT % dict(label=label, actions=" ".join(a if "_" in a else a + "_" for a in args), note=FEATURES_NOTE)
    return MENU_SCRIPT % dict(label=label, args=args)


def esd_block(version, top, feat, onoff, aa, exp):
    def kv(text):
        return ['keyValue', '    value   String sys 0x00000000 0', '    label   "%s"' % text, '    poll    0', '']
    def sc(name, label):
        return ['script', '    value   sys 1 0x0100 "%s/pmcp/menu/%s.sh"' % (MEDIA_ROOT, name), '    label   "%s"' % label, '']
    out = ['#' * 91, '#',
           '# GEM main -> %s: pmcp, CarPlay and Android Auto map on the AID (%s %s / %s), on the SD card only.' % (MIB_SCREEN, FW["car"], FW["id"], FW["cluster"]),
           '# The screen keeps the name and place of M.I.B. - More Incredible Bash (MIBonk & MIB-Wiki, GPL), whose menu',
           '# this card used to extend; none of M.I.B.\'s screens or files are on this card.',
           '#', '#' * 91, 'screen   %s main' % MIB_SCREEN, '']
    out += kv(version) + kv("Every button checks all files first and changes nothing on a mismatch. Photograph each result.")
    out += kv("1 removes any earlier install first (factory files back), then installs everything fresh. Then restart.")
    out += kv("Advanced: pmcp_advanced (below %d): diagnostics, saving logs, single features on/off, Android Auto details." % len(top))
    if WL_JOINT:
        out += kv("WL (below, after pmcp_advanced): the wireless CarPlay project's own buttons, %s." % WL_JOINT["version"])
    for n, _, l in top:
        out += sc(n, l)
    out += ['screen pmcp_advanced %s' % MIB_SCREEN, '']
    out += kv("1. diagnostics: status details, %schecks, CarPlay log, speed limit status, MOST bridge status, teardown shim off/on."
              % ("flags and settings, " if exp else ""))
    out += kv("2. features: route guidance system and single packages on/off.")
    out += kv("3. aa_advanced: Android Auto details and logs.")
    if exp:
        out += kv("4. experimental: map keyframe A/B, VW encoder MOST path, AA tests (experimental cards only).")
    out += ['screen diagnostics pmcp_advanced', '']
    for n, _, l in feat:
        out += sc(n, l)
    out += ['screen features pmcp_advanced', '']
    if NO_TRIAL:
        out += kv("A change stays at once (no trial, nothing to confirm). Then restart the unit.")
        out += kv("If something does not work: %s. Black screen: the rescue card." % BUTTON_NAMES["@@B_REMOVE@@"])
    else:
        out += kv("Press %s any time after a change (no test needed): then it stays." % BUTTON_NAMES["@@B_CONFIRM@@"])
        out += kv("Without Confirm only one trial start, then factory again (then: %s)." % BUTTON_NAMES["@@B_RETRY@@"])
        out += kv("Black screen: hold the volume knob ~10 s, the next start loads none of our JARs.")
    for n, _, l in onoff:
        out += sc(n, l)
    out += ['screen aa_advanced pmcp_advanced', '']
    if NO_TRIAL:
        out += kv("Android Auto: %s, then connect the phone (nothing to confirm)." % BUTTON_NAMES["@@B_AA@@"])
    else:
        out += kv("Android Auto: %s, then %s (no phone needed first)." % (BUTTON_NAMES["@@B_AA@@"], BUTTON_NAMES["@@B_CONFIRM@@"]))
    out += kv("VW arrows from Google Maps: rg (%s). Lost picture: AA status, then AA save log." % BUTTON_NAMES["@@B_FEAT@@"])
    for n, _, l in aa:
        out += sc(n, l)
    if exp:
        out += ['screen experimental pmcp_advanced', '']
        out += kv("Experimental card only. A release card has none of these buttons: before it, VW encoder: factory MOST path.")
        for n, _, l in exp:
            out += sc(n, l)
    if WL_JOINT:
        # the WL project's screen (wl-screen.json v1), rendered as WL's own esd_file() renders it; its buttons run the
        # card's wlcp/menu scripts. Header and place are ours: GEM main -> =>M.I.B.<= -> WL.
        out += wl_card_tree.render_screen(WL_JOINT["screen"], 'screen WL %s' % MIB_SCREEN)
    return "\r\n".join(out) + "\r\n"


def main():
    out = pathlib.Path(sys.argv[1])
    if out.exists():
        sys.exit("output exists: %s" % out)
    pm = out / "pmcp"
    (pm / "bin").mkdir(parents=True)
    (pm / "payload").mkdir()
    (out / "esd").mkdir()
    (pm / "menu").mkdir()

    stock = {k: read_pinned(p, h, s, k) for k, (p, h, s) in STOCK.items()}
    rows = []
    for key, (src, h, size, rel) in PAYLOAD.items():
        if h is None:
            h = TUNING_SHA[key[5:]]
        data = read_pinned(src, h, size, key)
        dst = pm / "payload" / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.write_bytes(data)
        rows.append((key, h, size, rel))

    if WL_BUNDLE and "JAR_wl" in PAYLOAD:
        # WL's NOTICE texts (for the wl JAR on every card); the rest of WL's sub-installer tree next to wlcp.sh only on a
        # card with WL_INSTALLER (wlcp.sh checks these itself)
        for p, data in sorted(WL_BUNDLE["files"].items()):
            if p.startswith("wlcp/") and p != "wlcp/wlcp.sh" and "WL_SH" in PAYLOAD:
                dst = pm / "payload" / p
            elif p.startswith("NOTICE/"):
                dst = pm / "notice/wl" / p[len("NOTICE/"):]
            else:
                continue
            if dst.exists():
                sys.exit("WL bundle file %s collides with a card file" % p)
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(data)

    if WL_JOINT:
        # the joint card: WL's tree next to pmcp/ (card root), byte for byte; WL's esd file is replaced by ours below
        assert MEDIA_ROOT == "/net/mmx/fs/sda0"
        for p, data in sorted(WL_JOINT["files"].items()):
            dst = out / p
            if dst.exists() or p.startswith(("pmcp/", "esd/")):
                sys.exit("WL card tree file %s collides with a card file" % p)
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(data)
        if out.joinpath("wlcp/wlcp.sh").read_bytes() != WL_BUNDLE["files"]["wlcp/wlcp.sh"]:
            sys.exit("joint card: wlcp/wlcp.sh is not the pinned bundle's")
    wl_card_sh = ""
    if WL_JOINT:
        _d = WL_JOINT["files"]["wlcp/wlcp.sh"]
        wl_card_sh = "%s %d wlcp/wlcp.sh" % (sha(_d), len(_d))

    # Java packages are loaded together (one -Xbootclasspath/p list): no two may replace the same class.
    owner = {}
    for key, (src, h, size, rel) in PAYLOAD.items():
        if key.startswith("JAR_"):
            import zipfile
            with zipfile.ZipFile(pm / "payload" / rel) as z:
                for n in z.namelist():
                    if n.endswith(".class"):
                        if n in owner:
                            sys.exit("class %s is in both %s and %s" % (n, owner[n], key))
                        owner[n] = key
    if {k for k in PAYLOAD if k.startswith("JAR_")} != {"JAR_" + n for n, _ in JAVA_PACKAGES}:
        sys.exit("JAVA_PACKAGES and JAR_* payload entries differ")
    # java-update relies on new file names: an earlier card's JAR file is never overwritten while its set is active.
    # A188: the file name carries the content (pmcp-<package>-<sha8>.jar), so new content always gets a new name and no
    # A251: the file name carries the content's date (pmcp-<package>-<YYYYMMDDHHMM>.jar). NavActiveIgnore.jar keeps its
    # stock-mod name (the file other NavActiveIgnore mods use); its content may not change under it.
    for k, (src, h, size, rel) in PAYLOAD.items():
        if not k.startswith("JAR_"):
            continue
        d = JAR_DATES.get(k[4:], "")
        if len(d) != 12 or not d.isdigit():
            sys.exit("%s: no content date YYYYMMDDHHMM in JAR_DATES" % k)
        want = "jars/NavActiveIgnore.jar" if k == "JAR_nai" else "jars/pmcp-%s-%s.jar" % (k[4:], d)
        if rel != want:
            sys.exit("%s: the unit file must be %s (got %s)" % (k, want, rel))
        if k == "JAR_nai" and h[:8] != "dbd031ec":
            sys.exit("JAR_nai: new content needs a new file name (NavActiveIgnore.jar is dbd031ec)")
    jar_dates = "\n".join("%s %s" % (k[4:], JAR_DATES[k[4:]]) for k in PAYLOAD if k.startswith("JAR_"))

    # CarPlay's flag descriptor (installer/cp_flags.py): carplaymaps/FLAGS on every card, read by the experimental
    # "Flags and settings (read-only)"; the version field is the card's base version (no build time: same content, same id)
    cp_flags_data = cp_flags.text(PMCP_BASE_VERSION, VARIANTS, START_VARIANT, IS_EXP)
    (pm / "payload/cp/FLAGS").parent.mkdir(parents=True, exist_ok=True)
    (pm / "payload/cp/FLAGS").write_bytes(cp_flags_data)
    rows.append(("CP_FLAGS", sha(cp_flags_data), len(cp_flags_data), "cp/FLAGS"))

    lsd_patched = patch_lsd(stock["LSD"])
    (pm / "payload/lsd/lsd.sh").parent.mkdir(parents=True, exist_ok=True)
    (pm / "payload/lsd/lsd.sh").write_bytes(lsd_patched)
    rows.append(("LSD_JAVA", sha(lsd_patched), len(lsd_patched), "lsd/lsd.sh"))
    if IS_EXP:
        # experimental cards (dm-path pmcp): the factory displaymanager.json with only the MOST encoder's device changed to
        # the link the lsd.sh block makes (one line, one byte longer: the rescue card tells the two apart by size)
        dm_pmcp = patch_dm_json(stock["DMJSON"])
        (pm / "payload/dm/displaymanager.json").parent.mkdir(parents=True, exist_ok=True)
        (pm / "payload/dm/displaymanager.json").write_bytes(dm_pmcp)
        rows.append(("DM_JSON", sha(dm_pmcp), len(dm_pmcp), "dm/displaymanager.json"))

    selftest = bytes(range(256)) * 3 + b"\n\n\0\r\nend-without-newline"
    (pm / "bin/selftest.bin").write_bytes(selftest)
    shutil.copyfile(HERE / "sd/pmcp/bin/sha256.awk", pm / "bin/sha256.awk")
    shutil.copyfile(HERE / "sd/pmcp/bin/diag.sh", pm / "bin/diag.sh")
    shutil.copyfile(HERE / "sd/pmcp/bin/timeline.sh", pm / "bin/timeline.sh")
    shutil.copyfile(HERE / "sd/pmcp/bin/navdiag.sh", pm / "bin/navdiag.sh")
    shutil.copyfile(HERE / "sd/pmcp/bin/rglast.sh", pm / "bin/rglast.sh")

    manifest = "\n".join("%s %s %d %s" % r for r in rows)
    # SHA-256 -> SHA-1 of the same bytes, for the unit's factory sha1sum (pmcp.sh hash_of/sha1_for)
    pairs = {sha(selftest): hashlib.sha1(selftest).hexdigest()}
    for data in stock.values():
        pairs[sha(data)] = hashlib.sha1(data).hexdigest()
    for h256, h1, _size in OLD_MATHSLS.values():   # recognition only (no payload file)
        pairs[h256] = h1
    for key, h, size, rel in rows:
        data = (pm / "payload" / rel).read_bytes()
        assert sha(data) == h and len(data) == size, key
        pairs[h] = hashlib.sha1(data).hexdigest()
    if WL_JOINT:   # pmcp.sh checks the card's wlcp/wlcp.sh with the unit's sha1sum before it runs it
        _d = WL_JOINT["files"]["wlcp/wlcp.sh"]
        pairs[sha(_d)] = hashlib.sha1(_d).hexdigest()
    hashmap = "\n".join("%s %s" % kv for kv in sorted(pairs.items()))
    # build id: payload manifest, installer template and the whole menu (labels and button scripts)
    menus = menu_entries()
    menu_text = esd_block("@@VERSION@@", *menus) + "".join(n + "\n" + menu_script(a, l) for scr in menus for n, a, l in scr)
    global PMCP_VERSION, PMCP_CONTENT_ID
    PMCP_CONTENT_ID = sha((manifest + "\n" + jar_dates + "\n"
                           + (("wl-bundle %s\n" % WL_BUNDLE_SHA) if WL_BUNDLE_SHA else "")
                           + (("wl-card %s\n" % sha(WL_JOINT["files"]["WLCP_CARD_MANIFEST.txt"])) if WL_JOINT else "")
                           + packages_text(PACKAGES, "@@CARD_VERSION@@") + "\n"
                           + template_for_id((HERE / "template/pmcp.sh.in").read_text())
                           + menu_text).encode())[:8]
    # the version the user sees (GEM, card name) is the local build time, e.g. 202611282146; PMCP_BUILD_STAMP sets it
    # (tests, a rebuild that must keep its name)
    stamp = os.environ.get("PMCP_BUILD_STAMP") or time.strftime("%Y%m%d%H%M")
    if len(stamp) != 12 or not stamp.isdigit():
        sys.exit("PMCP_BUILD_STAMP must be YYYYMMDDHHMM (12 digits), got %r" % stamp)
    PMCP_VERSION = PMCP_BASE_VERSION + "-" + stamp
    print("build %s (content id %s)" % (PMCP_VERSION, PMCP_CONTENT_ID))
    tpl = render_template((HERE / "template/pmcp.sh.in").read_text())
    # @@UNSUP_PKGS@@ only lives in the UNSUP block, which render_template keeps only for a profile with unsupported packages
    unsup_values = {"@@UNSUP_PKGS@@": " ".join(UNSUPPORTED)} if UNSUPPORTED else {}
    for k, v in {**unsup_values,
        "@@PMCP_VERSION@@": PMCP_VERSION, "@@MANIFEST@@": manifest, **BUTTON_NAMES,
        "@@PACKAGES@@": packages_text(PACKAGES, PMCP_VERSION), "@@NO_TRIAL@@": "1" if NO_TRIAL else "0",
        "@@WL_CARD_SH@@": wl_card_sh, "@@CR@@": "\r",
        "@@SELFTEST_SHA@@": sha(selftest), "@@SELFTEST_SIZE@@": str(len(selftest)),
        "@@HASHMAP@@": hashmap, "@@JAR_DATES@@": jar_dates,
        "@@STOCK_JXE_SIZE@@": str(FW["lsd_jxe"]["size"]), "@@PROFILE_ID@@": FW["id"], "@@PROFILE_CLUSTER@@": FW["cluster"],
        "@@STOCK_GAL_SHA@@": STOCK["GAL"][1], "@@STOCK_GAL_SIZE@@": str(STOCK["GAL"][2]),
        "@@STOCK_LSD_SHA@@": STOCK["LSD"][1], "@@STOCK_LSD_SIZE@@": str(STOCK["LSD"][2]),
        "@@STOCK_DIO_SHA@@": STOCK["DIO"][1], "@@STOCK_DIO_SIZE@@": str(STOCK["DIO"][2]),
        "@@STOCK_DRV_SHA@@": STOCK["IAP2DRV"][1], "@@STOCK_DRV_SIZE@@": str(STOCK["IAP2DRV"][2]),
        "@@STOCK_CFG_SHA@@": STOCK["IAP2CFG"][1], "@@STOCK_CFG_SIZE@@": str(STOCK["IAP2CFG"][2]),
        "@@STOCK_DMJ_SHA@@": STOCK["DMJSON"][1], "@@STOCK_DMJ_SIZE@@": str(STOCK["DMJSON"][2]),
        **{"@@OLD_MATHSLS_%s_SHA@@" % k: v[0] for k, v in OLD_MATHSLS.items()},
        **{"@@OLD_MATHSLS_%s_SIZE@@" % k: str(v[2]) for k, v in OLD_MATHSLS.items()},
    }.items():
        assert k in tpl, k
        tpl = tpl.replace(k, v)
    assert "@@" not in tpl
    (pm / "pmcp.sh").write_text(tpl)
    for name, args, label in [e for scr in menus for e in scr]:
        script = menu_script(args, label)
        (pm / "menu" / (name + ".sh")).write_text(script)
    (out / "esd/Launcher-sda0.esd").write_bytes(esd_block(PMCP_VERSION, *menus).encode("ascii"))

    lines = []
    for p in sorted(out.rglob("*")):
        if p.is_file():
            lines.append("%s  %8d  %s" % (sha(p.read_bytes()), p.stat().st_size, p.relative_to(out)))
    (out / "BUILD-MANIFEST.txt").write_text(PMCP_VERSION + "\n" + "\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
