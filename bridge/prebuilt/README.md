# Prebuilt MOST bridge binaries (QNX 6.5, armv7)

`installer/build_sd.py` takes these files only with the SHA-256 below, so `install.sh` needs no QNX toolchain.
Rebuild them with Docker (`bridge/build.sh OUTDIR`, image `qnx65-armv7-toolchain:8.5`); each build is made twice and
must give the same bytes (the script checks it).

| File | Built by | SHA-256 | Size |
|---|---|---|---|
| `altscreen-most-bridge` | `PMCP_MOST_LIB=1 bridge/build.sh OUTDIR` (pmcp-most stage 2: `src/pmcp_most_lib.c` on the Android Auto MOST output library `aa/most`, reader and writer threads at priority 14, rotated event file; A249: PTS slew down 2 ms per AU instead of the 100 ms jump, producer spacing for frames read together; 2026-11-28: `bridge.log` and `events.log` in the log root `/mnt/ota/pmcp/logs` with the log guard (`src/pmcp_log_guard.h`); was `70f18b16…`) | `5b952bdfc5c49a3fae4a32178c4f6371cd35a89e86214e6ccbfbbc4e0470e9f5` | 42068 |
| `pmcp-most-sup` | `PMCP_MOST_SUP=1 bridge/build.sh OUTDIR` (MOST supervisor v1, `src/pmcp_most_sup.c` + contract library; `ln` is `/bin/ln`, A247: ring made at start, `--boot` from lsd.sh; 2026-11-28: `sup.log` in the log root `/mnt/ota/pmcp/logs` (2 x 32 KB, log guard), new `diag.log` (2 x 32 KB: free space, free memory, pids every 30 s); was `fbc73f07…`) | `e02d6078aac486e407906e3c248459f3c2ccf6c546a06dccf3a11250538b323a` | 28472 |

Rebuilt from this tree on 2026-11-28 (two builds each, identical bytes). Not yet run in the car with these hashes; on
2026-11-22 the previous pair was rebuilt and reproduced. In the car (2026-11-22, A222) pmcp-most with
the supervisor ran CarPlay over the cable and over wireless (WL) with no dropped frames, and gave the MOST channel back
to the VW map after the phone left.
