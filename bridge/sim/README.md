# fake-car: the simulated car for the MOST bridge

Plan and model: `passat-mhi2-carplay/docs/28-symulator-auta.md`.

One process (`fakecar.py`) plays the car. The real supervisor `pmcp-most-sup` and the real pmcp-most stage 2 bridge run
unchanged in it, built for the host. The car provides:

- the isoTX2 channel (`sim_mlb.c`: a unix-socket client that replaces `aa/most/test/host_mlb.c`; `aa/` is not changed);
- dmdt (`dmdt` -> `dmdt.req`);
- the factory VW encoder as an adversary;
- the phones;
- the AID screen.

Verdicts come only from what the car saw. Every run leaves `build/runs/<scenario>/blackbox.txt` (ordered channel, dmdt,
encoder, process and screen events) next to the programs' own logs in `ramdisk/`.

```
./run_sim.sh                 # all scenarios, 4 cars at a time (about 2.5 minutes; FAKECAR_JOBS=1 one after another, ~9 min)
./run_sim.sh boot-steal      # one scenario
FAKECAR_RECLAIM_US=0 ./run_sim.sh boot-steal      # bridge without reclaim: the gap check must fail
FAKECAR_AA_RECLAIM_S=0 ./run_sim.sh aa-steal       # feeder without reclaim: the picture check must fail
```

Scenarios:

| Area | Scenarios |
|---|---|
| CarPlay over the cable | session, zoom, intersection, boot-steal, replug, cp-reverse |
| CarPlay over Wi-Fi (WL contract files) | wl-session, wl-steal, wl-crash |
| Android Auto (the real aa-most-feeder, `aa/` compiled, never edited) | aa-session, aa-kill, aa-holds, cp-then-aa, aa-steal, aa-steal-late, aa-reverse, aa-silence, aa-silence-noka (control) |

`bridge/test/run_tests.sh` (no arguments) runs it as its last stage.

## Intersection matrix (car 2026-11-28, A251)

The car report: at a keyframe every 30 frames (kf30) big map motion (a large junction) showed artifacts on the AID that
kf5 did not show; zoom was already fixed (A249). One cell = keyframe rule x maxFPS x writer stall. The phone (the
synthetic producer) sends 4 s of normal frames, then 3 s of 40000-byte P frames at the stream's frame rate
(`--burst-delta`), IDRs of 50000 bytes; keyframe rules `--gop 5|10|30` or `--keyframe-ms 1000`.

```
./run_sim.sh intersection                    # default suite guard: kf5 and kf30 at 40 fps, no stall, PCR clock
FAKECAR_JOBS=2 ./run_sim.sh intersection-matrix   # all 16 cells (2.1 min); isx-<kf5|kf10|kf30|time1s>-fps<40|30>-<nostall|stall>
python3 -I isx_table.py build                 # table from build/isx-*.json
FAKECAR_JOBS=2 FAKECAR_PARAMS='{"isx_idr_on_request": -1}' ./run_sim.sh isx-kf30-fps40-nostall   # IDR request ignored
```

Model switches (all assumptions, defaults keep every other scenario unchanged):

| Parameter | Default | Meaning |
|---|---|---|
| `aid_stc` | `pcr` | AID clock locked to the last PCR (assumption A). `pll`: runs at 90 kHz wall time from the first PCR, pulled to the PCRs with `aid_pll_tau_s`; TS reaching the AID below line rate makes AUs late. The matrix decodes with both clocks at once. |
| `aid_pll_tau_s` | 2.0 | time constant of the `pll` pull (not measured; an error over 0.5 s re-locks) |
| `chan_stall_ms` | 12 | stall cells: every accepted block costs the writer 12 ms more (block time at line rate 7.8 ms), so the line rate is not met; `isx_stall_s` shortens the window (default the whole burst) |
| `aid_cpb_bytes` | 0 | AID coded picture buffer: an AU that does not fit next to the AUs still waiting for their PTS is dropped (0 = unlimited) |
| `isx_idr_on_request` | 1 | the producer answers the bridge's IDR request with the next frame; -1 = ignored (keyframes only by the kf rule) |

Results 2026-11-28 (bridge 70f18b16 source, cd61204):

- No stall, IDR request answered: every AU decoded with both clocks in all 8 cells. At 40 fps the bridge queue goes over
  its 2048-packet limit (queue_hi ~2260): 0-2 latency resets, 9-11 PTS rebases up, 68-89 slew steps. At 30 fps queue_hi
  ~300, no reset, no rebase.
- Writer stall over the whole burst: PCR clock sees nothing (it re-locks to every PCR). PLL clock: 22-28 late AUs,
  1.2-1.5 s broken picture in every keyframe rule (kf5 as bad as kf30: the lateness lasts the whole stall). A 0.3 s
  stall: 11-22 late AUs, 0.37-0.65 s broken at 40 fps, again kf5 like kf30. Not the car's pattern.
- AID buffer limit (no stall): 250 KB: one or two overflows; 150 KB: kf5 and kf10 break (0.4-0.6 s, the frequent 50 KB
  IDRs fill it), kf30 does not. The opposite of the car's pattern.
- IDR request ignored, no stall (3 runs): at 40 fps the latency reset makes the bridge wait for the next keyframe of
  the kf rule; the AID picture freezes kf30 357-399 ms (IDR wait 629-675 ms) against kf5 63-64 ms; time1s 55-62 ms
  (no reset in those runs, the queue stayed just under the limit); at 30 fps no reset, freeze 72 ms (two frame
  intervals) in every rule. **The only model that gives "visible at kf30, not at kf5", and it is gone at 30 fps — but as a
  frozen picture, not artifacts.** Artifacts would need the AID to mishandle the resume (discontinuity flag, PTS jump)
  or the IDR request not to reach the phone; neither is measured.

What would decide it in the car: the bridge's latency resets and IDR waits (`events.log`: latency-reset, idr-request,
idr-resume wait_ms) during a junction at kf30, and whether the force-IDR request file is answered by core.so / the
phone (time from idr-request to idr-resume). The synthetic frame sizes do not depend on the keyframe rule (a real
encoder spends its bit budget differently with a longer GOP) and the frames are not decoded (reference-frame use of a
long GOP is invisible here).
