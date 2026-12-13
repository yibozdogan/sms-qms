# Grup 9 yabancı otorite mevzuatı (EASA, UK CAA, FAA, US DOT).
# Kullanım: python3 regulations/tools/build_foreign.py [--raw HAM_METIN_KLASORU] [--out CIKTI_KOK_KLASORU]
# Varsayılanlar: MEVZUAT_RAW (/tmp/mevzuat-kaynak/raw) ve MEVZUAT_OUT (<depo>/regulations/data); her belge
# <out>/<otorite klasörü>/<slug>/<etiket-slug>.json olarak yazılır.
# Kapsam (envanter kararı): operatör yükümlülükleri ve başvuru maddeleri; otorite bölümleri (Annex 2 Part-ART) alınmaz.
import argparse, json, os, re, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from parse_foreign import clean_eurlex, parse_eurlex, clean_legislation_gov_uk, parse_legislation_gov_uk, parse_ecfr, parse_ear_amc_gm

_ap = argparse.ArgumentParser(description='Yabancı otorite mevzuatı JSON dosyalarını üretir.')
_ap.add_argument('--raw', default=os.environ.get('MEVZUAT_RAW', '/tmp/mevzuat-kaynak/raw'), help='pdftotext çıktılarının klasörü')
_ap.add_argument('--out', default=os.environ.get('MEVZUAT_OUT', str(HERE.parent / 'data')), help='otorite klasörlerinin kökü')
_args = _ap.parse_args()
R, OUT = _args.raw, _args.out
BASE = '/A000_Aeroglobe/10_Mevzuat/10.4_Yabancı Otoriteler/'
EASA = {"code": "EASA", "name": "European Union Aviation Safety Agency"}
UKCAA = {"code": "UK-CAA", "name": "UK Civil Aviation Authority"}
FAA = {"code": "FAA", "name": "Federal Aviation Administration"}
DOT = {"code": "US-DOT", "name": "U.S. Department of Transportation"}

CLOSING = '\nThis Regulation shall be binding in its entirety and directly applicable in\nall Member States.'

def drop_closing(reqs):
    hits = [r for r in reqs if r['body'].endswith(CLOSING)]
    assert len(hits) == 1, len(hits)
    hits[0]['body'] = hits[0]['body'][:-len(CLOSING)]
    return reqs

def raw(name):
    return open(f'{R}/{name}').read()

docs = {
  'eu-452-2014': dict(
    # EUR-Lex konsolide metni (02014R0452, 11.04.2023); varsayılan pdftotext çıktısı -layout'tan temizdir.
    # Kapanış kalıbı ("This Regulation shall be binding …") gereklilik değildir; Article 4(4)'ün sonundan atılır.
    parse=lambda: drop_closing(parse_eurlex(clean_eurlex(raw('eu-452-2014.txt'), '02014R0452'))),
    auth=EASA, out_dir='easa',
    reg={"code": "EU 452/2014", "title": "Commission Regulation (EU) No 452/2014 — Third Country Operators (Part-TCO)", "kind": "diger", "phase": "faz_1a"},
    rev={"label": "Konsolide 11.04.2023", "published_on": "2023-04-11", "effective_on": "2023-04-11",
         "source_path": BASE + "EASA/EU 452-2014 Konsolide (11.04.2023).pdf"}),
  'ear-tco': dict(
    # EASA Easy Access Rules (Temmuz 2026) Annex 1 altındaki AMC/GM blokları; kural metinleri eu-452-2014'te, Part-ART alınmaz.
    # Yayım tarihi: basımda yalnız "July 2026" yazar, gün belli değil (01.07.2026 varsayımı). Yürürlük: AMC/GM'lerin son
    # değişikliği ED Decision 2023/006/R, uygulanma 21.04.2023.
    parse=lambda: parse_ear_amc_gm(raw('ear-tco.layout.txt')),
    auth=EASA, out_dir='easa',
    reg={"code": "EAR TCO AMC/GM", "title": "Easy Access Rules for Third Country Operators — AMC/GM to Part-TCO", "kind": "diger", "phase": "faz_1a"},
    rev={"label": "Temmuz 2026", "published_on": "2026-07-01", "effective_on": "2023-04-21",
         "source_path": BASE + "EASA/EAR TCO (Rev Temmuz 2026).pdf"}),
  'uk-452-2014': dict(
    # legislation.gov.uk sayfasının Chrome PDF çıktısı; -layout metni (dipnot blokları ayrı girintili) kullanılır.
    parse=lambda: parse_legislation_gov_uk(clean_legislation_gov_uk(raw('uk-452-2014.layout.txt'))),
    auth=UKCAA, out_dir='uk-caa',
    reg={"code": "UK 452/2014", "title": "UK Regulation (EU) No 452/2014 — Third Country Operators (Part-TCO)", "kind": "diger", "phase": "faz_1a"},
    rev={"label": "Revised 31.12.2020", "published_on": "2020-12-31", "effective_on": "2020-12-31",
         "source_path": BASE + "UK CAA/UK 452-2014 (Latest available revised, 31.12.2020).pdf"}),
  # eCFR: -layout metni satır sonu tirelerini ("U.S.-\nregistered") ve 129.115 tablolarının satır düzenini korur.
  'cfr-129': dict(
    parse=lambda: parse_ecfr(raw('cfr-129.layout.txt')),
    auth=FAA, out_dir='faa',
    reg={"code": "14 CFR 129", "title": "Operations: Foreign Air Carriers and Foreign Operators of U.S.-Registered Aircraft Engaged in Common Carriage", "kind": "diger", "phase": "faz_1a"},
    rev={"label": "eCFR 10.12.2026", "published_on": "2026-12-10", "effective_on": "2026-12-10",
         "source_path": BASE + "FAA/14 CFR Part 129 (up to date as of 10.12.2026).pdf"}),
  'cfr-211': dict(
    parse=lambda: parse_ecfr(raw('cfr-211.layout.txt')),
    auth=DOT, out_dir='us-dot',
    reg={"code": "14 CFR 211", "title": "Applications for Permits to Foreign Air Carriers", "kind": "diger", "phase": "faz_1a"},
    rev={"label": "eCFR 10.12.2026", "published_on": "2026-12-10", "effective_on": "2026-12-10",
         "source_path": BASE + "DOT/14 CFR Part 211 (up to date as of 10.12.2026).pdf"}),
  'cfr-212': dict(
    # Appendix A (teminat senedi formu) ve B (beyan formu) boş form şablonlarıdır; diğer belgelerdeki gibi alınmaz.
    parse=lambda: [r for r in parse_ecfr(raw('cfr-212.layout.txt')) if not (r['ref'] + r.get('parent_ref', '')).startswith('Appendix')],
    auth=DOT, out_dir='us-dot',
    reg={"code": "14 CFR 212", "title": "Charter Rules for U.S. and Foreign Direct Air Carriers", "kind": "diger", "phase": "faz_1a"},
    rev={"label": "eCFR 10.12.2026", "published_on": "2026-12-10", "effective_on": "2026-12-10",
         "source_path": BASE + "DOT/14 CFR Part 212 (up to date as of 10.12.2026).pdf"}),
}

for code, d in docs.items():
    reqs = d['parse']()
    label = d['rev']['label']
    slug = re.sub(r'[^a-z0-9]+', '-', label.lower()).strip('-')
    out = f"{OUT}/{d['out_dir']}/{code}"
    os.makedirs(out, exist_ok=True)
    doc = {"authority": d['auth'], "regulation": d['reg'], "revision": d['rev'], "requirements": reqs}
    path = f'{out}/{slug}.json'
    with open(path, 'w') as f:
        json.dump(doc, f, ensure_ascii=False, indent=2); f.write('\n')
    print(code, path, len(reqs), 'items', 'max', max(len(r['body']) for r in reqs))
