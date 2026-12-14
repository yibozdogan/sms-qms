# Kullanım: python3 regulations/tools/build.py [--raw HAM_METIN_KLASORU] [--out CIKTI_KLASORU]
# Varsayılanlar: MEVZUAT_RAW (/tmp/mevzuat-kaynak/raw) ve MEVZUAT_OUT (<depo>/regulations/data/shgm).
import argparse, json, os, re, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from parse import clean_pages, parse
from parse_genelge import parse_genelge

_ap = argparse.ArgumentParser(description='Ham metinlerden mevzuat JSON dosyalarını üretir.')
_ap.add_argument('--raw', default=os.environ.get('MEVZUAT_RAW', '/tmp/mevzuat-kaynak/raw'), help='pdftotext/pandoc çıktılarının klasörü')
_ap.add_argument('--out', default=os.environ.get('MEVZUAT_OUT', str(HERE.parent / 'data' / 'shgm')), help='JSON çıktı klasörü')
_args = _ap.parse_args()
R = _args.raw
OUT = _args.out
SRC = str(Path(R).parent)  # temizlenmiş ara metinler (<kod>.txt) ham klasörün üstüne yazılır
AUTH = {"code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü"}
BASE = '/A000_Aeroglobe/10_Mevzuat/'

def fix_two_line_heading(reqs, prev_ref, ref, first_line):
    # Başlığı iki satıra taşan madde: ilk satır önceki maddenin gövdesine karışır.
    prev = [r for r in reqs if r['ref'] == prev_ref or r.get('parent_ref') == prev_ref][-1]
    assert prev['body'].endswith('\n' + first_line), prev['ref']
    prev['body'] = prev['body'][:-len(first_line) - 1].rstrip()
    cur = next(r for r in reqs if r['ref'] == ref)
    if cur['body'] == cur['heading']:  # fıkralara bölünmüş maddede üst maddenin gövdesi başlıktır
        cur['body'] = first_line + ' ' + cur['heading']
    cur['heading'] = first_line + ' ' + cur['heading']
    return reqs

def split_list_annex(lines, ref, heading, intro_end, section=r'^\d\.\d+\)\s|^3\.1\.\s'):
    # Uzun olay listesi eki: giriş notları üst kayıt, her "N.M)" alt bölümü ayrı kayıt.
    # Alt bölüm başlığı olmayan bölüm (3. Bakım) tek kayıt olarak "N" ile adlandırılır.
    # Bir alt bölümün önündeki bölüm başlığı satırları ("1. HAVA ARACI ...") o alt bölümün gövdesine girer.
    body_lines = [l.strip() for l in lines]
    starts = [i for i, l in enumerate(body_lines) if re.match(section, l) and i >= intro_end]
    top = re.compile(r'^\d\. [A-ZÇĞİÖŞÜ ,]{5,}$')
    # bölüm başlığı (ve hemen ardından gelen değişiklik notu) bir sonraki alt bölümle birlikte başlar
    adj = []
    for st in starts:
        j = st
        while j - 1 >= intro_end and (top.match(body_lines[j - 1]) or body_lines[j - 1].startswith('(Ek:')) and (j - 1) not in starts:
            j -= 1
        while j - 1 >= intro_end and not body_lines[j - 1]:
            j -= 1
        adj.append(j)
    from parse import tidy
    out = [{'ref': ref, 'heading': heading, 'body': tidy(body_lines[:adj[0]])}]
    for k, (a, st) in enumerate(zip(adj, starts)):
        e = adj[k + 1] if k + 1 < len(adj) else len(body_lines)
        m = re.match(r'^(\d\.\d+)\)\s*(.*)$', body_lines[st])
        sub = m.group(1) if m else body_lines[st].split('.')[0]
        h = m.group(2).rstrip(',') if m else next(l for l in body_lines[a:st + 1] if top.match(l))
        out.append({'ref': f'{ref} {sub}', 'parent_ref': ref, 'heading': h, 'body': tidy(body_lines[a:e])})
    return out

def sht_olay(lines):
    ek = next(i for i, l in enumerate(lines) if l.strip() == 'Ek-1')
    reqs = parse(lines[:ek])
    # Ek-1 başlığı satırı "RAPOR EDİLMESİ ZORUNLU OLAYLAR"; içindekiler (İÇERİK) listesi giriş kaydında kalır.
    rest = lines[ek + 1:]
    intro_end = next(i for i, l in enumerate(rest) if l.strip() == '4. HAVA SEYRÜSEFER CİHAZLARI, SERVİSLERİ VE YER HİZMETLERİ') + 1
    return reqs + split_list_annex(rest, 'Ek-1', 'Rapor edilmesi zorunlu olaylar', intro_end)

def strip_tail(reqs, ref, lines, keep_last=None):
    # Gövdenin sonunda, iki satırlık bir sonraki madde başlığının önüne karışmış BÖLÜM satırlarını atar.
    r = [x for x in reqs if x['ref'] == ref or x.get('parent_ref') == ref][-1]
    tail = '\n' + '\n'.join(lines) + ('\n' + keep_last if keep_last else '')
    assert r['body'].endswith(tail), r['body'][-200:]
    r['body'] = r['body'][:-len(tail)].rstrip() + ('\n' + keep_last if keep_last else '')
    return reqs

def ek_inline_headings(lines):
    # "Ek 1 - Başlık" satırını parse.py'nin beklediği "EK-1" + başlık satırına çevirir; başlığın tek kelimelik
    # devam satırı ("Operasyonu", "Formu") başlığa eklenir. Ek başlığının önündeki değişiklik notu başlıkta kalır.
    out, i = [], 0
    while i < len(lines):
        m = re.match(r'^(\(Değişik[^)]*\)\s*)?Ek (\d+) - (.+)$', lines[i].strip())
        if m:
            title = (m.group(1) or '') + m.group(3).strip()
            if i + 1 < len(lines) and re.fullmatch(r'[A-ZÇĞİÖŞÜa-zçğıöşü]+', lines[i + 1].strip()):
                title += ' ' + lines[i + 1].strip(); i += 1
            out += [f'EK-{m.group(2)}', title]
        else:
            out.append(lines[i])
        i += 1
    return out

def split_numbered_items(reqs, limit=1500):
    # Uzun eklerde "1)", "2)" ... ile başlayan maddeleri ayrı kayıt yapar (fıkra bölmesine denk).
    out = []
    for r in reqs:
        if not r['ref'].startswith('Ek-') or 'parent_ref' in r or len(r['body']) <= limit:
            out.append(r); continue
        lines = r['body'].split('\n')
        starts, expect = [], 1
        for i, l in enumerate(lines):
            m = re.match(r'^(\d+)\)\s', l)
            if m and int(m.group(1)) == expect:
                starts.append(i); expect += 1
        if len(starts) < 2:
            out.append(r); continue
        from parse import tidy
        head = tidy(lines[:starts[0]])
        out.append({'ref': r['ref'], 'heading': r['heading'], 'body': head if head else r['heading']})
        for k, st in enumerate(starts):
            e = starts[k + 1] if k + 1 < len(starts) else len(lines)
            out.append({'ref': f"{r['ref']}({k + 1})", 'parent_ref': r['ref'], 'body': tidy(lines[st:e])})
    return out

def squash_layout(text, inline_drop=None):
    # pdftotext -layout çıktısında satır başı girintisi ve sütun boşlukları tek boşluğa indirilir; sayfa ayracı (\f) korunur.
    # inline_drop: satır sonuna sütun boşluğuyla eklenmiş, metin olmayan parçanın deseni (ör. filigran rakamı).
    out = []
    for l in text.split('\n'):
        if inline_drop:
            l = re.sub(r' {3,}(?:' + inline_drop + r')\s*$', '', l)
        out.append(re.sub(r' {2,}', ' ', l).strip(' '))
    return '\n'.join(out)

def join_lone_label(lines, expect):
    # -layout çıktısında bent harfi ("d)") metnin ilk satırının altına düşmüş: harf, üstteki satırın başına alınır.
    out, n = [], 0
    for l in lines:
        if re.fullmatch(r'[a-zçğıöşü]\)', l.strip()) and out and out[-1].strip():
            out[-1] = l.strip() + ' ' + out[-1].strip(); n += 1
        else:
            out.append(l)
    assert n == expect, n
    return out

def join_bare_article(lines):
    # "MADDE 5-" satırı tek başına, "(1) …" bir alt satırda: ikisi birleştirilir (fıkra bölmesi maddenin ilk satırından başlar).
    out = []
    for l in lines:
        if out and re.fullmatch(r'MADDE \d+\s*[–-]', out[-1].strip()) and l.strip():
            out[-1] = out[-1].strip() + ' ' + l.strip()
        else:
            out.append(l)
    return out

def rename_duplicate(reqs, ref, new_ref):
    # Kaynakta aynı numarayla ikinci kez geçen madde: ikinci kayıt (ve fıkraları) new_ref adını alır; gövde kaynaktaki gibi kalır.
    idx = [i for i, r in enumerate(reqs) if r['ref'] == ref]
    assert len(idx) == 2, idx
    for r in reqs[idx[1]:]:
        if r['ref'] == ref:
            r['ref'] = new_ref
        elif r.get('parent_ref') == ref:
            r['ref'] = new_ref + r['ref'][len(ref):]; r['parent_ref'] = new_ref
    return reqs

def fix_hyphen_joins(lines, words):
    # Varsayılan pdftotext satır sonundaki kısa çizgiyi birleştirirken siler ("SHT-\nCAM" -> "SHTCAM"); bilinen kodlar düzeltilir.
    return [re.sub(r'\b(' + '|'.join(re.escape(w.replace('-', '')) for w in words) + r')\b',
                   lambda m: next(w for w in words if w.replace('-', '') == m.group(1)), l) for l in lines]

UED_PAGE = [r'T\.C\.', r'ULAŞTIRMA VE ALTYAPI BAKANLIĞI', r'Sivil Havacılık Genel Müdürlüğü', r'']
# UED-2023/2 PDF'inin her sayfasında çapraz filigran rakamları var; pdftotext bunları tek başına satırlar olarak verir.
UED_2023_2_WM = r'5|6-|16|91|34|-5|66|11|49|53'
# İngilizce UED genelgelerinin sayfa üst bloğu ve alt künyesi.
UED_EN_PAGE = [r'Airworthiness Department', r'GENELGE', r'UED-20\d\d/\d', r'Memorandum on .*\(Rev\.\d+\)',
               r'Doküman No: SHGM\.SDE\.52217814\.FR\.24', r'Yürürlük Tarihi: 01\.06\.2020', r'Revizyon No-Tarihi: 00-00\.00\.0000', r'\d/\d', r'']

# resmigazete.gov.tr sayfa künyesi: yazdırma tarihi/saati, kurum adı, sayfa URL'si ve "n/3" sayfa numarası.
SIGORTA_PAGE = [r'\d+\.\d+\.\d{4} \d+:\d+', r'Başbakanlık Mevzuatı Geliştirme ve Yayın Genel Müdürlüğü', r'https://www\.resmigazete\.gov\.tr/eskiler/\S+', r'\d/\d']
def sigorta_join_page_breaks(lines):
    # Künye satırları atılınca sayfa sınırında kalan boş satırı kaldırır: önceki satır "," veya ";" ile bitiyorsa liste sürüyordur.
    out = []
    for i, l in enumerate(lines):
        if not l.strip() and out and out[-1].rstrip().endswith((',', ';')): continue
        out.append(l)
    return out
SIGORTA_3S_TABLE = ['', 'Kategori | Azami Kalkış Ağırlığı | Asgari Teminat Tutarı (Özel Çekme Hakkı – SDR)', "1 | 500 kg’a kadar | 750.000", '2 | 500 kg (dâhil) – 1000 kg | 1.500.000',
    '3 | 1.000 kg (dâhil) – 2.700 kg | 3.000.000', '4 | 2.700 kg (dâhil) – 6.000 kg | 7.000.000', '5 | 6.000 kg (dâhil) – 12.000 kg | 18.000.000',
    '6 | 12.000 kg (dâhil) – 25.000 kg | 80.000.000', '7 | 25.000 kg (dâhil) – 50.000 kg | 150.000.000', '8 | 50.000 kg (dâhil) – 200.000 kg | 300.000.000',
    '9 | 200.000 kg (dâhil) – 500.000 kg | 500.000.000', '10 | 500.000 kg ve üstü | 700.000.000',
    '* Özel Çekme Hakkı (SDR), Uluslar Arası Para Fonu tarafından kullanılan kaydi para birimini ifade eder. Özel Çekme Hakkının diğer para birimlerine dönüştürülmesinde Türkiye Cumhuriyet Merkez Bankası tarafından Resmî Gazete’de ilan edilen kurlar esas alınır.']

def uod_2018_3_lines():
    # Madde 1'in ilk satırı varsayılan pdftotext çıktısında harfleri boşluklu ("( 1 ) B u G e n e l g e n i n …") çıkar; -layout
    # çıktısında da aynıdır (PDF'te harf aralığı geniş). Kaynak metne sadık düzeltme: "MADDE 1 - (1) Bu Genelgenin amacı, Genel Müdürlükçe
    # yetkilendirilmiş" (sonraki satır "işleticiler/organizasyonlar …" ile devam eder). Sayfa numaraları (1/3, 2/3, 3/3) atılır.
    # "EKLER:" ve "EK-1 - ONAY VE DEĞERLENDİRME …" satırları gereklilik değildir; end_marker ile Madde 9'dan sonra kesilir.
    out = []
    for l in clean_pages(open(f'{R}/uod-2018-3.txt').read(), drop=[r'\d/3']):
        if l.startswith('MADDE 1 - ( 1 )'):
            assert re.sub(r'\s', '', l) == re.sub(r'\s', '', 'MADDE 1 - ( 1 ) Bu Genelgenin amacı, Genel Müdürlükçe yetkilendirilmiş'), l
            l = 'MADDE 1 - (1) Bu Genelgenin amacı, Genel Müdürlükçe yetkilendirilmiş'
        out.append(l)
    return out

def uod_2018_3_ek1(reqs):
    # Ek-1 ayrı PDF'tedir ("UOD-2018-3 Ek-1 (02.06.2020).pdf", ana PDF ile aynı klasör). Varsayılan pdftotext çıktısı madde numaralarını
    # satırlardan ayırdığı için -layout çıktısı kullanılır. Sayfa başı (T.C./Bakanlık/Genel Müdürlük, "EK") ve alttaki künye tablosu
    # ("İlgi Mevzuatlar / Daire/Birim … / Revizyon No - / Revizyon Tarihi -") gövdeye girmez; gövde 1.1–1.19 listesi ve "Not:" paragrafıdır.
    from parse import tidy
    L = [l.strip() for l in open(f'{R}/uod-2018-3-ek-1.layout.txt').read().split('\n')]
    h = next(i for i, l in enumerate(L) if l == 'ONAY VE DEĞERLENDİRME İŞLEMİNE TABİ EL KİTAPLARI')
    e = next(i for i, l in enumerate(L) if l == 'İlgi Mevzuatlar' or l.startswith('İlgi Mevzuatlar'))
    assert L[h - 1] == 'EK' or L[h - 2] == 'EK'
    reqs.append({'ref': 'Ek-1', 'heading': 'Onay ve Değerlendirme İşlemine Tabi El Kitapları', 'body': tidy(L[h + 1:e])})
    return reqs

def sht_denetim_lines(footer_pages=8):
    lines = clean_pages(open(f'{R}/sht-denetim.txt').read(), footer_start='SHT – DENETİM', footer_fields=[r'Yayım Tarihi', r'\d\d/\d\d/\d{4}', r'Değişiklik No', r'\d\d', r'Revizyon Tarihi', rf'Sayfa \d+ / {footer_pages}'])
    lines = [re.sub(r'^Madde 5/A-', 'MADDE 5/A-', l) for l in lines]
    broken = ['MADDE 9- (1) Denetim', 'şekilde düzenlenir.', '', 'raporu aşağıda belirtilen hususları', '', 'içerecek']
    i = lines.index(broken[0])
    assert lines[i:i + 6] == broken
    lines[i:i + 6] = ['MADDE 9- (1) Denetim raporu aşağıda belirtilen hususları içerecek', 'şekilde düzenlenir.']
    return lines

def shy_6a_ekler(lines):
    # Ek-2 (Ön İzin Talep Dosyası) ve Ek-3 (İşletme Ruhsatı Talep Dosyası); Ek-1 (başvuru formu şablonu) alınmaz.
    # Bir madde "N." ile başlar (N sıradaki numara); a)/b)/ç)/1./2. ile başlayan alt satırlar satır sonuyla korunur,
    # başka satırlar (madde 8 "Yeminli Mali Müşavir Raporu,", Ek-3 madde 2 devamı) önceki satıra boşlukla eklenir.
    lines = [re.sub(r'\s+', ' ', l).strip() for l in lines]
    def section(start, end, title, ref, heading, n_items):
        part = lines[start:end]
        assert part[0].startswith('EK - ') or title in part
        out = [{"ref": ref, "heading": heading, "body": title}]
        items, expl, in_expl = [], [], False
        for l in part:
            if not l or l in ('1', title) or l.startswith('EK - '):
                continue
            if l == 'Açıklamalar:':
                in_expl = True
            elif in_expl:
                expl.append(l)
            elif re.match(rf'^{len(items) + 1}\.\s*\S', l):
                items.append(l)
            elif re.match(r'^([a-zç]\)|\d\.)', l):
                items[-1] += '\n' + l
            elif items:
                items[-1] += ' ' + l
        assert len(items) == n_items and len(expl) == 2, (ref, len(items), len(expl))
        out += [{"ref": f"{ref} Madde {i}", "body": b, "parent_ref": ref} for i, b in enumerate(items, 1)]
        out.append({"ref": f"{ref} Açıklamalar", "body": '\n'.join(expl), "parent_ref": ref})
        return out
    e2 = lines.index('EK - 2')
    e3 = lines.index('EK - 3')
    reqs = (section(e2, e3 - 1, 'ÖN İZİN TALEP DOSYASI', 'Ek-2', 'Ön İzin Talep Dosyası', 24)
            + section(e3 - 1, len(lines), 'İŞLETME RUHSATI TALEP DOSYASI', 'Ek-3', 'İşletme Ruhsatı Talep Dosyası', 18))
    assert len(reqs) == 46
    return reqs

def shuo4208(lines):
    # e-Devlet hizmet gereklilik listesi (TSV): Sıra No, Gereklilik, Organizasyon, Mevzuat, İstek Türü, Süre.
    rows = [l.split('\t') for l in lines[1:] if l.strip()]
    assert len(rows) == 45
    reqs = []
    for n, (no, g, org, mev, tur, sure) in enumerate(rows, 1):
        assert int(no) == n and len(rows[n - 1]) == 6
        t = lambda x: re.sub(r'\s+', ' ', x).strip().rstrip(',').strip()
        reqs.append({"ref": f"Gereklilik {n}", "body": f"{n}. {t(g)}\nBirim: {t(org)}\nMevzuat: {t(mev)}\nİstek türü: {t(tur)}\nTahmini cevaplama süresi: {t(sure)}"})
    return reqs

# SHT-GRF PDF'inin her sayfasında çapraz filigran var: 5, 1-, 73, 87, 34, -5, 31, 77, 48, 53 parçaları. Varsayılan pdftotext bunları
# metnin arasına serpiştirir ve bent harflerini ("a)", "b)") metinden ayırır; -layout çıktısı okuma sırasını korur, bu yüzden -layout kullanılır.
# Filigran parçaları ya tek başına satırdır ya da satır sonuna sütun boşluğuyla eklenmiştir (squash_layout inline_drop); yalnız bu iki
# biçim atılır, gövdedeki sayılar (ör. "RWYCC 5", Ek tablolarındaki değerler) satır içinde kaldığı için etkilenmez.
GRF_WM = r'5|1-|-5|73|87|34|31|77|48|53'
GRF_PAGE = [r'Yayım Tarihi Değişiklik No Değişiklik Tarihi Sayfa', r'SHT – GRF', r'08/09/2024 01 03/07/2026 \d+ / 29']
def grf_lines():
    lines = squash_layout(open(f'{R}/sht-grf.layout.txt').read(), inline_drop=GRF_WM).split('\n')
    lines = [l for l in lines if not re.fullmatch(GRF_WM, l) and not any(re.fullmatch(d, l) for d in GRF_PAGE)]
    lines = [l for l in lines if l.strip()]  # sayfa sonu/filigran boşlukları atılır; kaynak satırları korunur
    lines = [l.replace(' ', '- ') for l in lines]  # Madde 6(2) madde işareti (Symbol yazı tipi karakteri) "- " olur
    # Bent harfi metnin ilk satırından ayrılıp bir alt satıra düşmüş (4 yer): Madde 4(1)(t), Madde 8(18)(a) ve (c), Madde 9(3)(a).
    # Harf, kaynak sırasına göre ait olduğu satırın başına alınır.
    out, n = [], 0
    for i, l in enumerate(lines):
        if re.fullmatch(r'[a-zçğıöşü]\)', l):
            n += 1
            if lines[i + 1].startswith('Havaalanlarındaki Havacılık Bilgi Yönetimi'):  # Madde 9(3)(a): harf sonraki satırın başına
                lines[i + 1] = l + ' ' + lines[i + 1]
            elif l == 'c)':  # Madde 8(18)(c): harf (b) bendinin satırları arasına düşmüş
                j = next(k for k in range(i, len(lines)) if lines[k].startswith('Kirletici maddelerin türüne, derinliğine'))
                lines[j] = 'c) ' + lines[j]
            else:  # t) ve a): harf üstteki satırın başına
                out[-1] = l + ' ' + out[-1]
        else:
            out.append(l)
    assert n == 4, n
    return out

GRF_EK7 = ['Ölçüm Cihazı | Test Lastik Tipi | Lastik Basıncı (kPa) | Ölçüm Hızı (km/h) | Su Filmi Derinliği (mm) | Yeni Yüzey Tasarım Seviyesi | Bakım Planlama Seviyesi | Minimum Sürtünme Seviyesi']
for _n, _t, _k, _l, _a, _m in [('Mu-meter Trailer', 'A', 70, 65, '0.72', ('0.52', '0.42')), ('Mu-meter Trailer', 'A', 70, 95, '0.66', ('0.38', '0.26')),
        ('Skiddometer Trailer', 'B', 210, 65, '0.82', ('0.60', '0.50')), ('Skiddometer Trailer', 'B', 210, 95, '0.74', ('0.47', '0.34')),
        ('Surface Friction Tester Vehicle', 'B', 210, 65, '0.82', ('0.60', '0.50')), ('Surface Friction Tester Vehicle', 'B', 210, 95, '0.74', ('0.47', '0.34')),
        ('Runway Friction Tester Vehicle', 'B', 210, 65, '0.82', ('0.60', '0.50')), ('Runway Friction Tester Vehicle', 'B', 210, 95, '0.74', ('0.54', '0.41')),
        ('TATRA Friction Tester Vehicle', 'B', 210, 65, '0.76', ('0.57', '0.48')), ('TATRA Friction Tester Vehicle', 'B', 210, 95, '0.67', ('0.52', '0.42')),
        ('RUNAR Trailer', 'B', 210, 65, '0.69', ('0.52', '0.45')), ('RUNAR Trailer', 'B', 210, 95, '0.63', ('0.42', '0.32')),
        ('Grip Tester Trailer', 'C', 140, 65, '0.74', ('0.53', '0.43')), ('Grip Tester Trailer', 'C', 140, 95, '0.64', ('0.36', '0.24'))]:
    GRF_EK7.append(f'{_n} | {_t} | {_k} | {_l} | 1.00 | {_a} | {_m[0]} | {_m[1]}')
GRF_EK8 = ['A) Kirletici Kaplama Yüzdesi', 'Değerlendirilen Yüzde (%) | Raporlanan Yüzde (%)', '10 - 25 | 25', '26 - 50 | 50', '51- 75 | 75', '76 - 100 | 100', '',
    'B) Kirleticiler İçin Derinlik Değerlendirmesi', 'Kirletici Türü | Raporlanacak Geçerli Değerler | Önemli Değişim Kriteri',
    'DURGUN SU | 04, ardından değerlendirilen değer | 3 mm’den 15 mm’ye kadar ve 15 mm dahil', 'SULU KAR | 03, ardından değerlendirilen değer | 3 mm’den 15 mm’ye kadar ve 15 mm dahil',
    'ISLAK KAR | 03, ardından değerlendirilen değer | 5 mm', 'KURU KAR | 03, ardından değerlendirilen değer | Değerlendirilen değerdeki değişim', '']

def grf_ekler(reqs):
    # Ek-1…Ek-5 (bilgi akışı ve akış şemaları, pistin üçte birlik bölümleri örneği) PDF'te görüntüdür, metin içermez: alınmaz.
    # Ek-6 (RCAM) tek görüntüdür (27. sayfa, 1198x823 piksel; metin katmanında yalnız "EK-6 RCAM" başlığı vardır): matris metin olarak
    # okunamadığından alınmaz. Ek-7 ve Ek-8 metin tablolarıdır: -layout satırlarındaki hücre kırılmaları (ör. "Vehicle" alt satırı, çok satırlı
    # hücreler) birleştirilip sütunlar " | " ile ayrılır; her sözcüğün kaynak satırlarında bulunduğu aşağıda doğrulanır. Tablo altındaki
    # "Kaynak/Not" satırları kaynaktaki gibi alınır.
    from parse import tidy
    L = grf_lines()
    e7 = next(i for i, l in enumerate(L) if l.startswith('Ek-7 Islak Pist'))
    e8 = next(i for i, l in enumerate(L) if l.startswith('Ek-8 (A-B)'))
    k7 = next(i for i in range(e7, e8) if L[i].startswith('Kaynak:'))
    k8 = next(i for i in range(e8, len(L)) if L[i].startswith('Not 1.'))
    for rows, src in ((GRF_EK7, ' '.join(L[e7 + 1:k7])), (GRF_EK8, ' '.join(L[e8 + 1:k8]))):
        words = re.findall(r'[^\s|]+', ' '.join(rows))
        for w in words:
            assert w in src.split(), w
    reqs.append({'ref': 'Ek-7', 'heading': L[e7][len('Ek-7 '):], 'body': tidy(GRF_EK7 + [''] + L[k7:e8])})
    reqs.append({'ref': 'Ek-8', 'heading': L[e8][len('Ek-8 '):], 'body': tidy(GRF_EK8 + L[k8:])})
    return reqs

def hud_2017_1(lines):
    # HUD 2017/1'de MADDE yapısı yoktur: "HUD 2017/1" başlığından sonra giriş paragrafları, ardından 1.–4. numaralı paragraflar,
    # sonra uyum süresini bildiren numarasız kapanış paragrafı gelir. Giriş -> "Giriş"; numaralı paragraf (a), b), c) alt bentleriyle) -> "Madde N";
    # "İşletmelerin Genelge hükümlerine uyumunu …" paragrafı -> "Son hüküm". "Gereğini rica ederim.", imza bloğu, dağıtım listesi ve e-imza notu alınmaz.
    # Sayı/tarih/Konu üst bilgisi giriş dışında kalır. Ek-1/Ek-2 (AIP GEN 1.2'deki sigorta belge formatları) bu PDF'te yoktur; metne atıf yapılır, ayrıca alınmaz.
    from parse import tidy
    L = [l.strip() for l in lines if l.strip()]
    s = next(i for i, l in enumerate(L) if l == 'HUD 2017/1') + 1
    e = next(i for i, l in enumerate(L) if l.startswith('Gereğini rica ederim'))
    t = next(i for i in range(s, e) if L[i].startswith('İşletmelerin Genelge hükümlerine'))
    heads, expect = [], 1
    for i in range(s, t):
        if re.match(rf'^{expect}\.\s+\S', L[i]):
            heads.append(i); expect += 1
    assert len(heads) == 4, heads
    reqs = [{'ref': 'Giriş', 'heading': 'Giriş', 'body': tidy(L[s:heads[0]])}]
    for k, h in enumerate(heads):
        reqs.append({'ref': f'Madde {k + 1}', 'body': tidy(L[h:heads[k + 1] if k + 1 < len(heads) else t])})
    reqs.append({'ref': 'Son hüküm', 'heading': 'Uyum süresi', 'body': tidy(L[t:e])})
    return reqs


docs = {
  'shy-sms': dict(
    lines=lambda: clean_pages(open(f'{R}/shy-sms.txt').read(), header_end='YÖNETMELİK', drop=[r'Sayfa \d+ / \d+']),
    reg={"code": "SHY-SMS", "title": "Sivil Havacılıkta Emniyet Yönetim Sistemi Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "Konsolide 15.11.2016", "published_on": "2016-11-15", "effective_on": "2016-11-15",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.5_Emniyet (SMS)/SHY-SMS Emniyet Yönetim Sistemi/SHY-SMS_Resmi_Gazete_16.112016.pdf"},
    kw={'end_marker': r'Yönetmeliğin Yayımlandığı'}),
  'sht-sms': dict(
    lines=lambda: clean_pages(open(f'{R}/sht-sms.txt').read(), footer_start='SHT – SMS', footer_fields=[r'Yayım Tarihi', r'14/01/2011', r'Değişiklik No', r'1', r'Değişiklik Tarihi', r'01/11/2015', r'Sayfa', r'\d+ / 28', r'Sayfa \d+ / 28']),
    reg={"code": "SHT-SMS", "title": "Emniyet Yönetim Sistemi Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Değ. 1 (01.11.2015)", "published_on": "2015-11-01", "effective_on": "2015-11-01",
         "source_path": BASE + "10.2_Talimatlar/10.2.6_Emniyet (SMS)/SHT-SMS Emniyet Yönetim Sistemi/SHT-SMS.pdf"},
    kw={'skip_eks': ('4',)}),
  'sht-uyumluluk-izleme': dict(
    lines=lambda: clean_pages(open(f'{R}/sht-uyumluluk-izleme.txt').read(), footer_start='SHT–UYUMLULUK İZLEME', footer_fields=[r'İlk Yayım Tarihi', r'\.\./\.\./\.\.', r'Revizyon No', r'00', r'Revizyon Tarihi', r'Sayfa \d+ / 10']),
    reg={"code": "SHT-UYUMLULUK İZLEME", "title": "Uyumluluk İzleme Fonksiyonunun Uygulanmasına İlişkin Talimat", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Rev.00", "published_on": "2018-04-06", "effective_on": "2018-04-06",
         "source_path": BASE + "10.2_Talimatlar/10.2.7_Uyumluluk ve Denetim/SHT-UYUMLULUK İZLEME/SHT-UYUMLULUK İZLEME.pdf"},
    kw={}),
  'shy-6a': dict(
    lines=lambda: [l.replace(' ', ' ').rstrip() for l in open(f'{R}/shy-6a.txt').read().split('\n')],
    reg={"code": "SHY-6A", "title": "Ticari Hava Taşıma İşletmeleri Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "Konsolide 26.07.2024", "published_on": "2024-07-26", "effective_on": "2024-07-26",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.1_Lisanslandırma/SHY-6A Ticari Hava Taşıma İşletmeleri/SHY-6A_Konsolide (son değ. RG 26.07.2024).docx"},
    kw={'end_marker': r'Yönetmeliğin eklerini görmek|^\s*-{20,}'}),
  'sht-ftl-hg': dict(
    lines=lambda: clean_pages(open(f'{R}/sht-ftl-hg.txt').read(), footer_start='SHT-FTL/HG', footer_fields=[r'Yayım Tarihi', r'13/04/2018', r'Revizyon No', r'00', r'Revizyon Tarihi', r'00/00/0000', r'Sayfa \d+ / 14']),
    reg={"code": "SHT-FTL/HG", "title": "Hava Taksi ve Genel Havacılık İşletmeleri için Uçuş ve Görev Süresi Sınırlamaları ile Dinlenme Gereklilikleri Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Rev.00 (13.04.2018)", "published_on": "2018-04-13", "effective_on": "2018-04-13",
         "source_path": BASE + "10.2_Talimatlar/10.2.2_Operasyon/SHT-FTL-HG Hava Taksi Uçuş ve Görev Süreleri/SHT-FTL-HG.pdf"},
    kw={},
    post=lambda reqs: fix_two_line_heading(reqs, 'Madde 10', 'Madde 11', 'Sabit kanat operasyonları kapsamında uçuş sırasındaki dinlenmeye bağlı olarak')),
  'shy-ca': dict(
    lines=lambda: clean_pages(open(f'{R}/shy-ca.txt').read(), drop=[r'\d{1,2}']),
    reg={"code": "SHY-CA", "title": "Sürekli Uçuşa Elverişlilik Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "RG 05.11.2022 / 32004", "published_on": "2022-11-05", "effective_on": "2023-02-05",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.4_CAMO/SHY-CA Sürekli Uçuşa Elverişlilik/SHY-CA.pdf"},
    kw={}),
  'shy-guvenlik': dict(
    lines=lambda: clean_pages(open(f'{R}/shy-guvenlik.txt').read()),
    reg={"code": "SHY-GÜVENLİK", "title": "Sivil Havacılık Güvenliği Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "RG 22.05.2026", "published_on": "2026-05-22", "effective_on": "2026-05-22",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.7_Güvenlik/SHY-GÜVENLİK Sivil Havacılık Güvenliği/SHY-GÜVENLİK.pdf"},
    kw={},
    post=lambda reqs: fix_two_line_heading(reqs, 'Madde 51', 'Madde 52', 'Ulusal havacılık güvenliği denetim görevlisi çalışma, usul ve esasları ile görev, yetki ve')),
  'sht-17-3': dict(
    lines=lambda: clean_pages(open(f'{R}/sht-17-3.txt').read()),
    reg={"code": "SHT-17.3", "title": "Havacılık İşletmeleri Güvenlik Yönetim Sistemi (SeMS) Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "17.12.2014", "published_on": "2014-12-17", "effective_on": "2014-12-17",
         "source_path": BASE + "10.2_Talimatlar/10.2.9_Güvenlik/SHT-17.3 Güvenlik Yönetim Sistemi (SeMS)/SHT-17.3 (17.12.2014).pdf"},
    kw={}),
  'gm-2025-1': dict(
    lines=lambda: clean_pages(open(f'{R}/gm-2025-1.txt').read(), drop=[r'T\.C\.', r'ULAŞTIRMA VE ALTYAPI BAKANLIĞI', r'Sivil Havacılık Genel Müdürlüğü', r'İlgi Mevzuatlar', r'4 numaralı CBK', r'Daire/Birim Genel Müdürlük Makamı', r'Koordinatörlük Revizyon No 2', r'Revizyon Tarihi 24\.07\.2025', r'\d/3']),
    reg={"code": "GM-2025/1", "title": "Yetkili Yönetici Personel Yetki Belgesi Onay İşlemleri Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev.02 (24.07.2025)", "published_on": "2025-07-24", "effective_on": "2025-07-24",
         "source_path": BASE + "10.3_Genelgeler/10.3.1_Lisanslandırma/GM-2025-1 Yetkili Yönetici Personel (Form-4)/GM-2025-1 Rev.02 (24.07.2025).pdf"},
    kw={}),
  'sht-6af': dict(
    lines=lambda: clean_pages(open(f'{R}/sht-6af.txt').read(), drop=[r'\d/4']),
    reg={"code": "SHT-6AF", "title": "Ticari Hava Taşıma İşletmelerinin Finansal ve Mali Konularda Denetlenmesine İlişkin Talimat", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "16.10.2026", "published_on": "2026-10-16", "effective_on": "2026-10-16",
         "source_path": BASE + "10.2_Talimatlar/10.2.1_Lisanslandırma/SHT-6AF Finansal ve Mali Denetim/SHT-6AF (güncel).pdf"},
    kw={}),
  'uod-2015-9': dict(
    lines=lambda: clean_pages(open(f'{R}/uod-2015-9.txt').read(), drop=[r'T\.C\.', r'ULAŞTIRMA, DENİZCİLİK VE HABERLEŞME BAKANLIĞI', r'Sivil Havacılık Genel Müdürlüğü', r'İlgi Mevzuatlar', r'SHT – FTL', r'Daire/Birim Uçuş Operasyon Dairesi', r'Şube Uçuş Operasyon Müdürlüğü', r'Revizyon No 1', r'Revizyon Tarihi 15\.03\.2017', r'\d/3', r'Bu belge 5070 sayılı kanuna göre elektronik imzalıdır\..*', r'1111097492']),
    parser=lambda lines: parse_genelge(lines, r'^UOD – 2015/9$', r'^Bilgi edinilmesini', last_heading_tail=r'^Bu Genelge’nin yayınlandığı tarih'),
    reg={"code": "UOD-2015/9", "title": "Ekip Planlamadan Sorumlu Yönetici Personel Yetkilendirmesi Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev.01 (17.03.2017)", "published_on": "2017-03-17", "effective_on": "2017-03-17",
         "source_path": BASE + "10.3_Genelgeler/10.3.1_Lisanslandırma/UOD-2015-9 Ekip Planlamadan Sorumlu Yönetici Personel/UOD-2015-9 Rev.01 (17.03.2017).pdf"},
    kw={}),
  'uod-2017-6': dict(
    # 2. sayfanın sonunda tek başına "b." satırı vardır; bent 3. sayfada "b. İlgili işletme…" diye tekrar başlar. Yinelenen satır atılır.
    lines=lambda: clean_pages(open(f'{R}/uod-2017-6.txt').read(), drop=[r'\d/4', r'b\.']),
    parser=lambda lines: parse_genelge(lines, r'^UOD – 2017/6$', r'^Bilgi edinilmesini'),
    reg={"code": "UOD-2017/6", "title": "Mali İşlerden Sorumlu Yönetici Personel Yetkilendirmesi Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "08.08.2017", "published_on": "2017-08-08", "effective_on": "2017-08-08",
         "source_path": BASE + "10.3_Genelgeler/10.3.1_Lisanslandırma/UOD-2017-6 Mali İşlerden Sorumlu Yönetici Personel/UOD-2017-6 (08.08.2017).pdf"},
    kw={}),
  'shy-olay': dict(
    # Kaynak .docx Resmî Gazete tablosu içinde; python-docx ile paragraflar sırayla çıkarılır (boş satırlar atılır).
    lines=lambda: [l.replace('\u00a0', ' ').rstrip() for l in open(f'{R}/shy-olay.txt').read().split('\n')],
    reg={"code": "SHY-OLAY", "title": "Sivil Havacılık Emniyet Olayları Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "RG 18.09.2026 / 33374", "published_on": "2026-09-18", "effective_on": "2027-03-18",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.6_Olay/SHY OLAY.docx"},
    kw={}),
  'sht-olay': dict(
    # Kaynak SHGM talimatlar sayfasındaki SHT-OLAY_2.pdf; Dropbox'a bu adla konur.
    lines=lambda: clean_pages(open(f'{R}/sht-olay.txt').read(), footer_start='SHT – OLAY', footer_fields=[r'Yayım Tarihi', r'31/12/201[23]', r'Değişiklik No', r'02', r'Değişiklik Tarihi', r'02/09/2015', r'Sayfa \d+ / 16']),
    parser=sht_olay,
    reg={"code": "SHT-OLAY", "title": "Sivil Havacılık Emniyet Olaylarının Raporlanmasına Dair Talimat", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Değ. 02 (02.09.2015)", "published_on": "2015-09-02", "effective_on": "2015-09-02",
         "source_path": BASE + "10.2_Talimatlar/10.2.6_Emniyet (SMS)/SHT-OLAY Olay Raporlama/SHT-OLAY Değ.02 (02.09.2015).pdf"},
    kw={}),
  'hky-13': dict(
    # mevzuat.gov.tr PDF'i (MevzuatNo 39820); sayfa künyesi yok. Ekler PDF'te yer almıyor ("Ekleri için tıklayınız").
    lines=lambda: [l.rstrip() for l in open(f'{R}/hky-13.txt').read().replace('\f', '\n').split('\n')],
    reg={"code": "HKY-13", "title": "Sivil Hava Aracı Kaza veya Ciddi Olaylarını Araştırma ve İnceleme Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "RG 08.11.2022 / 32007", "published_on": "2022-11-08", "effective_on": "2022-11-08",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.6_Olay/HKY-13_Sivil_Hava_Araci_Kaza_veya_Ciddi_Olaylarini_Arastirma_ve_Inceleme_Yonetmeligi.pdf"},
    kw={'end_marker': r'^Ekleri için tıklayınız'},
    # Bakanlık yönetmeliği (Ulaştırma Emniyeti İnceleme Başkanlığı): SHGM klasörünün yanındaki uab/ klasörüne yazılır.
    auth={"code": "UAB", "name": "Ulaştırma ve Altyapı Bakanlığı"}, out_dir='uab',
    # Madde 20 başlığı iki satır ve önünde BÖLÜM başlığı var: ikisi de Madde 19'un gövdesine karışır.
    post=lambda reqs: fix_two_line_heading(strip_tail(reqs, 'Madde 19', ['DÖRDÜNCÜ BÖLÜM', 'Kaza veya Ciddi Olay Araştırma ve İncelemesi'], 'Türk Hava Sahasında meydana gelen yabancı ülke sivil hava araçlarının kaza veya ciddi'), 'Madde 19', 'Madde 20', 'Türk Hava Sahasında meydana gelen yabancı ülke sivil hava araçlarının kaza veya ciddi')),
  'sht-18': dict(
    # SHGM SHT-18_20250604.pdf ile metin olarak aynı. Ek-1 iki sütunlu bir tablodur; metinde önce sol sütun, sonra sağ sütun gelir.
    lines=lambda: clean_pages(open(f'{R}/sht-18.txt').read(), footer_start='SHT-18', footer_fields=[r'Yayım Tarihi', r'04/06/2025', r'Değişiklik No', r'-', r'Değişiklik Tarihi', r'Sayfa', r'\d+ / 17']),
    reg={"code": "SHT-18", "title": "Tehlikeli Maddelerin Hava Yoluyla Emniyetli Taşınması Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "04.06.2025", "published_on": "2025-06-04", "effective_on": "2025-06-04",
         "source_path": BASE + "10.2_Talimatlar/10.2.2_Operasyon/SHT-18 Tehlikeli Maddelerin Hava Yoluyla Emniyetli Taşınması/SHT-18.pdf"},
    kw={},
    # YEDİNCİ BÖLÜM'ün adı iki satır olduğundan BÖLÜM başlığı Madde 40'ın gövdesine karışır.
    post=lambda reqs: strip_tail(reqs, 'Madde 40', ['YEDİNCİ BÖLÜM', 'Tehlikeli Maddelerin Hava Yoluyla Taşınmasında Yer Alan Diğer Tarafların', 'Sorumlulukları'])),
  'sht-kiralama': dict(
    # SHGM SHT-KIRALAMA_Rev03.pdf (11.09.2026). Ek 9 boş bilgilendirme formudur, alınmaz.
    lines=lambda: ek_inline_headings(clean_pages(open(f'{R}/sht-kiralama.txt').read(), drop=[r'Sayfa \d+ / 23'])),
    reg={"code": "SHT-KİRALAMA", "title": "Hava Aracı Kiralama Usul ve Esasları Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Rev03 (11.09.2026)", "published_on": "2026-09-11", "effective_on": "2026-09-11",
         "source_path": BASE + "10.2_Talimatlar/10.2.2_Operasyon/SHT-KİRALAMA Hava Aracı Kiralama Usul ve Esasları/SHT-KIRALAMA_Rev03.pdf"},
    # Ekler '(N)' alt listeleri içerdiğinden fıkra bölmesi kapalı; ekler '1)', '2)' maddelerine bölünür.
    kw={'skip_eks': ('9',), 'split_eks': False},
    post=lambda reqs: split_numbered_items(fix_two_line_heading(reqs, 'Madde 8', 'Madde 9', 'Kiralama anlaşmaları kapsamında kabin ekibi temel eğitim sertifikasının'))),
  'uod-2021-1': dict(
    lines=lambda: clean_pages(open(f'{R}/uod-2021-1.txt').read(), drop=[r'\d/4']),
    reg={"code": "UOD-2021/1", "title": "Adi Kiralama Anlaşması ve/veya İşletme Sözleşmesi Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "30.04.2021", "published_on": "2021-04-30", "effective_on": "2021-04-30",
         "source_path": BASE + "10.3_Genelgeler/10.3.3_Operasyon/UOD-2021-1 Adi Kiralama ve İşletme Sözleşmesi/UOD-2021-1 (30.04.2021).pdf"},
    kw={'end_marker': r'^Bilgilerinizi ve gereğini'}),
  'uod-2011-1': dict(
    lines=lambda: clean_pages(open(f'{R}/uod-2011-1.txt').read(), drop=[r'\d/4']),
    reg={"code": "UOD-2011/1", "title": "Hava Aracı Tescil Sözleşmeleri Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev. 06.01.2022", "published_on": "2022-01-06", "effective_on": "2022-01-06",
         "source_path": BASE + "10.3_Genelgeler/10.3.3_Operasyon/UOD-2011-1 Hava Aracı Tescil Sözleşmeleri/UOD-2011-1 (06.01.2022).pdf"},
    kw={'end_marker': r'^Bilgilerinizi ve gereğini'}),
  'shy-7': dict(
    # mevzuat.gov.tr konsolide docx (7.5.34702, son değişiklik RG 03.07.2026-33299: Ek-2 ve Ek-3 kaldırıldı); python-docx ile çıkarılmış metin.
    # "GEÇİCİ MADDE-3 (Ek:...)" tire ile yazılmış; ayrıştırıcının tanıması için "GEÇİCİ MADDE 3 –" biçimine getirilir.
    lines=lambda: [re.sub(r'^GEÇİCİ MADDE-3 ', 'GEÇİCİ MADDE 3 – ', l.rstrip()) for l in open(f'{R}/shy-7.txt').read().split('\n')],
    reg={"code": "SHY-7", "title": "Hava Aracı Milliyeti ve Tescil İşaretleri Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "Konsolide 03.07.2026", "published_on": "2026-07-03", "effective_on": "2026-07-03",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.2_Hava Aracı Tescil/SHY-7 Milliyet ve Tescil İşaretleri/SHY-7 Tescil 7.5.34702.docx"},
    kw={'end_marker': r'^Ekleri için tıklayınız'}),
  'sht-bpu': dict(
    # Bölüm satırları bazen bitişik ("İKİNCİBÖLÜM"); parse.BOLUM bunu da tanır. Madde 9'un kaynakta başlığı yoktur.
    lines=lambda: fix_hyphen_joins(clean_pages(open(f'{R}/sht-bpu.txt').read(), drop=UED_PAGE + [r'\d\|7']), ['SHT-CAM', 'SHT-OLAY']),
    reg={"code": "SHT-BPU", "title": "Hava Aracı Bakım Programı Periyotlarının Belirlenmesi ve Kısa Süreli Uzatılması Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Rev02 (03.04.2024)", "published_on": "2024-04-03", "effective_on": "2024-04-03",
         "source_path": BASE + "10.2_Talimatlar/10.2.5_CAMO/SHT-BPU Bakım Programı Periyotları/SHT-BPU_Rev02 (03.04.2024).pdf"},
    kw={'no_heading': ('Madde 9',)}),
  'ued-2024-1': dict(
    # -layout çıktısı kullanılır: varsayılan çıktıda tanım bentlerinin harfi ("a.)") metinden ayrı satıra düşüyor ve Madde 8'in
    # iki yana yaslı satırı sözcük sözcük bölünüyor. Gövdedeki "Ek-4: …" / "Ek-3: …" satırları "(Bakınız …)" atıflarının devamıdır, metindir.
    # Numarasız "GEÇİCİ MADDE- (1)" ayrıştırıcının tanıması için "GEÇİCİ MADDE 1 – (1)" biçimine getirilir; başlığı yoktur
    # (önündeki satır BEŞİNCİ BÖLÜM adıdır). "Ekler" listesinden sonrası (Ek-1…Ek-4) SHGM form/anketleridir, alınmaz.
    lines=lambda: [re.sub(r'^GEÇİCİ MADDE- ', 'GEÇİCİ MADDE 1 – ', l) for l in clean_pages(squash_layout(open(f'{R}/ued-2024-1.layout.txt').read()), drop=UED_PAGE + [r'\d+ \| 30'])],
    reg={"code": "UED-2024/1", "title": "Uçuşa Elverişlilik Gözden Geçirme Personeli Yetkilendirme Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "01.08.2024", "published_on": "2024-08-01", "effective_on": "2024-08-01",
         "source_path": BASE + "10.3_Genelgeler/10.3.2_CAMO/UED-2024-1 Uçuşa Elverişlilik Gözden Geçirme Personeli/UED-2024-1 (01.08.2024).pdf"},
    kw={'end_marker': r'^Ekler$', 'no_heading': ('Geçici Madde 1',)}),
  'ued-2023-2': dict(
    # Varsayılan pdftotext okuma sırası filigran nedeniyle karışık (ör. Madde 10'da "a) Güncel sigorta" (2)'den önce); -layout
    # çıktısında sıra doğrudur ve o kullanılır. Filigran rakamları (tek başına satırlar ve bir satır sonundaki "49") atılır.
    # Madde 6(1)(d)'nin harfi -layout'ta metnin altına düşmüş, yerine alınır. Madde 12'nin kaynakta başlığı yoktur.
    # Kaynakta "MADDE 10" iki kez geçer; ikincisi (Lisanslandırma Süreçleri) "Madde 10 (mükerrer)" ref'ini alır.
    lines=lambda: join_bare_article(join_lone_label(clean_pages(squash_layout(open(f'{R}/ued-2023-2.layout.txt').read(), inline_drop=UED_2023_2_WM),
                                              drop=UED_PAGE + [UED_2023_2_WM]), expect=1)),
    reg={"code": "UED-2023/2", "title": "Uçuşa Elverişlilik Dairesine Yapılacak Başvuru İşlemleri ve Gönderilecek Bildirimler Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev.04 (27.07.2026)", "published_on": "2026-07-27", "effective_on": "2026-07-27",
         "source_path": BASE + "10.3_Genelgeler/10.3.2_CAMO/UED-2023-2 Uçuşa Elverişlilik Başvuruları/UED-2023-2 Rev.04.pdf"},
    kw={'no_heading': ('Madde 12',)},
    # Madde 7 başlığı iki, Madde 10 başlığı üç satırdır.
    post=lambda reqs: rename_duplicate(
        fix_two_line_heading(fix_two_line_heading(fix_two_line_heading(reqs, 'Madde 6', 'Madde 7', 'Sürekli Uçuşa Elverişlilik Yönetimi Kuruluşu ve Birleşik Uçuşa Elverişlilik Yönetim'),
                                                  'Madde 9', 'Madde 10', 'sonrası düzenlenmiş veya uçuşa elverişlilik yönetim kuruluşu yetkilisince temdit edilmiş'),
                             'Madde 9', 'Madde 10', 'Uçuşa Elverişlilik Gözden Geçirme Yetkisi bulunan ve ARS tarafından yapılan inceleme'),
        'Madde 10', 'Madde 10 (mükerrer)')),
  'ued-2026-1': dict(
    # 592 sayfalık PDF; yalnız genelgenin Madde 1–14'ü alınır. "Ek:" listesinden sonrası (Ek-1 Part-21 AMC/GM, Ek-2 Part-M/ML/
    # CAMO/CAO AMC/GM, Ek-3 Form 201) rehber niteliğinde kabul edilebilir uyum yöntemleridir, alınmaz.
    lines=lambda: clean_pages(open(f'{R}/ued-2026-1.txt').read(), drop=UED_PAGE + [r'\d+ \| 592']),
    reg={"code": "UED-2026/1", "title": "Uçuşa Elverişlilik Talimatları Kabul Edilebilir Uygulama Usul ve Esasları ile Rehber Dokümanlar ve Alternatif Uyum Gösterim Yöntemi Onayı Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "15.09.2026", "published_on": "2026-09-15", "effective_on": "2026-09-15",
         "source_path": BASE + "10.3_Genelgeler/10.3.2_CAMO/UED-2026-1 Uçuşa Elverişlilik AMC-GM ve Alternatif Uyum Gösterim Yöntemi/UED-2026-1 Uçuşa Elverişlilik Talimatları Kabul Edilebilir Uygulama Usul ve Esasları ile Rehber Dokümanlar ve Alternatif Uyum Gösterim Yöntemi Onayı Genelgesi.pdf"},
    kw={'end_marker': r'^Ek:$'},
    post=lambda reqs: fix_two_line_heading(reqs, 'Madde 6', 'Madde 7', 'Sertifikasyon şartnamelerinin uygulanabilir sürümünün belirlenmesi ve gözden')),
  'ued-2017-1': dict(
    # İngilizce genelge: maddeler "ARTICLE N-"; PART satırları ve bölüm adları parse.BOLUM ile gövde dışında kalır.
    # Son maddeden sonraki "Sincerely," imzası ve "ENCL:" listesi alınmaz. Madde 21'deki Wingdings ok imi (U+F0D8) "•" yapılır.
    lines=lambda: [l.replace('bylaw', 'by-law').replace('\uf0d8', '•') for l in clean_pages(open(f'{R}/ued-2017-1.txt').read(), drop=UED_EN_PAGE)],
    reg={"code": "UED-2017/1", "title": "Memorandum on Maintenance Release of Turkish Registered Aircraft (SHT-145 Approval of Foreign AMOs)", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev.06 (29.12.2023)", "published_on": "2023-12-29", "effective_on": "2023-12-29",
         "source_path": BASE + "10.3_Genelgeler/10.3.2_CAMO/UED-2017-1 Yabancı Bakım Kuruluşları SHT-145 Onayı/UED-2017-1_Rev06 (29.12.2023).pdf"},
    kw={'end_marker': r'^Sincerely,$'}),
  'ued-2023-6': dict(
    lines=lambda: [l.replace('bylaw', 'by-law') for l in clean_pages(open(f'{R}/ued-2023-6.txt').read(), drop=UED_EN_PAGE)],
    reg={"code": "UED-2023/6", "title": "Memorandum on SHT-145 Approval of Foreign Maintenance Organisations Holding NAA Approval", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev.00 (29.12.2023)", "published_on": "2023-12-29", "effective_on": "2023-12-29",
         "source_path": BASE + "10.3_Genelgeler/10.3.2_CAMO/UED-2023-6 Yabancı Bakım Kuruluşları NAA Onaylı/UED-2023-6 (29.12.2023).pdf"},
    kw={'end_marker': r'^Sincerely,$'}),
  'sht-apam': dict(
    # Varsayılan pdftotext çıktısı kullanılır. Madde 4'ün kaynakta "MADDE 4 (1)" biçimindeki (tiresiz) başlığı ayrıştırıcının
    # tanıması için "MADDE 4 - (1)" yapılır. Madde 17-19, Geçici Madde 1-3'ten sonra gelir (kaynak sırası korunur); Geçici Madde 2 ve 3'ün
    # başlığı yoktur. EK-1 ve EK-2 (form şablonları) alınmaz.
    # Varsayılan pdftotext satır sonu tiresini silerek birleştirdiği iki yer ("9654-/AN/945", "5-/10 dakika") -layout çıktısına göre düzeltilir.
    lines=lambda: [re.sub(r'^MADDE 4 \(1\)', 'MADDE 4 - (1)', l).replace('9654AN/945', '9654-AN/945').replace('Test 510 dakika', 'Test 5-10 dakika') for l in clean_pages(open(f'{R}/sht-apam.txt').read(), footer_start='SHT–APAM', footer_fields=[r'Yayım Tarihi', r'16/04/2019', r'Değişiklik No', r'00', r'Değişiklik Tarihi', r'00/00/0000', r'Sayfa', r'\d+ / 17'])],
    reg={"code": "SHT-APAM", "title": "Kontrole Tabi Havacılık Personelinin Alkol ve Psikoaktif Madde Kontrollerine İlişkin Talimat", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Değ. 00 (16.04.2019)", "published_on": "2019-04-16", "effective_on": "2019-04-16",
         "source_path": BASE + "10.2_Talimatlar/10.2.6_Emniyet (SMS)/SHT-APAM Alkol ve Psikoaktif Madde Kontrolleri/SHT-APAM.pdf"},
    kw={'no_heading': ('Geçici Madde 2', 'Geçici Madde 3'), 'skip_eks': ('1', '2'), 'end_marker': r'^T\.C\.$'}),  # EK-1 sayfasının T.C. başlığı Madde 19'a karışmasın
  'sht-ops-n-o': dict(
    # Künyede tarih yok; envanterdeki 24.12.2021 kullanılır. Sondaki "EKLER:" listesi (Ek-1 ayrı PDF, alınmaz) kesilir.
    lines=lambda: clean_pages(open(f'{R}/sht-ops-n-o.txt').read(), drop=[r'\d+ / 10']),
    reg={"code": "SHT-OPS-N-O", "title": "Ticari Hava Taşıma ve Genel Havacılık İşletmelerinde Görevli Eğitim ve Kontrol Yapacak Personele İlişkin Asgari Gereklilikler Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "24.12.2021", "published_on": "2021-12-24", "effective_on": "2021-12-24",
         "source_path": BASE + "10.2_Talimatlar/10.2.3_Eğitim/SHT-OPS N-O Eğitim ve Kontrol Personeli/SHT-OPS-N-O.pdf"},
    kw={'end_marker': r'^EKLER:'},
    # Madde 11 başlığı iki satırdır.
    post=lambda reqs: fix_two_line_heading(reqs, 'Madde 10', 'Madde 11', 'Yol eğitim ve kontrolleri ile işletici yeterlilik kontrollerini (OPC) yapacak kaptan')),
  'shy-1': dict(
    # mevzuat.gov.tr konsolide PDF'i (7.5.23622; RG 02.06.2017/30084, son değişiklik RG 19.11.2026/33435); sayfa künyesi yok.
    # Sondaki RG künye tablosu ("Yönetmeliğin Yayımlandığı Resmî Gazete'nin ...") alınmaz. Ek yok. Geçici Madde 1 mülgadır, kayıt olarak alınır.
    # Varsayılan pdftotext satır sonu tiresini silerek birleştirdiği iki yer ("Ek1'ine", "RG1/7/2022-31883") -layout çıktısına göre düzeltilir.
    lines=lambda: [l.replace('Ek1’ine', 'Ek-1’ine').replace('ibare:RG1/7/2022', 'ibare:RG-1/7/2022') for l in clean_pages(open(f'{R}/shy-1.txt').read())],
    reg={"code": "SHY-1", "title": "Pilot Lisans Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "Konsolide 19.11.2026", "published_on": "2026-11-19", "effective_on": "2026-11-19",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.3_Uçuş Ekibi Lisanslama (FCL)/SHY-1 Pilot Lisans/SHY-1_Konsolide (son değ. RG 19.11.2026-33435).pdf"},
    kw={'end_marker': r'^Yönetmeliğin Yayımlandığı'}),
  'sigorta-ucuncu-sahis': dict(
    # resmigazete.gov.tr sayfa çıktısı (RG 27.07.2017/30136); sayfa künyesi (tarih/saat, kurum adı, URL, "n/3") atılır. Giriş satırları
    # (Resmî Gazete, tarih, sayı, YÖNETMELİK, başlık) ilk MADDE'den önce kaldığı için hiçbir maddeye girmez; Ek yok.
    # Madde 8(1)'deki asgari teminat tablosu PDF'te resim olarak durur, metinde yoktur: PDF s.2'deki tablo resminden elle aktarıldı
    # ve "olamaz." satırından hemen sonra eklenir.
    lines=lambda: [x for l in sigorta_join_page_breaks(clean_pages(open(f'{R}/sigorta-ucuncu-sahis.txt').read(), drop=SIGORTA_PAGE)) for x in ([l] + SIGORTA_3S_TABLE if l.strip() == 'olamaz.' else [l])],
    reg={"code": "SİGORTA-3Ş", "title": "Sivil Hava Araçları Üçüncü Şahıs Mali Sorumluluk Sigortası Hakkında Yönetmelik", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "RG 27.07.2017 / 30136", "published_on": "2017-07-27", "effective_on": "2017-07-27",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.8_Sigorta/Üçüncü Şahıs Mali Sorumluluk Sigortası/Üçüncü Şahıs Mali Sorumluluk Sigortası Yönetmeliği (RG 27.07.2017).pdf"},
    kw={},
    # Hazine ve Maliye Bakanlığı yönetmeliği: SHGM klasörünün yanındaki hmb/ klasörüne yazılır.
    auth={"code": "HMB", "name": "Hazine ve Maliye Bakanlığı"}, out_dir='hmb'),
  'sigorta-yolcu': dict(
    # resmigazete.gov.tr sayfa çıktısı (RG 27.07.2017/30136); sayfa künyesi atılır. Son sayfa yalnız künyedir. Ek yok.
    lines=lambda: sigorta_join_page_breaks(clean_pages(open(f'{R}/sigorta-yolcu.txt').read(), drop=SIGORTA_PAGE)),
    reg={"code": "SİGORTA-YOLCU", "title": "Türkiye’de Faaliyet Gösteren Hava Araçları İçin Yolcu, Bagaj, Yük ve Posta Malî Sorumluluk Sigortası Hakkında Yönetmelik", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "RG 27.07.2017 / 30136", "published_on": "2017-07-27", "effective_on": "2017-07-27",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.8_Sigorta/Yolcu, Bagaj, Yük ve Posta Mali Sorumluluk Sigortası/Yolcu, Bagaj, Yük ve Posta Mali Sorumluluk Sigortası Yönetmeliği (RG 27.07.2017).pdf"},
    kw={},
    auth={"code": "HMB", "name": "Hazine ve Maliye Bakanlığı"}, out_dir='hmb'),
  'sht-denetim': dict(
    # Varsayılan pdftotext çıktısı. İlk 8 sayfada künye tablosu vardır ("SHT – DENETİM / Yayım Tarihi / 23/01/2012 / Değişiklik No / 06 /
    # Revizyon Tarihi / 28/08/2024 / Sayfa n / 8"); footer_start/footer_fields ile atılır, cümleler sayfa sınırında birleşir.
    # Madde 5/A kaynakta "Madde 5/A-" (küçük harf) yazılır; ayrıştırıcı tanısın diye "MADDE 5/A-" yapılır, ref "Madde 5/A" olur.
    # Madde 9(1) kaynakta tablo düzeniyle yazıldığı için varsayılan çıktıda cümle parçaları dağılır; -layout çıktısındaki sıraya göre birleştirilir.
    # Madde 16'dan sonraki Ek-1… denetim raporu/form şablonları (ilk satır "T.C.") alınmaz: end_marker ile kesilir.
    lines=sht_denetim_lines,
    reg={"code": "SHT-DENETİM", "title": "Havacılık İşletmeleri Denetimlerine İlişkin Uygulama Esasları Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Değ. 06 (28.08.2024)", "published_on": "2024-08-28", "effective_on": "2024-08-28",
         "source_path": BASE + "10.2_Talimatlar/10.2.7_Uyumluluk ve Denetim/SHT-DENETİM Havacılık İşletmeleri Denetimleri/SHT-DENETİM v2.pdf"},
    kw={'end_marker': r'^T\.C\.$'}),
  'sht-ops-uod-eb': dict(
    # Baştaki "[E-İmzalıdır.]" ve başlık satırları ilk MADDE'den önce kaldığı için gövdeye girmez; sayfa numaraları (1/2, 2/2) atılır.
    # "EKLER:" satırından itibaren (EK-1 Uçuş Operasyon Direktifi, EK-2 Emniyet Bülteni form şablonları) alınmaz.
    lines=lambda: clean_pages(open(f'{R}/sht-ops-uod-eb.txt').read(), drop=[r'\d/2']),
    reg={"code": "SHT-OPS UOD/EB", "title": "Uçuş Operasyon Direktifi ve Emniyet Bülteni Talimatı", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Değ. 13.12.2019", "published_on": "2019-12-13", "effective_on": "2019-12-13",
         "source_path": BASE + "10.2_Talimatlar/10.2.2_Operasyon/SHT-OPS UOD-EB Uçuş Operasyon Direktifi ve Emniyet Bülteni/SHT-OPS UOD-EB.pdf"},
    kw={'end_marker': r'^EKLER:'}),
  'uod-2018-3': dict(
    # 02.06.2020 revizyonu; Madde 1'in harfleri boşluklu ilk satırı uod_2018_3_lines'ta düzeltilir. Ek-1 ayrı PDF'ten
    # ("UOD-2018-3 Ek-1 (02.06.2020).pdf", ana PDF ile aynı klasör; ham metin uod-2018-3-ek-1) post ile eklenir.
    lines=uod_2018_3_lines,
    reg={"code": "UOD-2018/3", "title": "El Kitabı İnceleme ve Onay İşlemleri Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev. 02.06.2020", "published_on": "2020-06-02", "effective_on": "2020-06-02",
         "source_path": BASE + "10.3_Genelgeler/10.3.3_Operasyon/UOD-2018-3 El Kitabı İnceleme ve Onay İşlemleri/UOD-2018-3 (02.06.2020).pdf"},
    kw={'end_marker': r'^EKLER:'},
    post=uod_2018_3_ek1),
  'shy-6a-ekler': dict(
    # SHGM'nin resmî Ek dosyası (SHY-6A-Ek1.doc; Dropbox kopyasının metni aynıdır). Dosya Ek-1, Ek-2 ve Ek-3'ü içerir; yalnız Ek-2 ve Ek-3 alınır.
    # Ek-1 (işletme ruhsatı başvuru formu şablonu) alınmaz: SHY-6A Madde 28(1) gereği hava taksi işletmeleri Ek-2 ile başvurur,
    # Ek-1 formu yalnız 20+ koltuk/kargo işletmeleri içindir. Ek-3'ün başlık satırı "EK - 3"ten önce gelir; sondaki tek başına sayfa numarası atılır.
    lines=lambda: open(f'{R}/shy-6a-ekler.txt').read().split('\n'),
    parser=shy_6a_ekler,
    reg={"code": "SHY-6A EKLER", "title": "Ticari Hava Taşıma İşletmeleri Yönetmeliği (SHY-6A) Ekleri: Ön İzin ve İşletme Ruhsatı Talep Dosyaları", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "SHGM Ek dosyası 25.04.2022", "published_on": "2022-04-25", "effective_on": "2022-04-25",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.1_Lisanslandırma/SHY-6A Ticari Hava Taşıma İşletmeleri/SHY-6A_Ekler (Ek-1 Başvuru Formu, Ek-2 Ön İzin, Ek-3 Ruhsat Dosyası).doc"}),
  'shuo4208': dict(
    # SHGM e-Devlet hizmet gereklilik listesi (SHUO4208, hava taksi ön izin); xlsx metni Dropbox'tan okunup TSV olarak kaydedildi.
    # Mevzuat sütunundaki sondaki ", " atılır.
    lines=lambda: open(f'{R}/shuo4208.tsv').read().split('\n'),
    parser=shuo4208,
    reg={"code": "SHUO4208", "title": "Hava Taksi Ön İzin Başvurusu e-Devlet Hizmet Gereklilikleri (SHUO4208)", "kind": "diger", "phase": "faz_1a"},
    rev={"label": "e-Devlet listesi 07.11.2026", "published_on": "2026-11-07", "effective_on": "2026-11-07",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.1_Lisanslandırma/SHY-6A Ticari Hava Taşıma İşletmeleri/SHUO4208 Hizmet Gereklilikleri (07.11.2026).xlsx"}),
  'sht-grf': dict(
    # Filigran ve bent harfi düzeltmeleri grf_lines'ta; Ek-1…Ek-6 görüntüdür (alınmaz), Ek-7 ve Ek-8 grf_ekler ile eklenir.
    # Kaynakta Madde 7 ve Madde 9'da fıkra numaraları tekrar eder (Madde 7: (4),(5) iki kez; Madde 9: (2),(3) iki kez); metin olduğu gibi bırakılır,
    # fıkra bölmesi sıralı numarayı izler, yinelenen numaralı fıkralar bir önceki fıkranın gövdesinde kalır.
    # Yürürlük (Madde 12): "yayımlandığı tarihte"; SHGM yayım tarihi 27.07.2026 kabul edilir (künyedeki Yayım Tarihi 08/09/2024 ilk yayımdır).
    lines=grf_lines,
    reg={"code": "SHT-GRF", "title": "Küresel Raporlama Formatı Uygulamalarına İlişkin Talimat", "kind": "talimat", "phase": "faz_1a"},
    rev={"label": "Değ. 01 (03.07.2026)", "published_on": "2026-07-27", "effective_on": "2026-07-27",
         "source_path": BASE + "10.2_Talimatlar/10.2.2_Operasyon/SHT-GRF Küresel Raporlama Formatı/SHT-GRF Değ.01 (03.07.2026).pdf"},
    kw={'end_marker': r'^EKLER$'},
    post=grf_ekler),
  'hud-2022-1': dict(
    # Üst bilgi (T.C./Bakanlık/Sayı/tarih/Konu/GENELGE/HUD 2022/1) MADDE 1'den önce olduğundan ayrıştırıcı tarafından atlanır; "n/3" sayfa numaraları atılır.
    # "Bilgilerinizi ve gereğini rica ederim", e-onay/imza bloğu ve "EKLER: EK-1 - İş Uçuşu Bildirme Formu" (form şablonu) alınmaz.
    # Yürürlük (Madde 10): 15 Haziran 2022.
    lines=lambda: clean_pages(open(f'{R}/hud-2022-1.txt').read(), drop=[r'\d/3']),
    reg={"code": "HUD-2022/1", "title": "İş Uçuşları Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "31.05.2022", "published_on": "2022-05-31", "effective_on": "2022-06-15",
         "source_path": BASE + "10.3_Genelgeler/10.3.3_Operasyon/HUD-2022-1 İş Uçuşları/HUD-2022-1 (31.05.2022).pdf"},
    kw={'end_marker': r'^Bilgilerinizi ve gereğini'}),
  'hud-2020-1': dict(
    # Rev01 (28.07.2021): değişiklik notları "( Değişik: 28/07/2021 - 5278 )" / "( Ek: … )" kaynaktaki gibi kalır. Üst bilgi ve "n/3" sayfa numaraları atılır;
    # "Bilgilerinizi ve gereğini rica ederim", e-onay bloğu ve "EKLER: EK-1 - Yabancı Tescilli Hava Aracı Uçuş İzin Talep Formu" (form şablonu) alınmaz.
    # Yürürlük (Madde 9): "yayımlandığı tarihte" -> 28.07.2021 (Rev01 tarihi).
    lines=lambda: clean_pages(open(f'{R}/hud-2020-1.txt').read(), drop=[r'\d/3']),
    reg={"code": "HUD-2020/1", "title": "Türkiye Hava Sahasında Uçuş Gerçekleştirecek Yabancı Tescilli Hava Araçları Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "Rev01 (28.07.2021)", "published_on": "2021-07-28", "effective_on": "2021-07-28",
         "source_path": BASE + "10.3_Genelgeler/10.3.3_Operasyon/HUD-2020-1 Yabancı Tescilli Hava Araçları/HUD-2020-1 Rev01 (28.07.2021).pdf"},
    kw={'end_marker': r'^Bilgilerinizi ve gereğini'}),
  'hud-2017-1': dict(
    # MADDE yapısı yok; hud_2017_1 numaralı paragrafları ayrıştırır. "n/4" sayfa numaraları atılır. Yürürlük tarihi metinde belirtilmemiştir
    # (uyum süresi 15 Eylül 2017); genelge tarihi 25.08.2017 kullanılır.
    lines=lambda: clean_pages(open(f'{R}/hud-2017-1.txt').read(), drop=[r'\d/4']),
    parser=hud_2017_1,
    reg={"code": "HUD-2017/1", "title": "Uçuş İzni İşlemlerinde Gönderilen Sigorta Belgeleri Genelgesi", "kind": "genelge", "phase": "faz_1a"},
    rev={"label": "25.08.2017", "published_on": "2017-08-25", "effective_on": "2017-08-25",
         "source_path": BASE + "10.3_Genelgeler/10.3.3_Operasyon/HUD-2017-1 Uçuş İzni Sigorta Belgeleri/HUD-2017-1 (25.08.2017).pdf"}),
}

for code, d in docs.items():
    lines = d['lines']()
    with open(f'{SRC}/{code}.txt', 'w') as f:
        f.write('\n'.join(lines))
    reqs = d['parser'](lines) if 'parser' in d else parse(lines, **d['kw'])
    if 'post' in d: reqs = d['post'](reqs)
    label = d['rev']['label']
    slug = re.sub(r'[^a-z0-9]+', '-', label.lower().replace('ğ','g').replace('ü','u').replace('ş','s').replace('ı','i').replace('ö','o').replace('ç','c')).strip('-')
    out = str(Path(OUT).parent / d['out_dir']) if 'out_dir' in d else OUT
    os.makedirs(f'{out}/{code}', exist_ok=True)
    doc = {"authority": d.get('auth', AUTH), "regulation": d['reg'], "revision": d['rev'], "requirements": reqs}
    path = f'{out}/{code}/{slug}.json'
    with open(path, 'w') as f:
        json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
    print(code, path, len(reqs), 'items', [r['ref'] for r in reqs if 'parent_ref' not in r][-3:], 'max', max(len(r['body']) for r in reqs))
