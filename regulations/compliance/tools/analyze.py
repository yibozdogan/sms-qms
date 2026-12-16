#!/usr/bin/env python3
"""El kitabı <-> mevzuat kütüphanesi atıf analizi (tek seferlik)."""
import json, glob, os, re, collections, pickle, sys

LIB = '/home/user/sms-qms/regulations/data'
ROOT = sys.argv[1] if len(sys.argv) > 1 else '/mnt/user-data/uploads/A000_Aeroglobe'

# ---------------------------------------------------------------- library
lib = {}      # slug -> {ref: rec}
libdoc = {}   # slug -> (code, label)
for d in sorted(glob.glob(f'{LIB}/*/*/')):
    slug = d.rstrip('/').split('/')[-1]
    base = [x for x in glob.glob(d + '*.json') if os.path.basename(x).count('.') == 1][0]
    app = base.replace('.json', '.applicability.json')
    m = json.load(open(base)); a = {r['ref']: r for r in json.load(open(app))['results']}
    reg = m['regulation']
    libdoc[slug] = (reg.get('code') if isinstance(reg, dict) else str(reg), m['revision'].get('label') if isinstance(m['revision'], dict) else '', reg.get('title', '') if isinstance(reg, dict) else '')
    lib[slug] = {}
    for r in m['requirements']:
        s = a.get(r['ref'], {})
        lib[slug][r['ref']] = dict(heading=r.get('heading') or '', body=r.get('body') or '',
                                   sugg=s.get('suggestion', ''), note=s.get('note', ''))

# ---------------------------------------------------------------- manuals
def p(rel): return os.path.join(ROOT, rel)
MANUALS = [
 ('OM-A', "02_Flight Ops/02.1_Manuals/M-02-01_Operations_Manual_Part_A/_kaynak/M-02-01_Operations_Manual_Part_A_EN.md", 'APPENDIX A — COMPLIANCE MATRIX'),
 ('OM-C', "02_Flight Ops/02.1_Manuals/M-02-03_Operations_Manual_Part_C/_kaynak/M-02-03_Operations_Manual_Part_C_EN.md", 'Appendix A — Compliance Matrix'),
 ('OM-D', "03_Training/03.1_Manuals/Operations_Manual_Part_D/_kaynak/OM-D_Operations_Manual_Part_D_EN.md", 'Appendix A — Compliance Matrix'),
 ('CMM', "04_Compliance/04.1_Manuals/M-04-00_Compliance_Monitoring_Manual/_kaynak/M-04-00_Compliance_Monitoring_Manual_EN.md", 'APPENDIX C. COMPLIANCE MATRIX'),
 ('SMM', "05_Safety/05.1_Manuals/M-05-00_Safety_Management_Manual/_kaynak/M-05-00_Safety_Management_Manual_EN.md", 'APPENDIX B. COMPLIANCE MATRIX'),
 ('ERP', "05_Safety/05.1_Manuals/M-05-01_Emergency_Response_Plan/_kaynak/M-05-01_Emergency_Response_Plan_EN.md", 'APPENDIX G — COMPLIANCE MATRIX'),
 ('OSP', "06_Security/06.1_Manuals/M-06-01_Operator_Security_Programme/_kaynak/M-06-01_Operator_Security_Programme_EN.md", 'APPENDIX A — COMPLIANCE MATRIX'),
 ('CAME', "08_Technical (CAMO)/08.1_Manuals/M-08-00_Continuing_Airworthiness_Management_Exposition/_kaynak/M-08-00_Continuing_Airworthiness_Management_Exposition_EN.md", 'APPENDIX A. COMPLIANCE MATRIX'),
 ('AMP', "08_Technical (CAMO)/08.1_Manuals/M-08-01_Aircraft_Maintenance_Programme_CL650/_kaynak/M-08-01_AMP_CL650_EN.md", 'ANNEX D — COMPLIANCE MATRIX'),
 ('CMM-RF', "04_Compliance/04.1_Manuals/M-04-00_Compliance_Monitoring_Manual/M-04-00_Reference_Framework_EN.md", None),
]
for f in sorted(glob.glob(ROOT + '/*/*/_kaynak/[PT]-*.md')):
    name = os.path.basename(f).rsplit('_', 1)[0]
    MANUALS.append((name, os.path.relpath(f, ROOT), 'Appendix 5 — Compliance Matrix' if name == 'P-FO-001' else None))

# ---------------------------------------------------------------- aliases
ALIAS = [  # (regex, slug)
 (r'SHT[- ]UYUMLULUK[ -]?İZLEME|SHT-Uyumluluk', 'sht-uyumluluk-izleme'),
 (r'SHT[- ]OPS[- ]N[- ]O', 'sht-ops-n-o'),
 (r'SHT[- ]OPS[- ]UOD[- /]?EB|SHT-UOD/EB', 'sht-ops-uod-eb'),
 (r'SHT[- ]OPS', 'sht-ops'), (r'SHT[- ]CAM', 'sht-cam'), (r'SHY[- ]CA\b', 'shy-ca'),
 (r'SHT[- ]SMS', 'sht-sms'), (r'SHY[- ]SMS', 'shy-sms'), (r'SHT[- ]17\.3', 'sht-17-3'),
 (r'SHT[- ]18\b', 'sht-18'), (r'SHT[- ]OLAY', 'sht-olay'), (r'SHY[- ]OLAY', 'shy-olay'),
 (r'SHY[- ]G[ÜU]VENL[İI]K', 'shy-guvenlik'), (r'SHY[- ]6A[- ]?(?:Ek(?:ler|leri)?|Annex(?:es)?)', 'shy-6a-ekler'),
 (r'SHY[- ]6A', 'shy-6a'), (r'SHT[- ]6AF', 'sht-6af'), (r'SHT[- ]APAM', 'sht-apam'), (r'SHT[- ]BPU', 'sht-bpu'),
 (r'SHT[- ]DENET[İI]M', 'sht-denetim'), (r'SHT[- ]FCL', 'sht-fcl'), (r'SHT[- ]FTL(?:/HG)?', 'sht-ftl-hg'),
 (r'SHT[- ]GRF', 'sht-grf'), (r'SHT[- ]K[İI]RALAMA', 'sht-kiralama'), (r'SHT[- ]MED', 'sht-med'),
 (r'SHY[- ]1\b', 'shy-1'), (r'SHY[- ]7\b', 'shy-7'), (r'SHUO[- ]?4208', 'shuo4208'), (r'HKY[- ]13', 'hky-13'),
 (r'GM[- ]2025/1', 'gm-2025-1'), (r'HUD[- ]2017/1', 'hud-2017-1'), (r'HUD[- ]2020/1', 'hud-2020-1'), (r'HUD[- ]2022/1', 'hud-2022-1'),
 (r'UED[- ]2017/1', 'ued-2017-1'), (r'UED[- ]2023/2', 'ued-2023-2'), (r'UED[- ]2023/6', 'ued-2023-6'), (r'UED[- ]2024/1', 'ued-2024-1'),
 (r'UED[- ]2026/1', 'ued-2026-1'), (r'UOD[- ]2011/1', 'uod-2011-1'), (r'UOD[- ]2015/9', 'uod-2015-9'), (r'UOD[- ]2017/6', 'uod-2017-6'),
 (r'UOD[- ]2018/3', 'uod-2018-3'), (r'UOD[- ]2021/1', 'uod-2021-1'),
 (r'(?:EU|Regulation \(EU\))\s*(?:No\.?\s*)?452/2014', 'eu-452-2014'), (r'UK\s*(?:Regulation\s*)?(?:\(EU\)\s*)?(?:No\.?\s*)?452/2014', 'uk-452-2014'),
 (r'14\s*CFR\s*(?:Part\s*)?129', 'cfr-129'), (r'14\s*CFR\s*(?:Part\s*)?211', 'cfr-211'), (r'14\s*CFR\s*(?:Part\s*)?212', 'cfr-212'),
]
ALIAS_RE = [(re.compile(r'(?<![A-Za-z0-9])(?:' + a + r')(?![A-Za-z0-9])'), s) for a, s in ALIAS]
OTHER_DOC_RE = re.compile(r'(?<![A-Za-z0-9])((?:SHY|SHT|UOD|UED|HUD|SHUO|HKY)[- ][A-ZİÜĞŞÇÖ0-9][A-Za-zİÜĞŞÇÖ0-9./-]*)')

RULE_RE = re.compile(r'(?<![A-Za-z0-9.])(?:(AMC\d*|GM\d*)\s+(?:to\s+)?)?'
                     r'((?:ORO|CAT|SPA|CAMO|FCL|MED|TCO|NCC)(?:\.[A-Z]+)*\.\d+[A-Z]?(?:\.[A-Z]+)?|M\.A\.\d+[A-Z]?)'
                     r'((?:\([a-zA-Z0-9]+\))*)((?:\s*(?:,|&|and)\s*\([a-zA-Z0-9]+\)(?:\([a-zA-Z0-9]+\))*)*)')
ART_RE = re.compile(r'[\s,:]*(?:Madde|Md\.|Article|Articles|Art\.|Arts\.|Section|§)?\s*'
                    r'((?:Geçici|Provisional|Temporary)\s+)?(\d+[A-Z]?)((?:\s?\([a-zçğıöşü0-9]+\))*)')
EK_RE = re.compile(r'[\s,:]*(?:Annex|Ek|Appendix)[- ]?(\d+)((?:\s?\([a-zçğıöşü0-9]+\))*)')


ROMAN = {'i','ii','iii','iv','v','vi','vii','viii','ix','x','xi','xii'}
def ptype(t, prevtypes=()):
    if t.isdigit(): return 'd'
    if t in ROMAN and (len(t) > 1 or 'r' in prevtypes): return 'r'
    if t.isupper(): return 'U'
    return 'l'
def contref(prev, tok):
    """prev='X(a)(6)(c)(1)', tok='(3)(ii)' -> 'X(a)(6)(c)(3)(ii)'"""
    base = re.sub(r'(\([^()]*\))+$', '', prev)
    groups = re.findall(r'\(([^()]*)\)', prev[len(base):])
    first = re.match(r'\(([^()]*)\)', tok).group(1)
    types = [ptype(g) for g in groups]
    tt = ptype(first, types)
    for k in range(len(groups) - 1, -1, -1):
        if types[k] == tt or (tt == 'r' and types[k] == 'l' and groups[k] in ROMAN):
            return base + ''.join('(' + g + ')' for g in groups[:k]) + tok
    return base + tok

def rule_slug(pref, code):
    part = code.split('.')[0]
    if pref:
        if part == 'ORO': return 'ear-air-ops-oro'
        if part == 'CAT': return 'ear-air-ops-cat'
        if part == 'SPA': return 'ear-air-ops-spa'
        if part == 'TCO': return 'ear-tco'
        return None
    return {'ORO': 'sht-ops', 'CAT': 'sht-ops', 'SPA': 'sht-ops', 'CAMO': 'sht-cam', 'M': 'sht-cam',
            'FCL': 'sht-fcl', 'MED': 'sht-med', 'TCO': 'eu-452-2014'}.get(part)

def parens(s): return re.sub(r'\s+', '', s or '')

def extract(line):
    """returns list of (slug, ref, raw) and list of unknown doc tokens"""
    out = []
    line = re.sub(r'\b(AMC\d+)\s+and\s+(GM\d+)\s+([A-Z][A-Za-z0-9.()]+)', r'\1 \3; \2 \3', line)
    for m in RULE_RE.finditer(line):
        pref, code, sub, cont = m.groups()
        slug = rule_slug(pref, code)
        if not slug: continue
        pfx = (pref + ' ') if pref else ''
        if pref and re.fullmatch(r'(AMC|GM)', pref): pfx = pref + '1 '  # "GM to X" -> belirsiz numara
        out.append((slug, pfx + code + parens(sub), m.group(0)))
        prev = pfx + code + parens(sub)
        for c in re.findall(r'(\([a-zA-Z0-9]+\)(?:\([a-zA-Z0-9]+\))*)', cont or ''):
            prev = contref(prev, c)
            out.append((slug, prev, m.group(0)))
    # document + article
    hits = []
    for rx, slug in ALIAS_RE:
        for m in rx.finditer(line):
            if any(m.start() < e and m.end() > s for s, e, _ in hits): continue
            hits.append((m.start(), m.end(), slug))
    hits.sort()
    for i, (s, e, slug) in enumerate(hits):
        nxt = hits[i + 1][0] if i + 1 < len(hits) else len(line)
        seg = line[e:nxt]
        seg = re.split(r'[;|]', seg)[0]
        found = False
        pos = 0; first = True
        while True:
            em = EK_RE.match(seg, pos)
            if em:
                out.append((slug, f'Ek-{em.group(1)}' + parens(em.group(2)), line[s:e] + seg[:em.end()])); found = True
                pos = em.end()
            else:
                am = ART_RE.match(seg, pos)
                if not am or (not first and not re.match(r'\s*(?:,|and|ve|&|–|-)', seg[pos:])) and not first:
                    if am is None: break
                if am and (first or True):
                    # require separator for non-first
                    if not first:
                        sep = re.match(r'\s*(?:,|and|ve|&)\s*', seg[pos:])
                        if not sep: break
                        am = ART_RE.match(seg, pos + sep.end())
                        if not am: break
                    num = am.group(2)
                    if slug.startswith(('sht-ops', 'sht-cam', 'sht-fcl', 'sht-med')) and not re.search(r'Madde|Article|Art\.', am.group(0)):
                        # SHT-OPS ORO... gibi kural kodları RULE_RE ile yakalandı; çıplak sayı belirsiz
                        if not re.match(r'\s*\d', am.group(0)): break
                    if slug in ('cfr-129', 'cfr-211', 'cfr-212'):
                        ref = f'§ {slug[-3:]}.{num}' + parens(am.group(3)) if '.' not in num else f'§ {num}'
                    elif slug in ('eu-452-2014', 'uk-452-2014'):
                        ref = f'Article {num}' + parens(am.group(3))
                    elif slug == 'shy-6a-ekler':
                        ref = f'Ek-{num}'
                    elif slug == 'shuo4208':
                        ref = f'Gereklilik {num}'
                    else:
                        ref = ('Geçici Madde ' if am.group(1) else 'Madde ') + num + parens(am.group(3))
                    # cümle içinde rastgele sayı yakalamayı azalt: ilk sayıdan sonra metin gelirse dur
                    if int(re.sub(r'\D', '', num) or 0) > 400: break
                    out.append((slug, ref, line[s:e] + seg[:am.end()])); found = True
                    pos = am.end()
                else:
                    break
            first = False
            # sub-continuation: ",(c)" after article
            while True:
                sm = re.match(r'\s*,\s*(\([a-zçğıöşü0-9]+\)(?:\([a-zçğıöşü0-9]+\))*)', seg[pos:])
                if not sm or not out: break
                out.append((slug, contref(out[-1][1], parens(sm.group(1))), sm.group(0))); pos += sm.end()
        if not found:
            out.append((slug, '', line[s:e]))
    unknown = []
    for m in OTHER_DOC_RE.finditer(line):
        tok = m.group(1).rstrip('.,/-')
        if not any(rx.match(line, m.start()) for rx, _ in ALIAS_RE):
            unknown.append(tok)
    return out, unknown

# ---------------------------------------------------------------- resolve
def resolve(slug, ref):
    """-> (matched_ref or None, kind) kind: exact|ancestor|doc"""
    L = lib.get(slug)
    if L is None: return None, 'nolib'
    if not ref: return None, 'doc'
    if ref in L: return ref, 'exact'
    r = ref
    while True:
        r2 = re.sub(r'\([^()]*\)$', '', r)
        if r2 == r: break
        r = r2
        if r in L: return r, 'ancestor'
    # AMC numara belirsiz: "GM1 X" yoksa herhangi bir AMC/GM X
    m = re.match(r'(AMC|GM)\d+ (.*)', ref)
    if m:
        for k in L:
            if re.match(r'(AMC|GM)\d+ ' + re.escape(m.group(2)) + r'(\(|$)', k): return k, 'ancestor'
    return None, 'unresolved'

def covers(cite, libref):
    return libref == cite or libref.startswith(cite + '(') or cite.startswith(libref + '(')

# ---------------------------------------------------------------- scan
cites = []     # dict(manual, part(body/matrix), line, heading, slug, ref, matched, kind, raw)
unknown_docs = collections.defaultdict(lambda: collections.Counter())
for mid, rel, mx in MANUALS:
    lines = open(p(rel), encoding='utf-8').read().split('\n')
    part = 'body'; heading = ''
    for i, ln in enumerate(lines, 1):
        if ln.startswith('#'):
            if mx and ln.lstrip('#').strip().upper() == mx.upper(): part = 'matrix'
            elif part == 'matrix' and re.match(r'#\s', ln): part = 'body-after'
            heading = ln.lstrip('#').strip()[:90]
        ex, unk = extract(ln)
        for t in unk: unknown_docs[t][mid] += 1
        for slug, ref, raw in ex:
            mref, kind = resolve(slug, ref)
            cites.append(dict(manual=mid, part='matrix' if part == 'matrix' else 'body', line=i, heading=heading,
                              slug=slug, ref=ref, matched=mref, kind=kind, raw=raw.strip()[:120],
                              text=ln.strip()[:300]))
pickle.dump(dict(cites=cites, unknown=dict((k, dict(v)) for k, v in unknown_docs.items()), lib=lib, libdoc=libdoc,
                 manuals=[(a, b, c) for a, b, c in MANUALS]), open('/tmp/ek/scan.pkl', 'wb'))
c = collections.Counter((x['kind']) for x in cites)
print(len(cites), c)
print(collections.Counter(x['manual'] for x in cites))
print(collections.Counter((x['manual'], x['part']) for x in cites if x['part'] == 'matrix'))
