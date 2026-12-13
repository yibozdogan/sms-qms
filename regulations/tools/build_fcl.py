# Kullanım: python3 regulations/tools/build_fcl.py [--raw HAM_METIN_KLASORU] [--out CIKTI_KLASORU]
# Girdi: sht-fcl.layout.txt (`pdftotext -layout "SHT-FCL (11.06.2025).pdf"`, Dropbox'taki 174 sayfalık PDF).
import argparse, json, os, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from parse_fcl import parse_fcl

ap = argparse.ArgumentParser(description='SHT-FCL ham metninden mevzuat JSON dosyasını üretir.')
ap.add_argument('--raw', default=os.environ.get('MEVZUAT_RAW', '/tmp/mevzuat-kaynak/raw'))
ap.add_argument('--out', default=os.environ.get('MEVZUAT_OUT', str(HERE.parent / 'data' / 'shgm')))
args = ap.parse_args()
reqs = parse_fcl(open(f'{args.raw}/sht-fcl.layout.txt').read())
# Künye: Yayım Tarihi 04/09/2024, Değişiklik No 01, Değişiklik Tarihi 11/06/2025. Revizyon tarihi değişiklik tarihidir.
doc = {
  "authority": {"code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü"},
  "regulation": {"code": "SHT-FCL", "title": "Uçak, Helikopter, Dikey Kalkışlı Hava Aracı ve Hava Gemisi Pilotu Lisanslandırma Talimatı", "kind": "talimat", "phase": "faz_1a"},
  "revision": {"label": "Değ. 01 (11.06.2025)", "published_on": "2025-06-11", "effective_on": "2025-06-11",
               "source_path": "/A000_Aeroglobe/10_Mevzuat/10.2_Talimatlar/10.2.4_Uçuş Ekibi Lisanslama (FCL)/SHT-FCL Pilot Lisanslandırma/SHT-FCL (11.06.2025).pdf"},
  "requirements": reqs,
}
os.makedirs(f'{args.out}/sht-fcl', exist_ok=True)
p = f'{args.out}/sht-fcl/deg-01-11-06-2025.json'
with open(p, 'w') as f:
    json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
print(p, len(reqs))
