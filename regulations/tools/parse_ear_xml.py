# EASA Easy Access Rules "XML" yayını (Word Flat OPC paketi) ayrıştırıcısı.
# Paket içindeki er:topic kayıtları (künye: başlık, türü, düzenleyici konu, kaynak karar, uygulanma tarihi) ile
# word/document.xml içindeki "topic" etiketli içerik denetimleri (w:sdt, w:id = sdt-id) eşleştirilir.
# Metin özetlenmez/düzeltilmez: paragraflar sırayla alınır, w:tab boşluğa çevrilir, otomatik numaralı
# paragrafların etiketi numbering.xml'den üretilir, tablolar satır satır "hücre | hücre" olarak yazılır.
import re
from lxml import etree

W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
PKG = 'http://schemas.microsoft.com/office/2006/xmlPackage'
ER = 'http://www.easa.europa.eu/erules-export'
q = lambda t: f'{{{W}}}{t}'


def load_parts(path, names):
    """Flat OPC paketinden istenen parçaların XML kökünü döndürür."""
    out = {}
    for _, el in etree.iterparse(path, tag=f'{{{PKG}}}part', huge_tree=True):
        name = el.get(f'{{{PKG}}}name')
        if name in names:
            data = el.find(f'{{{PKG}}}xmlData')
            out[name] = data[0]
        else:
            el.clear()
    return out


def topics_meta(path):
    """er:topic künyeleri: sdt-id -> öznitelikler (belge sırasıyla)."""
    meta = {}
    for _, el in etree.iterparse(path, tag=f'{{{ER}}}topic', huge_tree=True):
        meta[el.get('sdt-id')] = dict(el.attrib)
        el.clear()
    return meta


ROMAN = [(1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), (90, 'xc'), (50, 'l'), (40, 'xl'),
         (10, 'x'), (9, 'ix'), (5, 'v'), (4, 'iv'), (1, 'i')]


def fmt_num(n, fmt):
    if fmt == 'decimal':
        return str(n)
    if fmt in ('lowerLetter', 'upperLetter'):
        s = chr(ord('a') + (n - 1) % 26) * ((n - 1) // 26 + 1)
        return s.upper() if fmt == 'upperLetter' else s
    if fmt in ('lowerRoman', 'upperRoman'):
        s, k = '', n
        for v, r in ROMAN:
            while k >= v:
                s, k = s + r, k - v
        return s.upper() if fmt == 'upperRoman' else s
    return str(n)


class Numbering:
    """numbering.xml + styles.xml'den paragraf numara etiketi üretir (liste başına sayaç)."""

    def __init__(self, numbering, styles):
        self.abstract = {}
        for an in numbering.iter(q('abstractNum')):
            lv = {}
            for l in an.iter(q('lvl')):
                g = lambda t: (l.find(q(t)).get(q('val')) if l.find(q(t)) is not None else None)
                lv[int(l.get(q('ilvl')))] = {'start': int(g('start') or 1), 'fmt': g('numFmt') or 'decimal',
                                             'text': g('lvlText') or ''}
            self.abstract[an.get(q('abstractNumId'))] = lv
        self.num = {}
        for n in numbering.iter(q('num')):
            a = n.find(q('abstractNumId')).get(q('val'))
            ov = {}
            for o in n.iter(q('lvlOverride')):
                so = o.find(q('startOverride'))
                if so is not None:
                    ov[int(o.get(q('ilvl')))] = int(so.get(q('val')))
            self.num[n.get(q('numId'))] = (a, ov)
        self.style_num = {}
        for s in styles.iter(q('style')):
            np_ = s.find(f'{q("pPr")}/{q("numPr")}')
            if np_ is not None:
                nid = np_.find(q('numId'))
                il = np_.find(q('ilvl'))
                self.style_num[s.get(q('styleId'))] = (nid.get(q('val')) if nid is not None else None,
                                                        int(il.get(q('val'))) if il is not None else 0)
        self.counters = {}

    def label(self, p):
        ppr = p.find(q('pPr'))
        numid, ilvl = None, 0
        if ppr is not None:
            st = ppr.find(q('pStyle'))
            if st is not None and st.get(q('val')) in self.style_num:
                numid, ilvl = self.style_num[st.get(q('val'))]
            np_ = ppr.find(q('numPr'))
            if np_ is not None:
                nid, il = np_.find(q('numId')), np_.find(q('ilvl'))
                if nid is not None:
                    numid = nid.get(q('val'))
                if il is not None:
                    ilvl = int(il.get(q('val')))
        if not numid or numid == '0' or numid not in self.num:
            return ''
        a, ov = self.num[numid]
        lv = self.abstract.get(a, {})
        if ilvl not in lv:
            return ''
        c = self.counters.setdefault(numid, {})
        c[ilvl] = c.get(ilvl, ov.get(ilvl, lv[ilvl]['start']) - 1) + 1
        for k in list(c):
            if k > ilvl:
                del c[k]
        if lv[ilvl]['fmt'] == 'bullet':
            # Symbol/Wingdings yazı tipindeki özel alan karakterleri (U+F0B7, U+F0A7 …) madde işaretine çevrilir.
            t = lv[ilvl]['text']
            return '•' if not t or '\uf000' <= t[0] <= '\uf0ff' else t
        text = lv[ilvl]['text']
        for k in range(ilvl + 1):
            v = c.get(k, ov.get(k, lv.get(k, {'start': 1})['start']))
            text = text.replace(f'%{k + 1}', fmt_num(v, lv.get(k, {'fmt': 'decimal'})['fmt']))
        return text


# Symbol yazı tipiyle girilmiş karakterler (w:sym): belgede geçenler.
SYMBOL = {'F03E': '>', 'F0A3': '≤', 'F0B0': '°', 'F0B1': '±', 'F0B3': '≥'}


def run_text(el):
    """Paragraf/hücre içindeki metin: silinmiş metin ve alan kodları alınmaz, sekme boşluk olur."""
    out = []
    for e in el.iter(q('t'), q('tab'), q('br'), q('cr'), q('noBreakHyphen'), q('sym')):
        if e.tag == q('t'):
            out.append(e.text or '')
        elif e.tag == q('tab'):
            if e.getparent().tag == q('r'):
                out.append(' ')
        elif e.tag in (q('br'), q('cr')):
            out.append('\n')
        elif e.tag == q('noBreakHyphen'):
            out.append('-')
        elif e.tag == q('sym'):
            ch = e.get(q('char'), '').upper()
            assert ch in SYMBOL, ch
            out.append(SYMBOL[ch])
    return ''.join(out)


def para_text(p, numbering):
    lab = numbering.label(p)
    t = run_text(p)
    t = re.sub(r'[  ]+', ' ', t).strip()
    t = '\n'.join(x.strip() for x in t.split('\n'))
    if lab and t:
        return f'{lab} {t}'
    return t


def tag_of(sdt):
    t = sdt.find(f'{q("sdtPr")}/{q("tag")}')
    return t.get(q('val')) if t is not None else None


# Görsel (şekil/grafik) içeren paragrafın yerine konan işaret; görselin kendisi metne çevrilmez.
FIGURE = '[Şekil: kaynakta görsel, metne alınmadı]'


def block_lines(el, numbering, out, stats):
    """Gövde öğelerini (p, tbl, iç sdt) sırayla satırlara çevirir."""
    for ch in el:
        if ch.tag == q('p'):
            st = ch.find(f'{q("pPr")}/{q("pStyle")}')
            if st is not None and st.get(q('val')) == 'Dxshortdesc':
                continue  # başlık altındaki kaynak satırı ("ED Decision 2012/015/R") gövdeye girmez
            if ch.find(f'.//{q("drawing")}') is not None or ch.find(f'.//{q("pict")}') is not None or ch.find(f'.//{{urn:schemas-microsoft-com:vml}}shape') is not None:
                stats['drawings'] += 1
                out.append(FIGURE)
            t = para_text(ch, numbering)
            if t:
                out.append(t)
        elif ch.tag == q('tbl'):
            stats['tables'] += 1
            for tr in ch.iter(q('tr')):
                cells = []
                for tc in tr.findall(q('tc')):
                    sub = []
                    block_lines(tc, numbering, sub, stats)
                    cells.append(' '.join(sub).replace('\n', ' '))
                if any(c.strip() for c in cells):
                    out.append(' | '.join(cells))
        elif ch.tag == q('sdt'):
            if tag_of(ch) in ('Regulatory_x0020_source',):
                continue
            c = ch.find(q('sdtContent'))
            if c is not None:
                block_lines(c, numbering, out, stats)
        elif ch.tag in (q('ins'), q('customXml'), q('smartTag')):
            block_lines(ch, numbering, out, stats)


# Başlık: "AMC1 CAT.OP.MPA.140(d) Başlık", "AMC1 ORO.CC.125 & ORO.CC.130 Başlık", "GM1 Article 2(14) Başlık",
# "GM1 Annex I Definitions", "AMC1 ORO.FC.120&130 Başlık", "AMC1 ORO.GEN.110(c)&(e) Başlık". Ref, tür+sıra
# numarası ve (& ile bağlı) kural kodlarıdır; kalan başlıktır.
CODE = r'(?:[A-Z]+(?:\.[A-Z0-9]+)+[^\s&]*|Article\s+[^\s&]+|Annex\s+[IVX]+)'
REF = re.compile(rf'^((?:AMC|GM)\d+(?:\.\d+)?)\s*({CODE}(?:\s*&\s*(?:{CODE}|[(0-9.][^\s&]*)|(?<=;)\s+[0-9][^\s&]*)*)\s*(.*)$')


def parse_topics(path, keep):
    """keep(meta) True dönen konuların kayıtlarını belge sırasıyla döndürür.
    Kayıt: {ref, heading, body, meta}. İlk paragraf (başlık) ve "Regulatory source" satırı gövdeye girmez."""
    meta = topics_meta(path)
    parts = load_parts(path, {'/word/document.xml', '/word/numbering.xml', '/word/styles.xml'})
    numbering = Numbering(parts['/word/numbering.xml'], parts['/word/styles.xml'])
    body = parts['/word/document.xml'].find(q('body'))
    out, seen = [], set()
    for sdt in body.iter(q('sdt')):
        if tag_of(sdt) != 'topic':
            continue
        sid = sdt.find(f'{q("sdtPr")}/{q("id")}').get(q('val'))
        m = meta.get(sid)
        content = sdt.find(q('sdtContent'))
        # Aynı konu (aynı ERulesId) birden çok kurala ortak olduğunda belgede tekrar basılır; ilki alınır.
        if m is None or not keep(m) or m['ERulesId'] in seen:
            # Numaralı listelerin sayaçları alınmayan konularda da ilerlemeli.
            if content is not None:
                block_lines(content, numbering, [], {'drawings': 0, 'tables': 0})
            continue
        seen.add(m['ERulesId'])
        lines, stats = [], {'drawings': 0, 'tables': 0}
        block_lines(content, numbering, lines, stats)
        # Başlık belgedeki ilk paragraftan alınır; künyedeki başlık bölünmez tireleri düşürebildiği için
        # yalnız harf/rakam olarak karşılaştırılır.
        title = lines[0].replace('\n', ' ').strip()
        alnum = lambda s: re.sub(r'[^0-9A-Za-z]', '', s)
        assert alnum(title) == alnum(m['source-title']), (m['source-title'], title)
        rm = REF.match(title)
        assert rm, title
        ref = f'{rm.group(1)} {rm.group(2)}'
        # Kaynakta aynı başlıkla basılmış iki ayrı konu (ör. GM1 CAT.POL.A.355(b)(7)): ikinciye "#2" eklenir.
        n = sum(1 for o in out if o['ref'] == ref or o['ref'].startswith(ref + ' #'))
        if n:
            ref = f'{ref} #{n + 1}'
        out.append({'ref': ref, 'heading': rm.group(3).strip(),
                    'body': '\n'.join(lines[1:]).strip(), 'meta': m, 'stats': stats})
    return out
