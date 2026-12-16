# El kitabı ↔ mevzuat uyum baseline'ı

`aeroglobe/izlenebilirlik.json`, MMA Havacılık (Aeroglobe) el kitaplarının mevzuat kütüphanesine göre
16.12.2026 tarihli, onaylanmış uyum analizidir (varsayılan veri seti). Uygulamada **Uyum matrisi** ekranı (`/uyum`) bunu okur.

Biçim:
- `meta`: baseline tarihi, kaynak, kolonlar (el kitapları) ve renk anlamları.
- `yerler`: el kitabı yerleri (doküman, bölüm no, bölüm başlığı, `matris`/`govde`/`icerik`, metindeki atıf, kısa metin).
- `items`: her mevzuat maddesi (`belge`, `slug`, `ref`, `baslik`, `oneri`, `durum`, `not`, `hedef` = maddenin yer alması gereken el kitabı kolonu) ve `kapsama`:
  el kitabı kolonu → `{ durum: yesil|acik_yesil|sari|kirmizi|omb, yerler: [[yer indeksi, tur]] }`.
  `tur`: `tam` (madde veya üst maddesi anılmış), `kısmi` (yalnız alt fıkra), `dolaylı` (AMC/GM için temel kural), `konu` (atıf yok, konu var).

Renkler: koyu yeşil = atıfla karşılanıyor; açık yeşil = kısmi/dolaylı; sarı = konu var, atıf yok; kırmızı = eksik (o el kitabına eklenmeli);
mor = OM-B konusu, OM-B henüz yok. Ekran ayrıca hedef kolonda, madde başka el kitabında karşılanıyorsa gri "→ X" gösterir; hiçbir yerde
karşılanmıyorsa kesik çizgili "atıf yok" gösterir. Bir el kitabı seçildiğinde hedefi başka olan ve orada anılmayan maddeler
"bu el kitabının konusu değil" sayılır (uyumsuzluk değil).

Üretim (`tools/`): `analyze.py <A000_Aeroglobe kökü>` el kitaplarındaki atıfları çıkarıp kütüphaneye eşler; `report.py` ve
`add_class.py` Excel raporunu ve atıfsız madde sınıflandırmasını yazar; `trace.py <xlsx> <json>` izlenebilirlik matrisini
(Excel sayfaları 0 / 0b) ve bu JSON'u üretir. Eşleme otomatiktir; kesin hüküm değil, gözden geçirme listesidir.

## Kararlar

`aeroglobe/kararlar.json`, baseline'a göre her maddenin uygulanabilirlik kararıdır (`tools/decisions.py` üretir):
çelişkili 69 madde `CONFLICTS` tablosuna göre karara bağlandı (EFB 20 ve FDM 2 uygulanır; LVO, kabin ekibi, PBN, DG,
otorite/üçüncü taraf ve tip gereği 47 madde uygulanmaz; notunda gerekçesi var); 4a'da "operasyon gereği uygulanmaz" çıkan 372 madde `not_applicable`;
diğerleri AI önerisi (uygulanır maddelerin notuna el kitabı yeri eklenir). Uyum matrisi ekranındaki **Baseline kararlarını onayla**
düğmesi bunları kütüphane düzenleyicisinin kendi oturumuyla, yalnız "karar bekliyor" maddelere yazar.

## Yetki alanı

`otorite` alanı (regulations/data klasörü) ile her madde seçilen yetki alanında birincil, ikincil ya da yabancı otorite rolü alır.
Türkiye (SHGM): SHGM/UAB/HMB birincil; EASA Air OPS AMC/GM ve tanımlar ikincil; EU/UK TCO, FAA ve DOT yabancı otorite.
Ekran varsayılan olarak birincil mevzuatı ve el kitabının doğrudan atıf verdiği ikincil/yabancı maddeleri gösterir; bunların hücreleri mavi tondadır.
