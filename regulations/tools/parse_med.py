"""SHT-MED Rev.4 ayrıştırıcı. Girdi: `pdftotext -layout SHT-MED-Rev4.pdf sht-med.layout.txt` (SHGM sitesindeki PDF).

Düz pdftotext çıktısında bent harfleri ve metin ayrı satırlara dağıldığı için -layout çıktısı kullanılır; satır girintisi
ve fazla boşluklar tek boşluğa indirilir. Sayfa numaraları ("10 / 45") atılır; PDF'te sayfa künyesi yoktur.

Kapsam (Yusuf kararı): talimatın ana metni (Madde 1-19, Geçici Madde 1), "EK - HAVACILIK SAĞLIK GEREKLİLİKLERİ"nin giriş
paragrafı ("Ek" kaydı) ve ALT BÖLÜM A (MED.A.0xx). ALT BÖLÜM B, C ve D alınmaz.
"""
import re, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from parse import parse as parse_articles, tidy, LIMIT
from parse_ops import nxt

PAGE = re.compile(r'^\s*\d+ / 45\s*$')
CODE = re.compile(r'^MED\.A\.\d{3}$')
SUB = re.compile(r'^([a-zçğıöşü])\)')
HEAD_INDENT = 8  # kural başlıkları ve KISIM satırları ortalıdır; gövde satırları en çok 4 boşluk girintilidir


def squash(l):
    # Madde 10(6)'daki iki sütunlu üye tablosu (ÜYELER / GÖREVLERİ): sütunlar " | " ile ayrılır.
    l = re.sub(r'(\S) {5,}(\S)', r'\1 | \2', l.strip())
    return re.sub(r'\s{2,}', ' ', l)


def indent(l):
    return len(l) - len(l.lstrip())


def clean(text):
    """Sayfa ayracı ve sayfa numarası satırlarını atar; sayfa sonundaki boş satırlar da atılır."""
    out, after_page = [], False
    for l in text.replace('\f', '\n').split('\n'):
        if PAGE.match(l):
            while out and not out[-1].strip():
                out.pop()
            after_page = True
            continue
        if after_page and not l.strip():
            continue
        after_page = False
        out.append(l.rstrip())
    return out


def find(L, pred, start=0):
    return next(i for i in range(start, len(L)) if pred(L[i]))


def parse_rules(lines, parent):
    """Kural başlığı ortalı bir satırdır, kural kodu ("MED.A.020") altında tek başına durur. Üst düzey bentler sütun 0'daki
    a), b)… satırlarıdır; 1), 2)… alt bentleri girintilidir ve bölünmez."""
    lines = [l for l in lines if l.strip()]
    codes = [i for i, l in enumerate(lines) if CODE.match(l.strip())]
    reqs = []
    for k, c in enumerate(codes):
        code = lines[c].strip()
        assert c > 0 and indent(lines[c - 1]) >= HEAD_INDENT and not lines[c - 1].strip().startswith('KISIM'), code
        heading = squash(lines[c - 1])
        end = codes[k + 1] - 1 if k + 1 < len(codes) else len(lines)
        raw = lines[c + 1:end]
        # Kuraldan sonra gelen ortalı KISIM/ALT BÖLÜM satırları gövdeye girmez.
        while raw and indent(raw[-1]) >= HEAD_INDENT:
            raw.pop()
        assert not any(indent(l) >= HEAD_INDENT for l in raw), code
        body = [squash(l) for l in raw]
        text = tidy(body)
        starts, expect = [], {'a'}
        for j, l in enumerate(raw):
            m = SUB.match(l) if indent(l) <= 1 else None
            if m and m.group(1) in expect:
                starts.append((j, m.group(1))); expect = nxt(m.group(1))
        if len(text) > LIMIT and len(starts) >= 2:
            head = tidy(body[:starts[0][0]])
            reqs.append({'ref': code, 'heading': heading, 'body': head if head else f'{code} {heading}', 'parent_ref': parent})
            for j, (s, letter) in enumerate(starts):
                e = starts[j + 1][0] if j + 1 < len(starts) else len(body)
                reqs.append({'ref': f'{code}({letter})', 'parent_ref': code, 'body': tidy(body[s:e])})
        else:
            reqs.append({'ref': code, 'heading': heading, 'body': text, 'parent_ref': parent})
    return reqs


def parse_med(text):
    L = clean(text)
    ek = find(L, lambda l: l.strip() == 'EK')
    reqs = parse_articles([squash(l) for l in L[:ek]])
    for r in reqs:
        if r.get('parent_ref') is None: r.pop('parent_ref', None)
    title = find(L, lambda l: l.strip() == 'HAVACILIK SAĞLIK GEREKLİLİKLERİ', ek)
    a = find(L, lambda l: l.strip().startswith('ALT BÖLÜM A'), title)
    b = find(L, lambda l: l.strip().startswith('ALT BÖLÜM B'), a)
    intro = [squash(l) for l in L[title + 1:a] if l.strip()]
    reqs.append({'ref': 'Ek', 'heading': 'Havacılık Sağlık Gereklilikleri', 'body': tidy(intro)})
    reqs += parse_rules(L[a + 1:b], 'Ek')
    refs = [r['ref'] for r in reqs]
    dup = {x for x in refs if refs.count(x) > 1}
    assert not dup, f'yinelenen ref: {dup}'
    return reqs
