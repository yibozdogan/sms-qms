"""Numaralı paragraflı genelgeler (ör. UOD-2015/9, UOD-2017/6) için ayrıştırıcı.

Genelgede MADDE yoktur; "1. Amaç", "2. Kapsam" gibi numaralı başlıklar vardır. Her numaralı başlık
bir madde olur (ref "Madde N"). Numaralı başlıktan önceki giriş metni "Giriş", son numaralı başlıktan
sonra gelen ve imza/kapanış cümlesinden önce biten numarasız hüküm metni "Son hüküm" olarak eklenir.
"""
import re
from parse import tidy

HEAD = re.compile(r'^(\d{1,2})\.\s+(\S.{1,70})$')


def parse_genelge(lines, start_after, closing, last_heading_tail=None):
    """lines: künyesi atılmış satırlar. start_after: giriş metninin başladığı satırdan hemen önceki satırın deseni
    (ör. r'^UOD – 2015/9$'). closing: kapanış cümlesinin deseni (ör. r'^Bilgi edinilmesini').
    last_heading_tail: son numaralı maddeden sonra başlayan numarasız hüküm metninin ilk satırının deseni."""
    lines = [l.strip() for l in lines]
    s = next(i for i, l in enumerate(lines) if re.search(start_after, l)) + 1
    e = next(i for i in range(s, len(lines)) if re.search(closing, lines[i]))
    heads, expect = [], 1
    for i in range(s, e):
        m = HEAD.match(lines[i])
        if m and int(m.group(1)) == expect:
            heads.append((i, expect, m.group(2).strip())); expect += 1
    reqs = []
    intro = tidy(lines[s:heads[0][0]])
    if intro:
        reqs.append({'ref': 'Giriş', 'heading': 'Giriş', 'body': intro})
    tail_start = e
    if last_heading_tail:
        tail_start = next(i for i in range(heads[-1][0], e) if re.search(last_heading_tail, lines[i]))
    for k, (i, n, title) in enumerate(heads):
        end = heads[k + 1][0] if k + 1 < len(heads) else tail_start
        reqs.append({'ref': f'Madde {n}', 'heading': title, 'body': tidy(lines[i:end])})
    if tail_start < e:
        reqs.append({'ref': 'Son hüküm', 'heading': 'Geçiş ve başvuru hükmü', 'body': tidy(lines[tail_start:e])})
    return reqs
