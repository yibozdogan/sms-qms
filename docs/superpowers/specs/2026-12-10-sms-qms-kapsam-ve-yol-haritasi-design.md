# SMS / QMS Yazılımı: Kapsam, Mimari ve Yol Haritası

**Tarih:** 2026-12-10
**Durum:** Tasarım onaylandı, doküman incelemede
**Hazırlayan:** Claude (sistem analisti / SMS-kalite danışmanı rolüyle), Yusuf ile birlikte

---

## 1. Amaç ve bağlam

Yeni kurulan bir business jet (hava taksi) operasyonu için SMS, Compliance Monitoring, Documentation ve Training modüllerinden oluşan bir yönetim sistemi yazılımı geliştirilecek.

- **Faz 1:** Yalnızca kendi operasyonumuz, yalnızca SHGM mevzuatı.
- **Faz 2:** EASA, San Marino, OTAR ve IS-BAO; ardından diğer operatörlere ürün olarak sunma seçeneği.
- **Zaman kısıtı:** SHGM AOC başvurusu/denetimi yaklaşık 3 ay içinde.
- **Geliştirme ekibi:** Yusuf, Claude ile birlikte. Ayrı yazılımcı ekibi yok.
- **Referanslar:** Yusuf'un Prism SMS kullanım deneyimi; Centrik, AMOS, Vocus incelemeleri; Safejets MS v4.6 demo incelemesi.

### Tasarımın sabit kuralları

1. AOC, yazılıma bağımlı olmayacak. El kitapları Word'de hazırlanır; yazılım kayıt, izlenebilirlik ve kanıt sağlar.
2. Gereklilik kütüphanesi baştan otorite bağımsız kurulur. Faz 2'de yeni otorite eklemek veri girişi demektir, yeniden yazım değil.
3. Audit trail değişmezdir ve sunucu saatine dayanır.
4. Panolardaki her sayı, aynı sorgudan gelir ve veriyle birebir tutarlıdır.

## 2. Yaklaşım

Seçilen yaklaşım: **Kendi web uygulamamız, yönetilen altyapı üzerinde.**

Değerlendirilen alternatifler:
- Microsoft 365 low-code (SharePoint + Power Apps): en hızlı başlangıç, ancak çok otoriteli eşleme ve risk mantığı zor, ürünleşemez, Faz 2'de büyük ihtimalle yeniden yazım.
- Hibrit (önce SharePoint, sonra uygulama): AOC riski düşük, ama iki sistem ve bir veri taşıma işi.

Seçim gerekçesi: Faz 2 ve ürünleşme yolu açık kalır; Prism/Centrik/Safejets'teki eksikler baştan giderilir; AOC'ye bağımlılık 1. sabit kuralla kırılır.

## 3. Modüller ve kapsam

### 3.1 Ortak çekirdek
- **Kullanıcı ve roller:** Accountable Manager, Safety Manager, Compliance Monitoring Manager, diğer yetkili yönetici personel (Form-4), uçuş ekibi, raporlayan personel.
- **Değişmez audit log:** Kim, neyi, ne zaman, önceki ve sonraki değer.
- **Vade ve bildirim motoru:** Tüm vadeli kayıtlar (aksiyon, CAP, revizyon onayı, okundu onayı, otorite raporu, eğitim geçerliliği) tek yapıda izlenir.
- **Görevlerim / Onay bekleyenler** kutusu ve her ekranda sabit **Hazard Raporla** kısayolu.
- **Çıktılar:** Uyum matrisi, risk kaydı ve listeler için PDF/Excel.

### 3.2 Gereklilik kütüphanesi
- Yapı: Otorite → Mevzuat (revizyon, yürürlük tarihi, kaynak dosya) → Madde.
- **Düzenleyici profil:** Operasyon tipine (hava taksi) uygulanabilir mevzuat ve maddeler seçilir.
- **Kaynak:** Dropbox `A000_Aeroglobe/10_Mevzuat` klasörü resmi kaynaktır. Her mevzuat kaydı dosyaya ve revizyon tarihine bağlanır. Yeni revizyon girdiğinde etkilenen el kitabı bölümleri "gözden geçirilmeli" olarak işaretlenir.
- **Faz 1a çekirdek mevzuat:** SHY-SMS, SHT-SMS, SHT-UYUMLULUK İZLEME, SHY-6A (konsolide, son değ. RG 26.07.2024), SHT-OPS (22.09.2026 değişikliğiyle).
- **Faz 1b ek mevzuat:** SHT-DENETİM, SHT-FTL-HG, SHT-18, SHT-APAM, SHY OLAY.
- **Kapsam dışı (CAMO alanı):** SHY-CA, SHT-CAM, UED genelgeleri.
- Madde ayrıştırma Claude ile yapılır. Bağımsız bir doğrulama ajanı her maddeyi kaynak metinle karşılaştırır; uyumsuzlar ve uyumlu maddelerden %10'luk örneklem (revizyon başına en az 3) Yusuf veya Compliance Manager tarafından incelenir. Revizyonu yürürlüğe almak insan onayıdır.

### 3.3 Documentation
- El kitapları (OM-A/B/C/D, SMM, CMM ve diğerleri) Word/PDF olarak yüklenir. Faz 1'de uygulama içi içerik editörü yoktur.
- El kitabı tipleri ve onay türü (SHGM onayı veya değerlendirme) "Onay ve Değerlendirmeye Tabi El Kitapları" genelgesine göre tanımlanır.
- Revizyon akışı: taslak → inceleme → Accountable Manager onayı → (gerekiyorsa SHGM onayı) → yürürlük.
- Yürürlükteki revizyon değiştirilemez; yalnızca yeni revizyon açılır.
- Revizyon geçmişi, değişiklik özeti ve LEP otomatik tutulur.
- Okundu onayı: hedef gruba atanır, okumayanlar listelenir, vadesi geçince eskale edilir.
- Doküman listesi kolonları: Doküman No, Revizyon, Tarih, Geçerlilik sonu; doküman içinde arama.
- **Uyum eşlemesi:** Madde ↔ el kitabı bölümü (sayfa referansıyla). Matriste yalnızca onaylı eşlemeler "karşılanıyor" sayılır.

### 3.4 SMS
- Hazard/olay raporlama formu: mobil uyumlu, anonim seçenekli, raporlayana geri bildirim.
- Safety Manager triyajı: rapor yaşı ve öncelik görünür; zorunlu raporlama kapsamındaki olaylar (SHY OLAY) işaretlenir ve süresi izlenir.
- Risk değerlendirmesi: 5x5 matris (olasılık × şiddet), kabul edilebilirlik bölgeleri, ilk/son/güncel risk.
- Risk kaydı: tehlike, mevcut kontroller, ek önlemler, artık risk, sorumlu, vade.
- **Risk Board:** Değerlendirme → Önlem → Yeniden değerlendirme → İzleme. Kartlarda risk indeksi rengi görünür.
- Faz 1b: MOC, SPI'lar (trend grafiğiyle), Safety Review Board / Safety Action Group toplantıları.

### 3.5 Compliance Monitoring (AOC öncesine çekildi)
- Yıllık audit programı, checklist'ler (maddelere bağlı), audit kaydı.
- Bulgular: tek taksonomi (Seviye 1, Seviye 2, Gözlem); seviyeye göre zorunlu azami vade; uzatma onaylı ve gerekçeli.
- CAP (kök neden, düzeltici ve önleyici faaliyet), etkinlik doğrulaması ve kapatma.
- Tekrarlayan bulgu otomatik tespit edilir ve önceki bulguya bağlanır.
- SHGM'ye gönderilecek periyodik raporlar (UOD-2014-11) vade motorunda "otorite raporu" olarak izlenir.

### 3.6 Training (Faz 1c)
- Eğitim matrisi (rol × eğitim), kayıtlar, geçerlilik takibi, revizyon okundu onayıyla bağlantı.

### 3.7 Yapay zekâ özellikleri
- **Faz 1b:** Uyum eşlemesi önerisi (yapay zekâ önerir, Compliance Manager onaylar veya düzeltir); mevzuat değişikliği etki analizi.
- **Faz 1c:** Veri üzerinde soru-cevap asistanı; yönetim gözden geçirme raporu taslağı.
- Faz 1a'da yapay zekâ yoktur, ancak el kitapları bölüm bazında saklanarak altyapı hazır tutulur.

### 3.8 Bilinçli olarak kapsam dışı
Native mobil uygulama (web mobil uyumlu olacak), FRMS, bakım/CAMO takibi, uygulama içi el kitabı editörü, çok kiracılı yapı (Faz 2 sonrası).

## 4. Mimari

- **Uygulama:** Next.js (TypeScript), mobil uyumlu web.
- **Altyapı:** Supabase (PostgreSQL, kimlik doğrulama, dosya saklama, satır bazlı yetki). Sunucu yönetimi yok.
- **Barındırma:** AB bölgesi (Frankfurt). KVKK değerlendirmesi Bölüm 7'de karar maddesidir.
- **Kod:** Özel GitHub deposu; her değişiklik testli.

### 4.1 Ana veri yapıları
| Alan | Yapı |
|---|---|
| Mevzuat | Otorite → Mevzuat (revizyon, yürürlük, kaynak dosya) → Madde |
| Uyum eşlemesi | Madde ↔ El kitabı bölümü (ileride ↔ checklist sorusu, bulgu, eğitim); durum: önerildi / onaylandı |
| Doküman | El kitabı → Revizyon (durum, onaylayan, yürürlük) → Bölüm; Okundu onayı |
| SMS | Rapor → Tehlike → Risk değerlendirmesi (ilk/son) → Aksiyon |
| Compliance | Audit programı → Audit → Checklist sorusu → Bulgu → CAP |
| Kişi ve rol | Personel, post-holder atamaları, yetkiler |
| Vadeli iş | Tüm vadeli kayıtlar için ortak yapı |
| Audit log | Yalnızca ekleme; tablo, kayıt, alan, önceki/sonraki değer, kullanıcı, sunucu zamanı |

### 4.2 Güvenilirlik kuralları
- Audit log veritabanı tetikleyicileriyle yazılır; uygulama katmanı atlayamaz; güncelleme ve silme yetkisi yoktur.
- Tüm sistem zaman damgaları sunucudan gelir. Kullanıcının girdiği tek tarih olay tarihidir ve gelecek tarih olamaz.
- Vade taraması günlük çalışır: 7 gün kala, vade günü ve gecikmede e-posta; gecikmede bir üst yöneticiye eskalasyon.
- İki adımlı giriş zorunlu; günlük otomatik yedek; aylık geri yükleme testi.

## 5. Test ve doğrulama
- Her iş kuralı otomatik testle yazılır: vade hesapları, risk skoru, revizyon kilidi, audit log'un değiştirilemezliği.
- Safejets'te gözlenen hatalar için regresyon testleri: gelecek tarihli olay yok; pano sayıları veriyle birebir aynı; seviye bazlı vade kuralı aşılamaz.
- Her modül sonunda **kullanıcı kabul testi (UAT)**: Yusuf senaryoları yürütür, sonuç imzalı kayıt olarak saklanır. Bu kayıtlar SHGM'ye yazılım doğrulama kanıtı olarak sunulabilir.

## 6. Yol haritası

| Dönem | İçerik |
|---|---|
| Hafta 1 | Altyapı, giriş/roller, audit log, vade motoru |
| Hafta 2 | Gereklilik kütüphanesi; 5 çekirdek mevzuatın ayrıştırılması ve doğrulanması |
| Hafta 3 | Documentation: el kitabı, revizyon akışı, okundu onayı, uyum matrisi çıktısı |
| Hafta 4 | SMS: hazard raporu, triyaj, risk değerlendirmesi, risk kaydı, Risk Board |
| Hafta 5 | UAT, gerçek verilerin girilmesi (**Faz 1a tamam**) |
| Hafta 6-8 | Compliance Monitoring; Faz 1b mevzuatı; MOC, SPI; yapay zekâ eşleme önerisi |
| Hafta 9-12 | AOC denetimine hazırlık, tampon, düzeltmeler |
| Ay 4-6 | Training, FRAT, yapay zekâ asistanı ve rapor taslağı (Faz 1c) |
| Ay 6+ | Faz 2: EASA, San Marino, OTAR, IS-BAO; çapraz eşleme; ürünleşme kararı |

Takvimin asıl belirleyicileri kod yazımı değil; Yusuf'un onayları, mevzuat maddelerinin doğrulanması ve UAT süreleridir.

## 7. Riskler ve açık kararlar

| Risk / karar | Önlem |
|---|---|
| Geliştirme gecikmesi | AOC yazılıma bağlı değil; gecikmede SMS ve CM kısmı AOC sonrasına kayar |
| Tek kişiye bağımlılık | Kod GitHub'da, dokümante ve testli |
| **KVKK / veri yeri (açık karar)** | AB'de barındırma için yurt dışı aktarım şartları değerlendirilecek; gerekirse Türkiye'de barındırma seçeneği açık tutulur. Hafta 1 bitmeden karar verilmeli. |
| SHGM'nin yazılımı kabulü | UAT kayıtları ve değişmez audit log denetim öncesi sunulur |
| Mevzuat ayrıştırma hataları | Her madde bağımsız ajanla kaynağa karşı kontrol edilir; uyumsuzlar + örneklem insan incelemesinden geçer; yürürlüğe alma insan onayıdır |

## 8. Sonraki adım
Bu doküman onaylandıktan sonra Faz 1a için ayrıntılı uygulama planı (writing-plans) hazırlanacak. Her modül kendi plan ve geliştirme döngüsüyle ilerleyecek.
