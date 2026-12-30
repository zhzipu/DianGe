# SPDX-FileCopyrightText: 2026 zhzipu
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Build Resources/emoji.tsv from Unicode emoji-test.txt version 16.0."""
from pathlib import Path
import sys

groups = {}
for line in Path(sys.argv[1]).read_text().splitlines():
    if line.startswith('# group: '):
        group = line.split(': ')[1]
    if '; fully-qualified' not in line:
        continue
    sequence = ''.join(chr(int(n, 16)) for n in line.split(';')[0].split())
    groups.setdefault(group, []).append(sequence)

with Path('Resources/emoji.tsv').open('w') as out:
    for name, items in groups.items():
        print(name, len(items))
        out.write('\t'.join([name] + items) + '\n')
