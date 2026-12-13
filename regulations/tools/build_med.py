# Kullanım: python3 regulations/tools/build_med.py [--raw HAM_METIN_KLASORU] [--out CIKTI_KLASORU]
# Girdi: sht-med.layout.txt (`pdftotext -layout SHT-MED-Rev4.pdf`, SHGM sitesindeki 45 sayfalık PDF).
import argparse, json, os, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from parse_med import parse_med

ap = argparse.ArgumentParser(description='SHT-MED ham metninden mevzuat JSON dosyasını üretir.')
ap.add_argument('--raw', default=os.environ.get('MEVZUAT_RAW', '/tmp/mevzuat-kaynak/raw'))
ap.add_argument('--out', default=os.environ.get('MEVZUAT_OUT', str(HERE.parent / 'data' / 'shgm')))
args = ap.parse_args()
reqs = parse_med(open(f'{args.raw}/sht-med.layout.txt').read())
# PDF'te künye/tarih yok (HTML'den üretilmiş); Rev.4 tarihi envanterdeki 31.12.2021'dir (ilk yayım 15.06.2017).
doc = {
  "authority": {"code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü"},
  "regulation": {"code": "SHT-MED", "title": "Havacılık Sağlık Talimatı", "kind": "talimat", "phase": "faz_1a"},
  "revision": {"label": "Rev.4 (31.12.2021)", "published_on": "2021-12-31", "effective_on": "2021-12-31",
               "source_path": "/A000_Aeroglobe/10_Mevzuat/10.2_Talimatlar/10.2.4_Uçuş Ekibi Lisanslama (FCL)/SHT-MED Havacılık Sağlık/SHT-MED Rev4.pdf"},
  "requirements": reqs,
}
os.makedirs(f'{args.out}/sht-med', exist_ok=True)
p = f'{args.out}/sht-med/rev-4-31-12-2021.json'
with open(p, 'w') as f:
    json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
print(p, len(reqs))
