#!/usr/bin/env python3
"""Baseline uygulanabilirlik kararlarını üretir: Excel (1 Uygulanabilirlik + 4a sınıflandırma) + izlenebilirlik.json -> kararlar.json.
Kural: çelişkili madde karar bekler (null); 4a'da 'operasyon gereği uygulanmaz' -> not_applicable; diğerleri AI önerisi.
Kullanım: decisions.py <xlsx> <izlenebilirlik.json> <kararlar.json>"""
import json, sys
from openpyxl import load_workbook

xl, trace_path, out = sys.argv[1:4]
wb = load_workbook(xl, read_only=True)
cls = {}
for r in wb['4a Atıfsız sınıflandırma'].iter_rows(min_row=2, values_only=True):
    cls[(r[2], r[3])] = (r[0] or '', r[7] or '')
trace = json.load(open(trace_path))
evidence = {}
for it in trace['items']:
    places = []
    for col, cov in it['kapsama'].items():
        if cov['durum'] in ('yesil', 'acik_yesil'):
            for i, _ in cov['yerler']:
                p = trace['yerler'][i]
                s = f"{p['dokuman']} {p['bolum']}".strip()
                if s not in places: places.append(s)
    if places: evidence[(it['belge'], it['ref'])] = places

items = []
for r in wb['1 Uygulanabilirlik'].iter_rows(min_row=2, values_only=True):
    belge, ref, _, sugg, sugg_note, _, _, _, _, _, mark = r[:11]
    if not belge or not ref: continue
    sinif, reason = cls.get((belge, ref), ('', ''))
    if (mark or '').startswith('ÇELİŞKİ'):
        items.append(dict(belge=belge, ref=ref, karar=None, not_='Çelişki: öneri uygulanmaz, el kitabı atıf veriyor — karar gerekli'))
        continue
    if sinif.startswith('1'):
        items.append(dict(belge=belge, ref=ref, karar='not_applicable', not_=f'Baseline 2026-12-16: operasyon gereği uygulanmaz. {reason}'.strip()))
        continue
    if sugg not in ('applicable', 'not_applicable'): continue
    note = (sugg_note or '').strip()
    ev = evidence.get((belge, ref))
    if sugg == 'applicable' and ev:
        note = (note + ' ' if note else '') + 'El kitabı: ' + ', '.join(ev[:6]) + (' …' if len(ev) > 6 else '')
    items.append(dict(belge=belge, ref=ref, karar=sugg, not_=note or 'Baseline 2026-12-16'))
for it in items: it['not'] = it.pop('not_')
json.dump(dict(baseline='2026-12-16', items=items), open(out, 'w'), ensure_ascii=False, separators=(',', ':'))
from collections import Counter
print(len(items), Counter(i['karar'] for i in items))
