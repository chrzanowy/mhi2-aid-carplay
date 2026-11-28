#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Table of the intersection matrix (fakecar.py isx-* cells, docs/28): python3 -I isx_table.py DIR (isx-*.json)."""
import glob
import json
import os
import sys

ORDER = {'kf5': 0, 'kf10': 1, 'kf30': 2, 'time1s': 3}
rows = [json.load(open(f)) for f in glob.glob(os.path.join(sys.argv[1], 'isx-*.json'))]
rows.sort(key=lambda r: (r['stall'], -r['fps'], ORDER[r['kf']]))
print('| cell | PCR clock: late / overflow / broken ms / freeze ms | PLL clock: late / broken ms / max late ms '
      '| bridge: drops / latency resets / IDR wait max ms / rebase up / slew / forced / queue_hi |')
print('|---|---|---|---|')
for r in rows:
    p, l, b = r['pcr'], r['pll'], r['bridge']
    print('| %s | %d / %d / %d%s / %s | %d / %d%s / %.0f | %s / %s / %s / %s / %s / %s / %s |' % (
        r['cell'], p['late'], p.get('overflow', 0), p['broken_ms'], ' (open)' if p['broken_open'] else '',
        p.get('freeze_ms_max', '-'),
        l['late'], l['broken_ms'], ' (open)' if l['broken_open'] else '', l['late_ms_max'],
        b.get('drops'), b.get('latency_resets'), b.get('idr_wait_ms_max', '-'), b.get('rebase_up'), b.get('pts_slew'),
        b.get('pts_forced'), b.get('queue_hi')))
