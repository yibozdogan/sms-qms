# Kullanım: python3 regulations/tools/build.py [--raw HAM_METIN_KLASORU] [--out CIKTI_KLASORU]
# Varsayılanlar: MEVZUAT_RAW (/tmp/mevzuat-kaynak/raw) ve MEVZUAT_OUT (<depo>/regulations/data/shgm).
import argparse, json, os, re, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from parse import clean_pages, parse

_ap = argparse.ArgumentParser(description='Ham metinlerden mevzuat JSON dosyalarını üretir.')
_ap.add_argument('--raw', default=os.environ.get('MEVZUAT_RAW', '/tmp/mevzuat-kaynak/raw'), help='pdftotext/pandoc çıktılarının klasörü')
_ap.add_argument('--out', default=os.environ.get('MEVZUAT_OUT', str(HERE.parent / 'data' / 'shgm')), help='JSON çıktı klasörü')
_args = _ap.parse_args()
R = _args.raw
OUT = _args.out
SRC = str(Path(R).parent)  # temizlenmiş ara metinler (<kod>.txt) ham klasörün üstüne yazılır
AUTH = {"code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü"}
BASE = '/A000_Aeroglobe/10_Mevzuat/'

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
    rev={"label": "Rev.00", "published_on": "2018-03-29", "effective_on": "2018-03-29",
         "source_path": BASE + "10.2_Talimatlar/10.2.7_Uyumluluk ve Denetim/SHT-UYUMLULUK İZLEME/SHT-UYUMLULUK İZLEME.pdf"},
    kw={}),
  'shy-6a': dict(
    lines=lambda: [l.replace(' ', ' ').rstrip() for l in open(f'{R}/shy-6a.txt').read().split('\n')],
    reg={"code": "SHY-6A", "title": "Ticari Hava Taşıma İşletmeleri Yönetmeliği", "kind": "yonetmelik", "phase": "faz_1a"},
    rev={"label": "Konsolide 26.07.2024", "published_on": "2024-07-26", "effective_on": "2024-07-26",
         "source_path": BASE + "10.1_Yönetmelikler/10.1.1_Lisanslandırma/SHY-6A Ticari Hava Taşıma İşletmeleri/SHY-6A_Konsolide (son değ. RG 26.07.2024).docx"},
    kw={'end_marker': r'Yönetmeliğin eklerini görmek|^\s*-{20,}'}),
}

for code, d in docs.items():
    lines = d['lines']()
    with open(f'{SRC}/{code}.txt', 'w') as f:
        f.write('\n'.join(lines))
    reqs = parse(lines, **d['kw'])
    label = d['rev']['label']
    slug = re.sub(r'[^a-z0-9]+', '-', label.lower().replace('ğ','g').replace('ü','u').replace('ş','s').replace('ı','i').replace('ö','o').replace('ç','c')).strip('-')
    os.makedirs(f'{OUT}/{code}', exist_ok=True)
    doc = {"authority": AUTH, "regulation": d['reg'], "revision": d['rev'], "requirements": reqs}
    path = f'{OUT}/{code}/{slug}.json'
    with open(path, 'w') as f:
        json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
    print(code, path, len(reqs), 'items', [r['ref'] for r in reqs if 'parent_ref' not in r][-3:], 'max', max(len(r['body']) for r in reqs))
