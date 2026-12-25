"""Collect the English side of every bilingual call. Run from the repo root."""
import glob, json, re

def literal(s, i, lang):
    """Parse a string literal starting at s[i]=='"'. Returns (text_with_{n}, end) or None."""
    if s[i] != '"' or s.startswith('"""', i): return None
    i += 1; out = []; n = 0
    def skip_group(j, op, cl):
        depth = 1
        while j < len(s) and depth:
            if s[j] == '"':
                r = literal(s, j, lang)
                if not r: return None
                j = r[1]; continue
            depth += (s[j] == op) - (s[j] == cl); j += 1
        return j
    while i < len(s):
        c = s[i]
        if c == '"': return ''.join(out), i + 1
        if c == '\n': return None
        hole = None
        if lang == 'swift' and s.startswith('\\(', i): hole = skip_group(i + 2, '(', ')')
        elif lang == 'kt' and s.startswith('${', i): hole = skip_group(i + 2, '{', '}')
        elif lang == 'kt' and c == '$' and i + 1 < len(s) and (s[i+1].isalpha() or s[i+1] == '_'):
            hole = re.compile(r'\w+').match(s, i + 1).end()
        if hole:
            out.append('{%d}' % n); n += 1; i = hole; continue
        if c == '\\':
            out.append({'n': '\n', 't': '\t', '"': '"', '\\': '\\', "'": "'", '$': '$'}.get(s[i+1], s[i:i+2])); i += 2; continue
        out.append(c); i += 1
    return None

def calls(path, lang, names):
    s = open(path, encoding='utf-8').read()
    for m in re.finditer(r'(?<![\w.])(?:%s)\(\s*' % names, s):
        if re.search(r'func\s+$|fun\s+$', s[max(0, m.start()-12):m.start()]): continue
        a = literal(s, m.end(), lang) if s[m.end()] == '"' else None
        if a:
            comma = re.compile(r'\s*,\s*').match(s, a[1])
            if comma and s[comma.end()] == '"':
                b = literal(s, comma.end(), lang)
                if b and re.compile(r'\s*[,)]').match(s, b[1]):
                    yield a[0], b[0], None; continue
        yield None, None, f'{path}:{s.count(chr(10), 0, m.start()) + 1}'

def collect():
    keys, missed = {}, []
    for root, ext, names, lang in [('ios/JourneyControl', 'swift', 'JL|appText|tr|text', 'swift'),
                                   ('Android/app/src/main/java', 'kt', 'L', 'kt')]:
        for f in sorted(glob.glob(root + '/**/*.' + ext, recursive=True)):
            f = f.replace('\\', '/')
            if f.endswith('JourneyI18n.swift'): continue
            for ar, en, bad in calls(f, lang, names):
                if bad: missed.append(bad)
                elif en.strip(): keys.setdefault(en, ar)
    src = open('ios/JourneyControl/Services/JourneyLocalization.swift', encoding='utf-8').read()
    block = src[src.index('journeyStoredTranslations: [String: String] = ['):]
    block = block[:block.index('\n]')]
    for line in block.split('\n'):
        m = re.match(r'\s*"((?:[^"\\]|\\.)*)"\s*:\s*"((?:[^"\\]|\\.)*)"', line)
        if m: keys.setdefault(m.group(2).replace('\\"', '"'), m.group(1))
    return keys, missed
