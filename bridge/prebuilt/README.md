# Prebuilt MOST bridge binaries (QNX 6.5, armv7)

`installer/build_sd.py` takes these files only with the SHA-256 below, so `install.sh` needs no QNX toolchain.
Rebuild them with Docker (`bridge/build.sh OUTDIR`, image `qnx65-armv7-toolchain:8.5`); each build is made twice and
must give the same bytes (the script checks it).

| File | Built by | SHA-256 | Size |
|---|---|---|---|
| `altscreen-most-bridge` | `PMCP_MOST_LIB=1 bridge/build.sh OUTDIR` (pmcp-most stage 2: `src/pmcp_most_lib.c` on the Android Auto MOST output library `aa/most`, reader and writer threads at priority 14, rotated event file; A249: PTS slew down 2 ms per AU instead of the 100 ms jump, producer spacing for frames read together; 2026-11-28: `bridge.log` and `events.log` in the log root `/mnt/ota/pmcp/logs` with the log guard (`src/pmcp_log_guard.h`); 2026-11-29: session summary in the `exit` event of `events.log` (keys, duration, average fps, keyframe interval, late-AU and write counters) and a `summary` event every 10 min; was `5b952bdf…`) | `9459148f171e56e6b19406e08d6b1c13744a1c31d7540686447a195447c6bfca` | 43268 |
| `pmcp-most-sup` | `PMCP_MOST_SUP=1 bridge/build.sh OUTDIR` (MOST supervisor v1, `src/pmcp_most_sup.c` + contract library; `ln` is `/bin/ln`, A247: ring made at start, `--boot` from lsd.sh; 2026-11-28: `sup.log` in the log root `/mnt/ota/pmcp/logs` (2 x 32 KB, log guard), new `diag.log` (2 x 32 KB: free space, free memory, pids every 30 s); 2026-12-09: `/mnt/persist/pmcp/AID_MAP_OFF` read every 0.5 s (settings page switch "Navigation map on AID": no takeover, immediate giveback); was `e02d6078…`) | `687711e3ff012bd85287b4badb03846e303aadbb54c46b7822587ffe7476d021` | 28856 |

Rebuilt from this tree on 2026-11-28 (two builds each, identical bytes); `altscreen-most-bridge` rebuilt again on 2026-11-29
(two identical builds). Not yet run in the car with these hashes; on
2026-11-22 the previous pair was rebuilt and reproduced. In the car (2026-11-22, A222) pmcp-most with
the supervisor ran CarPlay over the cable and over wireless (WL) with no dropped frames, and gave the MOST channel back
to the VW map after the phone left.
