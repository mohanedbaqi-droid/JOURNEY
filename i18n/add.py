"""Append rows 'English|ckb|fa|tr|es|de|fr' from a text file: py -I i18n/add.py rows.txt"""
import json, sys, os
here = os.path.dirname(os.path.abspath(__file__))
keys = json.load(open(os.path.join(here, 'keys.json'), encoding='utf-8'))
have = set(keys); out = []
for line in open(sys.argv[1], encoding='utf-8').read().split('\n'):
    if not line: continue
    cells = line.split('|')
    if len(cells) != 7: sys.exit('bad row: ' + line)
    key = cells[0].replace('\\n', '\n')
    if key in have: continue
    have.add(key); keys.append(key); out.append('|'.join([str(len(keys) - 1)] + cells[1:]))
json.dump(keys, open(os.path.join(here, 'keys.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
n = 9
while os.path.exists(os.path.join(here, 'part%02d.tsv' % n)): n += 1
open(os.path.join(here, 'part%02d.tsv' % n), 'w', encoding='utf-8').write('\n'.join(out) + '\n')
print('added', len(out))
