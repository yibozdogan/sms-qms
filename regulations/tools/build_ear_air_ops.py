# EASA Easy Access Rules for Air Operations (Reg. (EU) 965/2012) — AMC/GM grubu.
# Kullanım: python3 regulations/tools/build_ear_air_ops.py [--xml EAR_XML] [--out CIKTI_KOK_KLASORU]
# Kaynak: EASA'nın "XML" yayını (Word Flat OPC); ayrıştırma parse_ear_xml.py.
# Kapsam (Yusuf, 14.12.2026): kural metinleri SHT-OPS'ta Türkçe olarak var; burada yalnız AMC ve GM'ler alınır:
#   - Annex I tanımlarına GM'ler,
#   - Part-ORO: GEN, AOC, MLR, FC, FTL, CC (SPO, DEC, TC ve helikoptere özgü ".H." kodları hariç),
#   - Part-CAT: tümü, helikoptere özgü ".H." kodları hariç,
#   - Part-SPA: GEN, PBN, MNPS, RVSM, LVO, EFB, ETOPS.
# ARO (otorite), NCC, NCO, SPO, IAM, UAM, CS-FTL ve kapak tüzüğü maddelerine ait GM'ler alınmaz.
import argparse, datetime, json, os, re, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from parse_ear_xml import parse_topics, REF

_ap = argparse.ArgumentParser(description='EAR Air OPS AMC/GM JSON dosyalarını üretir.')
_ap.add_argument('--xml', default=os.environ.get('EAR_AIR_OPS_XML', '/tmp/mevzuat-kaynak/easa/ear-air-ops.xml'))
_ap.add_argument('--out', default=os.environ.get('MEVZUAT_OUT', str(HERE.parent / 'data')))
args = _ap.parse_args()

EASA = {"code": "EASA", "name": "European Union Aviation Safety Agency"}
SOURCE = '/A000_Aeroglobe/10_Mevzuat/10.4_Yabancı Otoriteler/EASA/Easy Access Rules for Air Operations (XML).xml'
PUBLISHED = datetime.date(2026, 3, 27)  # er:document pub-time 2026-03-27T13:33:13Z


def group(ref):
    code = ref.split(' ', 1)[1]
    if code.startswith('Annex I'):
        return 'ear-air-ops-def'
    if '.H.' in code:
        return None
    if re.match(r'ORO\.(GEN|AOC|MLR|FC|FTL|CC)[.0-9]', code):  # kaynakta 'ORO.FC232' gibi noktasız yazım var
        return 'ear-air-ops-oro'
    if code.startswith('CAT.'):
        return 'ear-air-ops-cat'
    if re.match(r'SPA\.(GEN|PBN|MNPS|RVSM|LVO|EFB|ETOPS)\.', code):
        return 'ear-air-ops-spa'
    return None


DOCS = {
    'ear-air-ops-def': ("EAR Air OPS AMC/GM Annex I", "Easy Access Rules for Air Operations — GM to Annex I (Definitions)"),
    'ear-air-ops-oro': ("EAR Air OPS AMC/GM ORO", "Easy Access Rules for Air Operations — AMC/GM to Part-ORO"),
    'ear-air-ops-cat': ("EAR Air OPS AMC/GM CAT", "Easy Access Rules for Air Operations — AMC/GM to Part-CAT"),
    'ear-air-ops-spa': ("EAR Air OPS AMC/GM SPA", "Easy Access Rules for Air Operations — AMC/GM to Part-SPA"),
}


def keep(m):
    t = re.sub(r'\s+', ' ', m['source-title']).strip()  # künyede bölünmez boşluk olabilir (ör. "GM2 Annex\u00a0I")
    return m.get('TypeOfContent', '').startswith(('AMC', 'GM to IR')) and REF.match(t) and group(REF.match(t).group(1) + ' ' + REF.match(t).group(2))


recs = parse_topics(args.xml, keep)
for slug, (code, title) in DOCS.items():
    reqs = [r for r in recs if group(r['ref']) == slug]
    # Yürürlük: yayım tarihine kadar uygulanmaya başlamış en son AMC/GM değişikliğinin tarihi (künye ApplicabilityDate).
    dates = [datetime.datetime.strptime(r['meta']['ApplicabilityDate'], '%d %B, %Y').date() for r in reqs if r['meta']['ApplicabilityDate'][:1].isdigit()]
    effective = max(d for d in dates if d <= PUBLISHED)
    doc = {"authority": EASA,
           "regulation": {"code": code, "title": title, "kind": "diger", "phase": "faz_1a"},
           "revision": {"label": "Mart 2026", "published_on": PUBLISHED.isoformat(), "effective_on": effective.isoformat(),
                        "source_path": SOURCE},
           "requirements": [{'ref': r['ref'], 'heading': r['heading'], 'body': r['body']} for r in reqs]}
    out = f'{args.out}/easa/{slug}'
    os.makedirs(out, exist_ok=True)
    path = f'{out}/mart-2026.json'
    with open(path, 'w') as f:
        json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
    print(slug, path, len(reqs), 'items', 'effective', effective)
