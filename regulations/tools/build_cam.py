import json, os, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from parse_cam import parse_cam
raw = os.environ.get('MEVZUAT_RAW', '/tmp/mevzuat-kaynak/raw')
out = os.environ.get('MEVZUAT_OUT', str(Path(__file__).resolve().parents[1] / 'data' / 'shgm'))
reqs = parse_cam(open(f'{raw}/sht-cam.layout.txt').read())
# EK-1.6 (Olay Raporlama ve Takip raporu) boş form şablonudur; SHT-SMS Ek-4 gibi aktarılmaz.
reqs = [r for r in reqs if r['ref'] != 'Ek-1.6' and r.get('parent_ref') != 'Ek-1.6']
doc = {
  "authority": {"code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü"},
  "regulation": {"code": "SHT-CAM", "title": "Sürekli Uçuşa Elverişlilik Yönetimi Talimatı", "kind": "talimat", "phase": "faz_1a"},
  "revision": {"label": "Rev.09 (11.09.2026)", "published_on": "2026-09-11", "effective_on": "2026-09-11",
               "source_path": "/A000_Aeroglobe/10_Mevzuat/10.2_Talimatlar/10.2.5_CAMO/SHT-CAM Sürekli Uçuşa Elverişlilik Yönetimi/SHT-CAM Rev.09.pdf"},
  "requirements": reqs,
}
os.makedirs(f'{out}/sht-cam', exist_ok=True)
p = f'{out}/sht-cam/rev-09-11-09-2026.json'
with open(p, 'w') as f:
    json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
print(p, len(reqs))
