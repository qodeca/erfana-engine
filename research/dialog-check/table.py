"""Compares runs of the dialog test: table.py <folder with the results> <name> [<name> ...], one <name>.json per run."""
import json
import os
import sys

if len(sys.argv) < 3:
    raise SystemExit(__doc__)
folder, names = sys.argv[1], sys.argv[2:]
runs = []
for name in names:
    with open(os.path.join(folder, name + '.json'), encoding='utf-8') as f:
        runs.append({(r['kind'], r['host'], r['act']): (r['shown'], r['left']) for r in json.load(f)['results']})
width = max(12, *(len(n) + 2 for n in names))
print('case (boxes shown -> boxes left)'.ljust(42) + ''.join(n.ljust(width) for n in names))
different = 0
for case in dict.fromkeys(c for run in runs for c in run):
    values = [run.get(case) for run in runs]
    same = len(set(values)) == 1
    different += not same
    cells = ''.join((f'{v[0]} -> {v[1]}' if v else 'not run').ljust(width) for v in values)
    print(' '.join(case).ljust(42) + cells + ('' if same else 'DIFFERENT'))
if len(names) > 1:
    print(f'{different} cases are different')
