#!/usr/bin/env python3
"""Baseline uygulanabilirlik kararlarını üretir: Excel (1 Uygulanabilirlik + 4a sınıflandırma) + izlenebilirlik.json -> kararlar.json.
Kural: çelişkili maddeler CONFLICTS tablosuna göre karara bağlanır (Yusuf, 2026-12-16: EFB ve FDM uygulanır, kalanı uygulanmaz); 4a'da 'operasyon gereği uygulanmaz' -> not_applicable; diğerleri AI önerisi.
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

import re
# Çelişki çözümü (Yusuf, 2026-12-16). Sıra önemli: ilk eşleşen kural uygulanır.
CONFLICTS = [
    (r'SPA\.EFB\.', 'applicable', 'EFB kullanılıyor; el kitapları SPA.EFB kapsamında'),
    (r'ORO\.AOC\.130', 'applicable', 'FDM: kapsama giren (MCTOM > 27.000 kg) uçak işletildiğinde uygulanır'),
    (r'SPA\.LVO\.', 'not_applicable', 'LVO onayı yok; el kitapları onay alınırsa diye atıf veriyor'),
    (r'ORO\.CC\.|CAT\.IDE\.A\.230', 'not_applicable', 'Kabin görevlisi taşınmıyor; el kitapları atanırsa diye atıf veriyor'),
    (r'SPA\.PBN\.', 'not_applicable', 'PBN özel onayı (AR) yok'),
    (r'SPA\.DG\.', 'not_applicable', 'Tehlikeli madde taşıma onayı yok'),
    (r'^Madde', 'not_applicable', 'Otorite / üçüncü taraf yükümlülüğü; işletme el kitabında karşılık gerekmez'),
    (r'.', 'not_applicable', 'Uçak tipi / operasyon gereği uygulanmaz'),
]
def resolve_conflict(ref):
    for pat, karar, why in CONFLICTS:
        if re.search(pat, ref): return karar, f'Baseline 2026-12-16 (çelişki kararı): {why}'

items = []
for r in wb['1 Uygulanabilirlik'].iter_rows(min_row=2, values_only=True):
    belge, ref, _, sugg, sugg_note, _, _, _, _, _, mark = r[:11]
    if not belge or not ref: continue
    sinif, reason = cls.get((belge, ref), ('', ''))
    if (mark or '').startswith('ÇELİŞKİ'):
        karar, note = resolve_conflict(ref)
        items.append(dict(belge=belge, ref=ref, karar=karar, not_=note))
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
