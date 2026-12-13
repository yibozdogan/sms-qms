"""SHT-FCL (Değ. 01, 11.06.2025) ayrıştırıcı. Girdi: `pdftotext -layout "SHT-FCL (11.06.2025).pdf" sht-fcl.layout.txt`.

Düz pdftotext çıktısında bent harfleri ((a), (1)) ve metinleri ayrı satırlara dağıldığı için -layout çıktısı kullanılır;
satır girintisi ve iki yana yaslama boşlukları tek boşluğa indirilir (parse_foreign.squash gibi).

Kapsam (Yusuf kararı): talimatın ana metni (Madde 1-12, Geçici Madde 1) ve Ek-1 (Part-FCL) ALT BÖLÜM A (FCL.0xx),
H (FCL.7xx), J (FCL.9xx), K (FCL.10xx). ALT BÖLÜM B-G ve I ile Ek 1.1 ... Ek 1.10 ve Ek-2 alınmaz.
"""
import re, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from parse import parse as parse_articles, tidy, LIMIT

FOOTER = re.compile(r'^\s*SHT-FCL\s+Yayım Tarihi\s+Değişiklik No\s+Değişiklik Tarihi\s+Sayfa\s*$')
FOOTER_VALUES = re.compile(r'^\s*04/09/2024\s+01\s+11/06/2025\s+\d+\s*$')
SUBPART = re.compile(r'^ALT BÖLÜM ([A-K])$')
KISIM = re.compile(r'^KISIM \d+\s*[—–-]')
# Kural başlığı sütun 0'dadır (en çok 1 boşluk): "FCL.700      Başlık", "FCL.905.TRI TRI – ...", "FCL.1005.IRE IRE — ...".
RULE = re.compile(r'^(FCL\.\d{3,4}(?:\.[A-Za-z]+)?)\.?\s+(\S.*)$')
LETTER = re.compile(r'^\(([a-z]{1,2})\)')
UP = 'A-ZÇĞİÖŞÜ'


def squash(l):
    return re.sub(r'\s{2,}', ' ', l).strip()


def indent(l):
    return len(l) - len(l.lstrip())


def clean(text):
    """Sayfa ayracını kaldırır, her sayfanın altındaki künye tablosunu (iki satır) atar. Satırlar girintisiyle döner."""
    out, after_footer = [], False
    for l in text.replace('\f', '\n').split('\n'):
        if FOOTER.match(l) or FOOTER_VALUES.match(l):
            # Sayfa sonu boş satırları da atılır; madde gövdesinde sayfa geçişi boş satır bırakmasın.
            while out and not out[-1]:
                out.pop()
            after_footer = True
            continue
        if after_footer and not l.strip():
            continue
        after_footer = False
        out.append(l.rstrip())
    return out


def find(L, pred, start=0):
    return next(i for i in range(start, len(L)) if pred(L[i]))


def drop_headers(lines):
    """ALT BÖLÜM satırını ve ardından gelen büyük harfli alt bölüm adını, KISIM satırlarını ve boş satırları atar."""
    out, i = [], 0
    while i < len(lines):
        s = lines[i].strip()
        if SUBPART.match(s):
            i += 1
            while i < len(lines) and (not lines[i].strip() or (lines[i].strip() == lines[i].strip().upper() and not RULE.match(lines[i].strip()) and not KISIM.match(lines[i].strip()))):
                i += 1
            continue
        if KISIM.match(s) or not s:
            i += 1; continue
        out.append(lines[i])
        i += 1
    return out


def next_letters(c):
    # (d) -> (e) veya araya eklenmiş (da); (da) -> (db) veya (e)
    if len(c) == 1:
        return {chr(ord(c) + 1), c + 'a'}
    return {c[0] + chr(ord(c[1]) + 1), chr(ord(c[0]) + 1)}


def join_heading(heading, lines, i):
    """İki satıra taşan kural başlığı: başlık "—" ile bitiyorsa ya da sonraki satır küçük harfle başlayan kısa bir
    satırsa (ör. "kısıtlanması", "gereklilikler — Uçaklar") başlığa eklenir."""
    while i < len(lines):
        nxt = squash(lines[i])
        if heading.endswith(('—', '–')) or (nxt[:1].islower() and len(nxt) < 45 and not heading.endswith('.')):
            heading = heading + ' ' + nxt
            i += 1
        else:
            break
    return heading, i


def parse_rules(lines, parent):
    lines = drop_headers(lines)
    heads = [i for i, l in enumerate(lines) if indent(l) <= 1 and (m := RULE.match(l.strip())) and m.group(2)[0].isupper()]
    reqs = []
    for k, h in enumerate(heads):
        code, heading = RULE.match(lines[h].strip()).groups()
        heading = squash(heading)
        end = heads[k + 1] if k + 1 < len(heads) else len(lines)
        heading, b = join_heading(heading, lines, h + 1)
        raw = lines[b:end]
        body = [squash(l) for l in raw]
        text = tidy(body)
        # Üst düzey bentler sütun 0'daki (a), (b)… satırlarıdır; alt (1), (i) listeleri girintilidir.
        starts, expect = [], None
        for j, l in enumerate(raw):
            m = LETTER.match(l.strip()) if indent(l) <= 1 else None
            if m and (expect is None or m.group(1) in expect):
                starts.append((j, m.group(1))); expect = next_letters(m.group(1))
        if len(text) > LIMIT and len(starts) >= 2:
            head = tidy(body[:starts[0][0]])
            reqs.append({'ref': code, 'heading': heading, 'body': head if head else f'{code} {heading}', 'parent_ref': parent})
            for j, (s, letter) in enumerate(starts):
                e = starts[j + 1][0] if j + 1 < len(starts) else len(body)
                reqs.append({'ref': f'{code}({letter})', 'parent_ref': code, 'body': tidy(body[s:e])})
        else:
            reqs.append({'ref': code, 'heading': heading, 'body': text, 'parent_ref': parent})
    return reqs


def subpart(L, letter, start=0):
    return find(L, lambda l: l.strip() == f'ALT BÖLÜM {letter}', start)


def parse_fcl(text):
    L = clean(text)
    ek1 = find(L, lambda l: l.strip() == 'EK-1')
    reqs = parse_articles([squash(l) for l in L[:ek1]])
    for r in reqs:
        if r.get('parent_ref') is None: r.pop('parent_ref', None)
    reqs.append({'ref': 'Ek-1', 'heading': 'SHT-FCL', 'body': 'SHT-FCL'})
    a = subpart(L, 'A', ek1); b = subpart(L, 'B', a)
    h = subpart(L, 'H', b); i = subpart(L, 'I', h)
    j = subpart(L, 'J', i); k = subpart(L, 'K', j)
    k_end = find(L, lambda l: l.strip() == 'Ek 1.1', k)
    for s, e in ((a, b), (h, i), (j, k_end)):
        reqs += parse_rules(L[s:e], 'Ek-1')
    for r in reqs:
        if r.get('parent_ref') is None: r.pop('parent_ref', None)
    refs = [r['ref'] for r in reqs]
    dup = {x for x in refs if refs.count(x) > 1}
    assert not dup, f'yinelenen ref: {dup}'
    return reqs
