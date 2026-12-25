"""Check part*.tsv against keys.json and write the i18n.json both apps load.
Row: index|ckb|fa|tr|es|de|fr. An empty cell keeps the English text."""
import glob, json, re, sys
keys = json.load(open('i18n/keys.json', encoding='utf-8'))
LANG = ['ckb', 'fa', 'tr', 'es', 'de', 'fr']
TOKEN = re.compile(r'\{\d\}|%(?:\.\d)?[dfs@]|%%')
rows, bad = {}, []
for f in sorted(glob.glob('i18n/part*.tsv')):
    for n, line in enumerate(open(f, encoding='utf-8'), 1):
        line = line.rstrip('\n')
        if not line: continue
        cells = line.split('|')
        if len(cells) != 7: bad.append((f, n, 'cells=%d' % len(cells), line[:50])); continue
        i = int(cells[0]); key = keys[i]
        values = [c.replace('\\n', '\n') for c in cells[1:]]
        for lang, v in zip(LANG, values):
            if v and sorted(TOKEN.findall(v)) != sorted(TOKEN.findall(key)):
                bad.append((f, i, lang, 'placeholders differ', key[:50]))
            elif v and '%' in key and re.findall(r'%(?:\.\d)?[dfs@]', v) != re.findall(r'%(?:\.\d)?[dfs@]', key):
                bad.append((f, i, lang, 'format order differs', key[:50]))
        rows[i] = values
print('translated', len(rows), 'of', len(keys))
missing = [i for i in range(len(keys)) if i not in rows]
print('first missing', missing[:8])
for b in bad[:40]: print(*b)
print('problems', len(bad))
if '--write' in sys.argv and not bad:
    table = {keys[i]: v for i, v in sorted(rows.items()) if any(v)}
    for p in ('ios/JourneyControl/i18n.json', 'Android/app/src/main/assets/i18n.json'):
        import os; os.makedirs(os.path.dirname(p), exist_ok=True)
        json.dump(table, open(p, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
    print('written')
