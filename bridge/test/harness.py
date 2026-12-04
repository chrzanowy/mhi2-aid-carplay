#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""pmcp-most stage 1 host tests (run with python3 -I, called by run_tests.sh).

usage: harness.py BUILD_DIR TS_TOOLS_DIR [H264_CAPTURE|-] [only-test-name ...]

Every test runs the host bridge (ALTSCREEN_BRIDGE_FILE_OUTPUT, regular file instead of isoTX2) in its
own directory BUILD_DIR/runs/<test>/ with the ring, force-IDR marker, contract directory, log and fake
dmdt redirected there by environment variables (see shim/host_shim.h and src/pmcp_most.h).
"""
import hashlib, json, os, re, signal, subprocess, sys, time

BUILD, TOOLS = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
H264 = sys.argv[3] if len(sys.argv) > 3 and sys.argv[3] != '-' else None
ONLY = set(sys.argv[4:])
HERE = os.path.dirname(os.path.abspath(__file__))
PRODUCER = os.path.join(BUILD, 'producer')
BRIDGE = os.path.join(BUILD, os.environ.get('PMCP_TEST_BRIDGE', 'bridge-host'))   # stage 2: bridge-host-lib
BRIDGE_UP = os.path.join(BUILD, 'bridge-host-upstream')
BRIDGE_ENOMEM = os.path.join(BUILD, 'bridge-host-enomem')
BRIDGE_SLOW = os.path.join(BUILD, 'bridge-host-slow')
BRIDGE_SLOW_OLD = os.path.join(BUILD, 'bridge-host-slow-old')
BRIDGE_EV = os.path.join(BUILD, 'bridge-host-events')   # events limit 1024 B, status pid 2147483647
FAKE_DMDT = os.path.join(HERE, 'fake_dmdt.sh')
LOG_LIMIT = 64 * 1024
STATUS_KEYS = ['v', 'ready', 'pid', 'owner_gen', 'ring_gen', 'seq', 'frames', 'drops', 'overruns',
               'latency_resets', 'age_ms', 'queue_pkts', 'queue_hi', 'reclaims', 'most_errno', 'up_ms']

results = []


def check(name, cond, detail=''):
    results.append((name, bool(cond)))
    print(('ok     ' if cond else 'FAILED ') + name + (f'  [{detail}]' if detail and not cond else ''),
          flush=True)
    return bool(cond)


class Run:
    def __init__(self, name, bridge=BRIDGE, env=None, log='pmcp'):
        self.name = name
        self.dir = os.path.join(BUILD, 'runs', name)
        subprocess.run(['rm', '-rf', self.dir], check=True)
        os.makedirs(os.path.join(self.dir, 'input'))
        self.src_dir = os.path.join(self.dir, 'most-src')
        os.makedirs(self.src_dir)
        self.ring = os.path.join(self.dir, 'ring.bin')
        self.idr = os.path.join(self.dir, 'force-idr.request')
        self.log = os.path.join(self.dir, 'pmcp-most', 'bridge.log')
        self.stderr_path = os.path.join(self.dir, 'bridge.stderr')
        self.dmdt_log = os.path.join(self.dir, 'dmdt.log')
        self.env = dict(os.environ, HOST_RING_PATH=self.ring, HOST_IDR_PATH=self.idr,
                        HOST_CACHE_LOCK=os.path.join(self.dir, 'cache.lock'),
                        HOST_INTRO_ONCE_PATH=os.path.join(self.dir, 'intro-played'),
                        HOST_DMDT_PATH=FAKE_DMDT, FAKE_DMDT_LOG=self.dmdt_log,
                        PMCP_MOST_LOG=self.log, PMCP_MOST_SRC_DIR=self.src_dir)
        self.env.pop('CARPLAY_CLUSTER_INTRO', None)
        if env: self.env.update(env)
        self.bridge_bin = bridge
        self.log_kind = log   # 'pmcp': our log file; 'stderr': upstream build

    def start(self):
        self.err = open(self.stderr_path, 'w')
        self.t_start = time.monotonic()
        self.p = subprocess.Popen([self.bridge_bin, os.path.join(self.dir, 'mlb.ts')], env=self.env,
                                  stdout=self.err, stderr=subprocess.STDOUT)
        return self

    def produce(self, *args, wait=True):
        cmd = [PRODUCER, '--ring', self.ring, '--idr', self.idr, '--out', os.path.join(self.dir, 'input')]
        cmd += [str(a) for a in args]
        self.prod = subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True)
        if wait:
            self.prod.wait(timeout=120)
        return self.prod

    def stop(self, timeout=10):
        if self.p.poll() is None:
            self.p.send_signal(signal.SIGTERM)
        try:
            self.p.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            self.p.kill(); self.p.wait()
        self.err.close()
        return self.p.returncode

    def logtext(self):
        path = self.log if self.log_kind == 'pmcp' else self.stderr_path
        text = ''
        for p in (path + '.1', path):
            if os.path.exists(p):
                text += open(p, errors='replace').read()
        return text

    def frames_manifest(self):
        """frames.raw.jsonl + input.avcc -> input/frames.jsonl as ts_analyse.py expects."""
        inp = os.path.join(self.dir, 'input')
        data = open(os.path.join(inp, 'input.avcc'), 'rb').read()
        out = []
        for line in open(os.path.join(inp, 'frames.raw.jsonl')):
            r = json.loads(line)
            if 'avcc_off' in r:
                r['avcc_sha256'] = hashlib.sha256(data[r['avcc_off']:r['avcc_off'] + r['avcc_bytes']]).hexdigest()
            out.append(r)
        with open(os.path.join(inp, 'frames.jsonl'), 'w') as f:
            for r in out: f.write(json.dumps(r) + '\n')
        return out

    def analyse(self):
        self.frames_manifest()
        stderr = self.log if self.log_kind == 'pmcp' else self.stderr_path
        # ts_analyse reads one stderr file: give it the whole log (rotated part first)
        merged = os.path.join(self.dir, 'bridge.events')
        with open(merged, 'w') as f: f.write(self.logtext())
        r = subprocess.run([sys.executable, '-I', os.path.join(TOOLS, 'ts_analyse.py'), self.dir,
                            '--stderr', merged], capture_output=True, text=True)
        norm = json.load(open(os.path.join(self.dir, 'norm.json'))) if os.path.exists(
            os.path.join(self.dir, 'norm.json')) else None
        return r.returncode, r.stdout + r.stderr, norm

    def status(self):
        try:
            return open(os.path.join(self.src_dir, 'consumer')).read()
        except FileNotFoundError:
            return None

    def cleanup(self):
        if os.path.exists(self.ring): os.unlink(self.ring)


def parse_status(line):
    pairs = [tok.split('=', 1) for tok in line.strip().split(' ')]
    return [k for k, _ in pairs], {k: v for k, v in pairs}


def wait_ring(run, timeout=5.0):
    t = time.monotonic()
    while time.monotonic() - t < timeout:
        if os.path.exists(run.ring) and os.path.getsize(run.ring) == 0x1000710: return True
        time.sleep(0.02)
    return False


def log_sizes_ok(run):
    for p in (run.log, run.log + '.1'):
        if os.path.exists(p) and os.path.getsize(p) > LOG_LIMIT: return False
    return not os.path.exists(run.log + '.2')


# ------------------------------------------------------------------ tests
def test_steady(name='steady', h264=None, frames=150):
    r = Run(name).start()
    samples = []
    args = ['--frames', frames] + (['--h264', h264] if h264 else [])
    prod = r.produce(*args, wait=False)
    while prod.poll() is None:
        s = r.status()
        if s: samples.append((time.monotonic(), s))
        time.sleep(0.1)
    time.sleep(0.6)   # let the writer drain the queue
    alive = r.p.poll() is None
    rc = r.stop()
    code, out, norm = r.analyse()
    check(f'{name}: bridge keeps running without contract files (upstream behaviour)', alive)
    check(f'{name}: exit status 0 after SIGTERM', rc == 0, rc)
    check(f'{name}: ts_analyse format checks pass', code == 0, out[-600:])
    nin = norm['input_frames'] if norm else -1
    check(f'{name}: every input frame out, no drops', norm and not norm['missing_frame_nos'] and
          norm['output_aus'] == nin and nin > 0, f"in={nin} out={norm and norm['output_aus']} "
          f"missing={norm and norm['missing_frame_nos'][:10]}")
    check(f'{name}: log within 64 KB, no second rotation', log_sizes_ok(r))
    r.cleanup()
    return r, samples, norm


def test_status(r, samples):
    name = 'status'
    lines = [s for _, s in samples]
    ok_keys = all(parse_status(s)[0] == STATUS_KEYS for s in lines) and lines
    check(f'{name}: consumer file has exactly the contract v0.2 keys in order', ok_keys,
          lines[:1])
    check(f'{name}: one line, <= 255 bytes, ends with newline',
          lines and all(len(s.encode()) <= 255 and s.endswith('\n') and s.count('\n') == 1 for s in lines))
    vals = [parse_status(s)[1] for s in lines]
    check(f'{name}: pid is the bridge pid', vals and all(v['pid'] == str(r.p.pid) for v in vals))
    check(f'{name}: ready=1 while streaming', any(v['ready'] == '1' for v in vals))
    ups = sorted({int(v['up_ms']) for v in vals})
    steps = [b - a for a, b in zip(ups, ups[1:])]
    check(f'{name}: refreshed every 1000 +- 100 ms', len(steps) >= 3 and all(900 <= s <= 1100 for s in steps),
          steps)
    fr = [int(v['frames']) for v in vals]
    check(f'{name}: frames counter grows', fr and fr[-1] > fr[0], fr[:3] + fr[-3:])
    final = r.status()
    check(f'{name}: ready=0 written on exit', final and parse_status(final)[1].get('ready') == '0', final)
    leftovers = [f for f in os.listdir(r.src_dir) if '.tmp.' in f]
    check(f'{name}: no temporary files left', not leftovers, leftovers)


def test_upstream_parity():
    """Same deterministic input through the unmodified upstream bridge and ours: identical TS."""
    up = Run('parity-upstream', bridge=BRIDGE_UP, log='stderr').start()
    up.produce('--frames', 120); time.sleep(0.6); up.stop()
    c1, out1, _ = up.analyse(); up.cleanup()
    ours = Run('parity-pmcp').start()
    ours.produce('--frames', 120); time.sleep(0.6); ours.stop()
    c2, out2, _ = ours.analyse(); ours.cleanup()
    check('parity: upstream run passes ts_analyse', c1 == 0, out1[-400:])
    r = subprocess.run([sys.executable, '-I', os.path.join(TOOLS, 'ts_compare.py'), up.dir, ours.dir,
                        '--mode', 'cp'], capture_output=True, text=True)
    check('parity: ts_compare --mode cp upstream vs pmcp = SAME (no owner file: no gate)',
          r.returncode == 0 and 'SAME' in r.stdout, r.stdout[-600:])
    check('parity: no owner file, no gate lines in the log', 'owner-cut' not in ours.logtext() and
          'gate-' not in ours.logtext())
    with open(os.path.join(BUILD, 'runs', 'parity-compare.txt'), 'w') as f: f.write(r.stdout)


def test_force_idr():
    r = Run('force-idr').start()
    r.produce('--frames', 150, '--burst-at', 40, '--burst-count', 12, '--burst-size', 100000,
              '--idr-on-request', 1)
    time.sleep(0.8)
    rc = r.stop()
    code, out, norm = r.analyse()
    log = r.logtext()
    frames = [json.loads(l) for l in open(os.path.join(r.dir, 'input', 'frames.raw.jsonl'))]
    reqs = [f for f in frames if f.get('event') == 'idr-request']
    forced = [f for f in frames if f.get('forced_idr')]
    check('force-idr: backlog overflow -> latency-reset', 'bridge: latency-reset' in log)
    check('force-idr: marker created (latency-request-idr status=0)',
          re.search(r'latency-request-idr .*status=0', log) is not None)
    check('force-idr: producer saw the marker and sent an IDR', reqs and forced, f'{len(reqs)} {len(forced)}')
    check('force-idr: bridge resumed on the keyframe (latency-resume-idr)', 'latency-resume-idr' in log)
    check('force-idr: ts_analyse format checks pass', code == 0, out[-600:])
    runs = norm['drop_runs'] if norm else []
    check('force-idr: every drop run ends on an IDR, frames flow after it',
          runs and all(x['resumed_with_idr'] for x in runs) and norm['output_aus'] > 60,
          runs)
    st = parse_status(r.status() or '')[1]
    check('force-idr: consumer latency_resets >= 1', int(st.get('latency_resets', 0)) >= 1, st)
    check('force-idr: exit 0', rc == 0, rc)
    ev = events_of(r)
    i_reset = ev_index(ev, r'latency-reset seq=\d+ queued=\d+ discarded=\d+ ')
    i_req = ev_index(ev[i_reset:], r'idr-request seq=\d+ status=0') + i_reset if i_reset < len(ev) else 10 ** 6
    i_res = ev_index(ev[i_req:], r'idr-resume seq=\d+ wait_ms=\d+') + i_req if i_req < len(ev) else 10 ** 6
    check('force-idr: events latency-reset (queued=, discarded=), then idr-request, then idr-resume',
          i_reset < i_req < i_res < len(ev), ev[:12])
    r.cleanup()


def test_slow_recovery():
    """diasdio's fix: under intermittent slow MOST writes (> 30 ms) the IDR request after a latency reset
    is still made. Every 4th write is slow, so a streak of 8 fast writes never happens."""
    def run(name, binary):
        r = Run(name, bridge=binary).start()
        r.produce('--frames', 150, '--burst-at', 40, '--burst-count', 12, '--burst-size', 100000,
                  '--idr-on-request', 1)
        time.sleep(0.8)
        rc = r.stop()
        code, out, norm = r.analyse()
        return r, rc, code, out, norm, r.logtext()
    r, rc, code, out, norm, log = run('slow-recovery', BRIDGE_SLOW)
    reset = log.find('bridge: latency-reset')
    m = re.search(r'latency-request-idr sequence=\d+ status=0 wait_us=(\d+) blocks=\d+ streak=(\d+)', log[reset:]) \
        if reset >= 0 else None
    wait = int(m.group(1)) if m else None
    print(f'info   slow-recovery: IDR requested {wait} us after the latency reset', flush=True)
    check('slow-recovery: writes over 30 ms happened (write_us_max), latency-reset', 'bridge: latency-reset' in log and
          any(int(x) > 30000 for x in re.findall(r'write_us_max=(\d+)', log)))
    check('slow-recovery: IDR requested within 500 ms of the reset', wait is not None and wait <= 500000, wait)
    check('slow-recovery: resumed on the IDR (latency-resume-idr), every drop run ends on an IDR',
          'latency-resume-idr' in log[reset:] and norm and norm['drop_runs'] and
          all(x['resumed_with_idr'] for x in norm['drop_runs']) and norm['output_aus'] > 60,
          norm and norm['drop_runs'])
    check('slow-recovery: ts_analyse format checks pass, exit 0', code == 0 and rc == 0, out[-400:])
    r.cleanup()
    # control: the upstream rule (8 fast writes in a row) never requests the IDR here
    r, rc, code, out, norm, log = run('slow-recovery-old-rule', BRIDGE_SLOW_OLD)
    check('slow-recovery: control, old rule (streak 8) never requests the IDR under the same load',
          'bridge: latency-reset' in log and 'latency-request-idr' not in log)
    r.cleanup()

# Stage 2 (bridge-host-lib): the MOST failure comes from the simulated isoTX2 (aa/most/test/host_mlb.c), the same
# schedule as the stage 1 hook: ENOMEM at write 101, again every 60 writes.
LIB = os.path.basename(BRIDGE) == 'bridge-host-lib'
ENOMEM_ENV = dict(HOST_MLB_FAIL_AT_BLOCK='100', HOST_MLB_FAIL_ERRNO='12', HOST_MLB_FAIL_REPEAT='60') if LIB else {}


def test_enomem():
    r = Run('enomem', bridge=BRIDGE if LIB else BRIDGE_ENOMEM,
            env=dict(HOST_RECLAIM_WINDOW_US='600000000', **ENOMEM_ENV)).start()
    prod = r.produce('--frames', 400, '--idr-on-request', 1, wait=False)
    try:
        r.p.wait(timeout=20)
    except subprocess.TimeoutExpired:
        pass
    exited = r.p.poll() is not None
    prod.kill(); prod.wait()
    rc = r.stop()
    log = r.logtext()
    calls = open(r.dmdt_log).read().splitlines() if os.path.exists(r.dmdt_log) else []
    check('enomem: dmdt called as dc 72, sc 4 72, three times', calls == ['dc 72', 'sc 4 72'] * 3, calls)
    check('enomem: three reclaim attempts with dmdt=0/0 and reopen=ok',
          len(re.findall(r'most-reclaim attempt=\d+ uptime_ms=\d+ dmdt=0/0', log)) == 3 and
          len(re.findall(r'most-reclaim attempt=\d+ reopen=ok', log)) == 3)
    check('enomem: picture resynced after a reclaim (most-reclaim-resync, then latency-resume-idr)',
          'most-reclaim-resync' in log and 'latency-resume-idr' in log[log.find('most-reclaim-resync'):])
    check('enomem: fourth ENOMEM not attempted (max 3), bridge exits by itself',
          'most-reclaim not-attempted reclaims=3 max=3' in log and exited and rc == 0, f'exited={exited} rc={rc}')
    st = parse_status(r.status() or '')[1]
    check('enomem: consumer reclaims=3, most_errno=ENOMEM, ready=0',
          st.get('reclaims') == '3' and st.get('most_errno') == '12' and st.get('ready') == '0', st)
    ev = events_of(r)
    errs = [e for e in ev if ' most-error ' in e]
    check('enomem: events: four most-error errno=12, reclaim attempt=1..3 reopen=ok, reclaim-not-attempted, exit',
          len(errs) == 4 and all('errno=12' in e for e in errs) and
          [re.search(r'reclaim attempt=(\d+) dmdt=0/0 reopen=ok', e).group(1) for e in ev
           if re.search(r'reclaim attempt=\d+ dmdt=0/0 reopen=ok', e)] == ['1', '2', '3'] and
          any('reclaim-not-attempted reclaims=3' in e for e in ev) and
          re.search(r' exit result=0 .*reclaims=3 .*most_errno=12', ev[-1] if ev else '') is not None, ev)
    r.cleanup()

    w = Run('enomem-window', bridge=BRIDGE if LIB else BRIDGE_ENOMEM,
            env=dict(HOST_RECLAIM_WINDOW_US='0', **ENOMEM_ENV)).start()
    prod = w.produce('--frames', 200, wait=False)
    try:
        w.p.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass
    exited = w.p.poll() is not None
    prod.kill(); prod.wait(); w.stop()
    log = w.logtext()
    check('enomem-window: outside the window no dmdt call, not attempted, exit',
          not os.path.exists(w.dmdt_log) and 'most-reclaim not-attempted reclaims=0' in log and exited)
    w.cleanup()


def test_late_aus():
    """A251: late AUs at the AID (estimate in aa/most most_writer). Steady line rate: none late; a 300 ms MOST stall
    (the FIFO stops draining, the AID clock goes on) makes AUs whose lead is under the lag late."""
    if not LIB:
        print('skip   late-aus: stage 2 (bridge-host-lib) only')
        return
    def run(name, env):
        r = Run(name, env=env).start()
        r.produce('--frames', 200, '--idr-on-request', 1)
        time.sleep(0.6)
        r.stop()
        log = r.logtext()
        last = re.findall(r'aus_late=(\d+) aus_tight=(\d+) lag_ms=\d+ lag_ms_max=(\d+) pts_gap_small=(\d+)', log)
        return r, log, last[-1] if last else None
    r, log, m = run('late-steady', {})
    print(f'info   late-steady: aus_late/tight/lag_ms_max/gap_small = {m}', flush=True)
    check('late-aus: steady line rate: metrics line has the counters, aus_late=0, lag_ms_max < 50',
          m is not None and m[0] == '0' and int(m[2]) < 50, m)
    check('late-aus: steady: no late-aus event', not any('late-aus' in e for e in events_of(r)))
    r.cleanup()
    r, log, m = run('late-stall', dict(HOST_MLB_STALL_AT_BLOCK='150', HOST_MLB_STALL_MS='300'))
    print(f'info   late-stall: aus_late/tight/lag_ms_max/gap_small = {m}', flush=True)
    check('late-aus: 300 ms MOST stall: aus_late > 0, lag_ms_max >= 250', m is not None and int(m[0]) > 0 and
          int(m[2]) >= 250, m)
    ev = [e for e in events_of(r) if 'late-aus' in e]
    check('late-aus: stall: late-aus event in events.log', len(ev) >= 1 and re.search(r'late=[1-9]', ev[0]) is not None, ev)
    ex = summary_ok(events_of(r)[-1] if events_of(r) else '')
    check('late-aus: stall: exit event summary aus_late = the last metrics aus_late (> 0)',
          ex is not None and m is not None and ex['aus_late'] == int(m[0]) > 0, (ex, m))
    r.cleanup()


SUMMARY_RE = re.compile(r'keys=(\d+) dur_ms=(\d+) fps=(\d+)\.(\d) key_int=(\d+)\.(\d) aus_late=(\d+) aus_tight=(\d+) '
                        r'lag_ms_max=(\d+) pts_gap_small=(\d+) write_us_max=(\d+) slow_writes=(\d+)$')


def summary_ok(line):
    """The session summary fields at the end of an exit/summary event, consistent with its frames= (2026-11-29):
    fps = frames * 1000 / dur_ms and key_int = frames / keys, both truncated to one decimal."""
    s = SUMMARY_RE.search(line or '')
    f = re.search(r' frames=(\d+) ', line or '')
    if not s or not f:
        return None
    frames = int(f.group(1))
    keys, dur = int(s.group(1)), int(s.group(2))
    fps10, kint10 = int(s.group(3)) * 10 + int(s.group(4)), int(s.group(5)) * 10 + int(s.group(6))
    if dur == 0 or fps10 != frames * 10000 // dur or kint10 != (frames * 10 // keys if keys else 0):
        return None
    return dict(frames=frames, keys=keys, dur_ms=dur, fps10=fps10, kint10=kint10, aus_late=int(s.group(7)),
                write_us_max=int(s.group(11)), slow_writes=int(s.group(12)))


def test_summary():
    """Session summary (2026-11-29): the exit event carries keys, duration, average fps, keyframe interval and the
    late-AU/write counters; a summary event repeats them periodically (10 min, here 1 s by PMCP_MOST_SUMMARY_MS)."""
    if not LIB:
        print('skip   summary: stage 2 (bridge-host-lib) only')
        return
    r = Run('summary', env=dict(PMCP_MOST_SUMMARY_MS='1000')).start()
    r.produce('--frames', 150, '--gop', 10)
    time.sleep(1.2)
    rc = r.stop()
    ev = events_of(r)
    ex = summary_ok(ev[-1] if ev and ' exit ' in ev[-1] else '')
    print(f'info   summary: exit {ex}', flush=True)
    check('summary: exit event has the session summary, fps = frames*1000/dur_ms and key_int = frames/keys',
          ex is not None, ev[-1:])
    head = EV_HEAD.match(ev[-1]) if ev else None
    # 15 IDRs of --gop 10, plus any the bridge asked for (the start IDR request): key_int 8.8..10.0
    check('summary: exit: 150 frames, 15..17 keys, key_int 8.8..10.0, dur_ms ~ the run time (up_ms), fps 15..40, '
          'write_us_max > 0', ex and ex['frames'] == 150 and 15 <= ex['keys'] <= 17 and 88 <= ex['kint10'] <= 100 and
          head and
          abs(int(head.group(2)) - ex['dur_ms']) <= 100 and 150 <= ex['fps10'] <= 400 and ex['write_us_max'] > 0,
          (ex, ev[-1:]))
    sums = [e for e in ev if ' summary ' in e]
    check('summary: periodic summary events (>= 4 in ~6 s at 1 s), each consistent, up to 150 frames',
          len(sums) >= 4 and all(summary_ok(e) for e in sums) and
          [summary_ok(e)['frames'] for e in sums] == sorted(summary_ok(e)['frames'] for e in sums) and
          summary_ok(sums[-1])['frames'] == 150, sums[-2:])
    check('summary: every event line <= 400 bytes', all(len(e.encode()) <= 400 for e in ev),
          max((len(e) for e in ev), default=0))
    check('summary: exit 0', rc == 0, rc)
    r.cleanup()
    r = Run('summary-default').start()
    r.produce('--frames', 30)
    r.stop()
    ev = events_of(r)
    check('summary: default period 10 min: no summary event in a short run, exit has the summary',
          not any(' summary ' in e for e in ev) and ev and summary_ok(ev[-1]) is not None, ev[-1:])
    r.cleanup()


def write_contract(dirname, name, line):
    tmp = os.path.join(dirname, f'{name}.tmp.{os.getpid()}')
    with open(tmp, 'w') as f: f.write(line)
    os.rename(tmp, os.path.join(dirname, name))


def test_session_stop():
    r = Run('session-stop').start()
    prod = r.produce('--frames', 600, '--session-dir', r.src_dir, '--src', 'wired', '--gen', 7,
                     '--stop-after', 60, '--stop-hold-ms', 4000, wait=False)
    line = prod.stdout.readline()
    t_stop = time.monotonic()
    try:
        r.p.wait(timeout=5)
    except subprocess.TimeoutExpired:
        pass
    t_exit = time.monotonic()
    exited = r.p.poll() is not None
    prod.kill(); prod.wait()
    rc = r.stop()
    log = r.logtext()
    dt = t_exit - t_stop
    print(f'info   session-stop: bridge exit {dt * 1000:.0f} ms after state=stop', flush=True)
    check('session-stop: producer wrote state=stop', line.strip() == 'STOP', line)
    check('session-stop: bridge ended the stream within 1.5 s', exited and dt <= 1.5, f'{dt:.3f} s')
    check('session-stop: logged session-stop src=wired gen=7 reason=test',
          'session-stop src=wired gen=7' in log and 'reason=test' in log)
    st = parse_status(r.status() or '')[1]
    check('session-stop: exit 0, consumer ready=0 owner_gen=7', rc == 0 and st.get('ready') == '0' and
          st.get('owner_gen') == '7', f'rc={rc} {st}')
    r.cleanup()

    # a stop older than the bridge (previous session) must not stop a new bridge
    s = Run('session-stale')
    write_contract(s.src_dir, 'owner', 'v=1 src=wired pid=1 gen=3 since_ms=1\n')
    write_contract(s.src_dir, 'wired.session', 'v=1 state=stop gen=3 pid=1 ts_ms=1 reason=old\n')
    s.start()
    s.produce('--frames', 60)
    alive = s.p.poll() is None
    s.stop()
    check('session-stale: old state=stop is ignored, bridge keeps running',
          alive and 'session-stop-ignored' in s.logtext())
    s.cleanup()

    # the session file of a producer seen alive vanishes and its pid is dead
    v = Run('session-vanished')
    dead = subprocess.Popen(['/usr/bin/true']); dead.wait()
    write_contract(v.src_dir, 'owner', f'v=1 src=wireless pid={dead.pid} gen=2 since_ms=1\n')
    write_contract(v.src_dir, 'wireless.session', f'v=1 state=start gen=2 pid={dead.pid} ts_ms=1 reason=connect\n')
    v.start()
    wait_ring(v)
    time.sleep(0.5)
    alive_before = v.p.poll() is None
    os.unlink(os.path.join(v.src_dir, 'wireless.session'))
    t0 = time.monotonic()
    try:
        v.p.wait(timeout=3)
    except subprocess.TimeoutExpired:
        pass
    dt = time.monotonic() - t0
    print(f'info   session-vanished: bridge exit {dt * 1000:.0f} ms after the file vanished', flush=True)
    exited = v.p.poll() is not None
    v.stop()
    check('session-vanished: file gone + dead pid ends the stream within 1.5 s',
          alive_before and exited and dt <= 1.5 and 'reason=vanished-dead-pid' in v.logtext(),
          f'alive_before={alive_before} exited={exited} dt={dt:.3f}')
    v.cleanup()


# ------------------------------------------------------------------ stage 1b: consumer gate
def gate_run(name, *args):
    """Owner switch (producer --switch-after): old stream under owner gen 5, new under gen 6."""
    r = Run(name).start()
    prod = r.produce('--session-dir', r.src_dir, '--src', 'wired', '--gen', 5, '--switch-after', 30, *args,
                     wait=False)
    samples = []
    while prod.poll() is None:
        s = r.status()
        if s: samples.append((time.monotonic(), s))
        time.sleep(0.1)
    time.sleep(0.6)
    rc = r.stop()
    code, out, norm = r.analyse()
    man = [json.loads(l) for l in open(os.path.join(r.dir, 'input', 'frames.raw.jsonl'))]
    log = r.logtext()
    g = dict(r=r, rc=rc, code=code, out=out, norm=norm, man=man, log=log, samples=samples)
    g['switch'] = next((e for e in man if e.get('event') == 'switch'), None)
    g['killed'] = next((e for e in man if e.get('event') == 'old-killed'), None)
    g['by_fn'] = {f['frame_no']: f for f in man if 'frame_no' in f}
    g['out'] = [a for a in (norm['aus'] if norm else []) if a['frame_no'] is not None]
    m = re.search(r'gate-open reason=(\S+) gate_forced=(\d+)', log)
    g['open'] = m and (m.group(1), int(m.group(2)))
    m = re.search(r'gate-stats cuts=(\d+) forced=(\d+) gate_drops=(\d+) wait_ms=(\d+)', log)
    g['wait_ms'] = int(m.group(4)) if m else None
    m = re.search(r'gate-closed cut_seq=(\d+) write_seq=(\d+)', log)
    g['cut'] = m and (int(m.group(1)), int(m.group(2)))
    return g


def gate_common(name, g):
    """Checks every owner-switch run must pass."""
    log, sw = g['log'], g['switch']
    t_sw = sw['t_us'] if sw else 0
    # allowance: one 20 ms owner poll + 20 ms scheduling on a busy host; at 30 fps this still
    # catches the second old frame after the switch (+66 ms)
    old_late = [a['frame_no'] for a in g['out'] if g['by_fn'][a['frame_no']]['stream'] == 'old' and
                g['by_fn'][a['frame_no']]['t_us'] > t_sw + 40000]
    new_out = [a for a in g['out'] if g['by_fn'][a['frame_no']]['stream'] == 'new']
    check(f'{name}: producer switched owner gen 5 -> 6', sw is not None)
    check(f'{name}: exactly one owner-cut (the first owner seen does not cut)',
          len(re.findall(r'bridge: owner-cut owner_gen=6 ring_gen=\d+ kind=in prev_pid=\d+', log)) == 1 and
          log.count('owner-cut') == 1, re.findall(r'bridge: owner-cut.*', log))
    check(f'{name}: no ring generation change seen as foreign after the cut',
          'ring generation=' not in log, re.findall(r'bridge: ring generation=.*', log))
    check(f'{name}: no frame of the old writer written > 40 ms after the switch is sent', not old_late,
          old_late[:10])
    check(f'{name}: new stream on the output, starting with an IDR',
          len(new_out) > 20 and new_out[0]['idr'] and new_out[0]['discontinuity'],
          f'{len(new_out)} {new_out[:1]}')
    cut_at = log.find('bridge: gate-closed')
    open_at = log.find('bridge: gate-open')
    check(f'{name}: the new avcC is applied when the gate opens (avcC ready between cut and open)',
          0 <= cut_at < open_at and 'avcC ready' in log[cut_at:open_at + 200])
    reqs = [e for e in g['man'] if e.get('event') == 'idr-request' and e.get('stream') == 'new']
    forced = [f for f in g['man'] if f.get('stream') == 'new' and f.get('forced_idr')]
    check(f'{name}: IDR marker created on opening, producer sent a forced IDR', reqs and forced,
          f'{len(reqs)} {len(forced)}')
    check(f'{name}: ts_analyse format checks pass', g['code'] == 0, g['out'] and g['out'][-1:] or g['code'])
    check(f'{name}: exit 0', g['rc'] == 0, g['rc'])
    return new_out


def test_gate():
    # (1) previous writer (proxy) alive at the switch, dies after 1000 ms: gate opens on its exit
    g = gate_run('gate-held', '--kind', 'proxy', '--old-tail-ms', 400, '--new-delay-ms', 100,
                 '--kill-old-ms', 1000, '--new-frames', 90)
    gate_common('gate-held', g)
    w = g['wait_ms']
    print(f'info   gate-held: gate open {w} ms after the cut (old pid killed 1000 ms after the switch)', flush=True)
    check('gate-held: opens on the old pid exit (reason=pid-exit gate_forced=0)', g['open'] == ('pid-exit', 0),
          g['open'])
    check('gate-held: opened 0.9..1.2 s after the cut (not before the old pid died)',
          w is not None and 900 <= w <= 1200, w)
    reqs = [e for e in g['man'] if e.get('event') == 'idr-request' and e.get('stream') == 'new']
    check('gate-held: IDR requested after the old pid died', g['killed'] and reqs and
          reqs[0]['t_us'] >= g['killed']['t_us'], f"{g['killed']} {reqs[:1]}")
    g['r'].cleanup()

    # (2) previous writer (proxy) never exits: gate forced open at 3000 ms; status keeps refreshing
    g = gate_run('gate-forced', '--kind', 'proxy', '--old-tail-ms', 400, '--new-delay-ms', 100,
                 '--new-frames', 165)
    gate_common('gate-forced', g)
    w = g['wait_ms']
    print(f'info   gate-forced: gate open {w} ms after the cut', flush=True)
    check('gate-forced: forced open (reason=forced gate_forced=1)', g['open'] == ('forced', 1), g['open'])
    check('gate-forced: opened 3.0..3.2 s after the cut', w is not None and 3000 <= w <= 3200, w)
    vals = [parse_status(s)[1] for _, s in g['samples']]
    ups = sorted({int(v['up_ms']) for v in vals})
    steps = [b - a for a, b in zip(ups, ups[1:])]
    check('gate-forced: consumer status refreshed every 1000 +- 100 ms through the held gate',
          len(steps) >= 5 and all(900 <= s <= 1100 for s in steps), steps)
    gens = [v.get('owner_gen') for v in vals]
    check('gate-forced: status owner_gen 5 then 6, line <= 255 bytes',
          '5' in gens and gens[-1] == '6' and all(len(s.encode()) <= 255 for _, s in g['samples']), gens)
    g['r'].cleanup()

    # (3) previous writer kind=in never exits: forced at 100 ms
    g = gate_run('gate-in', '--kind', 'in', '--old-tail-ms', 60, '--new-delay-ms', 30, '--new-frames', 60)
    gate_common('gate-in', g)
    w = g['wait_ms']
    check('gate-in: kind=in forced open 100..250 ms after the cut', g['open'] == ('forced', 1) and
          w is not None and 100 <= w <= 250, f"{g['open']} {w}")
    g['r'].cleanup()

    # (4) OQ3 (a): old pid gone, owner + avcC + IDR written back to back, before the bridge's next owner
    # poll; cut_seq comes from the previous poll, so that avcC still opens the gate
    g = gate_run('gate-oq3', '--kind', 'proxy', '--old-tail-ms', 0, '--new-delay-ms', 0, '--kill-old-ms', 0,
                 '--new-frames', 60)
    gate_common('gate-oq3', g)
    avcc_new = next((e for e in g['man'] if e.get('event') == 'avcC' and e.get('stream') == 'new'), None)
    cut = g['cut']
    check('gate-oq3: the new avcC was already in the ring when the cut was noticed',
          cut and avcc_new and cut[1] >= avcc_new['ring_seq'] > cut[0], f'cut={cut} avcC={avcc_new}')
    check('gate-oq3: gate opened at once on that avcC (reason=pid-exit)', g['open'] == ('pid-exit', 0) and
          g['wait_ms'] is not None and g['wait_ms'] <= 100, f"{g['open']} {g['wait_ms']}")
    g['r'].cleanup()


def test_log_rotation():
    r = Run('log-rotation')
    os.makedirs(os.path.dirname(r.log))
    filler = ('x' * 99 + '\n') * 650   # 65000 bytes
    open(r.log, 'w').write(filler)
    open(r.log + '.1', 'w').write('OLD1\n')
    r.start()
    r.produce('--frames', 30)
    r.stop()
    a = open(r.log).read() if os.path.exists(r.log) else ''
    b = open(r.log + '.1').read() if os.path.exists(r.log + '.1') else ''
    check('log-rotation: full log moved to bridge.log.1 (old .1 replaced)', b.startswith('xxxx') and 'OLD1' not in b)
    check('log-rotation: both files <= 64 KB, no bridge.log.2', log_sizes_ok(r),
          f'{len(a.encode())} {len(b.encode())}')
    check('log-rotation: new bridge.log starts with the bridge lines', a.startswith('bridge: ') and
          'bridge: complete' in a, a[:120])
    check('log-rotation: nothing went to inherited stderr', os.path.getsize(r.stderr_path) == 0)
    r.cleanup()


def persist_run(name, make_parent, env=None):
    """A bridge run with the log root PMCP_LOG_ROOT=<run>/ota/pmcp/logs (the default layout of the unit); the
    parent ota/pmcp is made only when make_parent is set (a factory unit / after restore has none)."""
    r = Run(name, env=env)
    persist = os.path.join(r.dir, 'ota')
    os.makedirs(persist)
    if make_parent: os.makedirs(os.path.join(persist, 'pmcp'))
    logs = os.path.join(persist, 'pmcp', 'logs')
    r.log = os.path.join(logs, 'bridge.log')
    r.env.pop('PMCP_MOST_LOG', None)   # the default name in the log root
    r.env['PMCP_LOG_ROOT'] = logs
    r.start()
    r.produce('--frames', 30)
    time.sleep(0.3)
    rc = r.stop()
    return r, persist, logs, rc


def test_persist_logs():
    """Log guard (user decision 2026-11-28): logs in /mnt/ota/pmcp/logs, never creating /mnt/ota/pmcp,
    no write below 1 MB free on the partition; the video path never depends on it."""
    r, persist, logs, rc = persist_run('persist-ok', True)
    names = sorted(os.listdir(logs)) if os.path.isdir(logs) else []
    check('log root: logs dir made under an existing pmcp dir, bridge.log + events.log there', names ==
          ['bridge.log', 'events.log'] and 'bridge: complete' in r.logtext(), names)
    check('log root: nothing on inherited stderr, exit 0', os.path.getsize(r.stderr_path) == 0 and rc == 0, rc)
    r.cleanup()
    r, persist, logs, rc = persist_run('persist-no-parent', False)
    st = parse_status(r.status() or '')[1]
    check('log root: no pmcp dir -> nothing created under persist (no pmcp, no logs, no file)',
          os.listdir(persist) == [], os.listdir(persist))
    check('log root: no pmcp dir -> the bridge still streams (frames > 0), exit 0',
          int(st.get('frames', '0')) > 0 and rc == 0, (st, rc))
    r.cleanup()
    r, persist, logs, rc = persist_run('persist-full', True, env=dict(PMCP_LOG_FREE_KB='1000'))
    st = parse_status(r.status() or '')[1]
    files = [f for f in os.listdir(logs) if os.path.getsize(os.path.join(logs, f)) > 0] if os.path.isdir(logs) else []
    check('log root: < 1 MB free -> no bytes written to any log file', files == [], files)
    check('log root: < 1 MB free -> stderr muted (nothing on inherited stderr), the bridge still streams, exit 0',
          os.path.getsize(r.stderr_path) == 0 and int(st.get('frames', '0')) > 0 and rc == 0, (st, rc))
    r.cleanup()
    r, persist, logs, rc = persist_run('persist-free', True, env=dict(PMCP_LOG_FREE_KB='1024'))
    check('log root: exactly 1 MB free -> logs written', os.path.exists(os.path.join(logs, 'bridge.log')) and
          os.path.getsize(os.path.join(logs, 'bridge.log')) > 0)
    r.cleanup()
    src = open(os.path.join(HERE, '..', 'src', 'pmcp_most.h')).read()
    check('log root: default log path is /mnt/ota/pmcp/logs/bridge.log, limits 64 KB (log) and 64 KB (events)',
          '#define PMCP_LOG_ROOT "/mnt/ota/pmcp/logs"' in open(os.path.join(HERE, '..', 'src',
                                                                              'pmcp_log_guard.h')).read()
          and '#define PMCP_MOST_LOG_NAME "bridge.log"' in src
          and '#define PMCP_MOST_LOG_LIMIT (64U * 1024U)' in src and '#define PMCP_MOST_EVENTS_LIMIT (64U * 1024U)' in src
          and '/ramdisk/pmcp-most' not in src)


def events_of(run):
    """Lines of the run's events.log (next to bridge.log)."""
    p = os.path.join(os.path.dirname(run.log), 'events.log')
    return open(p, errors='replace').read().splitlines() if os.path.exists(p) else []


def ev_index(ev, pattern):
    """Index of the first event matching pattern, or a large number."""
    for i, e in enumerate(ev):
        if re.search(pattern, e): return i
    return 10 ** 6


EV_HEAD = re.compile(r'^boot_ms=(\d+) up_ms=(\d+) pid=(\d+) (\S+)')


def test_events():
    """Stage 1c logging: avcC logged only when it changes, the rotated event file, frame gaps."""
    # (1) the phone repeats the avcC before every IDR (IDR every 10 frames); one frame held back 600 ms
    r = Run('events').start()
    r.produce('--frames', 150, '--gop', 10, '--repeat-avcc', 1, '--pause-at', 70, '--pause-ms', 600)
    time.sleep(0.6)
    st = parse_status(r.status() or '')[1]
    rc = r.stop()
    code, out, norm = r.analyse()
    log = r.logtext()
    man = [json.loads(l) for l in open(os.path.join(r.dir, 'input', 'frames.raw.jsonl'))]
    n_avcc = sum(1 for m in man if m.get('event') == 'avcC')
    check('events: producer repeated the avcC (>= 10 times)', n_avcc >= 10, n_avcc)
    check('events: bridge.log has "avcC ready" once, avcc_repeats counts the rest',
          log.count('avcC ready') == 1 and f'avcc_repeats={n_avcc - 1} ' in log, (log.count('avcC ready'), n_avcc))
    nin = norm['input_frames'] if norm else -1
    check('events: repeated avcC changes nothing in the TS: every frame out, format checks pass',
          code == 0 and norm and not norm['missing_frame_nos'] and norm['output_aus'] == nin, out[-400:])
    ev = events_of(r)
    heads = [EV_HEAD.match(e) for e in ev]
    check('events: events.log next to bridge.log, every line boot_ms= up_ms= pid=<bridge pid> <event>',
          ev and all(h and h.group(3) == str(r.p.pid) for h in heads), ev[:3])
    ups = [int(h.group(2)) for h in heads if h]
    check('events: up_ms never goes back', ups == sorted(ups), ups)
    names = [h.group(4) for h in heads if h]
    check('events: start, most-open, avcC, video-start first; exit last',
          names[:1] == ['start'] and 'most-open' in names and names.index('avcC') < names.index('video-start')
          and names[-1] == 'exit' and names.count('avcC') == 1, names)
    gaps = [e for e in ev if ' frame-gap ' in e]
    g = re.search(r'gap_ms=(\d+) media_ms=(-?\d+) gaps=1', gaps[0]) if len(gaps) == 1 else None
    check('events: one frame-gap, gap_ms and media_ms ~600', g and 550 <= int(g.group(1)) <= 900 and
          550 <= int(g.group(2)) <= 900, gaps)
    check('events: exit line frame_gaps=1, bridge.log pmcp line frame_gaps=1',
          re.search(r' exit result=0 .*frame_gaps=1 gap_max_ms=\d+', ev[-1] if ev else '') is not None and
          'frame_gaps=1 ' in log, ev[-1:])
    check('events: consumer pid is still the bridge pid', st.get('pid') == str(r.p.pid), st)
    check('events: exit 0', rc == 0, rc)
    if LIB:
        check('priority: stage 2 handles the main thread before MOST open and the writer after start (target 14)',
              'priority thread=main unchanged (host build) target=14' in log and
              'priority thread=writer unchanged (host build) target=14' in log and
              log.index('priority thread=main') < log.index('priority thread=writer'),
              [l for l in log.splitlines() if 'priority' in l][:3])
    size1 = os.path.getsize(os.path.join(os.path.dirname(r.log), 'events.log'))
    # (2) a second bridge run of the same start appends (never truncates)
    r2 = Run('events')            # same directory: Run() clears it, so keep the first file aside
    r.cleanup()
    print(f'info   events: first run wrote {size1} bytes of events', flush=True)
    os.makedirs(os.path.dirname(r2.log))
    open(os.path.join(os.path.dirname(r2.log), 'events.log'), 'w').write('EARLIER RUN\n')
    r2.start()
    r2.produce('--frames', 20)
    r2.stop()
    ev2 = events_of(r2)
    check('events: a later run appends to the file of this start', ev2[:1] == ['EARLIER RUN'] and
          len(ev2) > 2 and ' start ' in ev2[1], ev2[:2])
    r2.cleanup()
    # (3) rotation (build with limit 1024 B: each file <= 512 B): a file that would pass half the limit
    #     becomes events.log.1 (one copy); nothing on /ramdisk only grows; the newest events are kept;
    #     the same build reports a 10-digit pid and keeps the status line <= 255 bytes
    r3 = Run('events-limit', bridge=BRIDGE_EV)
    os.makedirs(os.path.dirname(r3.log))
    pre = 'boot_ms=0 up_ms=0 pid=1 filler\n' * 25   # 775 bytes, over half the limit
    open(os.path.join(os.path.dirname(r3.log), 'events.log'), 'w').write(pre)
    r3.start()
    r3.produce('--frames', 60, '--gop', 10, '--pause-at', 20, '--pause-ms', 300)
    time.sleep(0.3)
    st3 = r3.status() or ''
    r3.stop()
    p3 = os.path.join(os.path.dirname(r3.log), 'events.log')
    text = open(p3).read()
    old = open(p3 + '.1').read() if os.path.exists(p3 + '.1') else ''
    lines = text.splitlines()
    both = old.splitlines() + lines
    check('events: rotated: events.log <= 512 B, events.log.1 is the earlier file or a rotated one (<= 512 B), '
          'no third file, no events-full',
          len(text.encode()) <= 512 and old and (old == pre or len(old.encode()) <= 512)
          and not os.path.exists(p3 + '.2') and 'events-full' not in text + old,
          (len(text.encode()), len(old.encode())))
    check('events: rotation keeps the newest events: exit is the last line of events.log, every line whole',
          lines and ' exit ' in lines[-1] and all(EV_HEAD.match(l) for l in both), lines[-2:])
    ups = [int(EV_HEAD.match(l).group(2)) for l in both if EV_HEAD.match(l) and ' filler' not in l]
    check('events: no line lost or reordered across the rotation (up_ms non-decreasing across .1 + log)',
          ups == sorted(ups), ups[:5])
    check('events: status line with pid=2147483647 (QNX pid_t range), <= 255 bytes, one newline',
          ' pid=2147483647 ' in st3 and len(st3.encode()) <= 255 and st3.count('\n') == 1, st3)
    r3.cleanup()
    # (4) PMCP_MOST_EVENTS=- : no event file
    r4 = Run('events-off', env=dict(PMCP_MOST_EVENTS='-')).start()
    r4.produce('--frames', 10)
    r4.stop()
    check('events: PMCP_MOST_EVENTS=- writes no event file', not events_of(r4) and
          not os.path.exists(os.path.join(os.path.dirname(r4.log), 'events.log')))
    r4.cleanup()
    if LIB:
        # (5) stage 2: MOST refused at start (START devctl status 16 = EBUSY, as when AA direct holds isoTX2):
        #     exit 0 by itself like stage 1, consumer ready=0, event most-open-failed
        r5 = Run('events-open-fail', env=dict(HOST_MLB_START_STATUS='16')).start()
        try:
            r5.p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
        exited = r5.p.poll() is not None
        rc5 = r5.stop()
        ev5 = events_of(r5)
        st5 = parse_status(r5.status() or '')[1]
        check('events: stage 2, MOST start refused: exits by itself with 0, ready=0, most-open-failed start_status=16',
              exited and rc5 == 0 and st5.get('ready') == '0' and
              any(' most-open-failed ' in e and 'start_status=16' in e for e in ev5), (exited, rc5, st5, ev5[-3:]))
        r5.cleanup()
        # (6) arbitration step (a): AA's guardian pid file with a live pid that is not our parent -> no open,
        #     most-busy, exit 0; a dead pid or our parent as the guardian (AA ring mode) -> normal start
        rundir = os.path.join(BUILD, 'runs', 'aa-rundir')
        os.makedirs(rundir, exist_ok=True)
        holder = subprocess.Popen(['sleep', '30'])
        open(os.path.join(rundir, 'pmcp-aa-guard.pid'), 'w').write(f'{holder.pid}\n')
        r6 = Run('events-aa-busy', env=dict(PMCP_AA_RUNDIR=rundir)).start()
        try:
            r6.p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
        exited = r6.p.poll() is not None
        rc6 = r6.stop()
        ev6 = events_of(r6)
        mlb_log = os.path.join(r6.dir, 'mlb.ts.log')
        check('events: stage 2, live AA guardian pid: isoTX2 not opened, most-busy holder=aa, exit 0',
              exited and rc6 == 0 and any(f'most-busy holder=aa pid={holder.pid} via=aa-guard-pid' in e for e in ev6)
              and not os.path.exists(os.path.join(r6.dir, 'mlb.ts')), (exited, rc6, ev6[-2:], os.path.exists(mlb_log)))
        r6.cleanup()
        holder.kill(); holder.wait()
        r7 = Run('events-aa-dead', env=dict(PMCP_AA_RUNDIR=rundir)).start()
        r7.produce('--frames', 20)
        r7.stop()
        ev7 = events_of(r7)
        check('events: stage 2, dead AA guardian pid: normal start (most-open ok, frames out)',
              any(' most-open ok ' in e for e in ev7) and not any('most-busy' in e for e in ev7)
              and re.search(r' exit result=0 frames=(\d+)', ev7[-1] if ev7 else '') is not None
              and int(re.search(r' frames=(\d+)', ev7[-1]).group(1)) > 10, ev7[-2:])
        r7.cleanup()
        # AA ring mode: the guardian itself starts this bridge (its parent) -> normal start
        open(os.path.join(rundir, 'pmcp-aa-guard.pid'), 'w').write(f'{os.getpid()}\n')
        r9 = Run('events-aa-parent', env=dict(PMCP_AA_RUNDIR=rundir)).start()
        r9.produce('--frames', 20)
        r9.stop()
        ev9 = events_of(r9)
        check('events: stage 2, AA guardian is our parent (AA ring mode): normal start, no most-busy',
              any(' most-open ok ' in e for e in ev9) and not any('most-busy' in e for e in ev9), ev9[-2:])
        r9.cleanup()
        # the isotx2 owner file (AA feeder step (b)): holder=aa with a live pid -> busy
        holder = subprocess.Popen(['sleep', '30'])
        r8 = Run('events-aa-file', env=dict(PMCP_AA_RUNDIR=os.path.join(BUILD, 'runs', 'no-rundir')))
        write_contract(r8.src_dir, 'isotx2', f'v=1 holder=aa pid={holder.pid} since_ms=1\n')
        r8.start()
        try:
            r8.p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
        rc8 = r8.stop()
        holder.kill(); holder.wait()
        check('events: stage 2, isotx2 holder=aa with a live pid: most-busy via=isotx2-file, exit 0',
              rc8 == 0 and any('most-busy holder=aa' in e and 'via=isotx2-file' in e for e in events_of(r8)),
              events_of(r8)[-2:])
        r8.cleanup()


def test_provenance():
    """upstream/ is verbatim (PROVENANCE.json sha256); src/ differs only in pmcp-marked hunks."""
    import difflib
    root = os.path.dirname(HERE)
    prov = json.load(open(os.path.join(root, 'upstream', 'PROVENANCE.json')))
    bad = [f['path'] for f in prov['files']
           if hashlib.sha256(open(os.path.join(root, 'upstream', f['path']), 'rb').read()).hexdigest() != f['sha256']]
    check('provenance: upstream/ files match PROVENANCE.json sha256', not bad and prov['files'], bad)
    unmarked = []
    for f in prov['files']:
        name = f['path']
        if not name.endswith(('.c', '.h')): continue
        a = open(os.path.join(root, 'upstream', name)).read().splitlines()
        b = open(os.path.join(root, 'src', name)).read().splitlines()
        hunk = []
        for line in list(difflib.unified_diff(a, b, lineterm='', n=0))[2:] + ['@@ end']:
            if line.startswith('@@'):
                if hunk and not any('pmcp' in h for h in hunk): unmarked.append((name, hunk[:3]))
                hunk = []
            elif line.startswith('-'):
                hunk.append('')   # removed lines need a pmcp marker in the hunk too
            else:
                hunk.append(line)
    check('provenance: every src/ change against upstream is marked pmcp', not unmarked, unmarked[:3])
    # stage 1b: src/pmcp_gate.c holds verbatim copies of contract kit functions
    def funcs(text):
        out, cur = {}, None
        for line in text.splitlines():
            m = re.match(r'^[a-z].*\b(pmcp_\w+|gate_\w+)\(', line)
            if cur is None and m:
                cur = [m.group(1), [line]]
            elif cur is not None:
                cur[1].append(line)
                if line == '}':
                    out[cur[0]] = '\n'.join(cur[1]); cur = None
        return out
    kit = funcs(open(os.path.join(root, 'contract', 'pmcp_most_producer.c')).read())
    ours = funcs(open(os.path.join(root, 'src', 'pmcp_gate.c')).read())
    diff = [n for n in ours if kit.get(n) != ours[n]]
    check('provenance: src/pmcp_gate.c functions are byte-identical to contract/pmcp_most_producer.c',
          len(ours) == 7 and not diff, f'{sorted(ours)} differ={diff}')


def test_wl_alt():
    """WL car 2026-12-04 (wireless, airplayd): (1) the phone pauses the alt stream 5-12 s while it sets up the main
    screen; (3) it sends a changed avcC between keyframes every 1-7 s. The bridge must keep running through a
    12 s pause, pass every frame after it, and pass every changed avcC without losing a frame."""
    # (3) config churn: new avcC (one SPS byte different, same lengths) every 17 frames, keyframe every 10
    r = Run('wl-churn').start()
    r.produce('--frames', 300, '--fps', 30, '--gop', 10, '--avcc-flip-every', 17)
    time.sleep(0.6)
    rc = r.stop()
    code, out, norm = r.analyse()
    man = [json.loads(l) for l in open(os.path.join(r.dir, 'input', 'frames.raw.jsonl'))]
    n_avcc = sum(1 for m in man if m.get('event') == 'avcC')
    ev = events_of(r)
    n_ev = sum(1 for e in ev if ' avcC ' in e)
    check('wl-alt: producer sent a changed avcC 17 times (+ the first)', n_avcc == 18, n_avcc)
    check('wl-alt: events.log has one avcC event per change', n_ev == n_avcc, (n_ev, n_avcc))
    nin = norm['input_frames'] if norm else -1
    check('wl-alt: config churn loses no frame: every frame out, format checks pass',
          code == 0 and norm and not norm['missing_frame_nos'] and norm['output_aus'] == nin, out[-600:])
    last = ev[-1] if ev else ''
    check('wl-alt: config churn: exit 0, drops=0, no latency reset',
          rc == 0 and ' exit result=0 ' in last and ' drops=0 ' in last and ' latency_resets=0 ' in last, last)
    r.cleanup()
    # (1) a 12 s pause of the alt stream in the middle of a session (no session stop)
    r = Run('wl-pause').start()
    r.produce('--frames', 120, '--fps', 30, '--gop', 10, '--pause-at', 60, '--pause-ms', 12000)
    time.sleep(0.6)
    st = parse_status(r.status() or '')[1]
    alive = r.p.poll() is None
    rc = r.stop()
    code, out, norm = r.analyse()
    ev = events_of(r)
    gaps = [e for e in ev if ' frame-gap ' in e]
    g = re.search(r'gap_ms=(\d+)', gaps[0]) if gaps else None
    check('wl-alt: 12 s pause: the bridge keeps running (same consumer pid)', alive and st.get('pid') == str(r.p.pid), st)
    check('wl-alt: 12 s pause: one frame-gap of ~12 s', len(gaps) == 1 and g and 11500 <= int(g.group(1)) <= 13500, gaps)
    nin = norm['input_frames'] if norm else -1
    check('wl-alt: 12 s pause: every frame before and after it out, format checks pass',
          code == 0 and norm and not norm['missing_frame_nos'] and norm['output_aus'] == nin, out[-600:])
    last = ev[-1] if ev else ''
    check('wl-alt: 12 s pause: exit 0, drops=0', rc == 0 and ' exit result=0 ' in last and ' drops=0 ' in last, last)
    print('info   wl-alt pause exit: ' + last[-400:], flush=True)
    r.cleanup()


def main():
    os.makedirs(os.path.join(BUILD, 'runs'), exist_ok=True)
    br = os.path.join(BUILD, 'build-results.txt')
    if os.path.exists(br):
        for line in open(br):
            st, _, name = line.strip().partition(' ')
            check(name, st == 'ok')
    tests = [('provenance', test_provenance), ('steady', None), ('real-h264', None), ('parity', test_upstream_parity), ('force-idr', test_force_idr),
             ('slow-recovery', test_slow_recovery),
             ('enomem', test_enomem), ('session', test_session_stop), ('gate', test_gate), ('log', test_log_rotation), ('persist', test_persist_logs),
             ('events', test_events), ('late-aus', test_late_aus), ('summary', test_summary), ('wl-alt', test_wl_alt)]
    for name, fn in tests:
        if ONLY and name not in ONLY: continue
        if LIB and name in ('parity', 'slow-recovery'):
            # stage 1 code only: byte parity with upstream's TS (stage 2 stamps the PTS when the packet is built;
            # 'steady' checks every AU out and ts_analyse) and the writer streak rule of Tomasz's writer
            print(f'skip   {name}: stage 1 only')
            continue
        if name == 'steady':
            r, samples, _ = test_steady('steady', frames=150)
            test_status(r, samples)
        elif name == 'real-h264':
            if H264 and os.path.exists(H264):
                test_steady('real-h264', h264=H264, frames=150)
            else:
                print('skip   real-h264: no capture given')
        else:
            fn()
    ok = sum(1 for _, c in results if c)
    bad = [n for n, c in results if not c]
    print(f'BRIDGE TESTS: {ok} ok, {len(bad)} failed')
    for n in bad: print('  failed: ' + n)
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
