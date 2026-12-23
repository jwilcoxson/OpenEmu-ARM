"""Summarize local log stream output. Keep raw traces outside source control."""
import json
import sys
from collections import defaultdict
from datetime import datetime
from statistics import median, quantiles

events = defaultdict(list)
gpu = []
callbacks = defaultdict(list)
with open(sys.argv[1]) as stream:
    for line in stream:
        if not line.startswith('{'):
            continue
        event = json.loads(line)
        name = event.get('signpostName')
        if not name or event.get('subsystem') != 'org.openemu.baseline':
            continue
        stamp = datetime.strptime(event['timestamp'], '%Y-%m-%d %H:%M:%S.%f%z').timestamp()
        events[name].append(stamp)
        if name == 'FramePresented':
            callbacks[event['processID']].append(stamp)
        if name == 'FinalGPU':
            gpu.append(float(event['eventMessage'].split('=')[1]))


def report(label, values):
    if len(values) < 2:
        sys.exit('Insufficient samples for ' + label)
    p95 = quantiles(values, n=100, method='inclusive')[94]
    print(f'{label} n={len(values)} median={median(values)*1000:.3f} ms p95={p95*1000:.3f} ms')


inputs = sorted(events['FixtureInput'])
greens = sorted(events['GreenObserved'])
if len(inputs) != 2 or len(greens) != 2 or not inputs[0] < greens[0] < inputs[1] < greens[1]:
    sys.exit('Need a complete fresh and copied profile recording')
for start, end in zip(inputs, greens):
    print(f'Input to green observation {(end-start)*1000:.1f} ms')
if len(callbacks) != 2:
    sys.exit('Expected two distinct helpers')
gaps = []
for frames in callbacks.values():
    frames.sort()
    gaps.extend(b-a for a, b in zip(frames, frames[1:]))
report('Presentation callbacks', gaps)
report('Final GPU command buffer', gpu)
print('Audio short reads', len(events['AudioShortRead']))
