#!/usr/bin/env python3
"""Madde x el kitabı izlenebilirlik matrisi (yeşil hücre + paragraf detayı).
Girdi: /tmp/ek/scan.pkl (analyze.py çıktısı) + mevcut Excel (4a sınıflandırma sayfası).
Çıktı: Excel'e '0 İzlenebilirlik' ve '0b Paragraf detayı' sayfaları + baseline JSON."""
import pickle, re, json, sys, collections
from openpyxl import load_workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.comments import Comment
from openpyxl.worksheet.hyperlink import Hyperlink
from openpyxl.utils import get_column_letter

XL = sys.argv[1]; OUTJSON = sys.argv[2]
d = pickle.load(open('/tmp/ek/scan.pkl', 'rb'))
C, lib, libdoc = d['cites'], d['lib'], d['libdoc']
COLS = ['OM-A', 'OM-B', 'OM-C', 'OM-D', 'CMM', 'SMM', 'ERP', 'OSP', 'CAME', 'AMP', 'Prosedürler']
def col_of(manual):
    if manual == 'CMM-RF': return 'CMM'
    if manual in COLS: return manual
    if re.match(r'[PT]-', manual): return 'Prosedürler'
    return None

def mx_section(text):
    cells = [x.strip() for x in (text or '').strip().strip('|').split('|')]
    return (cells[-1] if len(cells) >= 3 else ''), (cells[0] if cells else '')

def ir_of(slug, ref):
    m = re.match(r'(?:AMC|GM)\d* (.*)', ref)
    if not m: return None, None
    if slug == 'ear-tco': return 'eu-452-2014', m.group(1)
    if slug == 'ear-air-ops-def': return None, None
    return 'sht-ops', m.group(1)

def secno(h):
    m = re.match(r'\s*((?:\d+|[A-Z])(?:[.\-]\d+)*\.?)\s', h or '')
    return m.group(1).rstrip('.') if m else ''

def covers_kind(cite, ref):
    if cite == ref: return 'tam'
    if ref.startswith(cite + '('): return 'tam'      # üst madde atfı alt fıkrayı kapsar
    if cite.startswith(ref + '('): return 'kısmi'    # yalnız alt fıkraya atıf
    return None

# ---- cites by (slug, matched ref)
by_slug = collections.defaultdict(list)
for c in C:
    if c['matched']: by_slug[c['slug']].append(c)

# ---- classification (4a) for unreferenced items
wb = load_workbook(XL)
code2slug = {v[0]: k for k, v in libdoc.items()}
cls = {}
for r in wb['4a Atıfsız sınıflandırma'].iter_rows(min_row=2, values_only=True):
    sinif, omb, belge, ref, _, _, where, reason, tgt = r[:9]
    cls[(belge, ref)] = dict(sinif=sinif, omb=omb == 'Evet', where=where or '', reason=reason or '', tgt=tgt or '')
appl = {}
for r in wb['1 Uygulanabilirlik'].iter_rows(min_row=2, values_only=True):
    appl[(r[0], r[1])] = dict(sugg=r[3], mark=r[10], tgt=r[11])

MAN_RE = re.compile(r'\b(OM-[ABCD]|CMM|SMM|ERP|OSP|CAME|AMP|[PT]-[A-Z]{2}-\d{3})\b')

rows = []; detail = []
class Cells(collections.defaultdict):
    def add(self, col, x):
        key = (x['manual'], x['section'], x['heading'], x['part'], x['kind'])
        if any((y['manual'], y['section'], y['heading'], y['part'], y['kind']) == key for y in self[col]): return
        self[col].append(x)
for slug in lib:
    code = libdoc[slug][0]
    for ref, rec in lib[slug].items():
        a = appl.get((code, ref), {})
        cells = Cells(list)
        for c in by_slug.get(slug, []):
            k = covers_kind(c['matched'], ref)
            if not k: continue
            col = col_of(c['manual'])
            if not col: continue
            if c['part'] == 'matrix':
                sec, rid = mx_section(c['text']); head = f'Uyum matrisi {rid}'.strip()
            else:
                sec, head = secno(c['heading']), c['heading']
            cells.add(col, dict(manual=c['manual'], section=sec, heading=head,
                                   line=c['line'], part=c['part'], kind=k, cited=c['ref'], text=c['text']))
        irs, irr = ir_of(slug, ref)
        if irs:
            for c in by_slug.get(irs, []):
                if not covers_kind(c['matched'], irr): continue
                col = col_of(c['manual'])
                if not col or any(x['kind'] != 'dolaylı' for x in cells.get(col, [])): continue
                if c['part'] == 'matrix':
                    sec, rid = mx_section(c['text']); head = f'Uyum matrisi {rid}'.strip()
                else:
                    sec, head = secno(c['heading']), c['heading']
                cells.add(col, dict(manual=c['manual'], section=sec, heading=head, line=c['line'], part=c['part'],
                                       kind='dolaylı', cited=c['ref'], text=c['text']))
        k4 = cls.get((code, ref))
        status = {}
        for col, lst in cells.items():
            status[col] = 'yesil' if any(x['kind'] == 'tam' for x in lst) else 'acik_yesil'
        if k4 and k4['sinif'].startswith('2'):
            for mm in re.finditer(r'\b(OM-[ABCD]|CMM|SMM|ERP|OSP|CAME|AMP|[PT]-[A-Z]{2}-\d{3})\b\s*([0-9A-Z][0-9.A-Za-z\-–]*)?', k4['where']):
                m, sec = mm.group(1), (mm.group(2) or '').rstrip('.')
                if sec and not re.search(r'\d', sec): sec = ''
                col = col_of(m)
                if col and status.get(col, 'sari') == 'sari':
                    status[col] = 'sari'
                    cells.add(col, dict(manual=m, section=sec, heading=k4['where'], line=None, part='içerik',
                                           kind='konu', cited='', text=k4['reason']))
        if k4 and k4['sinif'].startswith('3'):
            col = 'OM-B' if k4['omb'] else (col_of(MAN_RE.findall(k4['tgt'])[0]) if MAN_RE.findall(k4['tgt']) else None)
            if col and col not in status: status[col] = 'omb' if col == 'OM-B' else 'kirmizi'
        if not status and a.get('sugg') != 'applicable': continue
        tg = (k4 or {}).get('tgt') or a.get('tgt') or ''
        sinif = (k4 or {}).get('sinif', '') or ''
        el_kitabi_disi = ('uygulanmaz' if sinif.startswith('1') else 'idari' if sinif.startswith('İdari')
                          else 'genel' if (a.get('mark') or '').startswith('Uygulanabilir — genel/çerçeve') else None)
        hedef = None if el_kitabi_disi else 'OM-B' if (k4 or {}).get('omb') else (col_of(MAN_RE.findall(tg)[0]) if MAN_RE.findall(tg) and not tg.startswith('İdari') else None)
        rows.append(dict(slug=slug, code=code, ref=ref, heading=rec['heading'], sugg=a.get('sugg'), mark=a.get('mark'),
                         sinif=(k4 or {}).get('sinif', ''), status=status, cells=cells, hedef=hedef, disi=el_kitabi_disi))

# ---- Excel
for t in ('0 İzlenebilirlik', '0b Paragraf detayı'):
    if t in wb.sheetnames: del wb[t]
ws = wb.create_sheet('0 İzlenebilirlik', 1)
wd = wb.create_sheet('0b Paragraf detayı', 2)
H = Font(bold=True, color='FFFFFF'); HF = PatternFill('solid', fgColor='1F4E78')
FILL = {'yesil': '63BE7B', 'acik_yesil': 'C6EFCE', 'sari': 'FFEB9C', 'kirmizi': 'F8696B', 'omb': 'D9D2E9'}
hdr = ['Belge', 'Ref', 'Başlık', 'Öneri', 'Durum'] + COLS
ws.append(hdr)
wd.append(['Belge', 'Ref', 'El kitabı kolonu', 'Doküman', 'Bölüm no', 'Bölüm başlığı', 'Satır (kaynak md)', 'Yer', 'Kapsam', 'Metindeki atıf', 'Metin'])
for s in (ws, wd):
    for c in s[1]: c.font = H; c.fill = HF; c.alignment = Alignment(wrap_text=True, vertical='top')
KLBL = {'tam': 'tam', 'kısmi': 'yalnız alt fıkra', 'konu': 'konu var, atıf yok', 'dolaylı': 'temel kurala (IR) atıf'}
drow = 2
for i, r in enumerate(rows, 2):
    any_green = any(v in ('yesil', 'acik_yesil') for v in r['status'].values())
    full = any(v == 'yesil' for v in r['status'].values())
    durum = ('Karşılanıyor' if full else 'Kısmen / dolaylı') if any_green else ('Konu var, atıfsız' if 'sari' in r['status'].values() else ('Eksik' if 'kirmizi' in r['status'].values() else ('OM-B bekleniyor' if 'omb' in r['status'].values() or r['hedef'] == 'OM-B' else (re.sub(r'^\d ', '', r['sinif']) if r['sinif'] else (r['mark'] or 'Atıf yok')))))
    ws.append([r['code'], r['ref'], r['heading'], r['sugg'], durum])
    for j, col in enumerate(COLS, 6):
        st = r['status'].get(col)
        if not st: continue
        cell = ws.cell(i, j)
        cell.fill = PatternFill('solid', fgColor=FILL[st])
        lst = r['cells'].get(col, [])
        if st in ('kirmizi', 'omb'):
            cell.value = 'EKSİK' if st == 'kirmizi' else 'OM-B bekleniyor'; continue
        # hücre metni: bölüm numaraları (kısa)
        secs = list(dict.fromkeys((x['manual'] + ' ' if col == 'Prosedürler' else '') + (x['section'] or '') for x in lst))
        secs = [x for x in secs if x.strip()]
        v = ', '.join(secs); cell.value = (v if len(v) <= 40 else v[:38].rsplit(',', 1)[0] + ' …') or ('konu' if st == 'sari' else '✓')
        first = drow
        for x in lst:
            wd.append([r['code'], r['ref'], col, x['manual'], x['section'], x['heading'], x['line'], {'matrix': 'Uyum matrisi', 'body': 'Gövde'}.get(x['part'], x['part']),
                       KLBL[x['kind']], x['cited'], re.sub(r'\s+', ' ', x['text'] or '')[:400]])
            drow += 1
        note = '\n'.join(f"• {x['manual']} {x['section']} — {re.sub(r'^[0-9.]+ ', '', x['heading'] or '')[:60]}"
                         f" [{ {'matrix':'matris','body':'gövde'}.get(x['part'], x['part']) }; {KLBL[x['kind']]}]"
                         for x in lst[:12])
        if len(lst) > 12: note += f'\n… +{len(lst)-12} yer (ayrıntı sayfasında)'
        cell.comment = Comment(note[:1500], 'Uyum analizi', width=420, height=min(60 + 16 * min(len(lst), 13), 260))
        cell.hyperlink = Hyperlink(ref=cell.coordinate, location=f"'0b Paragraf detayı'!A{first}", display=str(cell.value))
        cell.font = Font(color='000000', underline=None)
W = [18, 24, 34, 13, 16] + [14] * len(COLS)
for k, w in enumerate(W, 1): ws.column_dimensions[get_column_letter(k)].width = w
for k, w in enumerate([18, 24, 12, 12, 10, 45, 8, 12, 16, 24, 80], 1): wd.column_dimensions[get_column_letter(k)].width = w
for s in (ws, wd): s.freeze_panes = 'C2' if s is ws else 'A2'; s.auto_filter.ref = s.dimensions
wb.move_sheet('0 İzlenebilirlik', offset=-(wb.sheetnames.index('0 İzlenebilirlik') - 1))
wb.move_sheet('0b Paragraf detayı', offset=-(wb.sheetnames.index('0b Paragraf detayı') - 2))
# lejand on Özet
o = wb['Özet']
o.append([]); o.append(['İzlenebilirlik (sayfa 0)', 'Renk', 'Adet hücre'])
cnt = collections.Counter(v for r in rows for v in r['status'].values())
for k, l in [('yesil', 'Koyu yeşil: madde (veya üst maddesi) bu el kitabında atıfla karşılanıyor'), ('acik_yesil', 'Açık yeşil: yalnız alt fıkrasına ya da (AMC/GM için) temel kurala atıf var'),
             ('sari', 'Sarı: konu anlatılıyor, madde atfı yok'), ('kirmizi', 'Kırmızı: eksik, bu el kitabına eklenmeli'), ('omb', 'Mor: OM-B konusu, OM-B henüz yok')]:
    o.append([l, '', cnt[k]]); o.cell(o.max_row, 2).fill = PatternFill('solid', fgColor=FILL[k])
o.append(['Hücreye gelince not açılır; tıklayınca 0b sayfasındaki paragraf listesine gider.'])
wb.save(XL)
meta = dict(baseline='2026-12-16', isletme='MMA Havacılık (Aeroglobe)', kutuphane='sms-qms regulations/data @44ffddc',
            kolonlar=COLS, kaynak='A000_Aeroglobe _kaynak/*.md el kitapları ve P-/T- prosedürleri (OM-B yok)',
            renkler=dict(yesil='atıfla karşılanıyor', acik_yesil='yalnız alt fıkraya / temel kurala (IR) atıf', sari='konu var, atıf yok', kirmizi='eksik', omb='OM-B konusu, OM-B yok'))
def durum_of(r):
    st = set(r['status'].values())
    if 'yesil' in st: return 'karsilaniyor'
    if 'acik_yesil' in st: return 'kismen'
    if 'sari' in st: return 'konu_var'
    if 'kirmizi' in st: return 'eksik'
    if 'omb' in st: return 'omb'
    if r['disi']: return r['disi']
    if r['hedef'] == 'OM-B': return 'omb'
    return 'atif_yok'
places = []; pidx = {}
def pid(x):
    p = (x['manual'], x['section'], x['heading'], {'matrix': 'matris', 'body': 'govde'}.get(x['part'], 'icerik'), x['cited'], re.sub(r'\s+', ' ', x['text'] or '')[:240])
    if p not in pidx: pidx[p] = len(places); places.append(dict(zip(['dokuman', 'bolum', 'baslik', 'yer', 'atif', 'metin'], p)))
    return pidx[p]
import glob as _glob
AUTH = {p.rstrip('/').split('/')[-1]: p.rstrip('/').split('/')[-2] for p in _glob.glob('/home/user/sms-qms/regulations/data/*/*/')}
items = [dict(belge=r['code'], slug=r['slug'], otorite=AUTH.get(r['slug'], ''), ref=r['ref'], baslik=r['heading'], oneri=r['sugg'], durum=durum_of(r), hedef=r['hedef'],
              not_=(re.sub(r'^\d ', '', r['sinif']) if r['sinif'] else (r['mark'] or '')),
              kapsama={c: dict(durum=r['status'][c], yerler=[[pid(x), x['kind']] for x in r['cells'].get(c, [])]) for c in r['status']})
         for r in rows]
for it in items: it['not'] = it.pop('not_')
json.dump(dict(meta=meta, yerler=places, items=items), open(OUTJSON, 'w'), ensure_ascii=False, separators=(',', ':'))
print(len(rows), 'satır', drow - 2, 'detay', cnt)
