# aa-most-feeder

[Polska wersja: README.pl.md](README.pl.md)

Android Auto video for the cluster, written to MOST by pmcp's own writer: MacsInSpace hook in `gal` -> this program ->
`aa/most/ts_mux.c` + `aa/most/most_writer.c` -> `/dev/mlb/isoTX2` -> MOST -> AID 791. No ring file and no bridge process
are involved. Background: `docs/11-ring-altscreen.md` (the CarPlay path this once copied), `docs/06-audyt.md` A63-A68.

## How it works

- The hook starts it instead of its own player (`GAL_PLAYER_PATH`), with the stream address in `argv[1]`
  (`tcp://127.0.0.1:12346`). The stream is raw Annex B without framing; frame boundaries come from a NAL parser (AUD/SPS/PPS/SEI
  or a slice with `first_mb_in_slice == 0`) and from a gap of `PMCP_AA_IDLE_MS` (default 8 ms) after the last bytes.
- `aa/most/ts_mux.c` muxes the frames into MPEG-TS byte for byte as the old bridge did (PIDs, PAT/PMT/PCR every 327
  packets, PCR from the packet count, PES layout, AUD and SPS/PPS before an IDR, 12032-byte blocks). Decisions that
  differ, as in harman-f's corrected bridge: whole AUs only, the first AU carries the discontinuity flag, and the PTS is
  set when the AU's first packet is built (lead over PCR ~100 ms, never negative).
- `aa/most/most_writer.c` opens `/dev/mlb/isoTX2` with the bridge's devctl sequence and writes whole blocks from a
  thread (EAGAIN: poll with a fall-back to 1 ms sleeps, or a blocking driver).
- Nothing is ever dropped and no IDR is ever waited for or requested. Backpressure goes to the phone through the ACK
  (`/tmp/gal_ack.sock`, 1 byte per frame): ACKs are held while more than `PMCP_AA_ACK_HIGH_PKTS` (1024) TS packets are
  queued, and released below `PMCP_AA_ACK_LOW_PKTS` (512).
- MOST takeover (only `PMCP_AA_MODE=most`, on the first IDR): the feeder waits while CarPlay's bridge holds MOST
  (`carplay-bridge.ready` plus a live `altscreen-most-bridge`, up to `PMCP_AA_CP_WAIT_MS`) and never takes it over;
  `dmdt dc 72`, `dmdt sc 4 72`, 500 ms. A guardian process, forked before the first dmdt, waits on a pipe from the
  feeder: when the feeder ends in any way (including SIGKILL from the hook after 300 ms), the guardian hands the VW map
  back (`dmdt dc 70 33`, `dmdt sc 4 70`; the feeder closes isoTX2 first). A write error, a short write or a stuck write
  gives MOST back at once; the session goes on as analysis.
- `analyze` mode (default) takes over nothing: it reads, acknowledges and once a second writes a summary to
  `PMCP_AA_STATUS` (`/ramdisk/pmcp-aa-feeder.txt`): SPS (profile, level, resolution), PPS (CABAC/CAVLC), IDR intervals,
  frame sizes, bitrate, ACK, and in `most` mode the line `MOST <state> AU=<n> SPS/PPS=<n> guardian=<pid> dmdt=a/b`.
  The file is overwritten, nothing grows.
- Settings: the hook starts the player with a fixed environment (only `IPL_CONFIG_DIR`, `LD_LIBRARY_PATH`, `PATH`), so on
  the unit the settings come from `PMCP_AA_CONF` (default `/mnt/app/carplaymaps/aa/feeder.conf`, written by `pmcp.sh
  aa-on`), only the timing and mode keys, never a path: `PMCP_AA_MODE`, `PMCP_AA_IDLE_MS`, `PMCP_AA_SETTLE_MS`,
  `PMCP_AA_SYNC_HOLD_MS` (start hold, 1500 in `feeder-gamma.conf`), `PMCP_AA_ACK_HIGH_PKTS`, `PMCP_AA_ACK_LOW_PKTS`,
  `PMCP_AA_QUEUE_KB` (8192), `PMCP_AA_MOST_WAIT` (`auto`|`poll`|`sleep`|`block`), `PMCP_AA_MOST_STALL_MS` (5000),
  `PMCP_AA_LEAD_MS` / `_MIN_MS` / `_MAX_MS` (100/50/130), `PMCP_AA_DISC_FIRST` (1) and the keys of the later versions
  below. Environment variables take precedence (host tests). Environment only: `PMCP_AA_MOST_DEV` (`/dev/mlb/isoTX2`).
  An old `PMCP_AA_OUTPUT` line is ignored and counted.
- History: v2-v10 sent the frames through a ring file and CarPlay's `altscreen-most-bridge` (with a byte budget, pacing and
  IDR requests); v11 added the direct output as an option, v14 made it the default, v24 removed the ring output.

## Version history

- v11: the direct output described above (an option next to the ring, `PMCP_AA_OUTPUT=direct`).
- v12 (after the car test A147): no v10 pacing in direct mode (it held frames up to 405 ms for
  nothing; the pacing is removed altogether in v24), and `PMCP_AA_MOST_SLEEP_US` (6500, 0 = v11's 1 ms steps): the first sleep after an accepted block
  waits out most of the ~7.9 ms the driver needs per 12032-byte block (v11 woke ~4 times per block).
- v13 (after the car test A152): the PTS lead is rebased down above 130 ms (`PMCP_AA_LEAD_MAX_MS`, was 200: the lead
  sat at ~150 ms); the start sync hold in direct mode was `PMCP_AA_DIRECT_SYNC_HOLD_MS` (1500; since v24
  `PMCP_AA_SYNC_HOLD_MS` is that hold, `feeder-gamma.conf` sets 1500); the MOST events also note phone gaps of 1.5 s or more and a 3 s
  stall with the ACK and queue state at that moment, and every ACK hold on/off; the full status of the last 3 sessions
  is kept as `<status>-prev1..3` (GEM "AA save log" copies them); the session line has the gaps and ACK counts.
- v15 (A165, after tomasz-twardzicki's MU1367 v1.5.1-e): while the radio boots, the factory video encoder takes isoTX2
  by itself and the next write fails (ENOMEM on MU1367). Direct used to give MOST back for the rest of the session. Now
  a write error or a 5 s refused block in the first `PMCP_AA_RECLAIM_S` of uptime (180, 0 = off) takes MOST back, at
  most `PMCP_AA_RECLAIM_MAX` times (3): dmdt release again, the same open and devctl sequence, the discontinuity flag
  on the next AU, then SPS/PPS and the last IDR again. The status line `most reclaim:` counts it.
- v16 (A203-AA): the user's "AA breaks when I shift into reverse". After tomasz-twardzicki's MU1367 v1.5.3 the
  main thread is raised to `PMCP_AA_PRIO` (14, 0 = off) at start, never lowered: the reverse camera drives the CPU to
  ~100% and the VW navigation threads run at 10, the priority the feeder inherited from gal. The MOST writer thread and the
  guardian inherit 14 (the ring output's bridge did too); the capture thread goes back to the old priority. Status line `priorytet:`.
  Also the MOST owner file (docs/23, isoTX2 arbitration step b): `/ramdisk/most-src/isotx2` (`PMCP_AA_OWNER`, environment
  only, `off` = none) is claimed with O_EXCL before dmdt, then names the guardian (it gives MOST back) and is removed after
  the restore. A live holder (CarPlay's bridge) is waited for and never taken over; a dead one is removed. Status line
  `wlasciciel isoTX2:`. Note: the logs of 9-14.11 show the phone itself slowing the cluster stream when the main screen
  leaves AA (feeder idle, queue 0, no ACK hold); the priority covers the CPU side only.
- v17 (A215-AA, car 2026-11-20): the AID lost the AA map and only a replug brought it back. Standing still the
  phone sends the cluster stream only when the picture changes (gaps of 5 s, at times 18 s); each time it was silent for
  ~18 s the cluster dropped the map and retried every 5 s (datapool 1110045 flipping) until frames flowed again, and no
  IDR came for minutes. Direct now inserts a "nothing changed" picture every `PMCP_AA_KEEPALIVE_MS` (1000, 0 = off; also
  in aa-extra.conf, GEM "AA map keep-alive", experimental cards) while the phone is silent, once the session's IDR went
  out (`h264_ka.c`): a P slice of P_Skip macroblocks only, deblocking off, a reference picture with the next frame_num
  and POC; the phone's later pictures get frame_num += k and POC lsb += 2k until its next IDR (fixed-width fields, the
  NAL is re-escaped). Needs one reference frame, CAVLC, frames, POC type 0 or 2 (the phone: 0, refs 1); otherwise none.
  No ACK for them. Status line `keepalive:`, the gap event adds `keepalive=N`. Tests: `test/run_ka_test.py` (a phone
  capture, ffmpeg: no decode error, every phone picture pixel-identical, every keep-alive = the picture before) and
  section 17 of `run_direct_test.py` (libx264 stream through the feeder and the simulated isoTX2).

- v18 (A235-AA, CP's car simulator, chaos seed 5, repeatable): a feeder killed in the first second of a session (after
  dmdt dc 72 + sc 4 72, before the device opened) left MOST released with nobody to give it back: the AID stayed black
  and the VW map came back only with the next session. The guardian was forked only after the release and its 500 ms.
  It is now forked right after the owner claim, before the first dmdt; it rewrites the owner file to its pid at once,
  so CarPlay sees a live holder. (The ring output then started its bridge only on a byte `G` sent after the 500 ms.) A failed release also ends through the guardian. Host
  test: `early-kill-direct` (SIGKILL right after `sc 4 72`: one restore, owner file and marker removed, no device;
  v17 fails it; the ring variant is gone with v24).
- v19 (A236-AA, A234-AA found in CP's car simulator): after a MOST reclaim (v15) the AUs already queued at the steal
  went out before SPS/PPS and the replayed last IDR, and the phone's later pictures refer to a newer picture than that
  IDR: the AID could show artifacts until the phone's next IDR (up to a minute and more). Now direct keeps every AU put
  into the TS queue since the last IDR, as it went out (keep-alive pictures and shifted pictures included; at most
  `PMCP_AA_RECLAIM_GOP_KB`, default 4096, 0 = the v15 way). On a reclaim the queue is flushed (`ts_mux_flush`), then
  SPS/PPS, the IDR and the whole chain after it are replayed at most `PMCP_AA_REPLAY_FPS` (default 60) pictures a second
  and only while the queue is below the ACK release mark; new phone frames join the record and follow in order, an IDR
  from the phone restarts it, the replay backlog counts for the ACK hold. The AID ends on exactly the phone's pictures.
  A full record (or none yet) falls back to the v15 way, counted. Status line `gop replay:`. Host test section 19
  (libx264, IDR every 90 pictures, a slow device, ENOMEM mid-stream; also with keep-alive pictures in the record): the
  video after the reopen starts with SPS/PPS + IDR, decodes on its own without one error and gives exactly the original
  pictures from that IDR; with the record off, 82 of 148 pictures differ from the phone's (v18 fails the section).
- v20 (A246-AA, A249-AA): every PTS is at least `PMCP_AA_PTS_MIN_STEP_MS` (default 2, 0 = one tick as before) after the
  previous one, and a rebase down of the lead stops there (`ts_mux_cfg_t.min_step_90k`, additive, default 0 for
  pmcp-most). The old jump gave the next AUs PTS one tick apart (car 27.11: 31 rebases down, 14 forced steps in 191 s);
  the AID drops such AUs and the picture stays broken until the next IDR (CP A249). CP's slew
  (`PMCP_AA_SLEW_DOWN_MS`, default 0 here) is not used: with MOST slower than the phone, 2 ms per AU cannot keep up and
  the lead ran away to 4.2 s in the host test. The reclaim record is 8192 KB by default (car 27.11: 4096 KB was full
  after ~105 s without an IDR) and only exists while a reclaim can come: not taken when the session starts after
  `PMCP_AA_RECLAIM_S` of uptime or with reclaims off, freed when the window ends or the last attempt was used (never
  during a replay). Host test section 20: PTS step >= 180 ticks and lead 50..132 ms on a slow device, a burst and a 2 s
  stall (controls with the step 0 give one-tick steps); record not taken / freed at the window end / freed after the
  last attempt.
- 202611282223 (v21, A253-AA): no behaviour change. Every status line, event and error text of the feeder, the keep-alive
  (`h264_ka.c`), the MOST writer (`aa/most/most_writer.c`, also used by pmcp-most) and the AA route guidance hook
  (`pmcp_rg.c`, in `libgal_hook.so`) is now English (project rule 2026-11-28: all code in English), e.g. `gop replay:`,
  `most reclaim: attempts= IDR_again=`, `keepalive: sent= errors=`, `RG AA: messages ... guiding=yes`. The version is a
  date (YYYYMMDDHHMM): the status header reads `PMCP AA FEEDER 202611282223 (v21) mode=...`; the old number stays in
  brackets.
- 202611282307 (v22, A254-AA, user 2026-11-28: no logs on /ramdisk): the log files go to `/mnt/ota/pmcp/logs/aa` (eMMC, only
  when `/mnt/ota/pmcp` exists; `PMCP_AA_LOGDIR`, environment only): `feeder-1..3.txt` = the status of the last three
  sessions (at most 8 KB each; saved when a session ends, or at the next start for a killed one; replaces
  `<status>-prev1..3`) and `sessions.txt` (at most 4 KB; was `/ramdisk/pmcp-aa-sessions.txt`). Nothing is written with
  less than 1 MB free there, and never from the per-second loop. The live status `/ramdisk/pmcp-aa-feeder.txt` and the
  exchange files stay. The gal wrapper puts the hook log there too (`gal-hook.log` + `.1`, 12 KB each; the hook writes
  it from its own thread once a second, so no GAL thread waits for the flash), and the rg raw dump is
  `rg-raw.txt` + `.1` (6 KB each). AA uses at most ~64 KB of the 512 KB log budget. The capture is at most 1 MB (was
  6 MB) and is written only whole, with 1 MB left free on `/mnt/persist`.
- 202612091900 (v23, A255-AA, user 2026-12-09 through CP, docs/32): the settings page switch "Navigation map on AID".
  `/mnt/persist/pmcp/AID_MAP_OFF` exists = Off (`PMCP_AA_MAPOFF_FILE`, environment only, `off` = never looked at). It is
  checked at the start and then at most every 500 ms from the main loop. Off at the start: MOST is not taken, the session
  runs as analysis (every frame ACKed). Off later: MOST goes back exactly as at a session end (queue drained up to 200 ms,
  writer stopped, isoTX2 closed, the guardian restores dmdt and removes the isotx2 file). On again: no
  IDR request (a focus cycle breaks the phone's session, A-AA11), so MOST is taken again by the normal path once a record
  holds a chain from an IDR (the reclaim record if it still exists, else one of `PMCP_AA_MAPON_GOP_KB`, default 8192, kept
  only until its replay is done; the wait can be up to the phone's IDR interval, 64 s to 5 min), and the chain is replayed
  after `PMCP_AA_SETTLE_MS`. Events `aid-map-off` /
  `aid-map-on`, status line `AID map switch:`. Host test section 21: Off at the start, Off mid-session, Off then On
  with and without a reclaim record, Off at the start then On; the video after the take starts with SPS/PPS + IDR and
  decodes to exactly the phone's pictures.

- 202612172300 (v24, user 2026-12-17, next RC): the direct output is the only one. Removed: the ring output
  (`/ramdisk/carplay-alt-ring.bin`, `altscreen-most-bridge` started by the guardian, the avcC/frame ring slots), the
  pacing (`PMCP_AA_PACE_*`), the ACK byte budget (`PMCP_AA_RATE_KBPS`, `PMCP_AA_BURST_KB`), the fresh-IDR K/C requests
  (`PMCP_AA_KF_*`), `PMCP_AA_OUTPUT` and the environment variables `PMCP_AA_RING`, `PMCP_AA_BRIDGE`, `PMCP_AA_KF_REQ`.
  A `PMCP_AA_OUTPUT` line left in `aa-extra.conf` or `feeder.conf` by an earlier card is ignored and counted: the
  status shows `output: direct (the only one; PMCP_AA_OUTPUT lines ignored=N)` when N > 0. `PMCP_AA_DIRECT_SYNC_HOLD_MS`
  is gone: `PMCP_AA_SYNC_HOLD_MS` is the start hold (`aa/unit/feeder-gamma.conf` sets 1500, so the timing is as in
  v14-v23). The status line is `MOST <state> AU=<n> SPS/PPS=<n> guardian=<pid> dmdt=a/b` (was `ring=`/`avcC=`); there
  are no `IDR requests`, `pacing` or `ring file` lines. The wait for CarPlay's bridge (`carplay-bridge.ready` and a live
  `altscreen-most-bridge`, which is CarPlay's pmcp-most) stays. Tests: `run_host_test.py` and the fake bridge were
  deleted; `run_direct_test.py` is the feeder test (292/0), its section 22 holds the old host cases that were not about
  the ring. This went together with removing mathsls's bridge and the AA output choice (GEM buttons "AA output",
  `pmcp.sh aa-output`, the settings-page row).

Capture: `PMCP_AA_CAPTURE_S=N` (default 0) records the phone's access units for N s to `PMCP_AA_CAPTURE_PATH` (environment only,
default `/mnt/persist/pmcp/aa-stream.h264`, at most 6 MB, Annex B with an AUD per AU, plus `.idx` with the times).
v12/v13: 8 MB (v13: 4 MB) stay free on the partition; if the whole capture does not fit it is cut at an AU boundary (at least 256 KB),
and the status shows errno, the free space and what was written.

## Build and test

```
aa/feeder/build.sh build/aa/feeder                                   # QNX 6.5 armv7, image qnx65-armv7-toolchain:8.5
S="aa/feeder/aa_most_feeder.c aa/feeder/h264_ka.c aa/most/ts_mux.c aa/most/most_writer.c"
cc -O2 -Wall -Wextra -Werror -std=gnu99 -pthread -o /tmp/pmcp-aa/feeder-host $S
cc -O2 -Wall -Wextra -Werror -std=gnu99 -pthread -DMOST_HOST_SIM -o /tmp/pmcp-aa/feeder-host-sim $S aa/most/test/host_mlb.c
python3 -I aa/feeder/test/run_direct_test.py /tmp/pmcp-aa/feeder-host-sim [bridge-stage0/golden]   # the feeder test
python3 -I aa/most/test/run_mux_test.py bridge-stage0/golden /tmp/pmcp-aa/mux   # ts_mux against the golden captures
```

`run_direct_test.py` is the feeder test (stubs for the hook and dmdt, simulated isoTX2). It simulates isoTX2 with bridge-stage0's `host_mlb.c` (rate, EAGAIN or blocking, short writes, stalls,
EIO, devctl statuses) and decodes the TS with bridge-stage0's `ts_analyse.py` (both copied to `aa/most/test/`;
`host_mlb.c` since v15 also takes `HOST_MLB_FAIL_ERRNO` / `HOST_MLB_FAIL_REPEAT` and appends on a reopen).

Its sections cover a full `most` session (dmdt order, TS decoded, continuous counters, increasing time, ACK per frame),
ACK holds, reclaim, GOP replay, keep-alive, PTS steps, the AID map switch and, in section 22, the former host cases
that were not about the ring: `analyze` mode (no dmdt, correct summary), the settings file (path keys ignored),
defaults, the wait for a previous guardian, the wait for CarPlay's bridge, and SIGKILL of the feeder mid-stream (the
guardian hands MOST back). Result at v24: 292 passed, 0 failed.

Installation on the unit: `aa/README.md` (`gal` wrapper, trial start, GEM buttons). None of this has been run
on the unit yet.
