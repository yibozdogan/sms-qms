"""SHT-CAM Rev.09 ayrıştırıcı. Girdi: `pdftotext -layout SHT-CAM Rev.09.pdf sht-cam.layout.txt`.

Kapsam: Genel Hükümler (Madde 1-29, Geçici Madde 1-2), EK-1 Part-M BÖLÜM A (M.A.xxx) ve Part-M ilave
gereklilikleri (EK-1.1 ... EK-1.6), EK-4 Part-CAMO BÖLÜM A (CAMO.A.xxx). BÖLÜM B'ler, Part-ML, Part-MD,
Part-CAO, İHA ekleri ve AMC/GM blokları aktarılmaz.
"""
import re, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from parse import parse as parse_articles, tidy, LIMIT
from parse_ops import split_letters

HDR = 'Sürekli Uçuşa Elverişlilik Yönetimi Talimatı (SHT-CAM)'
FOOTER = 'SHT-CAM Rev.09'
UP = 'A-ZÇĞİÖŞÜ'
SECTION = re.compile(r'^(ALT ?BÖLÜM|BÖLÜM [AB]\b|PART-M İLAVE|PART-CAMO$)')
AMC = re.compile(r'^(AMC|GM)\d+\s')
TOC = re.compile(r'\.{5,}')
APPX = re.compile(r'^EK-1\.(\d+)\s+(\S.*)$')

def clean(text):
    """Sayfa üst bilgisini (sağ sütundaki 'EK-1 (Part-M) / Bölüm A- Teknik / Gereklilikler' vb.) ve
    'SHT-CAM Rev.09' alt bilgisini atar. Satırlar girintisiyle döner (başlıklar ortalıdır)."""
    out = []
    for page in text.split('\f'):
        ls = page.split('\n')
        h = next((i for i, l in enumerate(ls[:4]) if HDR in l), None)
        if h is not None:
            # Üst bilgi satırları sağ sütundadır (≥70 boşluk girinti); ilk gövde satırına kadar atılır.
            i = h + 1
            while i < len(ls) and (not ls[i].strip() or len(ls[i]) - len(ls[i].lstrip()) >= 70):
                i += 1
            ls = ls[i:]
        out += [l.rstrip() for l in ls if l.strip() != FOOTER]
    return out

def indent(l):
    return len(l) - len(l.lstrip())

def drop_sections(lines):
    """BÖLÜM/ALTBÖLÜM başlıklarını (büyük harfle süren devam satırlarıyla birlikte) ve boş satırları atar."""
    out, i = [], 0
    while i < len(lines):
        s = lines[i].strip()
        if SECTION.match(s):
            i += 1
            # Başlığın büyük harfli devam satırları (ör. ALTBÖLÜM H'nin 2. ve 3. satırı "(CRS)") da atılır.
            while i < len(lines) and (not lines[i].strip() or (lines[i].strip() == lines[i].strip().upper() and re.search('[' + UP + ']{2}', lines[i]))):
                i += 1
            continue
        if s: out.append(lines[i])
        i += 1
    return out

def parse_rules(lines, prefix, parent):
    """prefix 'M.A' veya 'CAMO.A'. Kural başlıkları ortalıdır: '<KOD> <Başlık>'.
    Alt başlıklar '<KOD> (a) <Başlık>' biçimindedir; AMC/GM blokları bir sonraki (alt) başlığa kadar atılır."""
    code_re = re.escape(prefix) + r'\.\d{3}'
    RULE = re.compile(r'^(' + code_re + r')\s+([' + UP + r'].*)$')
    lines = drop_sections(lines)
    heads = [i for i, l in enumerate(lines) if indent(l) >= 4 and RULE.match(l.strip())]
    reqs = []
    for k, h in enumerate(heads):
        code, heading = RULE.match(lines[h].strip()).groups()
        end = heads[k + 1] if k + 1 < len(heads) else len(lines)
        SUBH = re.compile(r'^' + re.escape(code) + r'\s?\(([a-z]{1,2})\)\s+[' + UP + r'0-9]')
        body, skip, subs = [], False, []
        for l in lines[h + 1:end]:
            s = l.strip()
            if AMC.match(s):
                skip = True; continue
            m = SUBH.match(s)
            if m:
                skip = False
                subs.append((len(body), m.group(1)))
            if not skip:
                body.append(s)
        text = tidy(body)
        if len(text) > LIMIT and len(subs) >= 2:
            head = tidy(body[:subs[0][0]])
            reqs.append({'ref': code, 'heading': heading, 'body': head if head else heading, 'parent_ref': parent})
            for j, (s, letter) in enumerate(subs):
                e = subs[j + 1][0] if j + 1 < len(subs) else len(body)
                reqs.append({'ref': f'{code}({letter})', 'parent_ref': code, 'body': tidy(body[s:e])})
        else:
            reqs += split_letters(code, heading, body, parent)
    return reqs

def parse_appendices(lines):
    """EK-1.1 ... EK-1.6: her ek tek madde (bentlere ayrılmaz; numaralı paragrafları iç içe ve
    tutarsız numaralandığı için güvenilir bölünemez)."""
    starts = [i for i, l in enumerate(lines) if APPX.match(l.strip()) and indent(l) >= 4]
    reqs = []
    for k, s in enumerate(starts):
        num, title = APPX.match(lines[s].strip()).groups()
        e = starts[k + 1] if k + 1 < len(starts) else len(lines)
        body = [l.strip() for l in lines[s + 1:e] if l.strip() and not SECTION.match(l.strip())]
        reqs.append({'ref': f'Ek-1.{num}', 'heading': title, 'body': tidy(body), 'parent_ref': 'Ek-1'})
    return reqs

def join_article_headings(lines):
    """Madde başlığı iki satıra taşmışsa (ör. Madde 24) tek satırda birleştirir. Başlık bloğu, MADDE
    satırının hemen üstündeki, öncesinde boş satır olan ardışık dolu satırlardır. Boş satırlar atılır."""
    out = list(lines)
    for i, l in enumerate(lines):
        if re.match(r'^(GEÇİCİ MADDE|EK MADDE|MADDE)\s+\d+\s*[–-]', l):
            j = i - 1
            while j >= 0 and lines[j]: j -= 1
            if i - j > 2:
                out[j + 1] = ' '.join(lines[j + 1:i])
                for t in range(j + 2, i): out[t] = ''
    return [l for l in out if l]

def find(L, pred, start=0):
    return next(i for i in range(start, len(L)) if pred(L[i]))

def parse_cam(text):
    L = clean(text)
    s = lambda l: l.strip()
    # Genel Hükümler: "Ekler:" listesine kadar
    ekler = find(L, lambda l: s(l) == 'Ekler:')
    reqs = parse_articles(join_article_headings([s(l) for l in L[:ekler]]))
    for r in reqs:
        if r.get('parent_ref') is None: r.pop('parent_ref', None)
    # EK-1 Part-M: içindekiler tablosundan sonraki gövde 'BÖLÜM A-TEKNİK GEREKLİLİKLER' ile başlar
    pm_a = find(L, lambda l: s(l).startswith('BÖLÜM A-TEKNİK GEREKLİLİKLER') and not TOC.search(l), ekler)
    pm_b = find(L, lambda l: s(l).startswith('BÖLÜM B-GENEL MÜDÜRLÜK PROSEDÜRLERİ') and not TOC.search(l), pm_a)
    pm_x = find(L, lambda l: s(l) == 'PART-M İLAVE GEREKLİLİKLERİ', pm_b)
    pm_end = find(L, lambda l: TOC.search(l), pm_x)  # EK-2 (Part-ML) içindekiler tablosu
    reqs.append({'ref': 'Ek-1', 'heading': 'Part-M', 'body': 'Part-M'})
    reqs += parse_rules(L[pm_a:pm_b], 'M.A', 'Ek-1')
    reqs += parse_appendices(L[pm_x:pm_end])
    # EK-4 Part-CAMO
    cm_a = find(L, lambda l: s(l).startswith('BÖLÜM A-ORGANİZASYON GEREKLİLİKLERİ') and not TOC.search(l), pm_end)
    cm_b = find(L, lambda l: s(l).startswith('BÖLÜM B-GENEL MÜDÜRLÜK PROSEDÜRLERİ') and not TOC.search(l), cm_a)
    reqs.append({'ref': 'Ek-4', 'heading': 'Part-CAMO', 'body': 'Part-CAMO'})
    reqs += parse_rules(L[cm_a:cm_b], 'CAMO.A', 'Ek-4')
    for r in reqs:
        if r.get('parent_ref') is None: r.pop('parent_ref', None)
        if r.get('heading') is None: r.pop('heading', None)
    refs = [r['ref'] for r in reqs]
    dup = {x for x in refs if refs.count(x) > 1}
    assert not dup, f'yinelenen ref: {dup}'
    return reqs
