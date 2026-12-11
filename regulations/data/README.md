# Ayrıştırılmış mevzuat (Faz 1a)

Her dosya `src/lib/regulations/file.ts` biçimindedir; yanındaki `*.ai-check.json` bağımsız doğrulama ajanının çıktısıdır.
Kaynak dosyalar Dropbox'taki `/A000_Aeroglobe/10_Mevzuat/` klasöründedir (her JSON'da `revision.source_path`).

## Nasıl üretildi

1. Kaynak PDF'ler `pdftotext`, SHY-6A DOCX'i `pandoc -t plain --wrap=none` ile metne çevrildi.
2. `regulations/tools/parse.py` + `build.py` sayfa üst/alt bilgilerini ayıklayıp metni maddelere böldü. Metin
   özetlenmedi, düzeltilmedi; yalnızca satır sonu boşlukları ve sayfa künyeleri atıldı. Hiçbir maddede `[OKUNAMADI]` yok.
3. Her mevzuat için ayrıştırmayı görmeyen **yeni bir doğrulama ajanı** ham kaynak metni ve JSON'u karşılaştırdı
   (talimat: `regulations/tools/dogrulama-ajani-talimati.ornek.md`). Ajan dosyayı yazınca `npm run stamp:ai-check -- <dosya.ai-check.json> <mevzuat.json>` kontrol dosyasına metnin
   `content_sha256` parmak izini ekledi (kodlar, etiket ve ref listesi uyuşmalı); sonuçlar `npm run record:ai-check`
   ile kaydedildi, o da parmak izi veritabanındaki metinle uyuşmazsa reddeder. Mevzuat JSON'u değişirse kontrol
   yeniden yapılıp yeniden damgalanmalıdır.

## Yeniden üretme

```bash
# 1) Ham metin: PDF'ler için pdftotext (-layout ayrıca), DOCX için pandoc -t plain --wrap=none; hepsini bir klasöre (ör. /tmp/mevzuat-kaynak/raw/<kod>.txt) koyun
# 2) python3 regulations/tools/build.py --raw /tmp/mevzuat-kaynak/raw --out /tmp/cikti   (varsayılanlar: MEVZUAT_RAW, MEVZUAT_OUT ortam değişkenleri)
```

`--out` verilmezse `regulations/data/shgm` üzerine yazar; çıktının commit'tekiyle aynı olduğunu `diff -r` ile doğrulayın.
Ara temiz metinler (`<kod>.txt`) ham klasörün bir üstüne yazılır.

## Ajan doğrulaması

| Mevzuat | Revizyon | Madde | Uyumlu | Uyumsuz | Örneklem | İnsan incelemesi |
|---|---|---:|---:|---:|---:|---:|
| SHY-SMS | Konsolide 15.11.2016 | 17 | 17 | 0 | 3 | 3 |
| SHT-SMS | Değ. 1 (01.11.2015) | 48 | 48 | 0 | 5 | 5 |
| SHT-UYUMLULUK İZLEME | Rev.00 | 48 | 48 | 0 | 5 | 5 |
| SHY-6A | Konsolide 26.07.2024 | 104 | 104 | 0 | 11 | 11 |
| **Toplam** | | **217** | **217** | **0** | **24** | **24** |

İlk turda ajanlar iki gerçek ayrıştırma hatası buldu; ikisi de düzeltilip yeni bir ajanla yeniden doğrulandı:
- SHY-6A: `EK MADDE 1` ve `GEÇİCİ MADDE 1–4` tanınmamış, Madde 50'nin içine karışmıştı (8 uyumsuz, 5 eksik madde).
  Ayrıştırıcı bu madde türlerini tanıyacak şekilde düzeltildi (`Ek Madde N`, `Geçici Madde N`).
- SHT-SMS Ek-8: son sayfadaki tablo hücreleri sayfa künyesiyle iç içe olduğu için atılmıştı. Künye alanları satır satır ayıklanacak şekilde düzeltildi.

## Notlar ve açık konular

- **SHT-SMS Ek-4** (SMS GAP Analizi Geliştirme Rehberi) şablon/kontrol listesi niteliğinde olduğu için eklenmedi.
- **SHY-6A ekleri** (Ek-1…Ek-3) kaynak DOCX'te yok ("Yönetmeliğin eklerini görmek için tıklayınız" bağlantısı). Gerekirse ayrıca eklenmeli.
- **SHT-UYUMLULUK İZLEME** belgesinde yayım/revizyon tarihi boş ("../../.."). Tarih olarak PDF'in oluşturma tarihi (29.03.2018) kullanıldı; resmî tarihle doğrulanmalı.
- **SHY-SMS** dosyası 22.01.2015 ve 15.11.2016 değişikliklerini içeren konsolide metindir; etiket ve tarih son değişikliğe göre verildi.
- PDF tablolarından (ör. SHT-SMS Ek-3, Ek-8) çıkarılan metin hücre sırasıyla gelir; okunabilirliği kaynağa göre zayıf olabilir.
- **SHT-OPS** bu sürümde yok (ayrı adımda ele alınacak).
