#!/usr/bin/env python3
import pickle, re, collections, json
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter

d = pickle.load(open('/tmp/ek/scan.pkl', 'rb'))
C, lib, libdoc = d['cites'], d['lib'], d['libdoc']
MANUAL_IDS = ['OM-A', 'OM-C', 'OM-D', 'CMM', 'SMM', 'ERP', 'OSP', 'CAME', 'AMP']
HAS_MATRIX = {m for m, _, mx in d['manuals'] if mx}

def covers(c, r):
    return r == c or r.startswith(c + '(') or c.startswith(r + '(')

def ir_of(slug, ref):
    m = re.match(r'(?:AMC|GM)\d* (.*)', ref)
    if not m: return None, None
    base = m.group(1)
    if slug == 'ear-tco': return 'eu-452-2014', base
    if slug == 'ear-air-ops-def': return 'sht-ops', 'Ek-1'
    return 'sht-ops', base

BOILER = re.compile(r'^\s*(Amaç|Kapsam|Dayanak|Tanımlar|Tanımlar ve kısaltmalar|Kısaltmalar|Yürürlük|Yürütme|Yürürlükten kaldırılan.*|Purpose|Scope|Authority|Definitions|Effective date|Applicability|Uygulama)\s*$', re.I)
by_slug = collections.defaultdict(list)
for c in C: by_slug[c['slug']].append(c)

NEG = re.compile(r'not applicable|N/A\b|not used|not conducted|does not (?:conduct|operate|carry|hold)|no (?:cabin crew|dangerous goods approval)|not (?:approved|authori[sz]ed|planned)|when assigned|if (?:applicable|approved)|uygulanmaz', re.I)

# ---------------------------------------------------------------- target manual
def target(slug, ref, heading):
    h = (heading or '').lower()
    base = re.sub(r'^(AMC|GM)\d* ', '', ref)
    if slug in ('sht-ops', 'ear-air-ops-oro', 'ear-air-ops-cat', 'ear-air-ops-spa', 'ear-air-ops-def'):
        if base.startswith('Ek-1') or slug == 'ear-air-ops-def' or base == 'Annex I': return 'OM-A Bölüm 0 (Tanımlar)'
        if base.startswith('Madde') or base.startswith('Ek-'): return kwtarget(heading) or 'OM-A Bölüm 0/1'
        if base.startswith('ORO.GEN.200'):
            if re.search(r'compliance|uyumluluk|audit|denetim|inspection', h): return 'CMM'
            if re.search(r'emergency|acil', h): return 'ERP'
            if re.search(r'training|eğitim', h): return 'SMM + OM-D'
            return 'SMM (+CMM: yönetim sistemi ortak)'
        if base.startswith('ORO.GEN.205'): return 'OM-A Bölüm 1 + CMM (dış kaynak denetimi)'
        if base.startswith(('ORO.GEN.210', 'ORO.GEN.215', 'ORO.GEN.220')): return 'OM-A Bölüm 1'
        if base.startswith('ORO.GEN.1') or base.startswith('ORO.GEN.3'): return 'OM-A Bölüm 0/1'
        if base.startswith('ORO.GEN.'): return 'OM-A'
        if base.startswith('ORO.AOC.150') or base.startswith('ORO.AOC.130'): return 'OM-A + SMM (FDM)' if '130' in base else 'OM-A'
        if base.startswith('ORO.AOC'): return 'OM-A Bölüm 0/1'
        if base.startswith('ORO.MLR.100') or base.startswith('ORO.MLR.101'): return 'OM-A Bölüm 0 (el kitabı sistemi)'
        if base.startswith('ORO.MLR.105'): return 'OM-B (MEL)'
        if base.startswith('ORO.MLR.110'): return 'OM-A Bölüm 8 (yolculuk kayıtları)'
        if base.startswith('ORO.MLR.115'): return 'OM-A Bölüm 0/1 (kayıt saklama)'
        if base.startswith('ORO.MLR'): return 'OM-A'
        if re.match(r'ORO\.FC\.1[01]\d\b', base) and not base.startswith(('ORO.FC.115', 'ORO.FC.110')): return 'OM-A Bölüm 4/5 (ekip oluşumu/yetkiler)'
        if base.startswith('ORO.FC'): return 'OM-D'
        if base.startswith('ORO.FTL'): return 'OM-A Bölüm 7'
        if base.startswith(('ORO.CC', 'ORO.TC')): return 'OM-D (+OM-A)'
        if base.startswith('ORO.SEC'): return 'OSP'
        if base.startswith('ORO.'): return 'OM-A'
        if re.match(r'CAT\.OP\.MPA\.1(0[5-7])\b', base): return 'OM-C'
        if base.startswith('CAT.OP.MPA.110') or base.startswith('CAT.OP.MPA.145'): return 'OM-A Bölüm 8 + OM-C'
        if base.startswith('CAT.OP'): return 'OM-A Bölüm 8'
        if base.startswith('CAT.POL'): return 'OM-B (performans/kütle-denge) + OM-A Bölüm 8'
        if base.startswith('CAT.IDE'): return 'OM-B / MEL (+CAME)'
        if base.startswith('CAT.GEN.MPA.14') or base.startswith('CAT.GEN.MPA.15') or base.startswith('CAT.GEN.MPA.16'): return 'OM-A Bölüm 9/10 (+OSP)'
        if base.startswith('CAT.GEN.MPA.10') or base.startswith('CAT.GEN.MPA.12'): return 'OM-A Bölüm 1'
        if base.startswith('CAT.GEN.MPA.18') or base.startswith('CAT.GEN.MPA.19'): return 'OM-A Bölüm 8 (taşınacak belgeler / kayıt cihazları)'
        if base.startswith('CAT.GEN'): return 'OM-A'
        if base.startswith('SPA.DG'): return 'OM-A Bölüm 9'
        if base.startswith(('SPA.MNPS', 'SPA.RVSM', 'SPA.ETOPS', 'SPA.PBN')): return 'OM-A Bölüm 8 + OM-C (+OM-D eğitim)'
        if base.startswith('SPA.LVO'): return 'OM-A Bölüm 8 + OM-D'
        if base.startswith('SPA.EFB'): return 'OM-A Bölüm 8 + OM-D'
        if base.startswith('SPA.'): return 'OM-A'
        return 'OM-A'
    if slug in ('shy-6a', 'sht-ops-uod-eb', 'shy-1') and kwtarget(heading): return kwtarget(heading)
    return {
        'sht-cam': 'CAME', 'shy-ca': 'CAME', 'ued-2017-1': 'CAME', 'ued-2023-2': 'CAME', 'ued-2023-6': 'CAME',
        'ued-2024-1': 'CAME', 'ued-2026-1': 'CAME', 'sht-bpu': 'AMP (+CAME)', 'shy-7': 'CAME / OM-A Bölüm 0',
        'sht-sms': 'SMM', 'shy-sms': 'SMM', 'shy-olay': 'SMM (+OM-A Bölüm 11)', 'sht-olay': 'SMM (+OM-A Bölüm 11)',
        'hky-13': 'ERP (+SMM)', 'sht-uyumluluk-izleme': 'CMM', 'sht-denetim': 'CMM',
        'shy-guvenlik': 'OSP', 'sht-17-3': 'OSP (SeMS)', 'sht-18': 'OM-A Bölüm 9 (+OM-D eğitim)',
        'sht-ftl-hg': 'OM-A Bölüm 7', 'sht-fcl': 'OM-D', 'shy-1': 'OM-D', 'sht-med': 'OM-A Bölüm 6 / OM-D',
        'sht-ops-n-o': 'OM-D', 'sht-apam': 'OM-A Bölüm 6 (+SMM)', 'sht-grf': 'OM-A Bölüm 8 + OM-C',
        'sht-ops-uod-eb': 'OM-A Bölüm 0 (+CMM)', 'shy-6a': 'OM-A Bölüm 0/1', 'shy-6a-ekler': 'OM-A Bölüm 0/1',
        'gm-2025-1': 'OM-A Bölüm 1', 'uod-2015-9': 'OM-A Bölüm 1', 'uod-2017-6': 'OM-A Bölüm 1',
        'uod-2018-3': 'OM-A Bölüm 0', 'uod-2011-1': 'OM-A Bölüm 0 / idari', 'uod-2021-1': 'OM-A Bölüm 0 / idari',
        'sht-6af': 'İdari/finans prosedürü (el kitabı dışı)', 'sht-kiralama': 'OM-A Bölüm 0/1 + CAME',
        'shuo4208': 'İdari (başvuru dosyası)', 'sigorta-yolcu': 'İdari (OM-A Bölüm 1 atıf)',
        'sigorta-ucuncu-sahis': 'İdari (OM-A Bölüm 1 atıf)', 'hud-2017-1': 'OM-A Bölüm 8 / OM-C',
        'hud-2020-1': 'OM-C', 'hud-2022-1': 'OM-A Bölüm 8 / OM-C', 'eu-452-2014': 'OM-C (+OM-A)',
        'uk-452-2014': 'OM-C (+OM-A)', 'ear-tco': 'OM-C (+OM-A)', 'cfr-129': 'OM-C (+OM-A)',
        'cfr-211': 'İdari (ABD izin dosyası) / OM-C', 'cfr-212': 'İdari (ABD charter) / OM-C',
    }.get(slug, 'OM-A')


KW = [(r'uçuş süresi|görev süresi|dinlenme|yorgunluk|ftl', 'OM-A Bölüm 7'),
      (r'eğitim|kontrol uçuşu|sınav|yeterlilik|öğretmen|instructor|training', 'OM-D'),
      (r'emniyet yönetim|risk|tehlike tanımlama|emniyet', 'SMM'),
      (r'güvenlik|tarama|security', 'OSP'),
      (r'bakım|uçuşa elverişlilik', 'CAME'),
      (r'acil durum|kaza|emergency', 'ERP'),
      (r'denetim|uyumluluk|inspection|audit', 'CMM'),
      (r'meydan|havaalanı|rota|aerodrome|route', 'OM-C'),
      (r'tehlikeli madde', 'OM-A Bölüm 9'),
      (r'yakıt|uçuş planlama|minima|operasyon prosedür', 'OM-A Bölüm 8')]
def kwtarget(h):
    h = (h or '').lower()
    for rx, t in KW:
        if re.search(rx, h): return t
    return None

def primary(tgt):
    for m in MANUAL_IDS + ['OM-B']:
        if tgt.startswith(m): return m
    return None

# ---------------------------------------------------------------- per requirement coverage
rows = []
for slug, L in lib.items():
    cs = by_slug.get(slug, [])
    doc_level = sorted({c['manual'] for c in cs if not c['ref']})
    if any(c['ref'] for c in cs): doc_level_partial = False
    else: doc_level_partial = bool(doc_level)
    irslug, irbase = (None, None)
    for ref, rec in L.items():
        if not rec['heading']:
            a = ref
            while True:
                a2 = re.sub(r'\([^()]*\)$', '', a)
                if a2 == a: break
                a = a2
                if L.get(a, {}).get('heading'):
                    rec['heading'] = L[a]['heading'] + ' (alt fıkra)'; break
        direct = [c for c in cs if c['ref'] and covers(c['ref'], ref)]
        mans = sorted({c['manual'] for c in direct})
        mx = sorted({c['manual'] for c in direct if c['part'] == 'matrix'})
        ind = []
        irs, irb = ir_of(slug, ref)
        if not direct and irs:
            ind = sorted({c['manual'] for c in by_slug.get(irs, []) if c['ref'] and covers(c['ref'], irb)})
        if direct: ev = 'Doğrudan atıf'
        elif ind: ev = 'Dolaylı (temel kurala atıf)'
        elif doc_level_partial: ev = 'Yalnız belge adı anılmış'
        else: ev = 'Atıf yok'
        neg = any(NEG.search(c['text']) for c in direct)
        s = rec['sugg']
        if s == 'applicable':
            mark = {'Doğrudan atıf': 'Uygulanabilir — teyit edildi',
                    'Dolaylı (temel kurala atıf)': 'Uygulanabilir — kısmen teyit',
                    'Yalnız belge adı anılmış': 'Uygulanabilir — kısmen teyit',
                    'Atıf yok': 'Uygulanabilir — el kitabında atıf YOK'}[ev]
        else:
            spec = [c for c in direct if c['ref'] == ref or c['ref'].startswith(ref + '(')]
            negs = any(NEG.search(c['text']) for c in spec)
            if spec:
                mark = 'ÇELİŞKİ — el kitabı atıf veriyor, öneri uygulanmaz' + (' (metin "uygulanmaz/atanırsa" diyor olabilir)' if negs else '')
                direct = spec + [c for c in direct if c not in spec]
            elif direct:
                mark = 'Uygulanmaz — yalnız üst maddeye genel atıf var (teyit)'
            else:
                mark = 'Uygulanmaz — teyit (atıf yok)'
        if s == 'applicable' and ev == 'Atıf yok' and (BOILER.search(rec['heading'] or '') or ref.startswith('Geçici Madde') or ref in ('Giriş', 'Son hüküm')
                or (len(re.sub(r'\s+', ' ', rec['body'])) < 60 and any(k.startswith(ref + '(') for k in L))):
            mark = 'Uygulanabilir — genel/çerçeve hüküm (atıf beklenmez)'
        tgt = target(slug, ref, rec['heading'])
        ex = direct[0] if direct else None
        rows.append(dict(slug=slug, code=libdoc[slug][0], ref=ref, heading=rec['heading'], body=rec['body'],
                         sugg=s, note=rec['note'], ev=ev, mans=', '.join(mans), mx=', '.join(mx),
                         ind=', '.join(ind), doclvl=', '.join(doc_level), mark=mark, tgt=tgt,
                         ex=(f"{ex['manual']} s.{ex['line']} [{ex['heading'][:50]}]: {ex['text'][:200]}" if ex else '')))

# ---------------------------------------------------------------- matrix gaps
gapA = collections.OrderedDict()
for m in MANUAL_IDS:
    if m not in HAS_MATRIX: continue
    mxc = [c for c in C if c['manual'] == m and c['part'] == 'matrix']
    for c in [c for c in C if c['manual'] == m and c['part'] == 'body']:
        if c['ref']:
            inmx = any(x['slug'] == c['slug'] and x['ref'] and covers(x['ref'], c['ref']) for x in mxc)
            if not inmx:
                irs, irb = ir_of(c['slug'], c['ref'])
                note = ''
                if irs and any(x['slug'] == irs and x['ref'] and covers(x['ref'], irb) for x in mxc): note = 'Matriste temel kural (IR) var, AMC/GM yok'
                key = (m, c['slug'], c['matched'] or c['ref'])
        else:
            inmx = any(x['slug'] == c['slug'] for x in mxc)
            note = 'Belge adıyla atıf (madde yok)'
            key = (m, c['slug'], '(belge)')
        if inmx: continue
        g = gapA.setdefault(key, dict(n=0, locs=[], cited=set(), note=note))
        g['n'] += 1; g['cited'].add(c['ref'] or '')
        if len(g['locs']) < 3: g['locs'].append(f"s.{c['line']} {c['heading'][:60]}")

# B: applicable requirement whose primary target is this manual, cited somewhere, but not in this manual's matrix (IR / national only)
rowidx = {(r['slug'], r['ref']): r for r in rows}
gapB = []
for r in rows:
    if r['sugg'] != 'applicable' or r['slug'].startswith('ear-'): continue
    pm = primary(r['tgt'])
    if pm not in HAS_MATRIX: continue
    if pm in r['mx'].split(', '): continue
    if not r['mans']: continue  # never cited -> sheet 4
    gapB.append((pm, r))

# ---------------------------------------------------------------- matrix -> body (matrix refs not found in library)
unres = collections.Counter((c['manual'], c['slug'], c['ref'], c['part']) for c in C if c['kind'] == 'unresolved')

# ---------------------------------------------------------------- workbook
wb = Workbook()
H = Font(bold=True, color='FFFFFF'); HF = PatternFill('solid', fgColor='1F4E78')
RED = PatternFill('solid', fgColor='F8CBAD'); YEL = PatternFill('solid', fgColor='FFF2CC'); GRN = PatternFill('solid', fgColor='E2EFDA')

def sheet(title, headers, data, widths, fills=None):
    ws = wb.create_sheet(title)
    ws.append(headers)
    for i, _ in enumerate(headers, 1):
        c = ws.cell(1, i); c.font = H; c.fill = HF; c.alignment = Alignment(wrap_text=True, vertical='top')
    for k, row in enumerate(data):
        ws.append([('' if v is None else v) for v in row])
        if fills:
            f = fills(row)
            if f:
                for i in range(1, len(headers) + 1): ws.cell(k + 2, i).fill = f
    for i, w in enumerate(widths, 1):
        ws.column_dimensions[get_column_letter(i)].width = w
    for row in ws.iter_rows(min_row=2):
        for c in row: c.alignment = Alignment(wrap_text=True, vertical='top')
    ws.freeze_panes = 'A2'; ws.auto_filter.ref = ws.dimensions
    return ws

def short(t, n=300): return re.sub(r'\s+', ' ', t or '')[:n]

# summary built later
ws0 = wb.active; ws0.title = 'Özet'

conf = [r for r in rows if r['mark'].startswith('ÇELİŞKİ')]
unref = [r for r in rows if r['mark'] == 'Uygulanabilir — el kitabında atıf YOK']
unref_nat = [r for r in unref if not r['slug'].startswith('ear-')]
unref_ear = [r for r in unref if r['slug'].startswith('ear-')]

sheet('1 Uygulanabilirlik', ['Belge', 'Ref', 'Başlık', 'Öneri (AI)', 'Öneri notu', 'El kitabı kanıtı', 'Atıf veren dokümanlar', 'Matrisinde olan', 'Dolaylı (IR) atıf', 'Belge adını anan', 'Önerilen işaret', 'Hedef el kitabı', 'Örnek atıf yeri'],
      [[r['code'], r['ref'], r['heading'], r['sugg'], r['note'], r['ev'], r['mans'], r['mx'], r['ind'], r['doclvl'], r['mark'], r['tgt'], r['ex']] for r in rows],
      [16, 24, 30, 13, 40, 18, 22, 16, 16, 16, 30, 26, 60],
      lambda row: RED if row[10].startswith('ÇELİŞKİ') else YEL if 'YOK' in row[10] else GRN if 'teyit edildi' in row[10] else None)

sheet('2 Çelişkiler', ['Belge', 'Ref', 'Başlık', 'Öneri (AI)', 'Öneri notu', 'Atıf veren dokümanlar', 'Matrisinde olan', 'Atıf yeri / metin', 'Değerlendirme', 'Önerilen karar'],
      [[r['code'], r['ref'], r['heading'], r['sugg'], r['note'], r['mans'], r['mx'], r['ex'], r['mark'], ''] for r in conf],
      [16, 24, 30, 13, 45, 22, 16, 70, 34, 30])

sheet('3A Matris eksikleri', ['El kitabı', 'Belge', 'Ref (kütüphane eşleşmesi)', 'Metinde geçen ref(ler)', 'Gövdede kaç kez', 'Gövdedeki yerler (ilk 3)', 'Not', 'Öneri uygulanabilirliği'],
      [[k[0], libdoc.get(k[1], (k[1],))[0], k[2], ', '.join(sorted(v['cited']))[:200], v['n'], ' | '.join(v['locs']), v['note'],
        (lib.get(k[1], {}).get(k[2], {}) or {}).get('sugg', '')] for k, v in gapA.items()],
      [9, 18, 28, 30, 9, 60, 34, 14])

sheet('3B Alanı ama matriste yok', ['Hedef el kitabı (matris)', 'Belge', 'Ref', 'Başlık', 'Atıf veren dokümanlar', 'Bu el kitabının matrisinde', 'Hedef (ayrıntı)', 'Örnek atıf yeri'],
      [[pm, r['code'], r['ref'], r['heading'], r['mans'], 'Hayır', r['tgt'], r['ex']] for pm, r in sorted(gapB, key=lambda x: (x[0], x[1]['code']))],
      [12, 18, 22, 34, 26, 12, 30, 70])

sheet('4 Atıfsız uygulanabilir', ['Hedef el kitabı', 'Hedef (ayrıntı)', 'Belge', 'Ref', 'Konu (başlık)', 'Gereklilik özeti', 'Öneri notu', 'Belge adı anılan dokümanlar'],
      [[primary(r['tgt']) or r['tgt'], r['tgt'], r['code'], r['ref'], r['heading'], short(r['body']), r['note'], r['doclvl']]
       for r in sorted(unref_nat, key=lambda r: (primary(r['tgt']) or 'zz', r['code']))],
      [12, 30, 18, 20, 32, 70, 40, 22])

sheet('4b Atıfsız AMC-GM', ['Hedef el kitabı', 'Hedef (ayrıntı)', 'Belge', 'Ref', 'Konu (başlık)', 'Özet', 'Temel kurala (IR) atıf veren', 'Öneri notu'],
      [[primary(r['tgt']) or r['tgt'], r['tgt'], r['code'], r['ref'], r['heading'], short(r['body'], 220), r['ind'], r['note']]
       for r in sorted(unref_ear, key=lambda r: (primary(r['tgt']) or 'zz', r['ref']))],
      [12, 30, 22, 30, 32, 60, 20, 40])

notlib = sorted(d['unknown'].items(), key=lambda kv: -sum(kv[1].values()))
sheet('5 Kütüphane dışı belgeler', ['Belge (metinde)', 'Toplam atıf', 'Geçtiği dokümanlar'],
      [[k, sum(v.values()), ', '.join(f'{a} ({b})' for a, b in sorted(v.items()))] for k, v in notlib],
      [24, 12, 80])

sheet('6 Çözülemeyen atıflar', ['Doküman', 'Belge', 'Ref (metinde)', 'Bölüm', 'Adet', 'Not'],
      [[a, libdoc[b][0], c, p, n, 'Kütüphanede bu numarada madde yok — ref yanlış/eski olabilir'] for (a, b, c, p), n in sorted(unres.items())],
      [12, 18, 30, 10, 8, 50])

# summary
cnt = collections.Counter(r['mark'] for r in rows)
pm_cnt = collections.Counter(primary(r['tgt']) or 'İdari/diğer' for r in unref_nat)
gapA_cnt = collections.Counter(k[0] for k in gapA)
gapB_cnt = collections.Counter(pm for pm, _ in gapB)
ws0.append(['El kitabı ↔ mevzuat uyum kontrolü (MMA / Aeroglobe)']); ws0['A1'].font = Font(bold=True, size=14)
ws0.append(['Kapsam', 'OM-A, OM-C, OM-D, CMM (+Reference Framework), SMM, ERP, OSP, CAME, AMP ve 28 prosedür (P-FO, P-CP, P-FS, P-MM, T-MM, P-QM). OM-B dosyası bulunamadı.'])
ws0.append(['Kütüphane', f'{len(lib)} belge, {len(rows)} gereklilik (profil 2.2 uygulanabilirlik önerileriyle)'])
ws0.append(['Yöntem', 'Metindeki atıflar (SHT-OPS kural kodları, AMC/GM, Madde/Ek numaraları) otomatik çıkarıldı ve kütüphaneye eşlendi. Üst madde atfı alt fıkraları da kapsar sayıldı. Otomatik eşleme: kesin hüküm değil, gözden geçirme listesi.'])
ws0.append([])
ws0.append(['Uygulanabilirlik işareti', 'Adet'])
for k in ['Uygulanabilir — teyit edildi', 'Uygulanabilir — kısmen teyit', 'Uygulanabilir — el kitabında atıf YOK', 'Uygulanabilir — genel/çerçeve hüküm (atıf beklenmez)', 'Uygulanmaz — yalnız üst maddeye genel atıf var (teyit)', 'Uygulanmaz — teyit (atıf yok)']:
    ws0.append([k, cnt.get(k, 0)])
ws0.append(['ÇELİŞKİ (öneri uygulanmaz, el kitabı atıf veriyor)', len(conf)])
ws0.append([])
ws0.append(['Matris eksikleri', '3A: gövdede atıf var, matriste yok', '3B: alanına giren uygulanabilir madde matriste yok'])
for m in MANUAL_IDS:
    ws0.append([m, gapA_cnt.get(m, 0) if m in HAS_MATRIX else 'matris yok', gapB_cnt.get(m, 0) if m in HAS_MATRIX else ''])
ws0.append([])
ws0.append(['Atıfsız uygulanabilir (ulusal/IR) — hedef el kitabı', 'Adet'])
for k, v in pm_cnt.most_common(): ws0.append([k, v])
ws0.append(['Atıfsız uygulanabilir AMC/GM (ayrı sayfa 4b)', len(unref_ear)])
ws0.column_dimensions['A'].width = 52; ws0.column_dimensions['B'].width = 40; ws0.column_dimensions['C'].width = 40
for row in ws0.iter_rows():
    for c in row: c.alignment = Alignment(wrap_text=True, vertical='top')

import os
out = '/mnt/project-files/analiz/el-kitabi-uyum/El_Kitabi_Mevzuat_Uyum_Kontrolu.xlsx'
os.makedirs(os.path.dirname(out), exist_ok=True)
wb.save(out)
json.dump(dict(marks=cnt, conf=len(conf), unref_nat=len(unref_nat), unref_ear=len(unref_ear), pm=pm_cnt,
               gapA=gapA_cnt, gapB=gapB_cnt, notlib=[(k, sum(v.values())) for k, v in notlib][:12]),
          open('/tmp/ek/summary.json', 'w'), ensure_ascii=False, indent=1, default=dict)
pickle.dump(rows, open('/tmp/ek/rows.pkl', 'wb'))
print(open('/tmp/ek/summary.json').read())
