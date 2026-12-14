# Ayrıştırılmış mevzuat (Faz 1a)

Her dosya `src/lib/regulations/file.ts` biçimindedir; yanındaki `*.ai-check.json` bağımsız doğrulama ajanının, `*.second-check.json` örneklemi kontrol eden ikinci ajanın çıktısıdır.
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
4. Örneklem maddeleri (örneklem tohumu `content_sha256`, her veritabanında aynı) insan yerine **ikinci bir bağımsız ajan** tarafından kontrol edilir; sonuç
   `npm run record:second-check -- <dosya.second-check.json>` ile kaydedilir, insan yalnızca revizyonu yürürlüğe alır.
5. Uygulanabilirlik: bir ajan işletme profiline (`regulations/profile/aeroglobe.md`) göre her madde için öneri (`applicable` / `not_applicable`) ve kısa Türkçe gerekçe yazar
   (`<dosya>.applicability.json`, `profile_version` ile); `npm run record:applicability -- <dosya.applicability.json>` ile kaydedilir. Öneri karar değildir: insan mevzuat ekranından
   bölüm bazında ya da toplu onaylar, tek tek değiştirebilir.

## Yeniden üretme

```bash
# 1) Ham metin: PDF'ler için pdftotext (-layout ayrıca), DOCX için pandoc -t plain --wrap=none; hepsini bir klasöre (ör. /tmp/mevzuat-kaynak/raw/<kod>.txt) koyun
# 2) python3 regulations/tools/build.py --raw /tmp/mevzuat-kaynak/raw --out /tmp/cikti   (varsayılanlar: MEVZUAT_RAW, MEVZUAT_OUT ortam değişkenleri)
```

`--out` verilmezse `regulations/data/shgm` üzerine yazar; çıktının commit'tekiyle aynı olduğunu `diff -r` ile doğrulayın.
Ara temiz metinler (`<kod>.txt`) ham klasörün bir üstüne yazılır.

## Yürürlükteki revizyonda metin düzeltmesi

Yürürlüğe alınmış bir revizyonun metninde **ayrıştırma hatası** bulunursa (mevzuat değişmedi, bizim metnimiz eksik/yanlış) yeni revizyon açılmaz; `import:regulation` yürürlükteki revizyonu değiştirmeyi zaten reddeder. Düzeltilmiş JSON ile:

```bash
npm run correct:revision -- regulations/data/<otorite>/<mevzuat>/<revizyon>.json --reason "<gerekçe>"
npm run record:ai-check -- <revizyon>.ai-check.json          # yeniden damgalanmış kontrol dosyası
npm run record:second-check -- <revizyon>.second-check.json  # yeni örneklemin ikinci ajan kontrolü
npm run record:applicability -- <revizyon>.applicability.json
```

- Madde kümesi (ref'ler ve üst maddeler) veritabanındakiyle birebir aynı olmalı; yalnız başlığı/gövdesi farklı maddeler düzeltilir. Fark yoksa komut hiçbir şey yapmaz. Taslak revizyon için `import:regulation -- <dosya> --replace` kullanılır.
- Düzeltme tek işlemde `correct_requirement_texts` veritabanı fonksiyonuyla yapılır: eski/yeni metin, gerekçe, önceki uygulanabilirlik kararı ve düzelteni `requirement_text_corrections` tablosuna (ve `audit_log`'a) yazar. Revizyon geçmişinde yeni revizyon görünmez; durum ve yürürlüğe alma bilgisi değişmez. Mevzuat ekranında maddenin altında "Metin düzeltildi (tarih): gerekçe" notu görünür.
- Düzeltilen maddenin ajan kontrolü, ikinci kontrolü, uygulanabilirlik önerisi ve insan kararı sıfırlanır (önceki karar düzeltme kaydında kalır); değişmeyen maddelerin kararlarına dokunulmaz. Revizyon, kontroller bitene kadar "yeniden kontrol" durumundadır: `record:ai-check` ve `record:second-check` yalnız bu durumda yürürlükteki revizyona yazabilir ve tüm kontroller kapanınca kilidi kendileri yeniden kapatır. Sonra düzeltilen maddelerin uygulanabilirliği ekrandan yeniden onaylanır.
- **Mevzuat değişikliği için kullanılmaz.** SHGM yeni bir değişiklik/revizyon yayımladıysa yeni revizyon olarak `import:regulation` ile yüklenir.

## Ajan doğrulaması

| Mevzuat | Revizyon | Madde | Uyumlu | Uyumsuz | Örneklem | İnsan incelemesi |
|---|---|---:|---:|---:|---:|---:|
| SHY-SMS | Konsolide 15.11.2016 | 17 | 17 | 0 | 3 | 3 |
| SHT-SMS | Değ. 1 (01.11.2015) | 48 | 48 | 0 | 5 | 5 |
| SHT-UYUMLULUK İZLEME | Rev.00 | 48 | 48 | 0 | 5 | 5 |
| SHY-6A | Konsolide 26.07.2024 | 104 | 104 | 0 | 11 | 11 |
| SHT-OPS | Değ. 22.09.2026 | 1158 | 1158 | 0 | 116 | 116 |
| SHT-FTL/HG | Rev.00 (13.04.2018) | 55 | 55 | 0 | 6 | 6 |
| SHY-CA | RG 05.11.2022 / 32004 | 143 | 143 | 0 | 15 | 15 |
| SHT-CAM | Rev.09 (11.09.2026) | 236 | 236 | 0 | 24 | 24 |
| SHY-GÜVENLİK | RG 22.05.2026 | 132 | 132 | 0 | 14 | 14 |
| SHT-17.3 | 17.12.2014 | 54 | 54 | 0 | 6 | 6 |
| GM-2025/1 | Rev.02 (24.07.2025) | 12 | 12 | 0 | 3 | 3 |
| SHT-6AF | 16.10.2026 | 21 | 21 | 0 | 3 | 3 |
| UOD-2015/9 | Rev.01 (17.03.2017) | 10 | 10 | 0 | 3 | 3 |
| UOD-2017/6 | 08.08.2017 | 10 | 10 | 0 | 3 | 3 |
| SHY-OLAY | RG 18.09.2026 / 33374 | 39 | 39 | 0 | 4 | 4 |
| SHT-OLAY | Değ. 02 (02.09.2015) | 39 | 39 | 0 | 4 | 4 |
| HKY-13 (UAB) | RG 08.11.2022 / 32007 | 85 | 85 | 0 | 9 | 9 |
| SHT-18 | 04.06.2025 | 75 | 75 | 0 | 8 | 8 |
| SHT-KİRALAMA | Rev03 (11.09.2026) | 87 | 87 | 0 | 9 | 9 |
| UOD-2021/1 | 30.04.2021 | 14 | 14 | 0 | 3 | 3 |
| UOD-2011/1 | Rev. 06.01.2022 | 11 | 11 | 0 | 3 | 3 |
| SHY-7 | Konsolide 03.07.2026 | 30 | 30 | 0 | 3 | 3 |
| SHT-BPU | Rev02 (03.04.2024) | 22 | 22 | 0 | 3 | 3 |
| UED-2024/1 | 01.08.2024 | 48 | 48 | 0 | 5 | 5 |
| UED-2023/2 | Rev.04 (27.07.2026) | 34 | 34 | 0 | 4 | 4 |
| UED-2026/1 | 15.09.2026 | 35 | 35 | 0 | 4 | 4 |
| UED-2017/1 | Rev.06 (29.12.2023) | 23 | 23 | 0 | 3 | 3 |
| UED-2023/6 | Rev.00 (29.12.2023) | 20 | 20 | 0 | 3 | 3 |
| EU 452/2014 (EASA) | Konsolide 11.04.2023 | 36 | 36 | 0 | 4 | 4 |
| UK 452/2014 (UK CAA) | Revised 31.12.2020 | 28 | 28 | 0 | 3 | 3 |
| 14 CFR Part 129 (FAA) | eCFR 10.12.2026 | 112 | 112 | 0 | 12 | 12 |
| 14 CFR Part 211 (US DOT) | eCFR 10.12.2026 | 45 | 45 | 0 | 5 | 5 |
| 14 CFR Part 212 (US DOT) | eCFR 10.12.2026 | 54 | 54 | 0 | 6 | 6 |
| EAR TCO AMC/GM (EASA) | Temmuz 2026 | 14 | 14 | 0 | 3 | 3 |
| SHY-1 | Konsolide 19.11.2026 | 52 | 52 | 0 | 6 | 6 |
| SHT-APAM | Değ. 00 (16.04.2019) | 54 | 54 | 0 | 6 | 6 |
| SHT-OPS-N-O | 24.12.2021 | 46 | 46 | 0 | 5 | 5 |
| SHT-FCL | Değ. 01 (11.06.2025) | 263 | 263 | 0 | 27 | 27 |
| SHT-MED | Rev.4 (31.12.2021) | 82 | 82 | 0 | 9 | 9 |
| SİGORTA-3Ş (HMB) | RG 27.07.2017 / 30136 | 14 | 14 | 0 | 3 | 3 |
| SİGORTA-YOLCU (HMB) | RG 27.07.2017 / 30136 | 13 | 13 | 0 | 3 | 3 |
| SHT-DENETİM | Değ. 06 (28.08.2024) | 50 | 50 | 0 | 5 | 5 |
| SHT-OPS UOD/EB | Değ. 13.12.2019 | 9 | 9 | 0 | 3 | 3 |
| UOD-2018/3 | Rev. 02.06.2020 | 10 | 10 | 0 | 3 | 3 |
| SHY-6A EKLER | SHGM Ek dosyası 25.04.2022 | 46 | 46 | 0 | 5 | 5 |
| SHUO4208 | e-Devlet listesi 07.11.2026 | 45 | 45 | 0 | 5 | 5 |
| SHT-GRF | Değ. 01 (03.07.2026) | 91 | 91 | 0 | 10 | 10 |
| HUD-2022/1 | 31.05.2022 | 11 | 11 | 0 | 3 | 3 |
| HUD-2020/1 | Rev01 (28.07.2021) | 10 | 10 | 0 | 3 | 3 |
| HUD-2017/1 | 25.08.2017 | 6 | 6 | 0 | 3 | 3 |
| EAR Air OPS AMC/GM Annex I (EASA) | Mart 2026 | 38 | 38 | 0 | 4 | 4 |
| EAR Air OPS AMC/GM ORO (EASA) | Mart 2026 | 382 | 382 | 0 | 39 | 39 |
| EAR Air OPS AMC/GM CAT (EASA) | Mart 2026 | 486 | 486 | 0 | 49 | 49 |
| EAR Air OPS AMC/GM SPA (EASA) | Mart 2026 | 111 | 111 | 0 | 12 | 12 |
| **Toplam** | | **4718** | **4718** | **0** | **518** | **518** |

İlk turda ajanlar iki gerçek ayrıştırma hatası buldu; ikisi de düzeltilip yeni bir ajanla yeniden doğrulandı:
- SHY-6A: `EK MADDE 1` ve `GEÇİCİ MADDE 1–4` tanınmamış, Madde 50'nin içine karışmıştı (8 uyumsuz, 5 eksik madde).
  Ayrıştırıcı bu madde türlerini tanıyacak şekilde düzeltildi (`Ek Madde N`, `Geçici Madde N`).
- SHT-SMS Ek-8: son sayfadaki tablo hücreleri sayfa künyesiyle iç içe olduğu için atılmıştı. Künye alanları satır satır ayıklanacak şekilde düzeltildi.

## Notlar ve açık konular

- **SHT-SMS Ek-4** (SMS GAP Analizi Geliştirme Rehberi) şablon/kontrol listesi niteliğinde olduğu için eklenmedi.
- **SHY-6A ekleri** (Ek-1…Ek-3) kaynak DOCX'te yok ("Yönetmeliğin eklerini görmek için tıklayınız" bağlantısı). Ek-2 ve Ek-3 grup 13'te ayrı belge olarak (`SHY-6A EKLER`) eklendi; bkz. aşağıda.
- **SHT-UYUMLULUK İZLEME** belgesinde yayım/revizyon tarihi boş ("../../.."). Yürürlük tarihi 06.04.2018 olarak işletme tarafından teyit edildi (önceden PDF oluşturma tarihi 29.03.2018 kullanılıyordu).
- **SHY-SMS** dosyası 22.01.2015 ve 15.11.2016 değişikliklerini içeren konsolide metindir; etiket ve tarih son değişikliğe göre verildi.
- PDF tablolarından (ör. SHT-SMS Ek-3, Ek-8) çıkarılan metin hücre sırasıyla gelir; okunabilirliği kaynağa göre zayıf olabilir.
### SHT-OPS

- Kaynak `SHT-OPS.pdf` (378 sayfa), 22.09.2026 değişikliği **işlenmiş** konsolide metindir ("( Ek: )", "( Değişik: )" işaretleri metindedir); ayrı değişiklik PDF'i bu yüzden uygulanmadı. Tek istisna: değişiklik talimatının 4. maddesi (Madde 11/1, MEL usul ve esaslarının SHT-MMEL/MEL yerine PART-ORO'ya bağlanması) konsolide metne işlenmemişti; `build_ops.py` bu fıkrayı değişiklik metnine göre düzeltir (Yusuf teyidi 11.12.2026). İçerik değiştiği için kontrol dosyası yeniden damgalandı ve yeni örneklem ikinci ajanla kontrol edildi (116/116 uyumlu).
- Kapsam (Yusuf'un kararı): Madde 1–17, Ek-1 Tanımlar, Ek-3 ORO, Ek-4 CAT, Ek-5 SPA. Ek-2 ARO, Ek-6 NCC, Ek-7 NCO, Ek-8 SPO, Ek-9 IAM aktarılmadı.
- Ayrıştırma: `pdftotext -layout` + `regulations/tools/parse_ops.py` / `build_ops.py`. Her kural kodu (ör. ORO.GEN.110) bir madde; 1.500 karakteri aşan kurallar a), b)… bentlerine bölünür. Ek-1'de her numaralı tanım ayrı maddedir (`Ek-1(a)(N)`). Kaynakta iki kez geçen tanım 4 için ikincisi `Ek-1(a)(4)-2`. Kural kodu olmayan ALTBÖLÜM FTL metni `ORO.FTL` olarak eklendi.
- PDF'te sayfalara serpiştirilmiş filigran rakamları (5, 38, 70, 06, 3-, 53, 87, 00, 63, -5) ve "N / 378" sayfa numaraları atıldı. Kaynaktaki "0R0.FC.400" başlığı "ORO.FC.400" olarak okundu.
- Kaynak tuhaflığı: ORO.FC.415 gövdesi kaynakta ORO.FC.400 paragrafının tekrarıdır; JSON kaynağı aynen izler.
- Doğrulama 5 parçalı yapıldı (her parça ayrı bağımsız ajan) ve sonuçlar tek kontrol dosyasında birleştirildi. Üç turda ajanların bulduğu hatalar düzeltildi: sütun sırası (`-layout` ile çözüldü), satıra yapışan filigran, iki satıra taşan başlıklar, gövdeye karışan bölüm başlıkları, sırası bozuk tanımlar (45, 43, 44), tireli kural kodları (SPA.SET-IMC, SPA.PINS-VFR). Son turda 1158/1158 uyumlu.
- İkinci ajan örneklem kontrolünde, 6 maddenin sonuna bir sonraki "ALT KISIM …" başlığının karıştığını buldu (CAT.POL.A.105, A.255(b), A.355(b), H.110(c), H.225(d), H.325(e)). Ayrıştırıcı düzeltildi, bu maddeler yeniden doğrulandı.

### SHT-CAM

- Kaynak `SHT-CAM Rev.09.pdf` (325 sayfa), `pdftotext -layout` + `regulations/tools/parse_cam.py` / `build_cam.py` (`MEVZUAT_RAW`, `MEVZUAT_OUT`). Çıktı `shgm/sht-cam/rev-09-11-09-2026.json`, 237 madde.
- Ek numaraları talimatın "Ekler:" listesine göredir: EK-1 Part-M, EK-2 Part-ML, EK-3 Part-MD, EK-4 Part-CAMO, EK-5 Part-CAO, EK-6 Part-ML.UAS / Part-CAO.UAS / Part-AR.UAS.
- Kapsam (işletmenin kararı): Madde 1–29 ve Geçici Madde 1–2; EK-1 Part-M BÖLÜM A (M.A.201–M.A.905, 24 kural; Part-M'de ALTBÖLÜM A / M.A.1xx yoktur); Part-M ilave gereklilikleri EK-1.1, 1.2, 1.4, 1.5 (kaynakta EK-1.3 yoktur; EK-1.6 boş form şablonu olduğu için aktarılmadı); EK-4 Part-CAMO BÖLÜM A (CAMO.A.105–CAMO.A.325, 21 kural). Aktarılmayanlar: tüm BÖLÜM B'ler (M.B., CAMO.B.), EK-2 Part-ML ve ekleri (EK-2.1–2.5, AMP eki dahil), EK-3 Part-MD, EK-5 Part-CAO, EK-6 İHA kısımları, AMC/GM blokları (AMC1 M.A.501 (a.1), AMC1 CAMO.A.150, AMC6 CAMO.A.305), içindekiler tabloları. Kural kodları içindekiler tablosuyla birebir karşılaştırıldı (45/45).
- Bölme: Kurallarda bentler "M.A.302 (a) Bakımların organizasyonu" biçiminde alt başlıklıdır. 1.500 karakteri aşan kurallar bu alt başlıklardan bölünür (`M.A.302(a)`; `(ea)`, `(eb)`, `(ba)` gibi bentler de); alt başlığı olmayan uzun kurallar (M.A.301, M.A.304) `a)`, `b)` bentlerinden bölünür. Alt madde gövdesi alt başlık satırıyla başlar. Maddeler `split_fikra` ile fıkralara bölünür (Madde 5 tanımlar dahil: yalnızca fıkra düzeyinde). EK-1.x ekleri bölünmeden tek madde olarak alınır (numaralı paragrafları iç içe ve tekrar eden numaralarla gelir, güvenilir bölünemez).
- Sayfa üst bilgisi sağ sütundadır ("EK-1 (Part-M) / Bölüm A- Teknik / Gereklilikler" vb.); başlık satırından sonraki ≥70 boşluk girintili satırlar atılır. Alt bilgi yalnızca "SHT-CAM Rev.09"; sayfa numarası yoktur. AMC/GM blokları bir sonraki kural ya da alt başlığa kadar atılır.
- Kaynak tuhaflıkları: Madde 24 başlığı iki satıra taşar (birleştirildi). PDF'te revizyon tarihi künyesi yoktur (alt bilgide yalnızca "Rev.09"); 11.09.2026 tarihi işletmenin verdiği değerdir, PDF oluşturma tarihi 14.09.2026.

### SHT-FTL/HG ve SHY-CA

- Her ikisi de `build.py` ile `parse.py` kurallarıyla ayrıştırıldı (MADDE N, fıkralara bölme).
- SHT-FTL/HG: Madde 11'in başlığı kaynakta iki satıra taşar; ilk satır Madde 10'un gövdesinden alınıp başlığa eklenir (`fix_two_line_heading`). Tablo 1 ve 2 pdftotext hücre sırasıyla gelir.
- SHY-CA: Resmî Gazete metni; tek başına duran sayfa numaraları atıldı. Yürürlük tarihi yayımdan 3 ay sonradır (05.02.2023).
- İnsan incelemesi sütunu ikinci ajan kontrolünü gösterir (örneklemi insan yerine ikinci ajan kontrol eder).

### SHY-GÜVENLİK ve SHT-17.3

- `build.py` ile ayrıştırıldı. Kaynak PDF'lerde sayfa künyesi yok.
- SHY-GÜVENLİK: yayım ve yürürlük 22.05.2026 (mevzuat.gov.tr; PDF'te tarih yok). Madde 52'nin başlığı iki satırdır. İlk ajan, fıkralara bölünen bu maddenin üst kaydında başlığın yalnız ikinci satırının kaldığını buldu. `fix_two_line_heading` üst kaydın gövdesini de düzeltecek şekilde güncellendi; Madde 51–52 yeni bir ajanla yeniden kontrol edildi (10/10 uyumlu).
- SHT-17.3: SHGM mevzuat dizinindeki bağlantı hâlâ 17.12.2014 metnine gidiyor (dizindeki son değişiklik tarihi 15.05.2026, metni yayımlanmamış). İşletme kararıyla bu metin esas alındı (12.12.2026).
- MSHGP gizli olduğu için kütüphanede yok.

### GM-2025/1, SHT-6AF, UOD-2015/9, UOD-2017/6

- GM-2025/1 ve SHT-6AF `parse.py` ile (MADDE N). Sayfa künyeleri `drop` desenleriyle atıldı.
- SHT-6AF: Dropbox'ta iki nüsha var (`10.2_Talimatlar/SHT-6AF_16102026.pdf` ve `SHT-6AF (güncel).pdf`); metinleri aynı. 04.08.2015 sürümü bu talimatla kaldırıldı.
- UOD genelgelerinde MADDE yoktur; `parse_genelge.py` numaralı başlıkları ("1. Amaç") `Madde N` yapar, giriş metni `Giriş`, son numaralı başlıktan sonraki numarasız geçiş hükmü `Son hüküm` olur. Kapanış cümlesi, imza ve ekler alınmaz.
- UOD-2017/6: 2. sayfanın sonunda tek başına bir "b." satırı vardır, bent 3. sayfada yeniden başlar; yinelenen satır atıldı.
- UOD-2015/9: yazı tarihi 17.03.2017, alt künyedeki revizyon tarihi 15.03.2017. Etikette yazı tarihi kullanıldı.
- Uygulanabilirlik profil 2.2 ile üretildi (kargo/posta kabul edilmez; güvenlik taraması hizmet alınır). SHY-GÜVENLİK ve SHT-17.3 önerileri de 2.2'ye göre güncellendi: kargo/posta (Md. 36–40) ve tarama/cihaz (Md. 47(5), 48(2), 48(3), 48(6)) maddeleri uygulanmaz.

### SHY-OLAY

- Kaynak: `10.1_Yönetmelikler/10.1.6_Olay/SHY OLAY.docx` (RG 18.09.2026 / 33374). Metin bir Resmî Gazete tablosunun içinde olduğundan pandoc yerine python-docx ile paragraf paragraf çıkarıldı (boş satırlar atıldı); `parse.py` ile ayrıştırıldı. 39 kayıt.
- Yürürlük yayımdan altı ay sonra (18.03.2027); revizyonun `effective_on` alanı buna göre. Geçici Madde 1: hizmet sağlayıcının raporlama sistemini yürürlükten itibaren 18 ay içinde (18.09.2028) kurması gerekir.
- Uygulanabilirlik önerisi (profil 2.2): 35 uygulanır, 4 uygulanmaz (md. 13 askeri taraflar, md. 15 SHGM komisyonu, md. 17 SHGM veri sistemi, md. 27 hava trafik yönetmeliğinin kaldırılması).
- Bu yönetmelik yürürlüğe girene kadar zorunlu raporlama esası mevcut SHT-OLAY'dır (aşağıda).

### SHT-OLAY

- Kaynak: SHGM talimatlar sayfasındaki `SHT-OLAY_2.pdf` (31.12.2012 yayım, Değişiklik No 02, 02.09.2015). Dropbox'a `10.2_Talimatlar/10.2.6_Emniyet (SMS)/SHT-OLAY Olay Raporlama/SHT-OLAY Değ.02 (02.09.2015).pdf` olarak konuldu. Aynı sitedeki `pdf/raporlama/sht-olay.pdf` eski Rev1 (2013), `kurumsal/SHT-OLAY.pdf` ise SHY-OLAY'a dayalı yeni talimatın sektör görüşüne açılan taslağıdır; ikisi de yüklenmedi. Yeni talimat yayımlanınca yeni revizyon olarak yüklenecek.
- Ek-1 (rapor edilmesi zorunlu olaylar) tek kayıt olamayacak kadar uzun olduğundan `build.py` içindeki `split_list_annex` ile alt bölümlere bölündü: `Ek-1` (notlar ve içerik), `Ek-1 1.1`…`1.7`, `2.1`…`2.5`, `3` (bakım ve tamir, alt bölümsüz), `4.1`…`4.4`. Bölüm başlık satırı ilk alt bölümün gövdesindedir.
- Uygulanabilirlik önerisi (profil 2.2): 33 uygulanır, 6 uygulanmaz (SHGM veri bankası ve kurul maddeleri, md. 5(3), 6, 7, 9, 10, 11).
- Dropbox'taki `SHT-OLAY_Sivil_Havacilik_Emniyet_Olaylari_Talimati.pdf` yeni talimatın taslağıdır (SHGM `kurumsal/SHT-OLAY.pdf` ile bayt bayt aynı); yüklenmedi.

### HKY-13

- Bakanlık yönetmeliği olduğundan otorite `UAB` (Ulaştırma ve Altyapı Bakanlığı) ve dosya `regulations/data/uab/` altında; `build.py` belge bazında `auth` ve `out_dir` alır.
- Kaynak: Dropbox `10.1.6_Olay/HKY-13_...pdf` (mevzuat.gov.tr, MevzuatNo 39820; RG 08.11.2022 / 32007). Metinde değişiklik işareti yok. Ekler PDF'te yer almadığından yüklenmedi.
- Madde 20'nin iki satırlık başlığı ve önündeki DÖRDÜNCÜ BÖLÜM satırları Madde 19'un gövdesine karışıyordu; `strip_tail` ve `fix_two_line_heading` ile düzeltildi.
- Uygulanabilirlik önerisi (profil 2.2): 37 uygulanır, 48 uygulanmaz. Uygulanmazlar Başkanlığın, inceleme grubunun, akredite temsilci/danışmanın, mülki amir/kolluğun ve havaalanı işletmecisinin görevleri ile devletler arası usuller.

### SHT-18

- Kaynak: Dropbox `SHT-18.pdf`; SHGM'deki `SHT-18_20250604.pdf` ile metin olarak aynı (değişiklik yok). 75 kayıt.
- YEDİNCİ BÖLÜM'ün iki satırlık adı Madde 40'ın gövdesine karışıyordu; `strip_tail` ile atıldı.
- Ek-1 iki sütunlu bir tablodur (izne tabi sınıflar / yetkili bakanlıklar); metinde önce sol, sonra sağ sütun gelir, satır eşleşmesi kaynak PDF'ten okunmalıdır.
- Uygulanabilirlik önerisi (profil 2.2: DG taşıma onayı yok, kargo/posta yok): 39 uygulanır, 36 uygulanmaz. DG kargo kabulü, yükleme ve gönderici hükümleri "teyit gerekli: DG kargo taşıma onayı alınırsa uygulanır" notuyla uygulanmaz. İşletme kendi malzemesini (COMAT) hava yoluyla gönderirse gönderici hükümleri (md. 22–29) yeniden değerlendirilmelidir.

### SHT-KİRALAMA, UOD-2021/1, UOD-2011/1, SHY-7

- Kaynaklar: SHT-KİRALAMA, UOD-2021/1 ve UOD-2011/1 SHGM sitesinden (`SHT-KIRALAMA_Rev03.pdf`, `UOD-2021-1.pdf`, `UOD-2011-1.pdf`); `source_path` Dropbox'taki hedef konumu gösterir. SHY-7 Dropbox'taki mevzuat.gov.tr konsolide docx'inden (7.5.34702; RG 03.07.2026-33299 ile Ek-2 ve Ek-3 kaldırıldı).
- SHT-KİRALAMA: ekler kaynakta "Ek N - Başlık" tek satırıdır (`ek_inline_headings`). Ekler "(N)" fıkralarına değil "1)", "2)" maddelerine bölünür (`split_eks=False` + `split_numbered_items`); a), (1)… alt listeler aynı kayıtta kalır. Ek 9 boş bilgilendirme formu olduğundan alınmadı. Madde 9'un iki satırlık başlığı düzeltildi; "MADDE 6/A" için ayrıştırıcı `N/A` madde numarasını tanır.
- UOD genelgelerinde kapanış ve imza ("Bilgilerinizi ve gereğini…", E-ONAYLI) `end_marker` ile atıldı. SHY-7'de tireli "GEÇİCİ MADDE-3" normalize edildi.
- Uygulanabilirlik önerisi (profil 2.2; uçak sahibinden işletme sözleşmesiyle alınıyor, tescildeki işletici değişikliği AOC günü):
  - UOD-2021/1 14/14 ve UOD-2011/1 11/11 uygulanır.
  - SHT-KİRALAMA 70 uygulanır, 17 uygulanmaz. Kiralama operasyonu hükümleri "teyit gerekli: kiralama operasyonu yapılırsa" notuyla uygulanır. Uygulanmazlar: kabin ekibi (md. 9–10, kabin ekibi bulundurulmuyor), 100+ koltuk/kargo, otoriteler arası 83 Bis usulleri, geçiş hükmü.
  - SHY-7 18 uygulanır, 12 uygulanmaz. Uygulanmazlar: İHA, hafif hava aracı ve hava gemisine özgü hükümler, Genel Müdürlüğün işaret tahsis usulleri ve geçici maddeler.

### SHT-BPU ve UED genelgeleri (bakım ve uçuşa elverişlilik)

- Kaynaklar: UED-2023/2 Rev.04 ve UED-2026/1 Dropbox'tan; SHT-BPU Rev02, UED-2024/1, UED-2017/1 Rev06 ve UED-2023/6 SHGM sitesinden (`source_path` Dropbox'taki hedef konumu gösterir). UED-2015/11 (yabancı bakım kuruluşlarıyla işbirliği) Aeroglobe'a yükümlülük getirmediği için Yusuf'un kararıyla yüklenmedi; envanterde Ref.
- `parse.py`: İngilizce genelgeler için `ARTICLE N-` (ref yine "Madde N"); bitişik "İKİNCİBÖLÜM" ve "PART-N" satırları; kaynakta başlığı olmayan maddeler için `no_heading`; ilk satırı "(Değişik: …) (1)" olan uzun maddeler fıkralara bölünür ve üst kaydın gövdesi "MADDE N- (Değişik: …)" olur. Mevcut çıktılar değişmedi.
- UED-2023/2 ve UED-2024/1 `-layout` metninden alındı (varsayılan çıktıda okuma sırası karışık). UED-2023/2'deki filigran rakamları atıldı; kaynakta iki kez geçen "MADDE 10"un ikincisi `Madde 10 (mükerrer)`.
- UED-2026/1: yalnız genelgenin Madde 1–14'ü alındı. 592 sayfalık Ek-1 (Part-21 AMC/GM), Ek-2 (Part-M/ML/CAMO/CAO AMC/GM) ve Ek-3 (Form 201) kabul edilebilir uyum yöntemi/rehber niteliğindedir ve gereklilik olarak yüklenmedi. UED-2024/1'in ekleri (SHGM formları) da alınmadı.
- Uygulanabilirlik önerisi (profil 2.2): 182 kaydın 134'ü uygulanır, 48'i uygulanmaz.
  - SHT-BPU: bağımsız teknisyen ve CAMO dışı hava araçları hükümleri uygulanmaz.
  - UED-2024/1: 5.700 kg altı nitelikler ve geçiş hükmü uygulanmaz.
  - UED-2023/2: tasarım/üretim, bakım kuruluşu, bireysel lisans süreçleri ve ithalat (ikinci uçakta uygulanır) uygulanmaz.
  - UED-2026/1: SHT-21 ve İHA sertifikasyon şartnameleri uygulanmaz; AltMoC hükümleri "teyit gerekli: başvuru yapılırsa".
  - UED-2017/1 ve UED-2023/6: MRO'nun iç süreçleri uygulanmaz. CRS, olay bildirimi ve onay geçerliliği gibi hükümler "CAMO, sözleşmeli yurt dışı MRO'da doğrular" notuyla uygulanır.

### Üçüncü ülke işletici izinleri (EU/UK 452/2014, EAR TCO AMC/GM, 14 CFR 129, 211, 212)

- Otoriteler: `EASA`, `UK-CAA`, `FAA`, `US-DOT`; dosyalar `regulations/data/{easa,uk-caa,faa,us-dot}/` altında. Ayrıştırma `regulations/tools/parse_foreign.py` + `build_foreign.py` (`--raw`, `--out`). Kapsam envantere göre: işletici yükümlülükleri ve başvuru hükümleri; otorite bölümleri (EU/UK Annex 2 Part-ART vb.) alınmadı.
- Kaynaklar `10.4_Yabancı Otoriteler/` altında. EU metni EUR-Lex konsolide sürümü (11.04.2023); kapanış cümlesi ("binding in its entirety…") atıldı. UK metni legislation.gov.uk'teki son revize sürüm (31.12.2020), tarayıcı çıktısı. eCFR PDF'leri resmî eCFR XML'inden üretildi (10.12.2026 itibarıyla güncel).
- Ref biçimi: EU/UK'de "Article N(…)" ve "TCO.200(a)"; CFR'de "§ 129.7(a)". Uzun paragraflar (a), (b)… düzeyinde bölünür; "(c)(1) …" ile başlayan satır da (c) paragrafının başıdır (ikinci kontrolde § 212.10 (c)–(f)'nin (b)'ye karıştığı bulunup düzeltildi). Part 212'nin Appendix A (teminat formu) ve Appendix B (beyan formu) form şablonu olduğundan alınmadı.
- **EAR TCO AMC/GM** (`EASA/EAR TCO (Rev Temmuz 2026).pdf`): Yusuf'un kararıyla (12.12.2026) Part-TCO'nun AMC ve GM blokları ayrı bir mevzuat olarak yüklendi, çünkü alternatif uyum yöntemi geliştirilmedikçe AMC fiilen zorunludur; GM açıklayıcıdır ama izlenir. 14 kayıt (4 AMC, 10 GM); ref başlıktaki koddur (`AMC1 TCO.200(b)`), bloklar bölünmez, bölüm anahtarı `AMC/GM TCO`. Kural metinleri ve Annex 2 Part-ART AMC/GM'leri alınmadı. Yayım tarihi 01.07.2026 varsayımdır (EAR'da yalnız "July 2026" yazar); yürürlük ED Decision 2023/006/R'nin uygulanma tarihi 21.04.2023. Uygulanabilirlik: 12 uygulanır; GM1 TCO.300(e)(1)–(2) (kiralanan uçak) uygulanmaz.
- EAR'ın değişiklik tablosuna göre son kural değişikliği Delegated Regulation (EU) 2023/659'dur (11.04.2023) ve AMC/GM son olarak ED Decision 2023/006/R ile değişti; yani yüklenen 11.04.2023 konsolide metni Temmuz 2026 itibarıyla günceldir.
- Uygulanabilirlik önerisi (profil 2.2): 275 kaydın 185'i uygulanır, 90'ı uygulanmaz.
  - EU 452/2014 32/36, UK 452/2014 27/28: geçiş hükümleri ve TCO.300(e) (kiralanan uçak) uygulanmaz.
  - 14 CFR 129 42/112: ABD tescilli uçak hükümleri ve Subpart B, döner kanat ve eski tip hükümleri uygulanmaz; § 129.28(a)–(c) 19 koltuk istisnası "teyit gerekli: TCDS koltuk sayısı".
  - 14 CFR 211 36/45: Serbest Bağlı Devletler (§ 211.30–35) uygulanmaz.
  - 14 CFR 212 48/54: yalnız ABD taşıyıcılarına ait hükümler (§ 212.3(h)–(l), § 212.9(a)) uygulanmaz. § 212.10 charter ön izni hükümleri "teyit gerekli: DOT izin türü" notuyla uygulanır.

### SHY-1, SHT-APAM, SHT-OPS-N-O (lisans ve eğitim, grup 10'un ilk parçası)

- SHY-1: mevzuat.gov.tr konsolide metni (mevzuatNo 23622), 19.11.2026/33435 değişikliği işlenmiş (Madde 4(2)(b),(ö) ve Geçici Madde 1 mülga, Madde 16 değişik). Dropbox'taki eski `SHY-1.pdf` 2022 sürümüdür; yeni dosya `SHY-1_Konsolide (son değ. RG 19.11.2026-33435).pdf` (Yusuf'un isteğiyle 13.12.2026'da indirildi). 52 kayıt. Tarih, diğer konsolidelerdeki gibi son değişiklik tarihi (19.11.2026).
- SHT-APAM: Madde 1–19 ve Geçici Madde 1–3 (Geçici 2–3 başlıksız). EK-1 ve EK-2 (test sonuç ve itiraz formları) alınmadı. Kaynakta tiresiz "MADDE 4 (1)" ayrıştırıcı için "MADDE 4 - (1)" yapıldı; düz pdftotext'in düşürdüğü satır sonu tireleri (`9654-AN/945`, `5-10 dakika`) -layout metnine göre geri kondu. İkinci ajan, Madde 19'un sonuna EK-1 sayfasının "T.C. / ULAŞTIRMA VE ALTYAPI BAKANLIĞI" başlığının karıştığını buldu; `end_marker` ile düzeltildi, belge yeni ajanla yeniden doğrulandı (54/54) ve yeni örneklem kontrol edildi (6/6).
- SHT-OPS-N-O: Madde 1–17. Kaynakta tarih künyesi yok; envanterdeki 24.12.2021 kullanıldı (teyit edilmeli). Ek-1 (kabin ekibi eğitmen yeterlilik çerçevesi, ayrı PDF) kabin ekibi bulundurulmadığı için alınmadı.
- Uygulanabilirlik önerisi (profil 2.2): 152 kaydın 126'sı uygulanır.
  - SHY-1 40/52: planör, balon, ultra hafif, LAPL/PPL, öğrenci pilot ve eğitim organizasyonu hükümleri, lisans formatı (Genel Müdürlük iç işi) ve mülga Geçici Madde 1 uygulanmaz. Madde 8 (devlet hava aracı pilotları), 10 (işletme içi TRE) ve 29 (test uçuşu) "teyit gerekli".
  - SHT-APAM 49/54: AeMC usulleri ve süresi dolmuş geçiş hükümleri uygulanmaz. Madde 5(1) "teyit gerekli": kabin hizmet elemanına emniyet görevi verilmezse kontrole tabi personel değildir.
  - SHT-OPS-N-O 37/46: kabin ekibi eğitmen/kontrolör hükümleri (Madde 7(2), 9(2), 12) uygulanmaz.
  - Yürürlük, yürütme ve kaldırma maddeleri diğer mevzuattaki gibi "uygulanır" olarak işaretlendi.

### SHT-FCL ve SHT-MED (lisans ve sağlık, grup 10'un ikinci parçası)

- Kapsam (Yusuf'un kararı, 13.12.2026): SHT-FCL ana metni (Madde 1–12, Geçici Madde 1) ve Part-FCL ALT BÖLÜM A (genel), H (sınıf/tip yetkileri), J (eğitmenler; TRI), K (examiner; TRE). ALT BÖLÜM B–G, I, Ek 1.1–1.10 (yetenek testi tabloları) ve Ek-2 alınmadı. SHT-MED ana metni (Madde 1–19, Geçici Madde 1), Ek giriş paragrafı ve ALT BÖLÜM A (MED.A.015–050); ALT BÖLÜM B (klinik kriterler), C (kabin ekibi), D (AME/AeMC) alınmadı.
- Ayrıştırma `regulations/tools/parse_fcl.py` / `build_fcl.py` ve `parse_med.py` / `build_med.py` (`--raw`, `--out`), `pdftotext -layout` metninden. Her kural kodu bir kayıttır (`FCL.700`, `MED.A.020`); 1.500 karakteri aşan ve iki ya da daha fazla üst düzey bendi olan kurallar bentlere bölünür (`FCL.700(a)`, `MED.A.020(a)`). Bölüm anahtarları: `FCL A`, `FCL H`, `FCL J`, `FCL K`, `MED.A`.
- SHT-FCL kaynağı Dropbox'taki `SHT-FCL (11.06.2025).pdf` (yayım 04.09.2024, Değ. 01). Kaynakta FCL.010 yoktur (tanımlar Madde 4'te); FCL.060 (b) ile başlar.
- SHT-MED kaynağı SHGM sitesindeki `SHT-MED-Rev4.pdf`; Dosya Yusuf'un isteğiyle Dropbox'a `10.2.4_Uçuş Ekibi Lisanslama (FCL)/SHT-MED Havacılık Sağlık/SHT-MED Rev4.pdf` olarak konuldu. PDF'te künye yok; tarih envanterdeki Rev4 tarihi (31.12.2021). Madde 10(6)'daki iki sütunlu tablo "Sütun1 | Sütun2" satırlarıyla yazıldı. MED.A.030'da kaynakta iki "i)" vardır, tek kayıtta tutuldu.
- Uygulanabilirlik önerisi (profil 2.2):
  - SHT-FCL 118/263: lisans alma usulleri, tek pilot/sınıf yetkisi bentleri, helikopter/powered-lift/hava gemisi kuralları, FI/CRI/IRI/STI/MI/FTI eğitmenleri, FE/CRE/IRE/FIE examiner'ları, MPL eğitmenleri (FCL.925), UPRT eğitmeni (FCL.915(d)) ve FCL.945 uygulanmaz. SFI, MCCI ve SFE kuralları da Yusuf'un teyidiyle (13.12.2026: bu rollerde görevli olmayacak) uygulanmaz; Geçici Madde 1(2)–(3) yabancı lisanslı pilot kullanımına, FCL.725(e) ve FCL.910.TRI(d) test uçuşu yetkisine bağlı.
  - SHT-MED 32/82: Hava Sağlık Birimi, yetkili tabip ve sağlık kurulu iç işleyişi, hekim yaptırımları, mülga hükümler, MED.A.015 (gizlilik), kabin ekibi (MED.A.020(d)), AeMC/AME görevleri ve LAPL/PPL/planör/balon/İHA/ATC sertifika hükümleri uygulanmaz. Madde 12 ve MED.A.020(e) (kabin ekibi kullanılırsa) ile Madde 16 (işletme tabibi yok) Yusuf'un teyidiyle (13.12.2026) uygulanmaz.

### Sigorta yönetmelikleri (grup 11)

- Kaynaklar: `10.1_Yönetmelikler/10.1.8_Sigorta/` altındaki iki Resmî Gazete çıktısı (RG 27.07.2017 / 30136): Sivil Hava Araçları Üçüncü Şahıs Mali Sorumluluk Sigortası Hakkında Yönetmelik (SİGORTA-3Ş, 12 madde, 14 kayıt) ve Türkiye'de Faaliyet Gösteren Hava Araçları İçin Yolcu, Bagaj, Yük ve Posta Malî Sorumluluk Sigortası Hakkında Yönetmelik (SİGORTA-YOLCU, 13 madde). Her ikisi de Hazine ve Ulaştırma bakanlıklarının ortak yönetmeliğidir; yürütme Hazine'ye ait olduğu için otorite `HMB` (Hazine ve Maliye Bakanlığı), dosyalar `hmb/` klasöründe. SHGM mevzuat listesinde değişiklik görünmüyor (13.12.2026).
- SİGORTA-3Ş Madde 8(1)'deki asgari teminat tablosu PDF'te resimdir; `build.py` içinde resimden elle aktarıldı (`Kategori | Azami Kalkış Ağırlığı | Asgari Teminat Tutarı` satırları). İkinci ajan ilk sürümde sütun başlığının kısaltıldığını ve "1000 kg" yazımının değiştirildiğini buldu; kaynağa göre düzeltildi, belge yeni ajanla yeniden doğrulandı (14/14) ve yeni örneklem kontrol edildi (3/3).
- SHGM 2026 hizmet tarifesi envanterde "Ref" (uyumluluk konusu değil, Yusuf 12.12.2026) olduğu için yüklenmedi.
- Uygulanabilirlik önerisi (profil 2.2): 27 kaydın 27'si uygulanır. CL650 kategori 6 (12.000–25.000 kg): olay başına asgari 80.000.000 SDR, ticari iç ve dış hatta %100. Yolcu başına 250.000 SDR, gecikme 4.694 SDR, bagaj 1.131 SDR. Yük/posta bentleri kargo kabul edilmediği için ilgisizdir, ama kayıtlar bagajı da kapsadığından bütün olarak uygulanır.

### SHT-DENETİM, SHT-OPS UOD/EB, UOD-2018/3 (denetim ve el kitabı onayı, grup 12)

- SHT-DENETİM: SHGM sitesindeki v2 (28.08.2024 değişikliği işlenmiş; Dropbox'taki `SHT-DENETİM v2.pdf` ile aynı dosya). Madde 1–16 ve Madde 5/A (kaynakta küçük harfli "Madde 5/A-"; ayrıştırıcı için büyük harfe çevrildi). Madde 9(1) kaynakta tablo düzeninde olduğundan -layout okuma sırasıyla birleştirildi. Madde 16'dan sonraki Ek-1…Ek-7 rapor ve form şablonları alınmadı. 50 kayıt.
- SHT-OPS UOD/EB: SHGM sitesindeki `SHT-OD.pdf` (13.12.2019 değişikliği; Dropbox'taki `SHT-OPS UOD-EB.pdf` ile aynı dosya). Madde 1–9. EK-1/EK-2 (direktif ve bülten form şablonları) alınmadı.
- UOD-2018/3: 02.06.2020 revizyonu ve Ek-1 (Onay ve Değerlendirme İşlemine Tabi El Kitapları; envanterdeki "Onaya Tabi El Kitapları Listesi" budur) SHGM sitesinden indirildi; Dropbox'a `10.3_Genelgeler/10.3.3_Operasyon/UOD-2018-3 El Kitabı İnceleme ve Onay İşlemleri/` altına konuldu. Madde 1'in ilk satırı PDF'te harfleri boşluklu basıldığından düz yazıyla düzeltildi. Madde 1–9 ve Ek-1, 10 kayıt.
- İlk ajanlar şablon ekleri `missing_refs`e yazmıştı; ekler bilerek alınmadığı için liste boşaltıldı (SHT-APAM'daki gibi).
- Uygulanabilirlik önerisi (profil 2.2): 69 kaydın 69'u uygulanır. SHGM iç usulleri "SHGM usulü; işletme bilgi ve hazırlık amacıyla izler" notuyla uygulanır. SHT-DENETİM Madde 11(6) (bulgu kapatma süresinden 15 gün önce kök neden ve düzeltici/önleyici faaliyet raporu): SHY-M, SHY-CA Madde 24(1)(b) ile yürürlükten kaldırıldığından (RG 05.11.2022/32004) Yusuf'un kararıyla SHY-M yerine SHY-CA okunur ve CAMO denetimlerine uygulanır; SHY-21 (tasarım/üretim), SHY-145 ve SHY-147 (bakım eğitimi) işletmeyle ilgili değildir (13.12.2026). UOD-2018/3 Ek-1'de Aeroglobe için onaya tabi olanlar OM-A, OM-B (CL650), OM-C, OM-D ve MEL; 20 ve üstü koltuk için olan CCM/CCTM/SMM/CMM/MSM ile ATO ve diğer organizasyon el kitapları uygulanmaz.

### SHY-6A Ekleri ve SHUO4208 (AOC başvuru kontrol listeleri, grup 13)

- Kapsam (Yusuf'un kararı, 13.12.2026): AOC kontrol listesi olarak SHGM'nin yayımladığı kaynaklar kullanılır. EASA ARO/AOC/Ops Specs kuralları EASA'yı bağlar ve EASA başvurusu yapılmadıkça Aeroglobe için kullanılmaz; SHT-OPS Ek-2 ARO da kaynakta boştur ("Bu kısım ayrıca düzenlenmektedir.").
- SHY-6A EKLER: SHGM sitesindeki `yonetmelikler/2022/SHY-6A-Ek1.doc` (25.04.2022; Ek-1, Ek-2, Ek-3 aynı dosyada; Dropbox'taki `SHY-6A_Ekler (Ek-1 Başvuru Formu, Ek-2 Ön İzin, Ek-3 Ruhsat Dosyası).doc` ile aynı metin). LibreOffice ile UTF-8 metne çevrildi. Yalnız Ek-2 (Ön İzin Talep Dosyası, 24 kalem ve Açıklamalar) ve Ek-3 (İşletme Ruhsatı Talep Dosyası, 18 kalem ve Açıklamalar) alındı; Ek-1 başvuru formu şablonudur ve SHY-6A Madde 28(1) gereği yalnız 20+ koltuk ve kargo işletmeleri içindir (hava taksi doğrudan Ek-2 ile başvurur). Kayıtlar "Ek-2 Madde N", "Ek-2 Açıklamalar" biçimindedir; 46 kayıt.
- SHUO4208: SHGM'nin e-Devlet "hava taksi ön izin" hizmetinin gereklilik listesi (`Hizmet_Gereklilikleri_SHUO4208_990_20261107_1322.xlsx`, 07.11.2026). Metin Dropbox'tan okunup sekmeyle ayrılmış metin olarak kaydedildi; Mevzuat sütunundaki sondaki ", " atıldı. Kayıtlar "Gereklilik N"; gövde gereklilik metni, birim, mevzuat, istek türü ve tahmini cevaplama süresidir. 45 kayıt. Kütüphane kaynak kuralı gereği `source_path` 10_Mevzuat altındaki kopyayı gösterir (`10.1_Yönetmelikler/10.1.1_Lisanslandırma/SHY-6A Ticari Hava Taşıma İşletmeleri/SHUO4208 Hizmet Gereklilikleri (07.11.2026).xlsx`).
- Uygulanabilirlik önerisi (profil 2.2): 91 kaydın 88'i uygulanır. Ek-2 Madde 13, 14 ve 24 yalnız 20 ve daha fazla koltuklu uçakla taşımacılık için olduğundan uygulanmaz (CL650 MOPSC ≤ 19). e-Devlet listesi ise bunların karşılığını (Gereklilik 21–24, 41) hava taksiden de istediği için orada uygulanır ve "teyit gerekli" notu taşır. Ek-3 Madde 10 (dış MRO'daki bakım personeli) ve Madde 11 (kabin hizmet elemanı/yükleme personeli) ile Gereklilik 12 (bağlı holding) da teyit notludur.

### SHT-GRF ve HUD genelgeleri (grup 14)

- Kaynaklar SHGM sitesinden indirildi (`talimatlar/SHT-GRF2026.pdf`, `genelgeler/2022/HUD-2022-1.pdf`, `genelgeler/2021/HUD-2020-1-Rev01.pdf`, `genelgeler/2017/HUD_2017_1.pdf`); `source_path` Dropbox'taki hedef konumu gösterir.
- Envanterdeki grup 14'ün diğer kalemleri bu turda yüklenmedi: SHY-21/SHT-21 (Yusuf: tasarım/üretim, işletmeyle ilgili değil), MMEL (OEM/otorite verisi, mevzuat değil; MEL hükümleri SHT-OPS'ta), Kıyı Emniyeti telsiz yönetmeliği (resmigazete.gov.tr ve mevzuat.gov.tr bu ortamdan erişilemedi; kaynak Dropbox'a konursa eklenir), ICAO NAT Doc 007 (ICAO sitesi erişilemedi; Dropbox'ta yalnız işletmenin kendi NAT prosedürü var).
- SHT-GRF: Değişiklik No 01 (03.07.2026), SHGM 27.07.2026'da yayımladı; Madde 12 yayım tarihinde yürürlük der. Her sayfada künye tablosu ve sayfaya dağılmış sayı filigranı (5, 34, 87, 73, 1-, -5, 31, 77, 48, 53) vardır; ayrıştırma -layout metninden yapıldı ve filigran yalnız tek başına satır ya da sütun boşluğundaki parça olarak atıldı. Madde 6(2)'deki Symbol madde imi "- " yapıldı; Madde 4, 8(18) ve 9(3)'te layout'ta kayan dört bent harfi yerine kondu. Kaynakta Madde 7'de (4)–(5), Madde 9'da (2)–(3) fıkra numaraları iki kez geçer; tekrarlanan metin önceki alt kayıtta kalır. Ek-1…Ek-5 akış şeması, Ek-6 RCAM tek bir resimdir (metin katmanında yalnız başlık var); alınmadı. Ek-7 ve Ek-8 tabloları satır başına " | " ile ayrılmış hücreler olarak yeniden kuruldu. 91 kayıt.
- HUD-2022/1 (Madde 1–11, yürürlük 15.06.2022) ve HUD-2020/1 Rev01 (Madde 1–10): antet, sayfa numarası ve imza blokları atıldı; EK-1 form şablonları alınmadı. HUD-2017/1'de MADDE yapısı yoktur: "Giriş", numaralı paragraflar "Madde 1–4" ve 15 Eylül 2017 uyum süresi "Son hüküm" olarak alındı; atıf yapılan Ek-1/Ek-2 (AIP GEN 1.2 formatları) PDF'te yoktur.
- Uygulanabilirlik önerisi (profil 2.2): 118 kaydın 65'i uygulanır. SHT-GRF'de yalnız havaalanı işletmecisi veya ATS/AIS yükümlülüğü olan 35 hüküm uygulanmaz; tanımlar, RWYCC/RCR içeriği, pilot frenleme raporu, SNOWTAM, son kullanıcı eğitimi ve Ek-7/Ek-8 uygulanır. HUD-2022/1 ve HUD-2020/1 yabancı tescilli hava araçlarına ilişkindir (TC-KZU Türk tescilli); yalnız kabotaj/Türk sicili esası ve yaptırım maddeleri uygulanır. HUD-2017/1'in wet-lease sigorta hükümleri "teyit gerekli: wet-lease yapılırsa" notuyla uygulanır, süresi dolmuş uyum süresi uygulanmaz.

### EASA Air OPS AMC/GM (Reg. (EU) 965/2012, grup 15)

- Kaynak: EASA Easy Access Rules for Air Operations, Mart 2026 basımı (yayım 27.03.2026), EASA'nın Word "XML" yayını (`10.4_Yabancı Otoriteler/EASA/Easy Access Rules for Air Operations (XML).xml`, Yusuf 14.12.2026'da koydu; PDF sürümü EASA sitesinin bot denetimi nedeniyle indirilemedi). Ayrıştırma `regulations/tools/parse_ear_xml.py` + `build_ear_air_ops.py` (`--xml`, `--out`): paketteki `er:topic` künyeleri ile `word/document.xml` içindeki "topic" içerik denetimleri eşleştirilir. Metin özetlenmedi: otomatik numara etiketleri ve madde işaretleri (`—`) `numbering.xml`'den üretildi, Symbol yazı tipli karakterler (°, ±, ≥, ≤, >) çevrildi, tablolar satır başına " | " ile ayrılmış hücreler olarak yazıldı, görsel bulunan yere `[Şekil: kaynakta görsel, metne alınmadı]` işareti kondu (11 kayıt). Başlık altındaki "ED Decision …" satırı ve dipnotlar (OJ künyeleri) alınmadı. Doğrulama için ayrıca LibreOffice ile bağımsız düz metin üretildi.
- Kapsam (Yusuf'un kararı, 12–14.12.2026): kural metinleri SHT-OPS'ta Türkçe olarak bulunduğundan yalnız AMC ve GM'ler alındı (alternatif uyum yöntemi geliştirilmedikçe AMC fiilen zorunludur; GM izlenir). Alınanlar: Annex I tanımlarına GM'ler (38); Part-ORO GEN, AOC, MLR, FC, FTL, CC (382); Part-CAT tümü (486); Part-SPA GEN, PBN, MNPS, RVSM, LVO, EFB, ETOPS (111). Alınmayanlar: Part-ARO (EASA AOC/Ops Specs EASA başvurusu yapılmadıkça bizi bağlamaz), NCC, NCO, SPO, IAM, UAM, ORO.SPO/DEC/TC, kodunda `.H.` geçen helikopter maddeleri, SPA HEMS/HHO/HOFO/NVIS/VEMS/SET/PINS/DG, CS-FTL GM'leri ve kapak tüzüğü (Article) GM'leri.
- Kayıtlar: ref başlıktaki tür, numara ve kod(lar)dır (`AMC1 CAT.OP.MPA.140(d)`, `AMC1 ORO.CC.125 & ORO.CC.130`, `AMC1 ORO.FC.120&130`, `GM1 Annex I`; kaynaktaki noktasız `AMC7 ORO.FC232` yazımı korundu); konular bölünmez. İki kurala ortak olduğu için iki kez basılan konular (aynı ERulesId) bir kez alındı; aynı başlıkla basılmış iki ayrı konudan ikincisi `GM1 CAT.POL.A.355(b)(7) #2`dir. Eski ve yeni sürümü `[applicable until …]` / `[applicable from …]` işaretleriyle basılmış 31 konuda iki sürüm aynı gövdededir (yeni sürümler 01.01.2028 FDM/yönetim sistemi, 27.03.2028 yer hizmetleri vb.). Revizyon yürürlük tarihi, yayım tarihine kadar uygulanmaya başlamış en son AMC/GM değişikliğinin tarihidir (Annex I 18.12.2025, ORO ve SPA 09.07.2025, CAT 22.01.2025).
- Uygulanabilirlik önerisi (profil 2.2): 1017 kaydın 606'sı uygulanır. Uygulanmayanlar: performans sınıfı B/C (CAT.POL.A.3xx/4xx), helikopter ve SPO/NCC/IAM'e özgü hükümler, kabin ekibi (ORO.CC tümü), MCTOM 27.000 kg ve MOPSC eşikli şartlar (ORO.AOC.130 FDM, uçak izleme vb.), EBT ve ATQP (ORO.FC.231/232, ORO.FC.A.245), LVO (SPA.LVO, 69 kayıt; varsayım), EFB onayı (SPA.EFB; "AOC sonrası onay planlanırsa uygulanır"), RNP AR (SPA.PBN.105). RVSM, NAT HLA (MNPS), ETOPS, temel PBN, UPRT, FTL ve MLR uygulanır. Varsayıma dayanan kararlar "teyit gerekli" notu taşır.
