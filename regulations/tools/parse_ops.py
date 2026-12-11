"""SHT-OPS (konsolide) ayrıştırıcı. Girdi: `pdftotext -layout SHT-OPS.pdf sht-ops.layout.txt`: Madde 1-17, Ek-1 tanımlar, Ek-3 ORO, Ek-4 CAT, Ek-5 SPA."""
import re, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from parse import parse as parse_articles, tidy, LIMIT

WATERMARK = {"5", "38", "70", "06", "3-", "53", "87", "00", "63", "-5"}
EK = re.compile(r'^EK-(\d+)$')
SECTION = re.compile(r'^(ALT ?BÖLÜM|ALT ?KISIM|KISIM|BÖLÜM)\b')
TR = 'abcçdefgğhıijklmnoöprsştuüvyz'
LAT = 'abcdefghijklmnopqrstuvwxyz'
SUB = re.compile(r'^([a-zçğıöşü])\s?[\)\.]')

def clean(text):
    lines = []
    for l in text.replace('\f', '\n').split('\n'):
        # pdftotext -layout: filigran rakamları bazen satır sonuna eklenir
        # "87" sütunu metne bitişebilir; tek başına "5" ise tablo değeri olabildiği için satır sonundan silinmez.
        l = re.sub(r'\s+87\s*$', '', l)
        l = re.sub(r'\s{3,}(38|70|06|3-|53|00|63|-5)\s*$', '', l)
        s = l.strip()
        # Kaynaktaki tek OCR hatası: ORO.FC.400 başlığı "0R0.FC.400" yazılmış
        s = re.sub(r'^0R0\.', 'ORO.', s)
        if not s or s in WATERMARK or re.fullmatch(r'\d+ / 378', s):
            continue
        lines.append(s)
    return lines

def rule_re(prefix):
    return re.compile(r'^(' + prefix + r'\.[A-Z]{2,5}(?:-[A-Z]{2,5})?(?:\.[A-Z0-9]+)*\.\d{3}[A-Za-z]?)(?:\.|\s|-)\s*(\S.*)$')

def nxt(c):
    out = set()
    for seq in (TR, LAT):
        i = seq.find(c)
        if 0 <= i < len(seq) - 1:
            out.add(seq[i + 1])
    return out

def split_letters(ref, heading, lines, parent):
    """1.500 karakteri aşan ve a), b)… alt bentleri olan metni alt gerekliliklere böler."""
    body = tidy(lines)
    starts, expect = [], {'a'}
    for i, l in enumerate(lines):
        m = SUB.match(l)
        if m and m.group(1) in expect:
            starts.append((i, m.group(1))); expect = nxt(m.group(1))
    item = {'ref': ref, 'heading': heading, 'body': body, 'parent_ref': parent}
    if len(body) <= LIMIT or len(starts) < 2:
        return [item]
    head = tidy(lines[:starts[0][0]])
    item['body'] = head if head else heading
    out = [item]
    for k, (s, letter) in enumerate(starts):
        e = starts[k + 1][0] if k + 1 < len(starts) else len(lines)
        out.append({'ref': f'{ref}({letter})', 'parent_ref': ref, 'body': tidy(lines[s:e])})
    return out

def join_wrapped(text, lines, i):
    """Başlık bir sonraki satıra taşmışsa (açık parantez ya da küçük harfle devam) birleştirir."""
    while i < len(lines) and (text.count('(') > text.count(')') or (lines[i][:1].islower() and not SUB.match(lines[i]) and len(lines[i]) < 60 and not text.endswith('.'))):
        text = (text + lines[i]) if text.endswith('-') else (text + ' ' + lines[i])
        i += 1
    return text, i

def parse_annex(lines, num, prefix):
    title, start = join_wrapped(lines[0], lines, 1)
    lines = [title] + lines[start:]
    reqs = [{'ref': f'Ek-{num}', 'heading': title, 'body': title}]
    R = rule_re(prefix)
    heads = [i for i, l in enumerate(lines) if (m := R.match(l)) and m.group(2)[0].isupper()]
    sub_heads = []
    # Alt bölüm başlığının altında kural kodu olmadan gelen içerik (ör. ALTBÖLÜM FTL'nin tamamı bir paragraf)
    # "<ÖNEK>.<ALT BÖLÜM KODU>" ref'iyle ayrı gereklilik olur.
    for k, h in enumerate([0] + heads):
        nxt_h = heads[k] if k < len(heads) else len(lines)
        for j in range(h + 1, nxt_h):
            if SECTION.match(lines[j]):
                hdr = [lines[j]]; t = j + 1
                while t < nxt_h and lines[t] == lines[t].upper(): hdr.append(lines[t]); t += 1
                intro = lines[t:nxt_h]
                code = re.match(r'^ALT ?BÖLÜM ([A-Z]+)-', lines[j])
                if len(intro) >= 2 and code:
                    sub_heads.append((j, {'ref': f'{prefix}.{code.group(1)}', 'heading': ' '.join(hdr), 'body': tidy(intro), 'parent_ref': f'Ek-{num}'}))
                break
    sub_heads.sort(key=lambda x: x[0])
    for k, h in enumerate(heads):
        while sub_heads and sub_heads[0][0] < h:
            reqs.append(sub_heads.pop(0)[1])
        m = R.match(lines[h])
        end = heads[k + 1] if k + 1 < len(heads) else len(lines)
        # Bölüm başlığı (çok satırlı olabilir) ve ardından gelen alt bölüm giriş metni kurala ait değildir
        end = next((j for j in range(h + 1, end) if SECTION.match(lines[j])), end)
        heading, b = join_wrapped(m.group(2), lines, h + 1)
        reqs += split_letters(m.group(1), heading, lines[b:end], f'Ek-{num}')
    reqs += [x[1] for x in sub_heads]
    return reqs

DEF = re.compile(r'^(\d+)([a-z]?)\s?\)\s?(["“]|\( ?(Ek|Değişik))?')

def parse_definitions(lines):
    """Ek-1: a) bendi altındaki numaralı tanımlar (1), 2a)…) ayrı alt gerekliliktir; b) bendi ayrıdır."""
    title = lines[0]
    out = [{'ref': 'Ek-1', 'heading': title, 'body': title}]
    body = lines[1:]
    # b) bendi: tanımlar bittikten sonra gelen ve "Bu Talimatta yer almayan" ile başlayan satır
    b_start = next(i for i, l in enumerate(body) if l.startswith('b)Bu Talimatta yer almayan') or l.startswith('b) Bu Talimatta yer almayan'))
    a_lines = body[:b_start]
    defs, last = [], 0
    for i, l in enumerate(a_lines):
        m = DEF.match(l)
        # Tanımlar tırnakla ya da ( Ek: ) işaretiyle başlar; kaynakta sıra bozuk olabilir (45, 43, 44).
        if m and i > 0 and (int(m.group(1)) >= last or (m.group(3) and int(m.group(1)) >= last - 5)):
            defs.append((i, m.group(1) + m.group(2))); last = int(m.group(1))
    out.append({'ref': 'Ek-1(a)', 'parent_ref': 'Ek-1', 'body': tidy(a_lines[:defs[0][0]])})
    for k, (s, n) in enumerate(defs):
        e = defs[k + 1][0] if k + 1 < len(defs) else len(a_lines)
        out.append({'ref': f'Ek-1(a)({n})', 'parent_ref': 'Ek-1(a)', 'body': tidy(a_lines[s:e])})
    out.append({'ref': 'Ek-1(b)', 'parent_ref': 'Ek-1', 'body': tidy(body[b_start:])})
    return out

def parse_ops(text):
    L = clean(text)
    eks = {int(EK.match(l).group(1)): i for i, l in enumerate(L) if EK.match(l)}
    order = sorted(eks.values())
    def seg(n):
        s = eks[n]; e = min([o for o in order if o > s], default=len(L))
        return L[s + 1:e]
    reqs = parse_articles(L[:eks[1]])
    for r in reqs:
        r.pop('parent_ref', None) if r.get('parent_ref') is None else None
    reqs += parse_definitions(seg(1))
    for num, prefix in ((3, 'ORO'), (4, 'CAT'), (5, 'SPA')):
        reqs += parse_annex(seg(num), num, prefix)
    seen = {}
    for r in reqs:
        # Kaynakta aynı numara iki kez geçiyorsa (ör. Ek-1 tanım 4) ikincisi "-2" ekiyle ayrılır.
        n = seen.get(r['ref'], 0) + 1
        seen[r['ref']] = n
        if n > 1:
            r['ref'] = f"{r['ref']}-{n}"
        if r.get('parent_ref') is None: r.pop('parent_ref', None)
        if r.get('heading') is None: r.pop('heading', None)
    return reqs
