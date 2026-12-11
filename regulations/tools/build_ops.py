import json, os, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from parse_ops import parse_ops
raw = os.environ.get('MEVZUAT_RAW', '/tmp/mevzuat-kaynak/raw')
out = os.environ.get('MEVZUAT_OUT', str(Path(__file__).resolve().parents[1] / 'data' / 'shgm'))
reqs = parse_ops(open(f'{raw}/sht-ops.layout.txt').read())

# 22.09.2026 değişiklik talimatının 4. maddesi (Madde 11/1) SHGM'nin konsolide metnine işlenmemiş;
# değişiklik metni (sht-ops-deg.pdf, MADDE 4) uygulanır. Yusuf teyidi 11.12.2026.
OLD_11 = "SHT-MMEL/MEL\nTalimatı ile düzenlenmiştir."
NEW_11 = "PART-ORO da\nilgili kısımda düzenlenmiştir."
_m11 = [r for r in reqs if r['ref'] == 'Madde 11']
assert len(_m11) == 1 and OLD_11 in _m11[0]['body'], 'Madde 11 beklenen eski metni içermiyor'
_m11[0]['body'] = _m11[0]['body'].replace(OLD_11, NEW_11)
doc = {
  "authority": {"code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü"},
  "regulation": {"code": "SHT-OPS", "title": "Uçuş Operasyonlarına Yönelik Usul ve Esaslar Talimatı", "kind": "talimat", "phase": "faz_1a"},
  "revision": {"label": "Değ. 22.09.2026", "published_on": "2026-09-22", "effective_on": "2026-09-22",
               "source_path": "/A000_Aeroglobe/10_Mevzuat/10.2_Talimatlar/10.2.2_Operasyon/SHT-OPS Uçuş Operasyonları/SHT-OPS.pdf"},
  "requirements": reqs,
}
os.makedirs(f'{out}/sht-ops', exist_ok=True)
p = f'{out}/sht-ops/deg-22-09-2026.json'
with open(p, 'w') as f:
    json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
print(p, len(reqs))
