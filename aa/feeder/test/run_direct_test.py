"""Host test for aa-most-feeder: the direct output (v11; the only one since v24) against the simulated isoTX2.

usage: python3 -I run_direct_test.py FEEDER_SIM_BINARY [GOLDEN_ROOT] [OUT_DIR]
  FEEDER_SIM_BINARY  the feeder built with -DMOST_HOST_SIM and aa/most/test/host_mlb.c (bridge-stage0's simulated
                     /dev/mlb/isoTX2: rate, EAGAIN / blocking, short writes, stalls, EIO, devctl statuses)
  GOLDEN_ROOT        bridge-stage0/golden (optional): its steady and burst inputs are replayed and compared
  OUT_DIR            where the runs are kept (default: a temporary directory)

A fake hook serves the stream and reads the ACK pipe. Its phone model keeps at most WINDOW frames unacknowledged
(the hook releases credit only per ACK; the phone's window is 8), so held ACKs slow it down; WINDOW 0 sends on
schedule whatever the ACKs say (a true 48-frame burst). The TS is decoded by bridge-stage0's analyser
(aa/most/test/ts_analyse.py, a verbatim copy).
"""
import hashlib, json, os, random, re, select, shutil, signal, socket, struct, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import h264synth as hs

FEEDER = os.path.abspath(sys.argv[1])
GOLDEN = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2] != '-' else None
OUT = os.path.abspath(sys.argv[3]) if len(sys.argv) > 3 else tempfile.mkdtemp(prefix='pmcp-direct-')
MOST_TEST = os.path.join(HERE, '..', '..', 'most', 'test')
PY = [sys.executable, '-I']
fails = []
_src = open(os.path.join(HERE, '..', 'aa_most_feeder.c')).read()
FEEDER_VERSION = re.search(r'#define FEEDER_VERSION "(\d{12})"', _src).group(1)
FEEDER_REV = re.search(r'#define FEEDER_REV "(\d+)"', _src).group(1)


def check(cond, msg):
    print(('ok    ' if cond else 'FAILED ') + msg, flush=True)
    if not cond:
        fails.append(msg)


def wait_for(fn, timeout=5.0):
    t = time.time()
    while time.time() - t < timeout:
        if fn(): return True
        time.sleep(0.02)
    return False


def split_nals(b):
    out, i, n, starts = [], 0, len(b), []
    while i + 3 <= n:
        if b[i] == 0 and b[i + 1] == 0 and b[i + 2] == 1:
            starts.append(i + 3); i += 3
        else:
            i += 1
    for k, s in enumerate(starts):
        e = starts[k + 1] - 3 if k + 1 < len(starts) else n
        while k + 1 < len(starts) and e > s and b[e - 1] == 0: e -= 1
        out.append(b[s:e])
    return out


def avcc_hash(au):
    body = b''.join(struct.pack('>I', len(x)) + x for x in split_nals(au) if (x[0] & 0x1f) not in (7, 8, 9))
    return hashlib.sha256(body).hexdigest()


def plan_synth(steps, seed=11):
    """steps: (count, idr_every, size_lo, size_hi, burst). Returns [(annexb, idr, burst)]."""
    rng = random.Random(seed); out = []
    for count, idr_every, lo, hi, burst in steps:
        for k in range(count):
            idr = idr_every and (len(out) % idr_every == 0)
            size = 20000 if idr and hi < 20000 else rng.randrange(lo, hi + 1)
            au, _ = hs.access_unit(bool(idr), size, rng)
            out.append((au, bool(idr), burst))
    return out


def plan_golden(name):
    g = os.path.join(GOLDEN, name)
    data = open(os.path.join(g, 'input', 'input.h264'), 'rb').read()
    aus, cur = [], b''
    for nal in split_nals(data):
        if (nal[0] & 0x1f) == 9 and cur:
            aus.append(cur); cur = b''
        cur += b'\x00\x00\x00\x01' + nal
    if cur: aus.append(cur)
    fr = [json.loads(l) for l in open(os.path.join(g, 'input', 'frames.jsonl'))]
    fr = [x for x in fr if 'frame_no' in x and 'ring_seq' in x]
    assert len(fr) == len(aus), (len(fr), len(aus))
    return [(au, x['idr'], x['t_us']) for au, x in zip(aus, fr)], os.path.join(g, 'input', 'frames.jsonl')


class Run:
    pass


def run(case, plan, env_add=None, window=8, fps=30.0, golden_times=False, conf='', ack_idle=1.0, sync_reps=False, extra=None, pause=None, status=None, pre=None, at=None):
    d = os.path.join(OUT, case)
    shutil.rmtree(d, ignore_errors=True); os.makedirs(os.path.join(d, 'input'))
    P = lambda n: os.path.join(d, n)
    ack_srv = socket.socket(socket.AF_UNIX); ack_path = os.path.join(tempfile.mkdtemp(prefix='ack'), 'a.sock')
    ack_srv.bind(ack_path); ack_srv.listen(1)
    srv = socket.socket(); srv.bind(('127.0.0.1', 0)); srv.listen(1)
    with open(P('feeder.conf'), 'w') as f: f.write(conf)
    env = {k: v for k, v in os.environ.items() if not k.startswith(('PMCP_', 'HOST_MLB_'))}
    env.update(PMCP_AA_CONF=P('feeder.conf'), PMCP_AA_STATUS=status or P('status.txt'),
               PMCP_AA_DMDT=os.path.join(HERE, 'fake_dmdt.sh'),
               PMCP_AA_ACK=ack_path, PMCP_AA_FLUSH_DEV=P('flush.dev'), FAKE_DMDT_LOG=P('dmdt.log'), PMCP_AA_RUNDIR=d,
               PMCP_AA_MODE='most', PMCP_AA_MOST_DEV=P('mlb.ts'), PMCP_AA_SETTLE_MS='200',
               PMCP_AA_CP_READY=P('cp.ready'), PMCP_AA_CONF_EXTRA=P('extra.conf'), PMCP_AA_OWNER=P('most-src/isotx2'),
               PMCP_AA_LOGDIR=P('logs'), PMCP_AA_MAPOFF_FILE=P('AID_MAP_OFF'))
    if pre is not None: pre(P)                    # v16: e.g. an owner file left by CarPlay
    if extra is not None:
        with open(P('extra.conf'), 'w') as f: f.write(extra)
    for k, v in (env_add or {}).items():
        if v is None: env.pop(k, None)
        else: env[k] = v
    feeder = subprocess.Popen([FEEDER, 'tcp://127.0.0.1:%d' % srv.getsockname()[1]], env=env)
    srv.settimeout(10)
    conn, _ = srv.accept()
    SP = status or P('status.txt')
    r = Run(); r.d = d; r.P = P; r.dmdt_at_connect = dmdt_lines(P)
    ack_srv.settimeout(5); ack, _ = ack_srv.accept(); ack.setblocking(False)
    acks = 0; other = 0
    def take(timeout=0.0):
        nonlocal acks, other
        rd, _, _ = select.select([ack], [], [], timeout)
        if not rd: return False
        try: b = ack.recv(4096)
        except BlockingIOError: return False
        if not b: return False
        k = b.count(b'K') + b.count(b'C'); other += k; acks += len(b) - k
        return True
    sps, pps = hs.sps(), hs.pps()
    conn.sendall(b''.join(hs.SC + n for n in (sps, pps)))      # codec config replay, as the hook does
    time.sleep(0.02)
    frames, t0 = [], time.time()
    wait_window, t_next = 0.0, t0
    mid = {}
    for i, item in enumerate(plan):
        au, idr = item[0], item[1]
        if at and i in at: at[i](P)               # v23: e.g. the settings page switch
        if pause and i in pause:                  # v13: the phone sends nothing for a while
            p_end = time.time() + pause[i]
            while time.time() < p_end: take(0.05)
            t_next = time.time()
        if golden_times:
            due = t0 + item[2] / 1e6
        else:
            due = t_next if not item[2] else time.time()
        while time.time() < due:
            take(max(0.0, min(0.005, due - time.time())))
        if window:
            w0 = time.time()
            while i - acks >= window:
                if not take(0.05) and time.time() - w0 > 30: break
            wait_window += time.time() - w0
        t_sent = time.time()
        if not golden_times and not item[2]:
            t_next = max(t_next + 1.0 / fps, t_sent - 0.5 / fps)
        conn.sendall(au)
        frames.append(dict(idx=i, frame_no=i + 1, ring_seq=i + 2, idr=idr, avcc_sha256=avcc_hash(au),
                           t_us=int((t_sent - t0) * 1e6)))
        take(0)
        if i == len(plan) // 2:
            mid['status'] = open(SP).read() if os.path.exists(SP) else ''
            mid['dmdt'] = dmdt_lines(P)
            mid['owner'] = open(P('most-src/isotx2')).read() if os.path.exists(P('most-src/isotx2')) else ''   # v16
            mid['guard'] = open(P('pmcp-aa-guard.pid')).read().strip() if os.path.exists(P('pmcp-aa-guard.pid')) else ''
    r.t_send = time.time() - t0
    last = time.time()
    while time.time() - last < ack_idle:
        if take(0.05): last = time.time()
    r.status_before_close = open(SP).read() if os.path.exists(SP) else ''
    r.dmdt_before_close = dmdt_lines(P)
    conn.close()
    try: feeder.wait(timeout=10)
    except subprocess.TimeoutExpired: feeder.kill(); feeder.wait()
    # v15: a reclaim logs a second release, so 4 lines can come before the restore; the guardian's marker goes last
    wait_for(lambda: len(dmdt_lines(P)) >= 4 and not os.path.exists(P('pmcp-aa-guard.pid')), 5)
    with open(P('input/frames.jsonl'), 'w') as f:
        f.write(json.dumps(dict(event='avcC', ring_seq=1, sps=sps.hex(), pps=pps.hex())) + '\n')
        for x in frames: f.write(json.dumps(x) + '\n')
    r.rc = feeder.returncode; r.acks = acks; r.other = other; r.frames = frames; r.wait_window = wait_window
    r.mid = mid
    r.status = open(SP).read() if os.path.exists(SP) else ''
    r.dmdt = dmdt_lines(P)
    return r


def dmdt_lines(P):
    try: return open(P('dmdt.log')).read().split('\n')[:-1]
    except FileNotFoundError: return []


def analyse(r, frames_file=None):
    if frames_file: shutil.copy(frames_file, r.P('input/frames.jsonl'))
    a = subprocess.run([*PY, os.path.join(MOST_TEST, 'ts_analyse.py'), r.d], capture_output=True, text=True)
    r.analyser_rc, r.analyser_out = a.returncode, a.stdout
    try:
        r.norm = json.load(open(r.P('norm.json'))); r.timing = json.load(open(r.P('timing.json')))
    except FileNotFoundError:
        r.norm = r.timing = None
    return r


def line(st, prefix):
    l = [x for x in st.split('\n') if x.startswith(prefix)]
    return l[0] if l else ''


def num(l, key):
    try: return int(re.match(r'-?\d+', l.split(key + '=')[1]).group(0))
    except (IndexError, ValueError, AttributeError): return -1


DEVCTL = [['0x4004050c', 'from', 4, 0, 0], ['0x4004050d', 'from', 4, 0, 0], ['0x40040510', 'from', 4, 0, 0],
          ['0x40040506', 'from', 0, 0, 0], ['0x80040509', 'to', 4, 64, 0]]
RESTORE = ['dc 72', 'sc 4 72', 'dc 70 33', 'sc 4 70']


def common(r, name, n_frames, lead_min=0):
    t = r.norm['transport'] if r.norm else {}
    check(r.analyser_rc == 0, '%s: analyser passes %s' % (name, (r.norm or {}).get('errors', ['no norm'])[:3]))
    check(r.norm and r.norm['output_aus'] == n_frames and not r.norm['missing_frame_nos'],
          '%s: every input AU once, in order (%s/%d, missing %s)' % (name, r.norm and r.norm['output_aus'], n_frames,
                                                                    r.norm and r.norm['missing_frame_nos'][:10]))
    check(t.get('write_sizes') == [12032] and t.get('partial_writes') == 0 and t.get('capture_whole_blocks'),
          '%s: whole 12032-byte writes only' % name)
    check(t.get('devctl') == DEVCTL, '%s: devctl sequence + start 64 %s' % (name, t.get('devctl')))
    lm = r.timing and r.timing['lead_90k_min']
    check(lm is not None and lm >= lead_min, '%s: PTS lead never below %d: min=%s max=%s' % (name, lead_min, lm,
                                                                                       r.timing and r.timing['lead_90k_max']))
    check(r.acks == n_frames, '%s: one ACK per frame (%d/%d)' % (name, r.acks, n_frames))
    check(r.other == 0, "%s: no IDR request ('K'/'C') ever (%d)" % (name, r.other))
    check(r.dmdt == RESTORE, '%s: dmdt release + restore %r' % (name, r.dmdt))
    check(r.dmdt_at_connect == ['dc 72', 'sc 4 72'], '%s: MOST taken before the stream connected' % name)
    check(not os.path.exists(r.P('ring.bin')) and not os.path.exists(r.P('bridge.jsonl')), '%s: no ring, no bridge' % name)
    check(not os.path.exists(r.P('pmcp-aa-guard.pid')), '%s: guardian marker removed after the restore' % name)
    flags = [(a['discontinuity'], a['random_access'] == a['idr']) for a in (r.norm or {}).get('aus', [])]
    check(flags and flags[0][0] and not any(f[0] for f in flags[1:]) and all(f[1] for f in flags),
          '%s: discontinuity on the first AU only, random access = IDR' % name)
    check(r.rc == 0, '%s: feeder exit 0 (%s)' % (name, r.rc))


def build_compare(r, golden_name):
    c = subprocess.run([*PY, os.path.join(MOST_TEST, 'ts_compare.py'), os.path.join(GOLDEN, golden_name), r.d,
                        '--mode', 'aa', '--lead-min', '0'], capture_output=True, text=True)
    diffs = [l[5:] for l in c.stdout.split('\n') if l.startswith('DIFF ')]
    return [d for d in diffs if not d.startswith('au.discontinuity differs')], c.stdout


# ------------------------------------------------------------------ cases
STEADY = [(1, 1, 20000, 20000, False), (149, 0, 1500, 6000, False)]

# 1. steady, default settings
r = analyse(run('steady', plan_synth(STEADY)))
common(r, 'steady', 150, lead_min=4500)
st = r.status
check(st.startswith('PMCP AA FEEDER %s (v%s) mode=' % (FEEDER_VERSION, FEEDER_REV) + 'most output=direct'), 'steady: status header %r' % st.split('\n')[0])
for p in ('direct queue:', 'ACK hold:', 'most writes:', 'block write time:', 'PTS-PCR (90kHz):', 'devctl: interface=0 (status 0)',
          'MOST first 01: ', 'AU direct:'):
    check(any(l.startswith(p) for l in st.split('\n')), 'steady: status line %r' % p)
check('MOST taken (direct)' in r.mid.get('status', ''), 'steady: status mid-session says MOST taken (direct)')
check('devctl start status=0 packets=64' in st and 'first block written' in st, 'steady: MOST events (devctl, first block)')
check(num(line(st, 'AU direct:'), 'mismatch') == 0 and num(line(st, 'AU direct:'), 'sent') == 150, 'steady: AU counts %s' % line(st, 'AU direct:'))
check('bridge:' not in st, 'steady: no bridge lines in direct mode')
sess = open(r.P('logs/sessions.txt')).read() if os.path.exists(r.P('logs/sessions.txt')) else ''
check('frames=150' in sess, 'steady: session line %r' % sess.strip())

# 2. golden replay through the whole feeder: steady and the 48-frame burst (no window: the burst really arrives at once)
if GOLDEN:
    for gname in ('steady', 'burst'):
        plan, ff = plan_golden(gname)
        r = analyse(run('golden-' + gname, plan, window=0, golden_times=True), frames_file=ff)
        common(r, 'golden-' + gname, len(plan), lead_min=4500)
        other, txt = build_compare(r, gname)
        check(not other, 'golden-%s: only documented differences from the golden bridge %s' % (gname, other))
        print('   ', [l for l in txt.split('\n') if l.startswith('note lead') or 'discontinuity' in l])
        if gname == 'burst':
            ql = line(r.status, 'direct queue:')
            check(num(ql, 'max') > 1024, 'golden-burst: the queue took the whole burst (%s)' % ql)

# 3. burst of 48 frames 6-12 KB with the phone's window of 8: ACKs held, the phone waits, nothing lost
BURST = [(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False), (48, 0, 6000, 12000, True), (60, 0, 1500, 6000, False)]
r = analyse(run('burst-window', plan_synth(BURST, seed=5), env_add={'HOST_MLB_BPS': '6000000'}))
common(r, 'burst-window', 138, lead_min=4500)
al = line(r.status, 'ACK hold:')
check(num(al, 'times') >= 1 and num(al, 'ACK') >= 1, 'burst-window: ACKs held and released: %s' % al)
check(r.wait_window > 0.1, 'burst-window: the phone waited %.2f s for ACKs' % r.wait_window)

# 4. slow device (2 Mbit/s against ~2.9 Mbit/s of frames): the phone slows down to it, nothing lost
SLOW = [(1, 1, 20000, 20000, False), (119, 0, 11000, 13000, False)]
r = analyse(run('slow-device', plan_synth(SLOW, seed=6), env_add={'HOST_MLB_BPS': '2000000'}, ack_idle=3.0))
common(r, 'slow-device', 120, lead_min=0)
al = line(r.status, 'ACK hold:')
fps = 120 / r.t_send if r.t_send else 0
check(num(al, 'times') >= 3 and num(al, 'ACK') > 10, 'slow-device: ACKs held and released repeatedly: %s' % al)
check(fps < 25 and r.wait_window > 1.0, 'slow-device: the phone slowed down to %.1f fps, waited %.1f s for ACKs' % (fps, r.wait_window))
ql = line(r.status, 'direct queue:')
check(0 < num(ql, 'max') < 1024 + 8 * 80, 'slow-device: queue bounded by the hold + window (%s)' % ql)

# 5. MOST stalls for 2 s mid-stream (EAGAIN): nothing lost, lead stays positive, no failure
r = analyse(run('stall-2s', plan_synth(STEADY, seed=7), env_add={'HOST_MLB_STALL_AT_BLOCK': '300', 'HOST_MLB_STALL_MS': '2000'},
                ack_idle=3.0))
common(r, 'stall-2s', 150, lead_min=4500)
zl = line(r.status, 'most writes:'); cl = line(r.status, 'block write time:')
check(num(zl, 'EAGAIN') > 100 and num(cl, 'max') >= 1900000, 'stall-2s: EAGAIN while stalled, longest write ~2 s: %s | %s' % (zl, cl))
check(num(line(r.status, 'ACK hold:'), 'times') >= 1, 'stall-2s: ACKs held during the stall')
check('longest write' in r.status, 'stall-2s: slow write logged in the MOST events')

# 6. a driver that blocks in write() (stage 0 block mode) with poll, and our blocking open: same result
r = analyse(run('block-driver', plan_synth(STEADY, seed=8), env_add={'HOST_MLB_MODE': 'block'}))
common(r, 'block-driver', 150, lead_min=4500)
r = analyse(run('block-open', plan_synth(STEADY, seed=9), env_add={'PMCP_AA_MOST_WAIT': 'block', 'HOST_MLB_MODE': 'block'}))
common(r, 'block-open', 150, lead_min=4500)
log = open(r.P('mlb.ts.log')).read()
check('nonblock=0' in log and 'wait=block' in r.status, 'block-open: device opened without O_NONBLOCK')
r = analyse(run('sleep-wait', plan_synth(STEADY, seed=10), env_add={'PMCP_AA_MOST_WAIT': 'sleep'}))
common(r, 'sleep-wait', 150, lead_min=4500)
zl = line(r.status, 'most writes:')
check(num(zl, 'poll') == 0 and num(zl, 'sleeps') > 0, 'sleep-wait: sleeps, no poll: %s' % zl)

# 7. EIO mid-session: MOST given back at once (device closed, guardian restores), the session goes on with ACKs
r = analyse(run('eio', plan_synth([(1, 1, 20000, 20000, False), (119, 0, 1500, 6000, False)], seed=12),
                env_add={'HOST_MLB_FAIL_AT_BLOCK': '150'}))
check(r.dmdt_before_close == RESTORE, 'eio: MOST given back while the stream still ran %r' % r.dmdt_before_close)
check('error: MOST: write error errno=5' in r.status_before_close and 'MOST given back (write error errno=5)' in r.status_before_close,
      'eio: error and state in the status')
check(r.acks == 120, 'eio: every frame still ACKed (%d)' % r.acks)
check('close fd' in open(r.P('mlb.ts.log')).read(), 'eio: isoTX2 closed')
check(r.rc == 0 and r.dmdt == RESTORE, 'eio: exit 0, dmdt %r' % r.dmdt)
check('MOST given back: write error errno=5' in r.status, 'eio: event logged')

# 7b. v15 (A165): ENOMEM early after boot (the factory encoder took isoTX2): MOST taken back once, the session goes on
#     with our picture: dmdt release again, the device reopened with the same devctl sequence, SPS/PPS + last IDR again.
#     The host's uptime is far over 180 s, so the window is set huge here; the eio case above is the "too late" one.
RECLAIM_ENV = {'HOST_MLB_FAIL_AT_BLOCK': '150', 'HOST_MLB_FAIL_ERRNO': '12', 'PMCP_AA_RECLAIM_S': '4000000000'}
r = run('reclaim', plan_synth([(1, 1, 20000, 20000, False), (119, 0, 1500, 6000, False)], seed=15), env_add=RECLAIM_ENV)
rl = line(r.status, 'most reclaim:')
mlog = open(r.P('mlb.ts.log')).read()
check(r.dmdt_before_close == ['dc 72', 'sc 4 72', 'dc 72', 'sc 4 72'], 'reclaim: dmdt release again, no restore while running %r'
      % r.dmdt_before_close)
check(r.dmdt == ['dc 72', 'sc 4 72', 'dc 72', 'sc 4 72', 'dc 70 33', 'sc 4 70'], 'reclaim: one restore at the end %r' % r.dmdt)
check(num(rl, 'attempts') == 1 and num(rl, 'failed') == 0 and num(rl, 'IDR_again') == 1, 'reclaim: counted %r' % rl)
check('MOST stolen (write error errno=12)' in r.status and 'MOST ours again' in r.status and 'IDR again: gop replay' in r.status,
      'reclaim: events logged')
check('taken again (direct)' in r.status_before_close and 'MOST given back' not in r.status_before_close,
      'reclaim: MOST still ours after it')
check(mlog.count('open path=') == 2 and mlog.count('code=0x80040509') == 2 and mlog.count('close fd') == 2,
      'reclaim: device reopened with the start devctl, closed twice')
check(mlog.split('errno=12', 1)[-1].count('ret=12032') > 50, 'reclaim: blocks written after the reopen')
check(r.acks == 120 and r.other == 0 and r.rc == 0, 'reclaim: every frame ACKed, no IDR request, exit 0 (%d %d %s)'
      % (r.acks, r.other, r.rc))

# 7c. the third failure with PMCP_AA_RECLAIM_MAX=2: two reclaims, then MOST given back as before
r = run('reclaim-max', plan_synth([(1, 1, 20000, 20000, False), (149, 0, 1500, 6000, False)], seed=16),
        env_add=dict(RECLAIM_ENV, HOST_MLB_FAIL_AT_BLOCK='100', HOST_MLB_FAIL_REPEAT='100', PMCP_AA_RECLAIM_MAX='2'))
rl = line(r.status, 'most reclaim:')
check(num(rl, 'attempts') == 2 and num(rl, 'IDR_again') == 2, 'reclaim-max: two reclaims %r' % rl)
check(r.dmdt == ['dc 72', 'sc 4 72'] * 3 + ['dc 70 33', 'sc 4 70'], 'reclaim-max: then given back %r' % r.dmdt)
check('no reclaim' in r.status and 'MOST given back (write error errno=12)' in r.status,
      'reclaim-max: the third one goes the old way')
check(r.acks == 150 and r.rc == 0, 'reclaim-max: every frame ACKed, exit 0 (%d %s)' % (r.acks, r.rc))

# 7d. PMCP_AA_RECLAIM_S=0 turns it off; a short write is never reclaimed
r = run('reclaim-off', plan_synth([(1, 1, 20000, 20000, False), (59, 0, 1500, 6000, False)], seed=17),
        env_add=dict(RECLAIM_ENV, PMCP_AA_RECLAIM_S='0'))
check(r.dmdt_before_close == RESTORE and num(line(r.status, 'most reclaim:'), 'attempts') == 0,
      'reclaim-off: MOST given back at once %r' % r.dmdt_before_close)
r = run('reclaim-short', plan_synth([(1, 1, 20000, 20000, False), (59, 0, 1500, 6000, False)], seed=18),
        env_add={'HOST_MLB_PARTIAL': '1', 'PMCP_AA_RECLAIM_S': '4000000000'})
check(r.dmdt_before_close == RESTORE and num(line(r.status, 'most reclaim:'), 'attempts') == 0,
      'reclaim-short: a short write is not reclaimed %r' % r.dmdt_before_close)

# 8. short write (the driver takes part of a block): reported, MOST given back
r = analyse(run('short-write', plan_synth(STEADY, seed=13), env_add={'HOST_MLB_PARTIAL': '1'}))
check('short write' in r.status_before_close and r.dmdt_before_close == RESTORE, 'short-write: reported, MOST given back %r'
      % line(r.status_before_close, 'error:'))
check(num(line(r.status, 'most writes:'), 'short') == 1 and r.acks == 150, 'short-write: counted, ACKs go on (%d)' % r.acks)

# 9. start devctl fails: no MOST, guardian restores, session = analysis
r = run('start-fail', plan_synth([(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False)], seed=14),
        env_add={'HOST_MLB_START_STATUS': '5'})
check(r.dmdt_before_close == RESTORE and 'MOST giving back' in r.status_before_close,
      'start-fail: MOST given back at once, session went on %r' % r.dmdt_before_close)
check('isoTX2 open errno=0 start=5' in r.status_before_close and 'start=5' in line(r.status, 'devctl:'),
      'start-fail: reason and devctl values in the status')
check(r.acks == 30, 'start-fail: every frame ACKed (%d)' % r.acks)

# 10. frames over 256 KB (the old ring slot) go out whole
BIG = [(1, 1, 20000, 20000, False), (5, 0, 1500, 3000, False), (2, 0, 300000, 320000, False), (12, 0, 1500, 3000, False)]
r = analyse(run('big-frames', plan_synth(BIG, seed=15), env_add={'PMCP_AA_ACK_HIGH_PKTS': '1024'}, ack_idle=2.0))
common(r, 'big-frames', 20, lead_min=4500)
check('dropped: large=0' in r.status, 'big-frames: no frame refused (300 KB)')

# 11. start sync (v6) in direct mode: the first IDR repeated while its ACK is held, then every frame in order
r = run('sync', plan_synth([(1, 1, 20000, 20000, False), (59, 0, 1500, 6000, False)], seed=16),
        env_add={'PMCP_AA_SYNC_HOLD_MS': '600', 'PMCP_AA_SYNC_REPEAT_MS': '200', 'PMCP_AA_DIRECT_SYNC_HOLD_MS': '3000'})
sl = line(r.status, 'start sync')
check('plan 600ms every 200ms' in sl, 'sync: v24 hold from PMCP_AA_SYNC_HOLD_MS (DIRECT_SYNC_HOLD_MS gone): %s' % sl)
rep = num(sl, 'IDR_repeats')
fr = [json.loads(l) for l in open(r.P('input/frames.jsonl'))]
first = [x for x in fr if x.get('frame_no') == 1][0]
with open(r.P('input/frames.jsonl'), 'w') as f:   # the repeats are inputs of their own for the analyser
    for x in fr:
        f.write(json.dumps(x) + '\n')
    for k in range(rep):
        f.write(json.dumps(dict(first, frame_no=1 + (k + 1) / 10.0, idx=1000 + k, ring_seq=1000 + k)) + '\n')
analyse(r)
check('done' in sl and rep >= 2, 'sync: done in direct mode %s' % sl)
check(r.analyser_rc == 0 and r.norm['output_aus'] == 60 + rep, 'sync: IDR x %d then 59 frames in the TS (%s AUs)' % (1 + rep, r.norm and r.norm['output_aus']))
check(r.acks == 60, 'sync: one ACK per frame (%d)' % r.acks)

# 12. the shipped gamma settings (v24: direct only, start sync 1500 ms), shorter settle: nothing lost
s3 = open(os.path.join(HERE, '..', '..', 'unit', 'feeder-gamma.conf')).read()
check('PMCP_AA_OUTPUT' not in s3 and 'PACE' not in s3 and 'KF_' not in s3 and 'PMCP_AA_SYNC_HOLD_MS=1500\n' in s3
      and 'PMCP_AA_SETTLE_MS=5000\n' in s3 and 'PMCP_AA_SYNC_REPEAT_MS=500\n' in s3 and 'PMCP_AA_MODE=most\n' in s3,
      'gamma: v24 settings file (direct only, hold 1500 ms, settle 5 s)')
r = run('gamma-direct', plan_synth([(1, 1, 20000, 20000, False), (59, 0, 1500, 6000, False)], seed=17),
        conf=s3.replace('SETTLE_MS=5000', 'SETTLE_MS=200'), env_add={'PMCP_AA_MODE': None, 'PMCP_AA_SETTLE_MS': None})
check('mode=most output=direct' in r.status.split('\n')[0] and 'pacing:' not in r.status and 'start sync: done' in r.status,
      'gamma-direct: mode from feeder.conf, no pacing line, sync on')
check(r.acks == 60 and num(line(r.status, 'AU direct:'), 'sent') >= 60, 'gamma-direct: every frame (%s)' % line(r.status, 'AU direct:'))
check('plan 1500ms every 500ms' in line(r.status, 'start sync'), 'gamma-direct: hold 1500 ms as v14-v23: %s' % line(r.status, 'start sync'))
check('max 18000' not in line(r.status, 'PTS-PCR') and '(target 9000 min 4500 max 11700 min_step 180 slew 0)' in line(r.status, 'PTS-PCR'),
      'gamma-direct: v13 lead max 130 ms: %s' % line(r.status, 'PTS-PCR'))
check('output:' not in r.status, 'gamma-direct: no output line without a stale PMCP_AA_OUTPUT line')

# 12b. v13 (A152): a 3.5 s phone gap and a 4 s silence before the end are in the MOST events; the full status of the
# earlier sessions is kept (v22: in the log directory, feeder-1..3.txt, at most 8 KB each) and the session line has the gap
# and ACK counts (v22: <logdir>/sessions.txt)
SPATH = os.path.join(OUT, 'prev-status', 'status.txt')
LDIR = os.path.join(OUT, 'prev-status', 'logs')
shutil.rmtree(os.path.dirname(SPATH), ignore_errors=True); os.makedirs(os.path.dirname(SPATH))
for k in range(4):
    r = run('prev%d' % k, plan_synth([(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False)], seed=40 + k), status=SPATH,
            pause={15: 3.5} if k == 3 else None, ack_idle=4.0 if k == 3 else 1.0, env_add={'PMCP_AA_LOGDIR': LDIR})
check('phone gap 3' in r.status or 'phone gap 4' in r.status, 'gap: phone gap logged %s' % [l for l in r.status.split('\n') if 'phone gap' in l])
bl = [l for l in r.status.split('\n') if 'no frames 3 s' in l]
check(len(bl) == 2 and 'ACKs waiting 0 (held no)' in bl[-1] and 'queue 0 packets/0 AU' in bl[-1], 'gap: stall noted with ACK/queue state %s' % bl)
pv = [open(os.path.join(LDIR, 'feeder-%d.txt' % k)).read() if os.path.exists(os.path.join(LDIR, 'feeder-%d.txt' % k)) else ''
      for k in (1, 2, 3)]
check(all(x.startswith('PMCP AA FEEDER %s (v%s)' % (FEEDER_VERSION, FEEDER_REV)) for x in pv) and not os.path.exists(os.path.join(LDIR, 'feeder-4.txt'))
      and not any(f.startswith('status.txt-prev') for f in os.listdir(os.path.dirname(SPATH)))
      and all(len(x) <= 8192 for x in pv), 'prev: 3 full statuses kept in the log directory (<= 8 KB), none on the status dir')
check([num(line(x, 'frames='), 'frames') for x in pv] == [30, 30, 30] and pv[0] != pv[1] != pv[2], 'prev: feeder-1..3 are separate sessions')
check(pv[0] == open(SPATH).read() and os.path.exists(SPATH + '.saved'), 'prev: feeder-1 = the last session, saved when it ended')
sess = [l for l in open(os.path.join(LDIR, 'sessions.txt')).read().split('\n') if l]
check(not os.path.exists(os.path.join(OUT, 'prev3', 'pmcp-aa-sessions.txt')), 'session line: no longer in the run directory')
sess = sess[-1:]
check(len(sess) == 1 and '>3s=1' in sess[0] and 'ACK=30' in sess[0]
      and ('last frame 4s before the end' in sess[0] or 'last frame 5s before the end' in sess[0]), 'session line: gaps, last frame, ACKs %s' % sess)

# 13. capture: 2 s of a 5 s stream, Annex B with an AUD per AU, replayable; plus the limit (v22: 1 MB, was 6 MB)
r = run('capture', plan_synth(STEADY, seed=18),
        env_add={'PMCP_AA_CAPTURE_S': '2', 'PMCP_AA_CAPTURE_PATH': os.path.join(OUT, 'capture-files', 'cap', 'aa.h264')})
cp = os.path.join(OUT, 'capture-files', 'cap', 'aa.h264')
data = open(cp, 'rb').read() if os.path.exists(cp) else b''
aus, cur = [], []
for nal in split_nals(data):
    if (nal[0] & 0x1f) == 9:
        if cur: aus.append(cur)
        cur = []
    else:
        cur.append(nal)
if cur: aus.append(cur)
idx = open(cp + '.idx').read().split('\n')[:-1] if os.path.exists(cp + '.idx') else []
sent = [split_nals(a) for a, _, _ in plan_synth(STEADY, seed=18)]
ok = all([n for n in got if (n[0] & 0x1f) not in (7, 8)] == [n for n in want if (n[0] & 0x1f) not in (7, 8, 9)]
         for got, want in zip(aus, sent))
check(50 <= len(aus) <= 66 and len(idx) == len(aus) and ok, 'capture: %d AUs (~2 s at 30 fps), same NALs as sent, idx lines %d'
      % (len(aus), len(idx)))
check(len(aus) and (aus[0][0][0] & 0x1f) == 7 and (aus[0][1][0] & 0x1f) == 8, 'capture: SPS/PPS sent before the first frame kept in front of it')
check('capture: written' in r.status, 'capture: status %s' % line(r.status, 'capture:'))
r = run('capture-limit', plan_synth([(1, 1, 20000, 20000, False), (79, 0, 95000, 105000, False)], seed=19),
        env_add={'PMCP_AA_CAPTURE_S': '600', 'PMCP_AA_CAPTURE_PATH': os.path.join(OUT, 'capture-files', 'big.h264')}, ack_idle=2.0)
sz = os.path.getsize(os.path.join(OUT, 'capture-files', 'big.h264')) if os.path.exists(os.path.join(OUT, 'capture-files', 'big.h264')) else 0
check(0.85 * 2 ** 20 < sz <= 2 ** 20 and 'capture: written' in r.status, 'capture-limit: stopped at the 1 MB limit (%d bytes)' % sz)

# 14. v24: no ring output any more. PMCP_AA_OUTPUT=ring from the environment, an earlier card's aa-extra.conf or a
# feeder.conf changes nothing: MOST through isoTX2, no bridge started, no ring file, the stale lines counted
r = run('ring-gone', plan_synth([(1, 1, 20000, 20000, False), (39, 0, 1500, 6000, False)], seed=20),
        conf='PMCP_AA_MODE=most\nPMCP_AA_OUTPUT=ring\n', extra='PMCP_AA_OUTPUT=ring\n',
        env_add={'PMCP_AA_OUTPUT': 'ring', 'PMCP_AA_RING': '@ring', 'PMCP_AA_BRIDGE': '/bin/false'})
check(os.path.exists(r.P('mlb.ts')) and r.acks == 40 and r.dmdt == RESTORE, 'ring-gone: direct output, every frame, MOST back')
check(r.status.startswith('PMCP AA FEEDER %s (v%s) mode=most output=direct' % (FEEDER_VERSION, FEEDER_REV)),
      'ring-gone: header %r' % r.status.split('\n')[0])
check('output: direct (the only one; PMCP_AA_OUTPUT lines ignored=2)' in r.status, 'ring-gone: stale lines counted %s' % line(r.status, 'output:'))
check(not os.path.exists(r.P('pmcp-aa-bridge.txt')) and not os.path.exists(r.P('pmcp-aa-bridge.pid'))
      and not any(x.startswith(('ring', '@ring')) for x in os.listdir(r.d)), 'ring-gone: no bridge files, no ring file')
check('bridge' not in r.status.lower().replace('carplay bridge', ''), 'ring-gone: no bridge lines in the status')
check(r.other == 0, "ring-gone: no 'K'/'C' byte ever (%d)" % r.other)

# 15. GEM switches (pmcp.sh aa-capture / aa-keepalive) in /mnt/persist/pmcp/aa-extra.conf: they win over the pinned
# feeder.conf, any other key there is ignored (here PMCP_AA_MODE=analyze would turn MOST off)
r = run('extra-switch', plan_synth([(1, 1, 20000, 20000, False), (39, 0, 1500, 6000, False)], seed=21),
        conf='PMCP_AA_MODE=most\n', env_add={'PMCP_AA_MODE': None,
        'PMCP_AA_CAPTURE_PATH': os.path.join(OUT, 'capture-files', 'extra.h264')},
        extra='PMCP_AA_CAPTURE_S=1\nPMCP_AA_MODE=analyze\nPMCP_AA_CAPTURE_PATH=/tmp/x\n')
check(r.status.startswith('PMCP AA FEEDER %s (v%s) mode=' % (FEEDER_VERSION, FEEDER_REV) + 'most output=direct'), 'extra-switch: MODE in aa-extra.conf ignored')
check(os.path.exists(os.path.join(OUT, 'capture-files', 'extra.h264')) and 'capture: written' in r.status,
      'extra-switch: capture switched on there, path key there ignored')
check(r.acks == 40, 'extra-switch: every frame (%d)' % r.acks)

# 15b. any PMCP_AA_OUTPUT value (the old switch, good or bad) is ignored, counted, and changes no file
BAD = ['PMCP_AA_OUTPUT=\n', 'PMCP_AA_OUTPUT=bridge\n', 'PMCP_AA_OUTPUT=direct\n', 'PMCP_AA_OUTPUT=ring \r\n',
       'PMCP_AA_OUTPUT=\xc3\xa9\n', 'PMCP_AA_OUTPUT=junk\nPMCP_AA_OUTPUT=ring\n']
for k, ex in enumerate(BAD):
    r = run('extra-old%d' % k, plan_synth([(1, 1, 20000, 20000, False), (9, 0, 1500, 6000, False)], seed=60 + k),
            conf='PMCP_AA_MODE=most\n', extra=ex)
    before = open(r.P('extra.conf'), newline='').read()
    check(r.rc == 0 and os.path.exists(r.P('mlb.ts')) and r.acks == 10
          and 'PMCP_AA_OUTPUT lines ignored=%d)' % ex.count('PMCP_AA_OUTPUT') in r.status and 'error: stream closed' in r.status
          and before == ex, 'extra-old %r: direct, counted, no error, file unchanged' % ex)

# 16. v16 (A203-AA): priority line; MOST owner file (docs/23 "arbitraz isoTX2" v2)
r = run('owner-steady', plan_synth([(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False)], seed=81))
o = r.mid.get('owner', '')
check(o.startswith('v=1 holder=aa pid=') and r.mid.get('guard') and ('pid=%s ' % r.mid['guard']) in o,
      'owner: mid-session the file names the guardian (it gives MOST back): %r guard=%r' % (o, r.mid.get('guard')))
check(not os.path.exists(r.P('most-src/isotx2')), 'owner: removed after the restore')
check('isoTX2 owner: taken (feeder pid=' in r.status_before_close, 'owner: status line')
check(line(r.status, 'priority: main before=') != '' and ' target=14 ' in line(r.status, 'priority:'),
      'priority: status line, target 14: %r' % line(r.status, 'priority:'))
check(any('priority thread=main' in x for x in r.status.split('\n')), 'priority: event line for the main thread')
r = run('owner-prio-off', plan_synth([(1, 1, 20000, 20000, False), (5, 0, 1500, 6000, False)], seed=82), env_add={'PMCP_AA_PRIO': '0'})
check('priority: off (PMCP_AA_PRIO=0)' in r.status, 'priority: PMCP_AA_PRIO=0 leaves it alone')

cp_live = subprocess.Popen(['sleep', '60'])
def pre_cp(P, pid=cp_live.pid, body=None):
    os.makedirs(P('most-src'), exist_ok=True)
    with open(P('most-src/isotx2'), 'w') as f: f.write(body if body is not None else 'v=1 holder=cp pid=%d since_ms=1\n' % pid)
r = run('owner-cp-live', plan_synth([(1, 1, 20000, 20000, False), (5, 0, 1500, 6000, False)], seed=83),
        env_add={'PMCP_AA_CP_WAIT_MS': '1500'}, pre=pre_cp)
check(r.dmdt == [] and 'CarPlay (isotx2 file)' in r.status and os.path.exists(r.P('most-src/isotx2'))
      and 'holder=cp pid=%d' % cp_live.pid in open(r.P('most-src/isotx2')).read() and r.acks > 0,
      'owner: a live CarPlay holder is waited for, never taken over, no dmdt; the session runs as analysis')
cp_live.kill(); cp_live.wait()
dead = subprocess.Popen(['true']); dead.wait()
r = run('owner-cp-dead', plan_synth([(1, 1, 20000, 20000, False), (5, 0, 1500, 6000, False)], seed=84),
        pre=lambda P: pre_cp(P, pid=dead.pid))
check(len(r.dmdt) >= 4 and 'holder=cp pid=%d dead, removed' % dead.pid in r.status and not os.path.exists(r.P('most-src/isotx2')),
      'owner: a dead holder is removed, MOST taken and given back as usual')
def pre_garbled(P, age):
    pre_cp(P, body='junk')
    t = time.time() - age; os.utime(P('most-src/isotx2'), (t, t))
r = run('owner-garbled-old', plan_synth([(1, 1, 20000, 20000, False), (5, 0, 1500, 6000, False)], seed=85), pre=lambda P: pre_garbled(P, 60))
check(len(r.dmdt) >= 4 and 'unreadable, older than 5 s, removed' in r.status, 'owner: an unreadable file older than 5 s counts as dead')
r = run('owner-garbled-new', plan_synth([(1, 1, 20000, 20000, False), (5, 0, 1500, 6000, False)], seed=86),
        env_add={'PMCP_AA_CP_WAIT_MS': '9000'}, pre=lambda P: pre_garbled(P, 0))
check(len(r.dmdt) >= 4 and 'unreadable, older than 5 s, removed' in r.status,
      'owner: a fresh unreadable file is waited for (a writer between create and write) until it is 5 s old')
r = run('owner-off', plan_synth([(1, 1, 20000, 20000, False), (5, 0, 1500, 6000, False)], seed=88), env_add={'PMCP_AA_OWNER': 'off'})
check(len(r.dmdt) >= 4 and 'isoTX2 owner: off' in r.status_before_close, 'owner: PMCP_AA_OWNER=off = no file')
r = run('owner-nodir', plan_synth([(1, 1, 20000, 20000, False), (5, 0, 1500, 6000, False)], seed=89),
        env_add={'PMCP_AA_OWNER': '/nonexistent-pmcp/x/isotx2'})
check(len(r.dmdt) >= 4 and 'open error errno=' in r.status_before_close, 'owner: no directory for the file does not stop AA')

# 17. v17 (A215-AA): keep-alive pictures while the phone is silent. A real H.264 stream (libx264 baseline, one
# reference, ffmpeg needed), a 3.5 s pause before picture 30: the TS on "MOST" must decode without one error, every
# phone picture to the pixels of the original, every keep-alive picture to a copy of the one before; no ACK for them.
def x264_plan(path, frames=90):
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=800x480:rate=30', '-frames:v', str(frames),
                    '-c:v', 'libx264', '-profile:v', 'baseline', '-x264-params', 'keyint=1000:ref=1:bframes=0:aud=1',
                    '-f', 'h264', path], check=True)
    data = open(path, 'rb').read(); aus, cur = [], b''
    for nal in split_nals(data):
        if (nal[0] & 0x1f) == 9 and cur: aus.append(cur); cur = b''
        cur += b'\x00\x00\x00\x01' + nal
    if cur: aus.append(cur)
    return [(au, k == 0, False) for k, au in enumerate(aus)]


def framemd5(path, fmt):
    r = subprocess.run(['ffmpeg', '-v', 'error', '-err_detect', 'crccheck+bitstream+buffer+explode', '-f', fmt, '-i', path,
                        '-map', '0:v', '-fps_mode', 'passthrough', '-f', 'framemd5', '-'], capture_output=True, text=True)
    return r.returncode, r.stderr.strip(), [l.split(',')[-1].strip() for l in r.stdout.splitlines() if l and not l.startswith('#')]


if shutil.which('ffmpeg') and 'libx264' in subprocess.run(['ffmpeg', '-hide_banner', '-encoders'], capture_output=True, text=True).stdout:
    src = os.path.join(OUT, 'ka-src.h264')
    plan = x264_plan(src)
    rc0, err0, orig = framemd5(src, 'h264')
    r = run('keepalive', plan, pause={30: 3.5}, ack_idle=1.5)
    ka = line(r.status, 'keepalive:')
    rc, err, got = framemd5(r.P('mlb.ts'), 'mpegts')
    n_ka, n_gap = num(ka, 'sent'), num(ka, 'max_in_gap')   # the gap's, plus any after the last picture (silent too)
    check(rc0 == 0 and len(orig) == len(plan), 'keepalive: source decodes (%d pictures)' % len(orig))
    check(2 <= n_gap <= 4 and n_ka - n_gap <= 2 and 'state=ready' in ka and num(ka, 'errors') == 0 and num(ka, 'rewritten') == len(plan) - 30,
          'keepalive: 2-4 pictures in a 3.5 s pause at 1000 ms, the 60 phone pictures after it shifted: %r' % ka)
    check(rc == 0 and err == '', 'keepalive: the TS decodes without an error %s' % err[:200])
    check(len(got) == len(orig) + n_ka, 'keepalive: %d pictures out = %d phone + %d keep-alive' % (len(got), len(orig), n_ka))
    check(got == orig[:30] + [orig[29]] * n_gap + orig[30:] + [orig[-1]] * (n_ka - n_gap),
          'keepalive: phone pictures identical, keep-alive pictures = the picture before the pause')
    check(r.acks == len(plan) and r.other == 0, 'keepalive: one ACK per phone picture only (%d/%d)' % (r.acks, len(plan)))
    check(any('phone gap' in x and 'keepalive=%d' % n_gap in x for x in r.status.split('\n')),
          'keepalive: the gap event names the pictures sent')
    r = run('keepalive-off', plan, pause={30: 3.5}, ack_idle=1.5, extra='PMCP_AA_KEEPALIVE_MS=0\n')
    rc, err, got = framemd5(r.P('mlb.ts'), 'mpegts')
    check('keepalive: every=0ms sent=0' in r.status and 'state=off' in line(r.status, 'keepalive:') and got == orig,
          'keepalive: PMCP_AA_KEEPALIVE_MS=0 in aa-extra.conf (GEM switch) = the phone stream untouched')
    r = run('keepalive-synth', plan_synth([(1, 1, 20000, 20000, False), (20, 0, 1500, 6000, False)], seed=91), pause={10: 2.5})
    check('keepalive: every=1000ms sent=0' in r.status and 'state=ready' not in line(r.status, 'keepalive:'),
          'keepalive: a stream it cannot follow gets none: %r' % line(r.status, 'keepalive:'))
else:
    check(False, 'keepalive: ffmpeg with libx264 needed for section 17')

# 19. v19 (A234-AA): after a reclaim the stream is replayed from the last IDR. A real H.264 stream (libx264, an IDR every
# 90 pictures), a slow device so frames are queued at the steal, ENOMEM mid-stream. The video after the reopen (from the
# AU with the discontinuity flag) must start with SPS/PPS + IDR, decode without one error on its own, and give exactly
# the original pictures from that IDR to the end: the AID ends on the phone's own pictures, no artifacts. ACK = frames.
def ts_video_aus(path):
    """[(discontinuity, keyframe flag, Annex B bytes)] of PID 0x11, one per PES (PUSI)."""
    b = open(path, 'rb').read(); aus = []
    for i in range(0, len(b) - 187, 188):
        p = b[i:i + 188]
        if p[0] != 0x47 or ((p[1] & 0x1f) << 8 | p[2]) != 0x11: continue
        pusi, afc, o, disc, rai = p[1] & 0x40, (p[3] >> 4) & 3, 4, False, False
        if afc & 2:
            if p[4] > 0: disc, rai = bool(p[5] & 0x80), bool(p[5] & 0x40)
            o = 5 + p[4]
        if not afc & 1: continue
        pl = p[o:]
        if pusi:
            pl = pl[9 + pl[8]:]
            aus.append([disc, rai, bytearray()])
        if aus: aus[-1][2] += pl
    return [(d, k, bytes(x)) for d, k, x in aus]


if shutil.which('ffmpeg') and 'libx264' in subprocess.run(['ffmpeg', '-hide_banner', '-encoders'], capture_output=True, text=True).stdout:
    src = os.path.join(OUT, 'gop-src.h264')
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=800x480:rate=30', '-frames:v', '240',
                    '-c:v', 'libx264', '-profile:v', 'baseline', '-x264-params', 'keyint=90:min-keyint=90:scenecut=0:ref=1:bframes=0:aud=1',
                    '-f', 'h264', src], check=True)
    data = open(src, 'rb').read(); gplan, cur = [], b''
    for nal in split_nals(data):
        if (nal[0] & 0x1f) == 9 and cur: gplan.append(cur); cur = b''
        cur += b'\x00\x00\x00\x01' + nal
    if cur: gplan.append(cur)
    gplan = [(au, b'\x00\x00\x00\x01\x65' in au, False) for au in gplan]
    rc0, err0, gorig = framemd5(src, 'h264')
    idr_at = [k for k, x in enumerate(gplan) if x[1]]
    for case, env_extra, pause in (('gop-replay', {}, None), ('gop-off', {'PMCP_AA_RECLAIM_GOP_KB': '0'}, None),
                                   ('gop-keepalive', {'HOST_MLB_FAIL_AT_BLOCK': '110'}, {93: 3.0})):
        env = dict(RECLAIM_ENV, HOST_MLB_FAIL_AT_BLOCK='60', HOST_MLB_BPS='1600000')
        env.update(env_extra)
        r = run(case, gplan, env_add=env, ack_idle=6.0, pause=pause)
        aus = ts_video_aus(r.P('mlb.ts'))
        disc = [k for k, a in enumerate(aus) if a[0]]
        gl = line(r.status, 'gop replay:')
        check(rc0 == 0 and len(gorig) == 240 and idr_at == [0, 90, 180] and len(disc) == 2,
              '%s: source 240 pictures, IDRs %r, two discontinuities in the TS %r' % (case, idr_at, disc))
        if len(disc) < 2: continue
        seg = aus[disc[1]:]
        check(seg[0][1] and b'\x00\x00\x00\x01\x67' in seg[0][2] and b'\x00\x00\x00\x01\x65' in seg[0][2],
              '%s: after the reopen the first AU is SPS/PPS + IDR (flagged)' % case)
        if case != 'gop-keepalive':
            check(num(gl, 'queue_flushed') >= 1, '%s: frames were queued at the steal (%r)' % (case, gl))
        es = r.P('after-reopen.h264')
        open(es, 'wb').write(b''.join(a[2] for a in seg))
        rc, err, got = framemd5(es, 'h264')
        if case == 'gop-keepalive':           # v17 + v19: keep-alive pictures (and shifted phone pictures) are in the record
            ded = [x for k, x in enumerate(got) if k == 0 or x != got[k - 1]]
            start = gorig.index(ded[0]) if ded and ded[0] in gorig else -1
            kl = line(r.status, 'keepalive:')
            check(rc == 0 and err == '' and start in idr_at and ded == gorig[start:] and len(got) > len(ded)
                  and start <= 92 and got.count(gorig[92]) >= 2 and num(kl, 'errors') == 0,
                  '%s: replay over keep-alive pictures decodes without an error to the phone pictures from the IDR at %d '
                  '(%d pictures, %d keep-alive) %s' % (case, start, len(got), len(got) - len(ded), err[:150]))
        elif case == 'gop-replay':
            check(rc == 0 and err == '', '%s: the stream after the reopen decodes on its own without an error %s' % (case, err[:200]))
            start = gorig.index(got[0]) if got and got[0] in gorig else -1
            tail = len(got) - (len(gorig) - start)      # keep-alive pictures after the phone's last one (it is silent then)
            check(start in idr_at and 0 <= tail <= num(line(r.status, 'keepalive:'), 'sent') and
                  got == gorig[start:] + [gorig[-1]] * tail,
                  '%s: it gives exactly the original pictures from the IDR at %d to the end (%d pictures, %d keep-alive after)'
                  % (case, start, len(got), tail))
            check(num(gl, 'replays') == 1 and num(gl, 'no_GOP') == 0 and num(gl, 'frames_replayed') >= 1 and 'state=ready' in gl,
                  '%s: replay counted %r' % (case, gl))
        else:
            check(num(gl, 'no_GOP') == 1 and num(gl, 'replays') == 0 and 'state=off' in gl,
                  '%s: PMCP_AA_RECLAIM_GOP_KB=0: last IDR only, as v15 (%r)' % (case, gl))
            wrong = sum(1 for x in got if x not in gorig)
            check(wrong > 0, '%s: control: the v15 way gives %d of %d pictures the phone never had (A234 artifacts)'
                  % (case, wrong, len(got)))
        check(r.acks == len(gplan) and r.other == 0 and r.rc == 0,
              '%s: one ACK per phone frame, no IDR request, exit 0 (%d/%d %d %s)' % (case, r.acks, len(gplan), r.other, r.rc))
else:
    check(False, 'gop: ffmpeg with libx264 needed for section 19')

# 20. v20 (A249-AA): every PTS at least 2 ms after the previous one, also after a rebase down. Car 27.11 (v19): 31
# rebases down and 14 forced steps of one tick in 191 s; CP's AID decoder model drops an AU whose PTS is under 1 ms after
# the previous one. Control with PMCP_AA_PTS_MIN_STEP_MS=0: the old one-tick steps. CP's slew (2 ms per AU) would let the
# lead run away to seconds here (slow device: 4.2 s), so it stays off by default.
SLOW20 = [(1, 1, 20000, 20000, False), (119, 0, 11000, 13000, False)]
BURST20 = [(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False), (48, 0, 6000, 12000, True), (60, 0, 1500, 6000, False)]
for case, plan, env, kw in (('pts-slow', SLOW20, {'HOST_MLB_BPS': '2000000'}, dict(ack_idle=3.0)),
                            ('pts-burst', BURST20, {'HOST_MLB_BPS': '6000000'}, dict(window=0)),
                            ('pts-stall', STEADY, {'HOST_MLB_STALL_AT_BLOCK': '300', 'HOST_MLB_STALL_MS': '2000'}, dict(ack_idle=3.0))):
    for step in (None, '0'):
        name = case + ('' if step is None else '-old')
        e = dict(env) if step is None else dict(env, PMCP_AA_PTS_MIN_STEP_MS=step)
        ps = plan_synth(plan, seed=6)
        r = analyse(run(name, ps, env_add=e, **kw))
        steps = [t['pts_step'] for t in (r.timing or {}).get('aus', [])[1:]]
        pl = line(r.status, 'PTS-PCR')
        n = len(ps)
        check(r.analyser_rc == 0 and r.norm and r.norm['output_aus'] == n and not r.norm['missing_frame_nos'],
              '%s: every AU once, in order (%s/%d)' % (name, r.norm and r.norm['output_aus'], n))
        if step is None:
            check(steps and min(steps) >= 180 and num(pl, 'rebase_down') >= 1 and 'min_step 180 slew 0' in pl,
                  '%s: PTS step never under 2 ms (min %s ticks), rebased down %d times: %s'
                  % (name, min(steps) if steps else None, num(pl, 'rebase_down'), pl))
            check(r.timing and r.timing['lead_90k_max'] <= 11700 + 180 and r.timing['lead_90k_min'] >= 4500,
                  '%s: lead stays between 50 and 132 ms (%s..%s)' % (name, r.timing and r.timing['lead_90k_min'],
                                                                      r.timing and r.timing['lead_90k_max']))
        else:
            check(steps and min(steps) == 1 and num(pl, 'forced_step') >= 1,
                  '%s: control: the v19 way gives PTS one tick apart (%d forced steps)' % (name, num(pl, 'forced_step')))

# 20b. v20 (A246-AA): the reclaim record lives only while a reclaim can come. The window is uptime (CLOCK_MONOTONIC, the
# same clock here): a session that starts after it takes no record; one that runs into its end frees it; a reclaim that
# uses the last attempt frees it once its replay is over.
mono = int(time.clock_gettime(time.CLOCK_MONOTONIC))
r = run('gop-late', plan_synth([(1, 1, 20000, 20000, False), (59, 0, 1500, 6000, False)], seed=21),
        env_add={'PMCP_AA_RECLAIM_S': str(max(1, mono - 5))})
gl = line(r.status, 'gop replay:')
check('state=not taken (after window)' in gl and num(gl, 'record') == 0 and r.acks == 60 and r.rc == 0,
      'gop-late: a session after the window takes no record (%r)' % gl)
mono = int(time.clock_gettime(time.CLOCK_MONOTONIC))
r = run('gop-window-end', plan_synth([(1, 1, 20000, 20000, False), (179, 0, 1500, 6000, False)], seed=22),
        env_add={'PMCP_AA_RECLAIM_S': str(mono + 3)})
gl = line(r.status, 'gop replay:')
check('state=freed (after window)' in gl and 'gop replay: record freed' in r.status and r.acks == 180 and r.rc == 0,
      'gop-window-end: freed when the window ended, the session goes on (%r)' % gl)
r = run('gop-last-attempt', plan_synth([(1, 1, 20000, 20000, False), (119, 0, 1500, 6000, False)], seed=15),
        env_add=dict(RECLAIM_ENV, PMCP_AA_RECLAIM_MAX='1'))
gl = line(r.status, 'gop replay:')
check(num(gl, 'replays') == 1 and 'state=freed (after window)' in gl and 'record freed' in r.status
      and 'MOST ours again' in r.status and r.acks == 120 and r.rc == 0,
      'gop-last-attempt: replayed once, then freed (no attempt left) (%r)' % gl)

# 20c. v22 (A254-AA): a session killed before it could save itself (no <status>.saved marker) is saved at the next start
def pre_killed(P):
    open(P('status.txt'), 'w').write('PMCP AA FEEDER killed-session\nframes=7\n')
r = run('log-killed', plan_synth([(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False)], seed=23), pre=pre_killed)
lf = [open(r.P('logs/feeder-%d.txt' % k)).read() if os.path.exists(r.P('logs/feeder-%d.txt' % k)) else '' for k in (1, 2)]
check(lf[1].startswith('PMCP AA FEEDER killed-session') and lf[0].startswith('PMCP AA FEEDER %s' % FEEDER_VERSION)
      and os.path.exists(r.P('status.txt.saved')) and os.path.exists(r.P('logs/sessions.txt')),
      'log-killed: the killed session saved at the start (feeder-2), this one at its end (feeder-1)')

# 21. v23 (A255-AA, docs/32): the settings page switch "Navigation map on AID" (file AID_MAP_OFF, exists = Off).
# Off at the start: MOST never taken. Off mid-session: given back exactly as at a session end, the stream goes on.
# On again: MOST taken again by the normal path once there is a chain from an IDR (no IDR request), the chain replayed;
# the stream after the reopen decodes on its own to the phone's pictures.
def mk_off(P): open(P('AID_MAP_OFF'), 'w').close()
def rm_off(P): os.unlink(P('AID_MAP_OFF'))
RESTORE2 = RESTORE + RESTORE
if 'gplan' in dir():
    snap = {}
    def snap_at(P):
        snap['dmdt'] = dmdt_lines(P); snap['owner'] = os.path.exists(P('most-src/isotx2'))
        snap['guard'] = os.path.exists(P('pmcp-aa-guard.pid'))
    for case, pre, at, env, exp_dmdt, exp_start in (
            ('mapoff-start', mk_off, {}, {}, [], None),
            ('mapoff-mid', None, {60: mk_off, 120: snap_at}, {}, RESTORE, None),
            ('mapoff-back', None, {30: mk_off, 60: rm_off}, {'PMCP_AA_RECLAIM_S': '0'}, RESTORE2, 90),
            ('mapoff-back-record', None, {30: mk_off, 60: rm_off}, {'PMCP_AA_RECLAIM_S': '4000000000'}, RESTORE2, 0),
            ('mapoff-start-on', mk_off, {30: rm_off}, {'PMCP_AA_RECLAIM_S': '0'}, RESTORE, 90)):
        snap.clear()
        r = run(case, gplan, env_add=env, ack_idle=4.0, pre=pre, at=at)
        ml = line(r.status, 'AID map switch:')
        check(r.dmdt == exp_dmdt, '%s: dmdt %r' % (case, r.dmdt))
        check(r.acks == len(gplan) and r.other == 0 and r.rc == 0,
              '%s: one ACK per phone frame, no IDR request, exit 0 (%d/%d %d %s)' % (case, r.acks, len(gplan), r.other, r.rc))
        check(not os.path.exists(r.P('most-src/isotx2')) and not os.path.exists(r.P('pmcp-aa-guard.pid')),
              '%s: owner file and guardian marker removed at the end' % case)
        if case == 'mapoff-start':
            check(r.dmdt_at_connect == [] and not os.path.exists(r.P('mlb.ts')) and 'aid-map-off at start: MOST not taken' in r.status
                  and ml.startswith('AID map switch: off') and 'not taken (AID map off)' in r.status,
                  '%s: MOST never taken, no device opened (%r)' % (case, ml))
            continue
        if case == 'mapoff-mid':
            aus = ts_video_aus(r.P('mlb.ts'))
            check(snap.get('dmdt') == RESTORE and not snap.get('owner') and not snap.get('guard'),
                  '%s: MOST given back mid-session, owner file and guardian marker gone (%r)' % (case, snap))
            check('aid-map-off: giving MOST back' in r.status and 'given back (AID map off)' in r.status
                  and num(ml, 'off') == 1 and 30 <= len(aus) <= 80,
                  '%s: event logged, %d AUs went out before Off (%r)' % (case, len(aus), ml))
            continue
        aus = ts_video_aus(r.P('mlb.ts'))
        disc = [k for k, a in enumerate(aus) if a[0]]
        check('aid-map-on: MOST taken again' in r.status and num(ml, 'taken_again') == 1 and num(ml, 'take_failed') == 0
              and ml.startswith('AID map switch: on '),
              '%s: MOST taken again once (%r)' % (case, ml))
        ndisc = 1 if case == 'mapoff-start-on' else 2
        check(len(disc) == ndisc, '%s: %d discontinuities in the TS %r' % (case, ndisc, disc))
        if len(disc) != ndisc: continue
        seg = aus[disc[-1]:]
        check(seg[0][1] and b'\x00\x00\x00\x01\x67' in seg[0][2] and b'\x00\x00\x00\x01\x65' in seg[0][2],
              '%s: after the take the first AU is SPS/PPS + IDR (flagged)' % case)
        es = r.P('after-take.h264')
        open(es, 'wb').write(b''.join(a[2] for a in seg))
        rc, err, got = framemd5(es, 'h264')
        start = gorig.index(got[0]) if got and got[0] in gorig else -1
        tail = len(got) - (len(gorig) - start)
        check(rc == 0 and err == '' and start == exp_start and 0 <= tail <= num(line(r.status, 'keepalive:'), 'sent')
              and got == gorig[start:] + [gorig[-1]] * tail,
              '%s: the stream after the take decodes without an error to the phone pictures from the IDR at %s '
              '(start %d, %d pictures, %d keep-alive) %s' % (case, exp_start, start, len(got), tail, err[:150]))
else:
    check(False, 'mapoff: ffmpeg with libx264 needed for section 21')

# 18. v18 (A235-AA, CP's car simulator): the feeder SIGKILLed right after the dmdt release (gal dying in the first second
# of an AA session), before the device opens or the stream connects: the guardian still gives MOST back, exactly once,
# and removes the owner file and its marker.
def early_kill(case):
    d = os.path.join(OUT, case)
    shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    P = lambda n: os.path.join(d, n)
    srv = socket.socket(); srv.bind(('127.0.0.1', 0)); srv.listen(1)
    open(P('feeder.conf'), 'w').close()
    env = {k: v for k, v in os.environ.items() if not k.startswith(('PMCP_', 'HOST_MLB_'))}
    env.update(PMCP_AA_CONF=P('feeder.conf'), PMCP_AA_STATUS=P('status.txt'),
               PMCP_AA_DMDT=os.path.join(HERE, 'fake_dmdt.sh'),
               PMCP_AA_ACK=P('ack.sock'), PMCP_AA_FLUSH_DEV=P('flush.dev'), FAKE_DMDT_LOG=P('dmdt.log'), PMCP_AA_RUNDIR=d,
               PMCP_AA_MODE='most', PMCP_AA_MOST_DEV=P('mlb.ts'), PMCP_AA_SETTLE_MS='200',
               PMCP_AA_CP_READY=P('cp.ready'), PMCP_AA_CONF_EXTRA=P('extra.conf'), PMCP_AA_OWNER=P('most-src/isotx2'),
               PMCP_AA_PRIO='0')
    feeder = subprocess.Popen([FEEDER, 'tcp://127.0.0.1:%d' % srv.getsockname()[1]], env=env)
    released = wait_for(lambda: 'sc 4 72' in dmdt_lines(P), 5)
    feeder.send_signal(signal.SIGKILL); feeder.wait()
    t_kill = time.time()
    back = wait_for(lambda: dmdt_lines(P)[-2:] == ['dc 70 33', 'sc 4 70'] and not os.path.exists(P('pmcp-aa-guard.pid')), 5)
    time.sleep(0.5)                               # nothing more may come
    dm = dmdt_lines(P)
    check(released and back and dm == ['dc 72', 'sc 4 72', 'dc 70 33', 'sc 4 70'],
          '%s: SIGKILL right after the dmdt release: MOST given back exactly once (%r, %.1fs)'
          % (case, dm, time.time() - t_kill - 0.5))
    check(not os.path.exists(P('most-src/isotx2')) and not os.path.exists(P('pmcp-aa-guard.pid')),
          '%s: owner file and guardian marker removed' % case)
    check(not os.path.exists(P('mlb.ts')), '%s: no device opened' % case)
    srv.close()


early_kill('early-kill')

# 22. v24: cases of the old ring host test (run_host_test.py, removed with the ring output) that are not about the ring.
# 22a. analysis mode touches nothing: no dmdt, no device, no owner file; the stream is parsed and every frame ACKed
r = run('analyze', plan_synth([(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False), (1, 1, 20000, 20000, False),
                               (29, 0, 1500, 6000, False)], seed=90), env_add={'PMCP_AA_MODE': 'analyze'})
check(r.dmdt == [] and r.dmdt_at_connect == [] and not os.path.exists(r.P('mlb.ts')) and not os.path.exists(r.P('most-src/isotx2')),
      'analyze: no dmdt, no device, no owner file')
check('mode=analyze time=' in r.status.split('\n')[0] and 'frames=60 IDR=2' in r.status and 'CAVLC' in r.status
      and 'direct output' not in r.status, 'analyze: summary parsed %r' % r.status.split('\n')[:3])
check(r.acks == 60 and r.other == 0 and r.rc == 0, 'analyze: one ACK per frame (%d)' % r.acks)
# 22b. mode from the settings file (as on the unit); path keys there are ignored (dmdt, device, status stay the test's)
r = run('conf-mode', plan_synth([(1, 1, 20000, 20000, False), (19, 0, 1500, 6000, False)], seed=91),
        conf='# pmcp\nPMCP_AA_MODE=most\nPMCP_AA_DMDT=/nonexistent\nPMCP_AA_MOST_DEV=/nonexistent\nPMCP_AA_RUNDIR=/nonexistent\n',
        env_add={'PMCP_AA_MODE': None})
check(r.dmdt == RESTORE and os.path.exists(r.P('mlb.ts')) and r.acks == 20, 'conf-mode: most from feeder.conf, path keys ignored %r' % r.dmdt)
# 22c. the default settings: no start sync, the v9 diagnostics lines (windows, gaps, large frames: two 20 KB IDRs = none)
r = run('defaults', plan_synth([(1, 1, 40000, 40000, False), (29, 0, 1500, 6000, False), (1, 1, 40000, 40000, False),
                                (29, 0, 1500, 6000, False)], seed=92))
st = r.status.split('\n')
check('start sync' not in r.status, 'defaults: no start sync')
check(any(l.startswith('frames per 10s (from 0s, oldest->now): ') for l in st) and any(l.startswith('gaps: last frame ') for l in st)
      and any(l.startswith('large frames >=32KB: 2 last') for l in st), 'defaults: windows, gaps, large frames %s'
      % [l for l in st if l.startswith('large frames')])
check(line(r.status, 'MOST ').startswith('MOST taken (direct) AU=60 SPS/PPS=') or 'AU=60 ' in line(r.status, 'MOST '),
      'defaults: MOST line counts AUs %r' % line(r.status, 'MOST '))
# 22d. the previous session's guardian still alive for ~1.5 s: wait, then take MOST; alive longer than
# PMCP_AA_WAIT_MS: no takeover, analysis, reason shown, every frame still ACKed
holder = []
def guard_alive(sec):
    def pre(P):
        pid = int(subprocess.run(['sh', '-c', 'sleep %s >/dev/null 2>&1 & echo $!' % sec], capture_output=True, text=True).stdout)
        holder.append(pid)
        open(P('pmcp-aa-guard.pid'), 'w').write('%d\n' % pid)
    return pre
wms = lambda l: int(l.split(': ')[1].split('ms')[0])
r = run('prev-guard', plan_synth([(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False)], seed=93), pre=guard_alive(1.5))
wl = line(r.status, 'wait before MOST takeover:')
check(r.dmdt_at_connect == ['dc 72', 'sc 4 72'] and wl and 1300 <= wms(wl) <= 3000 and '(previous AA session)' in wl,
      'prev-guard: waited, then took MOST %r %r' % (r.dmdt_at_connect, wl))
r = run('prev-guard-busy', plan_synth([(1, 1, 20000, 20000, False), (19, 0, 1500, 6000, False)], seed=94), pre=guard_alive(10),
        env_add={'PMCP_AA_WAIT_MS': '800'})
check('MOST busy (previous AA session)' in r.status and r.dmdt == [] and r.acks == 20, 'prev-guard-busy: no takeover, reason, ACKs')
# 22e. CarPlay's bridge (carplay-bridge.ready; no /proc here, so the marker alone counts) for ~1.5 s: wait, then take
# MOST; longer than PMCP_AA_CP_WAIT_MS: no takeover
def cp_alive(sec):
    def pre(P):
        open(P('cp.ready'), 'w').close()
        pid = int(subprocess.run(['sh', '-c', '(sleep %s; rm -f %s) >/dev/null 2>&1 & echo $!' % (sec, P('cp.ready'))],
                                 capture_output=True, text=True).stdout)
        holder.append(pid)
    return pre
r = run('cp-wait', plan_synth([(1, 1, 20000, 20000, False), (29, 0, 1500, 6000, False)], seed=95), pre=cp_alive(1.5))
wl = line(r.status, 'wait before MOST takeover:')
check(r.dmdt_at_connect == ['dc 72', 'sc 4 72'] and wl and 1300 <= wms(wl) <= 3000 and '(CarPlay bridge)' in wl,
      'cp-wait: waited for CarPlay, then took MOST %r' % wl)
r = run('cp-busy', plan_synth([(1, 1, 20000, 20000, False), (19, 0, 1500, 6000, False)], seed=96), pre=cp_alive(10),
        env_add={'PMCP_AA_CP_WAIT_MS': '800'})
check('MOST busy (CarPlay bridge)' in r.status and r.dmdt == [] and r.acks == 20, 'cp-busy: no takeover, reason, ACKs')
for pid in holder:
    try: os.kill(pid, signal.SIGKILL)
    except ProcessLookupError: pass
# 22f. the hook SIGKILLs the feeder mid-stream: the guardian gives MOST back and removes the owner file and its marker
def kill_mid(case):
    d = os.path.join(OUT, case)
    shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    P = lambda n: os.path.join(d, n)
    srv = socket.socket(); srv.bind(('127.0.0.1', 0)); srv.listen(1)
    open(P('feeder.conf'), 'w').close()
    env = {k: v for k, v in os.environ.items() if not k.startswith(('PMCP_', 'HOST_MLB_'))}
    env.update(PMCP_AA_CONF=P('feeder.conf'), PMCP_AA_STATUS=P('status.txt'), PMCP_AA_DMDT=os.path.join(HERE, 'fake_dmdt.sh'),
               PMCP_AA_ACK=P('ack.sock'), PMCP_AA_FLUSH_DEV=P('flush.dev'), FAKE_DMDT_LOG=P('dmdt.log'), PMCP_AA_RUNDIR=d,
               PMCP_AA_MODE='most', PMCP_AA_MOST_DEV=P('mlb.ts'), PMCP_AA_SETTLE_MS='200', PMCP_AA_CP_READY=P('cp.ready'),
               PMCP_AA_CONF_EXTRA=P('extra.conf'), PMCP_AA_OWNER=P('most-src/isotx2'), PMCP_AA_LOGDIR=P('logs'),
               PMCP_AA_MAPOFF_FILE='off', PMCP_AA_PRIO='0')
    feeder = subprocess.Popen([FEEDER, 'tcp://127.0.0.1:%d' % srv.getsockname()[1]], env=env)
    srv.settimeout(10); conn, _ = srv.accept()
    conn.sendall(b''.join(hs.SC + n for n in (hs.sps(), hs.pps())))
    for a, _, _ in plan_synth([(1, 1, 20000, 20000, False), (19, 0, 1500, 6000, False)], seed=97):
        conn.sendall(a); time.sleep(0.033)
    opened = os.path.exists(P('mlb.ts')) and os.path.exists(P('most-src/isotx2'))
    feeder.send_signal(signal.SIGKILL); feeder.wait()
    back = wait_for(lambda: dmdt_lines(P) == RESTORE and not os.path.exists(P('pmcp-aa-guard.pid')), 5)
    check(opened and back and not os.path.exists(P('most-src/isotx2')),
          '%s: SIGKILL mid-stream: the guardian gave MOST back, owner file and marker gone (%r)' % (case, dmdt_lines(P)))
    conn.close(); srv.close()


kill_mid('kill-mid')

print('runs kept in', OUT)
print('FAILED CHECKS: %d' % len(fails))
sys.exit(1 if fails else 0)
