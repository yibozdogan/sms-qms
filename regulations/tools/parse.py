import re, json, sys

ART = re.compile(r'^(EK MADDE|GEÇİCİ MADDE|MADDE)\s+(\d+(?:/[A-Z])?)\s*[–-]')
PREFIX = r'^(?:EK MADDE|GEÇİCİ MADDE|MADDE)\s+\d+(?:/[A-Z])?\s*[–-]\s*'
REFNAME = {'MADDE': 'Madde', 'EK MADDE': 'Ek Madde', 'GEÇİCİ MADDE': 'Geçici Madde'}
EK = re.compile(r'^EK ?[–-] ?(\d+)\s*$')
FIKRA = re.compile(r'^\((\d+)\)')
BOLUM = re.compile(r'^(\S+\s+)?(BÖLÜM|KISIM)\s*$')
LIMIT = 1500

def clean_pages(text, footer_start=None, header_end=None, drop=(), footer_fields=()):
    out = []
    for page in text.split('\f'):
        lines = page.split('\n')
        if header_end is not None:
            for i, l in enumerate(lines[:12]):
                if l.strip() == header_end:
                    lines = lines[i + 1:]
                    break
        if footer_start is not None:
            for i in range(len(lines) - 1, -1, -1):
                if lines[i].strip() == footer_start:
                    tail = [l for l in lines[i + 1:] if l.strip() and not any(re.fullmatch(f, l.strip()) for f in footer_fields)]
                    lines = lines[:i] + tail
                    break
        lines = [l for l in lines if not any(re.fullmatch(d, l.strip()) for d in drop)]
        out.extend(lines)
    return [l.rstrip() for l in out]

def tidy(lines):
    s = '\n'.join(lines).strip('\n')
    s = re.sub(r'\n{3,}', '\n\n', s)
    return s.strip()

def prev_nonblank(lines, i):
    j = i - 1
    while j >= 0 and not lines[j].strip():
        j -= 1
    return j

def split_fikra(ref, heading, body, order):
    lines = body.split('\n')
    starts, expect = [], 1
    for i, l in enumerate(lines):
        m = FIKRA.match(re.sub(PREFIX, '', l) if i == 0 else l)
        if m and int(m.group(1)) == expect:
            starts.append(i); expect += 1
    if len(body) <= LIMIT or len(starts) < 2:
        return None
    items = [{'ref': ref, 'heading': heading, 'body': heading}]
    for k, s in enumerate(starts):
        e = starts[k + 1] if k + 1 < len(starts) else len(lines)
        chunk = lines[s:e]
        if k == 0 and s == 0:
            chunk = [re.sub(PREFIX, '', chunk[0])] + chunk[1:]
        items.append({'ref': f'{ref}({k+1})', 'parent_ref': ref, 'body': tidy(chunk)})
    if starts[0] > 0:
        # Fıkra öncesi metin (örn. değişiklik notu) üst maddenin gövdesine eklenir.
        items[0]['body'] = tidy(lines[:starts[0]])
    return items

def parse(lines, end_marker=None, ek_titles=True, skip_eks=(), split_eks=True):
    arts = [i for i, l in enumerate(lines) if ART.match(l.strip())]
    eks = [i for i, l in enumerate(lines) if EK.match(l.strip())]
    eks = [i for i in eks if i > arts[-1]]
    stop = len(lines)
    if end_marker:
        for i in range(arts[-1], len(lines)):
            if re.search(end_marker, lines[i]):
                stop = i; break
    if eks: stop = min(stop, eks[0])
    reqs = []
    for k, a in enumerate(arts):
        am = ART.match(lines[a].strip())
        num = am.group(2)
        h = prev_nonblank(lines, a)
        heading = lines[h].strip()
        if k + 1 < len(arts):
            nh = prev_nonblank(lines, arts[k + 1])
            end = nh
            p = prev_nonblank(lines, nh)
            pp = prev_nonblank(lines, p)
            if pp >= 0 and BOLUM.match(lines[pp].strip()):
                end = pp
        else:
            end = stop
            while end > a and re.fullmatch(r'\s*(\d+\.)?\s*', lines[end - 1]):
                end -= 1
        body = tidy([l.strip() for l in lines[a:end]])
        ref = f'{REFNAME[am.group(1)]} {num}'
        sp = split_fikra(ref, heading, body, len(reqs))
        reqs.extend(sp if sp else [{'ref': ref, 'heading': heading, 'body': body}])
    for k, e in enumerate(eks):
        num = EK.match(lines[e].strip()).group(1)
        if num in skip_eks: continue
        end = eks[k + 1] if k + 1 < len(eks) else len(lines)
        t = e + 1
        while not lines[t].strip(): t += 1
        heading = lines[t].strip()
        rest = [l.strip() for l in lines[t + 1:end]]
        m = re.match(r'^(\((?:Değişik|Ek)[^)]*\))\s*(.+)$', heading)
        if m:
            heading = m.group(2)
            rest = [m.group(1)] + rest
        body = tidy(rest)
        ref = f'Ek-{num}'
        sp = split_fikra(ref, heading, body, len(reqs)) if split_eks else None
        reqs.extend(sp if sp else [{'ref': ref, 'heading': heading, 'body': body}])
    return reqs
