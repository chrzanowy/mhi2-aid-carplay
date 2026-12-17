# pmcp-teardown.so: let dio_manager end after the CarPlay cable is unplugged

<!-- SPDX-License-Identifier: GPL-3.0-or-later -->

A small preload for the factory `dio_manager` on the VW MHI2 MU1161 head unit (QNX 6.5, armv7). The pmcp-most
wrapper (`installer/pmcp-most/dio_manager.wrapper.sh`) loads it **first**, before `libcardshim.so`, `core.so` and
`libcarplay-security-bridge.so`.

## Why

After the cable is unplugged, the factory SmartPhoneIntegrator gives `dio_manager` 3 s (`stopTimeout`) to end.
Then it kills the process (TIMEOUT_SHUTDOWN, black screen, `smartphone_integrator_error_*` dump). The analysis is in
`passat-mhi2-carplay/build/upstream-check-20261213/DIO-MANAGER-LUKA.md` (Polish). In short:

- `core.so` is closed and comes from upstream. For the AID map stream (type 111) it creates a TCP listener. Then a
  detached thread (`passive_listener_thread`) takes a reference on the AirPlay session (`CFRetain`) and waits in
  `select()`: up to 180 s for `accept`, then up to 10 s for each frame.
- After the unplug no FIN/RST arrives, so the thread keeps the session for up to 10 s (180 s before `accept`).
  libairplay never finalizes the session in time, and `dio_manager` misses the stop timeout.
- `core.so`'s own `AirPlayReceiverSessionTearDown` calls the real teardown and never touches that socket.

## What it does

- `listen()` and `accept()` called **from core.so** record the returned socket in a small table (16 entries, one
  mutex). The caller is identified by `dladdr()` on the return address: the object's basename must be exactly
  `core.so`. Calls from anywhere else pass straight through.
- Locking: under the table lock there are only non-blocking calls (`getsockname`, `shutdown`). The loopback wake
  of a listener (below, up to 200 ms) runs after the lock is released, on the address read under the lock, so a
  `close()` in another thread never waits for it. A `fork()` child gets a fresh lock and an empty table
  (`pthread_atfork`). Known limit: a socket closed by a path that is not interposed (`close()` from inside libc,
  close-on-exec) stays in the table; when core.so's `listen`/`accept` returns the same number again, the new socket
  replaces that entry, otherwise a teardown may `shutdown()` a socket that reuses the number.
- `close()` from any caller removes the fd from the table under the lock, then calls the real `close`. A socket that
  later gets the same number is never touched. When the table is empty there is no lock and no allocation.
- `AirPlayReceiverSessionTearDown(session, request, reason, outDone)` (void; the same 4 arguments that `core.so`
  forwards) first calls the next definition, which is `core.so`'s, and that one calls libairplay's. When the
  teardown is final, it then calls `shutdown(fd, SHUT_RDWR)` on every recorded socket that is not done yet, and
  never `close`. "Final" uses the rule `core.so` itself uses: `outDone` is NULL or libairplay set it. A teardown of
  single streams leaves the map alone. The woken reader closes its fd and drops the session reference itself.
  Calling it twice, or with a NULL session, is harmless. If the next symbol is missing, it does nothing and logs
  `next-missing`.
- Listener fallback: the behaviour of `shutdown()` on a *listening* socket differs by stack. Linux wakes `select()`;
  macOS (XNU) does not (both seen in the host tests). QNX io-pkt (NetBSD stack) is **unverified**. So for a recorded
  listener the library also connects to the listener's own port on loopback and closes at once. With an unspecified
  address it tries 127.0.0.1, or `::1` and then 127.0.0.1 for IPv6. It waits at most 200 ms for each connect, without
  blocking. If the listener is still alive, `core.so` accepts, reads end of file, closes and releases the session.
  If `shutdown()` already killed it, the connect is refused and nothing happens. This path only runs while the
  iPhone has not yet connected to stream 111 (after `accept`, `core.so` closes its listener).
- The library does **not** define `AirPlayReceiverSessionSetup`. Its exports are `listen`, `accept`, `close` and
  `AirPlayReceiverSessionTearDown` (`-fvisibility=hidden`). NEEDED is `libc.so.3` only. The socket functions
  (libsocket on QNX) are looked up with `dlsym`.

Idea credit: luka-dev/mib2q-carplay-rgi, commit 04148b8 (GPL-3.0): `shutdown(fd, SHUT_RDWR)` without `close` on
teardown, under a lock. Their fix is for their own wireless screen reader. No code was copied: this is a different
layer and a different thread.

## Switching it off

- Create `/mnt/persist/pmcp/TEARDOWN_SHIM_OFF`. The wrapper then does not preload the library at all
  (`teardown-shim=off` in `launcher.log`). The library also checks the same file at its first
  listen/accept/teardown and passes everything through (second layer).
- No `pmcp-teardown.so` in `/mnt/app/carplaymaps`, or an empty one: the wrapper starts `dio_manager` exactly as
  before.
- Every card since 2.2.1 installs the shim (confirmed in the car 2026-12-17). Experimental cards also have two GEM buttons, "Teardown shim: off" and "Teardown shim: on" (`pmcp.sh teardown off|on`),
  that write or remove the flag file; from the next unit start. "Install all" and restore remove the flag with the
  rest of `/mnt/persist/pmcp`, so the shim is on again after them. Without the button: "Bridge: mathsls" and a restart of the unit (its wrapper
  never loads the shim) or restore.

## Log

One line per `AirPlayReceiverSessionTearDown` call goes to `/mnt/ota/pmcp/logs/dio-teardown.log`, and only when that
directory already exists (it is never created, and nothing is written to `/ramdisk`). The file is opened with
O_APPEND. Before a write that would take it past 16 KB, it is moved to `dio-teardown.log.1` (one copy). It is best
effort: errno is preserved and a failure never reaches the caller. Example:

    2026-12-13 21:54:37.953 pid=50 teardown action=shutdown n=1 listen=0 conn=1 woken=0 already=0 errors=0 tracked=1

`action` is one of: `shutdown`, `partial-skip` (single streams), `nothing-new` (an earlier teardown already handled
everything), `nothing-tracked`, `next-missing`.

For tests, `PMCP_TEARDOWN_OFF_FILE` and `PMCP_TEARDOWN_LOG_DIR` override the two paths.

## Prebuilt (what the cards carry)

`installer/build_sd.py` takes `prebuilt/pmcp-teardown.so` only with this SHA-256 (manifest key `PMCP_TEARDOWN`,
installed as `/mnt/app/carplaymaps/pmcp-teardown.so`, mode 644, with the pmcp-most bridge set), so `install.sh`
needs no QNX toolchain. **Experimental cards only** until it is confirmed in the car; release cards carry no file.

| File | Built by | SHA-256 | Size |
|---|---|---|---|
| `pmcp-teardown.so` | `dio-teardown/build.sh OUTDIR` (2026-12-16, two identical builds; review fixes: listener wake outside the table lock, fork child gets a fresh lock; was `6857c57e…`, 9472 B) | `997ca2cbe7d9eee77d03d90c943390d3701a93744a75aaf7bc04b2e06201c797` | 10156 |

Not yet run in the car.

## Build

    dio-teardown/build.sh OUTDIR

This builds in `qnx65-armv7-toolchain:8.5` (`--network=none`). It builds twice, requires identical output, strips, and
prints the size, sha256, NEEDED, exports and imports (`OUTDIR/pmcp-teardown.so.{imports,exports}.txt`).

## Tests (host, no card)

    dio-teardown/test/run_tests.sh          # PMCP_TD_NO_DOCKER=1: macOS/host unit tests only

1. `test/td_unit.c` exercises `src/td_core.c` with the host cc (macOS or Linux). It uses real loopback TCP sockets and
   threads that behave like `passive_listener_thread`. Cases: teardown during `select(10 s)` + `recv`; teardown
   before `accept` (shutdown only, reported for information, and with the loopback fallback); closed and reused fd
   numbers; caller recognition; double, NULL and partial teardowns; missing next symbol; full table; log format,
   rotation and missing directory.
2. `test/linux_tests.sh` runs in the same toolchain image with its native x86_64 gcc. It repeats the unit tests, then
   runs a real LD_PRELOAD interposition test: `pmcp-teardown.so:core.so`, where `core.so` is a fake built under
   exactly that name. The fake does listen/accept/select/recv like the real one, and its TearDown calls a fake
   libairplay. Modes: connected, listen, off switch, no next symbol, no log directory.

Not covered on the host: QNX's `dladdr`/`RTLD_NEXT` behaviour inside the real `dio_manager`, and io-pkt's answer to
`shutdown()` on a listening socket. Both need a car test, which `DIO-MANAGER-LUKA.md` section 3.3 describes (A/B/C
runs with `dio-exit.log` and `dio-teardown.log`).
