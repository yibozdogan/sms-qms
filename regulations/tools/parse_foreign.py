"""Yabancı otorite mevzuatı ayrıştırıcıları (Grup 9): EUR-Lex konsolide AB tüzüğü, legislation.gov.uk çıktısı (UK)
ve eCFR (14 CFR). Kayıtlar mevcut biçimdedir: {ref, heading?, body, parent_ref?}.

Bölme kuralı SHT-OPS (parse_ops.split_letters) ile aynıdır: gövdesi 1.500 karakteri aşan ve en az iki üst düzey
paragrafı olan kayıt paragraflara bölünür; üst kaydın gövdesi paragraf öncesi giriş metni, yoksa başlık satırıdır
(ör. "TCO.300 Application for an authorisation"); alt kayıtların gövdesi paragraf işaretiyle ("(a) …") başlar."""
import re
from parse import tidy, LIMIT

ROMAN_NEXT = {'i': 'ii', 'v': 'vi', 'x': 'xi'}


def squash(text):
    """pdftotext -layout: satır girintisi ve sütun/iki yana yaslama boşlukları tek boşluğa iner; sayfa ayracı atılır."""
    return [re.sub(r' {2,}', ' ', l).strip() for l in text.replace('\f', '').split('\n')]


def split_paras(ref, heading, head_line, lines, numbered=False):
    """Uzun kaydı üst düzey paragraflarına böler. numbered=False: (a), (b)…; True: "1." ya da "(1)" (Article)."""
    body = tidy(lines)
    item = {'ref': ref, 'heading': heading, 'body': body} if heading else {'ref': ref, 'body': body}
    if len(body) <= LIMIT:
        return [item]
    starts = []
    if numbered:
        for pat in (r'^(\d+)\.(?:\s|$)', r'^\((\d+)\)\s'):
            starts, expect = [], 1
            for i, l in enumerate(lines):
                m = re.match(pat, l)
                if m and int(m.group(1)) == expect:
                    starts.append((i, m.group(1))); expect += 1
            if len(starts) >= 2:
                break
    else:
        expect = 'a'
        for i, l in enumerate(lines):
            m = re.match(r'^\(([a-z])\)(?:\s|\(\d+\)\s)', l)  # "(c)(1) …" satırı da (c) paragrafının başıdır
            if not m or m.group(1) != expect:
                continue
            # (h) paragrafının altındaki romen (i)/(v)/(x) listesi üst düzey (i)/(v)/(x) sanılmasın:
            # ardından (ii)/(vi)/(xi) geliyorsa romen rakamıdır.
            if expect in ROMAN_NEXT:
                nxt = chr(ord(expect) + 1)
                window = []
                for x in lines[i + 1:]:
                    if re.match(r'^\(' + nxt + r'\)\s', x): break
                    window.append(x)
                if any(re.match(r'^\(' + ROMAN_NEXT[expect] + r'\)\s', x) for x in window):
                    continue
            starts.append((i, expect)); expect = chr(ord(expect) + 1)
    if len(starts) < 2:
        return [item]
    head = tidy(lines[:starts[0][0]])
    item['body'] = head if head else head_line
    out = [item]
    for k, (s, mark) in enumerate(starts):
        e = starts[k + 1][0] if k + 1 < len(starts) else len(lines)
        out.append({'ref': f'{ref}({mark})', 'parent_ref': ref, 'body': tidy(lines[s:e])})
    return out


# ---------------------------------------------------------------- EUR-Lex konsolide metin (EU 452/2014)

def clean_eurlex(text, celex):
    """Sayfa başlığı ("02014R0452 — EN — 11.04.2023 — 002.001 — N"), sayfa sonu dipnotları, konsolidasyon işaretleri
    (▼B, ►M1 …, ◄), silinmiş metin yeri ("__________") ve dipnot imleri atılır; yumuşak tireyle bölünmüş sözcükler birleşir."""
    text = text.replace('\u00ad\n', '')
    header = re.compile(r'^' + re.escape(celex) + r' — EN — [\d.]+ — [\d.]+ — \d+$')
    pages, cur = [], []
    for l in text.split('\n'):
        if header.match(l.strip()):
            pages.append(cur); cur = []
        else:
            cur.append(l.rstrip())
    pages.append(cur)
    out = []
    for page in pages:
        # Sayfa sonu dipnotu: metne boş satırsız bitişen "(1) Regulation/Commission …" satırından sayfa sonuna kadar.
        fn = next((i for i, l in enumerate(page) if i > 0 and page[i - 1].strip()
                   and re.match(r'^\(\d+\) (Commission|Regulation|Council|Directive)\b', l)), len(page))
        for l in page[:fn]:
            s = l.strip()
            if re.fullmatch(r'[▼►][A-Z]\d*', s) or re.fullmatch(r'_{5,}', s):
                continue
            s = re.sub(r'►[A-Z]\d*\s*|\s*◄', '', s)
            # Dipnot imi: "… of the Council (1)", "… No 965/2012 (1)."
            s = re.sub(r'(Council|/\d{4}) \(\d\)', r'\1', s)
            out.append(s)
    return out


def parse_eurlex(lines, prefix='TCO', stop=r'^ANNEX 2$'):
    """Maddeler (Article N) ve Ek 1'in kuralları (TCO.xxx); Ek 2 (Part-ART) ve sonrası alınmaz."""
    start = next(i for i, l in enumerate(lines) if l == 'Article 1')
    end = next(i for i, l in enumerate(lines) if re.match(stop, l))
    L = lines[start:end]
    art = re.compile(r'^Article (\d+)$')
    rule = re.compile(r'^(' + prefix + r'\.\d{3})$')
    # Gövdeyi bitiren yapı satırları: Ek başlığı ve SECTION satırları (ardından gelen bölüm adı da gövdeye girmez).
    struct = re.compile(r'^(ANNEX \d+|SECTION [IVX]+)$')
    heads = [i for i, l in enumerate(L) if art.match(l) or rule.match(l)]
    reqs = []
    for k, h in enumerate(heads):
        e = heads[k + 1] if k + 1 < len(heads) else len(L)
        e = next((j for j in range(h + 1, e) if struct.match(L[j])), e)
        j = h + 1
        while not L[j]: j += 1
        heading = L[j]
        body = L[j + 1:e]
        am = art.match(L[h])
        if am:
            ref = f'Article {am.group(1)}'
            # "1." numarası kendi satırında: metnin ilk satırıyla birleşir.
            joined = []
            for l in body:
                if joined and re.fullmatch(r'\d+\.', joined[-1]):
                    joined[-1] += ' ' + l
                else:
                    joined.append(l)
            reqs += split_paras(ref, heading, f'{ref} {heading}', joined, numbered=True)
        else:
            ref = L[h]
            reqs += split_paras(ref, heading, f'{ref} {heading}', body)
    return reqs


# ---------------------------------------------------------------- legislation.gov.uk (UK 452/2014)

def clean_legislation_gov_uk(text):
    """Chrome çıktısı: sayfa üst/alt satırları (tarih-saat + başlık, URL + "N/21"), "Textual Amendments" dipnot
    blokları, atlanmış metin satırları ("F6 2.. . . .", "F7 ...") ve metin içi değişiklik imleri ("[ F1 United Kingdom]"
    -> "United Kingdom") temizlenir. Çerez bandı, menü ve "Changes to legislation" kutusu Article 1'den önce kaldığı için
    ayrıştırıcı tarafından zaten alınmaz."""
    lines = []
    for l in text.replace('\f', '\n').split('\n'):
        s = l.strip()
        if re.match(r'^\d\d\.\d\d\.\d{4} \d\d:\d\d\s', s):
            continue
        if re.match(r'^https://www\.legislation\.gov\.uk/\S+\s+\d+/\d+$', s):
            # Sayfa altı satırından önceki boş satırlar cümleyi bölmesin.
            while lines and not lines[-1].strip(): lines.pop()
            continue
        lines.append(l)
    out, i = [], 0
    while i < len(lines):
        s = lines[i].strip()
        if s in ('Textual Amendments', 'Modifications etc. (not altering text)'):
            # Dipnot girdileri "F12 Word in …" ile başlar, "… Sch. 5 para. 1(1)" ile biter; girdiler arasında boş satır olabilir.
            i += 1
            while True:
                while i < len(lines) and not lines[i].strip(): i += 1
                if i >= len(lines) or not re.match(r'^F\d+\s', lines[i].strip()):
                    break
                while i < len(lines) and not lines[i].rstrip().endswith('1(1)'): i += 1
                i += 1
            continue
        if re.fullmatch(r'F\d+\s*(\d+\.)?[. ]*\.', s):
            i += 1; continue
        out.append(lines[i]); i += 1
    text = '\n'.join(out)
    while True:
        new = re.sub(r'\[ ?F\d+ ([^\[\]]*)\]', r'\1', text)
        if new == text: break
        text = new
    # AB dipnot imleri: "216/2008(3)", "965/2012(4)", "Council(5)" (Article 4(1)(d) gibi atıflar etkilenmez).
    text = re.sub(r'(Council|/\d{4})\(\d\)', r'\1', text)
    return squash(text)


def parse_legislation_gov_uk(lines):
    """Maddeler (Article N) ve Annex 1 (TCO.xxx başlığı kodla aynı satırda); imza bloğu ve Annex 2 alınmaz."""
    start = next(i for i, l in enumerate(lines) if l == 'Article 1')
    end = next(i for i, l in enumerate(lines) if l == 'ANNEX 2')
    L = lines[start:end]
    art = re.compile(r'^Article (\d+)$')
    rule = re.compile(r'^(TCO\.\d{3}) (\S.*)$')
    struct = re.compile(r'^(ANNEX \d+|SECTION [IVX]+|Done at .*)$')
    heads = [i for i, l in enumerate(L) if art.match(l) or rule.match(l)]
    reqs = []
    for k, h in enumerate(heads):
        e = heads[k + 1] if k + 1 < len(heads) else len(L)
        e = next((j for j in range(h + 1, e) if struct.match(L[j])), e)
        am = art.match(L[h])
        if am:
            j = h + 1
            while not L[j]: j += 1
            ref, heading, body = f'Article {am.group(1)}', L[j], L[j + 1:e]
            reqs += split_paras(ref, heading, f'{ref} {heading}', body, numbered=True)
        else:
            m = rule.match(L[h])
            reqs += split_paras(m.group(1), m.group(2), L[h], L[h + 1:e])
    return reqs


# ---------------------------------------------------------------- eCFR (14 CFR Part 129, 211, 212)

SEC = re.compile(r'^§ (\d+\.\d+) (\S.*)$')
APPX = re.compile(r'^Appendix ([A-Z]+) to Part (\d+)(?:—(.+)| \[Reserved\])$')
SUBPART = re.compile(r'^Subpart [A-Z]+—')
HISTORY = re.compile(r'^\[(.*\bFR\b.*|Doc|Docket|Amdt|ER-|Redesignated|Removed)')


def strip_cfr_notes(lines):
    """Bölüm sonundaki "[Docket …, NN FR …]" tarihçe parantezleri (çok satırlı) ve OMB onay notları atılır."""
    out, i = [], 0
    while i < len(lines):
        l = lines[i]
        if l.startswith('[') and HISTORY.match(l):
            while not lines[i].endswith(']'): i += 1
            i += 1; continue
        if re.fullmatch(r'\(Approved by the Office of Management and Budget under control number [\d-]+\)', l):
            i += 1; continue
        out.append(l); i += 1
    return out


def parse_ecfr(text):
    lines = squash(text)
    first = next(i for i, l in enumerate(lines) if SEC.match(l) or SUBPART.match(l))
    L = lines[first:]
    heads = [i for i, l in enumerate(L) if SEC.match(l) or APPX.match(l)]
    reqs = []
    for k, h in enumerate(heads):
        e = heads[k + 1] if k + 1 < len(heads) else len(L)
        # Subpart başlığı ve altındaki "Source:" / "Editorial Note:" satırları bir sonraki bölümün önündedir.
        sp = next((j for j in range(h + 1, e) if SUBPART.match(L[j])), None)
        if sp is not None:
            assert all(not x or re.match(r'^(Source|Editorial Note):', x) for x in L[sp + 1:e]), L[sp:e]
            e = sp
        sm, am = SEC.match(L[h]), APPX.match(L[h])
        j = h + 1
        if sm:
            title = sm.group(2)
            # İki satıra taşan bölüm başlığı (ör. "§ 129.17 … under IFR or" / "over the top.")
            while not title.endswith('.') and title != '[Reserved]':
                title += ('' if title.endswith('-') else ' ') + L[j]; j += 1
            if title == '[Reserved]':
                continue
            ref, heading, head_line = f'§ {sm.group(1)}', title, f'§ {sm.group(1)} {title}'
        else:
            if am.group(3) is None:  # Appendix … [Reserved]
                continue
            ref, heading = f'Appendix {am.group(1)} to Part {am.group(2)}', am.group(3)
            head_line = L[h]
        body = strip_cfr_notes(L[j:e])
        items = split_paras(ref, heading, head_line, body)
        # Bölünmüş kayıtta yalnız "(b) [Reserved]" olan paragraf ayrı kayıt olmaz; geriye tek paragraf kalırsa
        # bölüm bölünmez (§ 129.101 gibi "(b) [Reserved]" gövdede kalır).
        kept = [r for r in items if not re.fullmatch(r'\([a-z]\) \[Reserved\]', r['body'])]
        if len(items) > 1 and len(kept) < 3:
            kept = [{'ref': ref, 'heading': heading, 'body': tidy(body)}]
        reqs += kept
    return reqs


# --- EASA Easy Access Rules (Part-TCO AMC/GM) ---
EAR_HEAD = re.compile(r'^((?:AMC|GM)\d+)\s+(TCO\.\d+(?:\([a-z0-9]+\))*)\s+(.+)$')
EAR_RULE = re.compile(r'^(?:TCO|ART)\.\d+\s+\S')
EAR_END = re.compile(r'^(?:SECTION\b|ANNEX\b)')
EAR_SOURCE = re.compile(r'^(?:ED Decision|Regulation \(EU\)|Commission (?:Implementing )?Regulation)(?:\s|$)')
EAR_FOOT = re.compile(r'^Powered by EASA eRules Page \d+ of \d+\|')
EAR_HEADER = 'Easy Access Rules for Third Country ANNEX'


def parse_ear_amc_gm(text):
    """EASA Easy Access Rules (pdftotext -layout): yalnız Annex 1 (Part-TCO) altındaki AMC/GM blokları.
    Kural metinleri, Annex 2 (Part-ART) ve başlıkların altındaki kaynak satırı ("ED Decision …") alınmaz;
    sayfa künyeleri (üst bilgi: 2 satır + "Section …" 1-2 satır, alt bilgi: "Powered by … Page N of 41") atılır,
    metin olduğu gibi kalır. -layout seçildi: liste işaretleri "(a) metin" satır içinde kalır, okuma sırası bozulmaz.
    Kayıt: {ref: "AMC1 TCO.200(b)", heading, body}."""
    rows = squash(text)
    start = rows.index('SECTION I — GENERAL REQUIREMENTS')
    lines, i = [], start
    while i < len(rows):
        l = rows[i]
        if l.startswith(EAR_HEADER):
            if l.startswith(EAR_HEADER + ' 2 '):
                break
            i += 3  # "Easy Access … ANNEX 1 …", "Operators OPERATORS (Part-TCO)", "Section … —"
            if rows[i] == 'country operators':
                i += 1
            continue
        if not EAR_FOOT.match(l):
            lines.append(l)
        i += 1
    out, cur = [], None
    for i, l in enumerate(lines):
        m = EAR_HEAD.match(l)
        # Kural başlığı ("TCO.100 Scope") hemen ardından kaynak satırı gelir; satır başına düşen "TCO.100 and …"
        # gibi metin içi atıflar başlık sayılmaz.
        is_rule = EAR_RULE.match(l) and i + 1 < len(lines) and EAR_SOURCE.match(lines[i + 1])
        if m:
            cur = {'ref': f'{m.group(1)} {m.group(2)}', 'heading': m.group(3), 'lines': []}
            out.append(cur)
        elif is_rule or EAR_END.match(l):
            cur = None
        elif cur is not None:
            if not cur['lines'] and EAR_SOURCE.match(l):
                continue
            cur['lines'].append(l)
    return [{'ref': c['ref'], 'heading': c['heading'], 'body': tidy(c['lines'])} for c in out]
