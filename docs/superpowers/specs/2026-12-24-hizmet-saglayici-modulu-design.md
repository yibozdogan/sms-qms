# Hizmet Sağlayıcılar Modülü: Tasarım

**Tarih:** 2026-12-24
**Durum:** Onaylandı (24.12.2026)
**Ana sistem:** SMS-QMS (`~/sms-qms`)
**Dayanak:** P-QM-013 (ana kaynak), P-QM-007, P-QM-003, P-QM-010; F-QM-007, 008, 010, 012, 013, 021, 023; CL-QM-018, 019, 020, 021
**Ekran taslağı:** `docs/superpowers/mockups/hizmet-saglayicilar-acass-duzeni.html` (önceki taslak `hizmet-saglayicilar-taslak.html` geçersizdir)

## 1. Amaç ve kapsam

Modül; MRO, simülatör ve eğitim, yer hizmetleri, FBO ve dispatch sağlayıcılarının ilk değerlendirmesini, statüsünü, denetimlerini ve bulgularını SMS-QMS içinde yönetir. Denetim programı, kontrol formu, bulgu, düzeltici faaliyet planı (CAP), kanıt dosyası, görev ve bildirim özellikleri yeniden yazılmaz; mevcut özellikler genişletilir.

Kullanıcının üç işi vardır: onaylı listeyi görmek, denetimi planlayıp izlemek ve denetimi yapmak. Ekranlar bu işlere göre kurulur; statü, kademe ve madde numaraları arka planda çalışır.

**Kapsam dışı:**

- Ürün ve malzeme tedarikçileri (P-MM-001 ve CAME)
- P-QM-014 kapsamındaki veri ve abonelik sağlayıcıları
- Sağlayıcıların sisteme giriş yapması
- Sistemden sağlayıcıya otomatik e-posta gönderimi
- Uçuş sayısının uçuş sisteminden otomatik alınması
- Puanlama (P-QM-013'te yok)
- ACASS verisinin aktarılması

## 2. Alınan kararlar

| No | Konu | Karar (24.12.2026) |
|---|---|---|
| K1 | Ana sistem | SMS-QMS altında |
| K2 | Kademe 2'nin "Onaylı" olması | Belge kontrolü ve yazılı denetimden sonra Koşullu; hizmet başlangıcından itibaren 12 ay içinde canlı görüntülü veya yerinde denetim olumluysa Onaylı |
| K3 | Kayıtlı onay tarihinin dolması | Onay yenilenmiş ama belgesi bize ulaşmamış olabilir. Geçerlilik teyit edilip kaydedilirse hizmet sürer; teyit yoksa yeni hizmet alınmaz. Belge 10 iş gününde gelmezse askı önerilir |
| K4 | Zamanında yapılmayan denetim | Statü değişmez. Gecikme işareti ve bildirim olur, 3 ay içinde yeniden planlanır; statüye Emniyet ve Uyumluluk İzleme Direktörü karar verir |
| K5 | Askıdan çıkış | Direktör önerir, Sorumlu Müdür onaylar; statü Koşullu olur, sonraki olumlu denetimde Onaylı'ya döner |
| K6 | Süresi geçtiği için Seviye 1'e yükselen Seviye 2 | Yeni süre verilmez; gecikmiş Seviye 1 sayılır, askı önerilir, Sorumlu Müdür'e bildirilir |
| K7 | Numaralar | Yeni raporlar REP-QM-, yeni bulgular NCR- alır; iç denetim ve sağlayıcı aynı sırayı kullanır. Eski DNT ve BLG numaraları değişmez |
| K8 | Statünün görünümü | Statüler arka planda çalışır. Hizmet alınabilen firma onaylı listede görünür, alınamayan görünmez |
| K9 | Ekran düzeni | ACASS Audit Monitor'ün düzeni esas alınır; görünüm SMS-QMS'e, kurallar MMA prosedürlerine uyar. Genel bakış sadedir, grafik yoktur |

Bu dokümanda "Direktör", Emniyet ve Uyumluluk İzleme Direktörü'dür (sistemde `compliance_manager`). "SM", Sorumlu Müdür'dür (`accountable_manager`).

## 3. Temel yaklaşım

**Dört sağlayıcı sahası:** Mevcut `audit_areas` tablosuna `kind` alanı (`ic` / `saglayici`) ve dört saha eklenir:

| Saha | Hizmet türleri | Kontrol listesi | Saha sorumlusu |
|---|---|---|---|
| HS-MRO | Bakım | CL-QM-018 (25 madde) | Sürekli Uçuşa Elverişlilik Direktörü |
| HS-EGT | Simülatör, eğitim | CL-QM-019 (28 madde) | Eğitim Direktörü |
| HS-YER | Yer hizmetleri, FBO | CL-QM-020 (21 madde) | Yer İşletme ve Güvenlik Direktörü |
| HS-DSP | Dispatch | CL-QM-021 (22 madde) | Uçuş İşletme Direktörü |

Böylece saha başına tek etkin form, denetçi yetkisi ve "kendi sahasını denetleyemez" kuralları olduğu gibi çalışır.

**Ayrılması gerekenler:** Denetim aralığı ve tekrar eden bulgu, saha yerine hizmet kaydı bazında hesaplanır. Aksi hâlde bir MRO'nun denetimi bütün MRO'ları denetlenmiş gösterir, iki ayrı firmanın bulgusu da birbirinin tekrarı sayılır. Sağlayıcı sahaları iç denetim sahalarının aralık tablosunda görünmez.

**Değerlendirilen diğer yollar:** Ayrı denetim ve bulgu tabloları iki bulgu listesi doğurur; F-QM-007 ise tek liste ister. Her sağlayıcıyı ayrı saha yapmak denetçi yetkisini ve kontrol listesini her firma için tekrarlatır. İkisi de seçilmedi.

## 4. Veri modeli

### 4.1 Yeni tablolar

| Tablo | İçerik |
|---|---|
| `service_providers` | Ticari unvan, ülke, şehir, irtibat |
| `provider_services` | F-QM-010'un bir satırı: sağlayıcı, hizmet türü, saha, istasyon, kapsam, onay durumu, kademe, statü (adayda boş), sözleşme ve iç onay no, sözleşme bitişi, sözleşme için SHGM onayı gerekip gerekmediği ve onay tarihi, hizmet başlangıcı, sonraki değerlendirme, 24 ay gerekçesi |
| `provider_approvals` | Onay veya ruhsat, veren otorite, no, kapsam, geçerlilik tarihi ya da "süresiz", belge; yenilenen belge yeni satırdır |
| `provider_approval_checks` | Süresi dolan onayın geçerlilik teyidi: yöntem (otorite sitesi / yazışma), sonuç, tarih, teyit eden, kanıt |
| `provider_status_events` | Eski ve yeni statü, neden, prosedür maddesi, gerekçe, öneren, karar veren, SM onayı, bağlı denetim veya bulgu |
| `provider_reports` | P-QM-013 5.7 kapsamında esas alınan rapor: kuruluş, tarih, bulgu ve düzeltici faaliyete erişim, SHGM'ye bildirim ve itiraz durumu |
| `provider_feedback` | Olumsuz F-FO-024: tarih, istasyon, açıklama, belge, değerlendirme |
| `public_holidays` | İş günü hesabı için resmî tatiller |
| `provider_documents` | Sağlayıcı, varsa hizmet kaydı, denetim ve bulgu; tür, revizyon, belge tarihi, geçerlilik sonu, dosya, durum (güncel / eski sürüm / hatalı yükleme) |
| `aircraft` | Tescil, tip, etkin olup olmadığı. SMS-QMS'te bugün uçak kaydı yoktur |
| `aircraft_mro_assignments` | Uçak, bakım hizmet kaydı, rol (asıl / yedek), başlangıç ve bitiş tarihi, değiştiren |

Aynı firma birden çok hizmet veriyorsa her hizmet ayrı satır ve ayrı statüdür. Yer hizmetleri ve FBO'da istasyon zorunludur ve satır istasyon bazındadır.

**Belgeler:** `provider_approvals`, `provider_approval_checks`, `provider_reports` ve `provider_feedback` dosyayı kendisi tutmaz, `provider_documents` kaydına bağlanır. Aynı hizmet kaydında aynı onayın veya sözleşmenin yeni belgesi eklenince önceki belge "eski sürüm" olur. Farklı otoritelerin onayları birbirinin yerine geçmez. Belge silinmez; yanlış yüklenen belge gerekçeyle "hatalı yükleme" yapılır. Dosyalar özel depoda durur; tür ve 20 MB sınırı mevcut denetim kanıtlarıyla aynıdır. Kontrol listesi kanıtları `audit_evidence_files` tablosunda kalır.

### 4.2 Mevcut tablolardaki değişiklikler

| Tablo | Değişiklik |
|---|---|
| `audit_areas` | `kind` alanı |
| `audits` | `provider_service_id`, yöntem (yerinde / uzaktan / yazılı), amaç (ilk / periyodik / plansız / takip), plansız denetim nedeni, denetimin yapıldığı tarih, rapor onaylayan ve tarihi, iptal nedeni. Sağlayıcı sahasında hizmet kaydı zorunlu, iç sahada boştur |
| `checklist_result` | `sorulmadi` değeri (S) |
| `findings` | `provider_service_id`, `delivered_on` (teslimi teyit edilen tarih), `escalated_at`; etkinlik değerlendirmesi ayrı tabloda (`finding_effectiveness_checks`), çünkü kapanmış bulgu değiştirilemez; kaynak listesine `hizmet_saglayici` |

Eski `tedarikci` denetim türü geçmiş kayıtlar için kalır, yeni kayıtta sunulmaz. Kayıtlar silinmez; her değişiklik mevcut değişiklik geçmişine yazılır.

## 5. Statü kuralları

Sistem statüyü kendisi değiştirmez; **önerir**, nedenini ve maddesini gösterir. Ayrıca statüden bağımsız **"Yeni hizmet alınmaz"** işareti vardır. Hizmet, statü Onaylı veya Koşullu ise ve bu işaret yoksa alınabilir. **Onaylı liste bu koşulu sağlayan hizmet kayıtlarından oluşur**; elle satır eklenip çıkarılmaz.

| Durum | Sistemin yaptığı | Karar | Dayanak |
|---|---|---|---|
| Otorite onaylı kuruluşta ilk değerlendirme olumlu | Koşullu önerir; 12 ay içinde yerinde veya canlı görüntülü denetim işi açar | Direktör | P-QM-013 5.3(4), K2 |
| Onaysız kuruluşta hizmet öncesi yerinde denetim olumlu | Onaylı önerir | Direktör | 5.3(3)–(4) |
| Koşullu iken yerinde veya canlı görüntülü denetim olumlu, açık Seviye 1/2 yok | Onaylı önerir | Direktör | 5.3(4), 5.10, K5 |
| Açık Seviye 2 | Koşullu önerir | Direktör | 5.10 |
| Olumsuz F-FO-024 | Koşullu, Kademe 3'te Kullanılmaz önerir | Direktör | 5.4(4) |
| Açık Seviye 1 | Bulgu kaydedildiği an "Yeni hizmet alınmaz" işaretini koyar, Askıda önerir, SM'ye bildirir | Direktör | 5.9(5), 5.10 |
| Süresinde kapanmayan bulgu | Askıda önerir | Direktör | 5.10, K6 |
| Onayın askıya alınması, iptali, kapsam dışı kalması; erişimin reddi; ciddi emniyet olayı | Kayıt girilince işareti koyar, Askıda önerir | Direktör | 5.10 |
| Onay tarihinin dolması | Bölüm 6 | Direktör | K3 |
| Üs bakımı, planlı hat bakımı veya motor bakımı sözleşmesinin SHGM onayı yok | "Yeni hizmet alınmaz" işareti; nedeni "Sözleşme SHGM onayında". Onay tarihi girilince kalkar | Sistem | 5.5(4) |
| Zorunlu denetimin kaçması | Gecikme işareti; statü önerisi yok | Direktör | K4 |
| 90 gün askıda kalma, tekrarlayan Seviye 1, sözleşmenin bitmesi | Listeden çıkarma önerir | Direktör önerir, SM onaylar | 5.10(3) |

- Birden çok neden varsa en ağır statü önerilir, nedenlerin tümü gösterilir.
- Direktör öneriyi kabul eder veya gerekçeyle reddeder. Reddedilen öneri yeni bir neden oluşana kadar tekrarlanmaz.
- Askıya alma aynı gün SM'ye ve sahanın direktörüne bildirilir.
- **Askıdan olağan çıkış:** Bütün askı nedenleri kalkınca Direktör önerir, SM onaylar, statü Koşullu olur. İki işlemi aynı kişi yapamaz.
- **İstisnai çıkış:** Neden sürerken SM, risk değerlendirmesine dayanan yazılı gerekçeyle askıyı kaldırabilir veya geçici önlem koyabilir (5.10(2)). Statü Koşullu olur, gerekçe ve belge zorunludur. Bu karar o nedenin "Yeni hizmet alınmaz" işaretini de kaldırır; firma onaylı listede "Geçici önlemle" notuyla görünür.
- Listeden çıkarılan kuruluş için yeni ilk değerlendirme açılır; eski kayıt geçmişte kalır.
- İlk değerlendirmesi olumsuz biten aday, gerekçesiyle Firmalar ekranında kalır; yeniden değerlendirilecekse yeni ilk değerlendirme açılır.
- Bir neden kalkınca yalnız o nedenin işareti kalkar; başka neden sürüyorsa firma listeye dönmez.

## 6. Onay süresi

1. Kayıtlı tarihe 90, 60 ve 30 gün kala Direktör'e ve sahanın direktörüne hatırlatma gider.
2. Tarih dolunca kayıt **"Güncel belge bekleniyor"** olur ve "Yeni hizmet alınmaz" işareti konur. Statü değişmez.
3. Direktör geçerliliği otorite sitesinden veya yazışmayla teyit edip kanıtını eklerse işaret kalkar; belge bekleme süresi devam eder.
4. Süre, kayıtlı geçerlilik tarihinden sonraki ilk iş günü başlar ve 10 iş günüdür. Yeni belge kaydedilince süreç kapanır. Belge gelmezse, teyit yapılmış olsa da Askıda önerilir.
5. Teyit sonucunda onayın geçersiz olduğu anlaşılırsa 10 iş günü beklenmez; Askıda hemen önerilir.

## 7. Denetim kuralları

**Yöntem denetimi:** Uygun olmayan yöntem seçilemez ve nedeni ekranda yazar.

| Denetim | Yazılı | Uzaktan veya yerinde |
|---|---|---|
| İlk değerlendirme, otorite onaylı | Olur | Olur |
| İlk değerlendirme, onaysız | Olmaz | Hizmet başlamadan zorunlu |
| Koşullu'dan Onaylı'ya geçiş | Olmaz | Zorunlu |
| Periyodik, otorite onaylı | Dört koşul sağlanıyorsa olur | Olur |
| Periyodik, onaysız | Olmaz | Yılda bir zorunlu |

Dört koşul: kuruluş otorite onaylı, son denetimde Seviye 1 yok, açık bulgu yok, önceki periyodik denetim yazılı değil. P-QM-013'te canlı görüntülü denetim yerinde denetim yerine geçer.

**Aralık:** Yapılan denetim tarihinden itibaren 12 ay. 24 aya uzatma için son denetimde Seviye 1 olmaması, açık bulgu bulunmaması, riskin düşük olması, gerekçe ve SM bilgisi gerekir. Onaysız kuruluşta uzatma yoktur. 24 ay aşılırsa SM'ye ayrıca "mevzuat sınırı aşıldı" bildirimi gider; K4 gereği statü yine değişmez.

**Planlama:**

- Periyodik denetim son tarihten sonraya planlanamaz. Bir hizmet kaydında aynı anda tek periyodik denetim planlı olabilir.
- Yapılamayan denetim, ilk planlanan tarihten itibaren en geç 3 ay içine ve gerekçeyle yeniden planlanır (P-QM-007 5.3(6)). Son tarih daha önceyse ve geçmemişse o tarih geçerlidir.
- 3 ay da geçmişse planlama engellenmez; gerekçe zorunlu olur, gecikme işareti kalır ve SM'ye bildirilir.
- Denetim, planlanan günde başlatılır. Başka gün yapılacaksa önce tarih değiştirilir.
- İptal nedeni yalnız şunlardan biridir: sözleşmenin iptali, sürecin durdurulması veya kaldırılması, mücbir sebep (P-QM-007 5.3(6)). Açıklama zorunludur, kayıt silinmez.

**Rapora dayanma:** Bulgu ve düzeltici faaliyete erişim yoksa rapor seçilemez. SHGM itiraz ederse denetim işi açılır.

**Kontrol listesi:** Sonuçlar U, UD, UY ve S'dir. UY ve S için gerekçe zorunludur; S uygun sayılmaz ve raporda ayrıca listelenir. U için kanıt zorunlu değildir; raporda kanıtsız "Uygun" maddelerin sayısı yazar. Sonuç elle seçilmez, yanıtlardan ve bulgulardan çıkar. Denetim bitirilince her UD için bir NCR açılır; eksik madde varsa denetim bitirilemez. Ciddi durumda denetçi denetimin bitmesini beklemez: maddedeki "Seviye 1'i hemen bildir" düğmesi NCR'ı açar, işareti koyar ve Direktör ile SM'ye bildirir (5.8(4), 5.9(5)). Gözlem, denetime bağlı ayrı kayıt olarak eklenir.

**Yazılı denetim:** Doldurulmuş F-QM-012 kanıt olarak yüklenir; denetçi ilgili kontrol listesini belgelerle değerlendirir. Uzaktan doğrulanamayan maddeler gerekçeli S olur.

**Rapor:** Denetçi, denetim tarihinden sonraki 5 iş günü içinde raporu onaya gönderir. Direktör onaylar veya gerekçeyle iade eder. Denetçi Direktör'ün kendisiyse onay adımı aynı kişide birleşir ve raporda açıkça görünür. Rapordaki her değerlendirme kayıtlı yanıt, kanıt veya denetçinin yazdığı metinden gelir; sistem olumlu cümle üretmez. Onaylanan rapor değişmez ve Belgeler'e kendiliğinden eklenir; düzeltme yeni revizyon olarak onaylanır.

**Kademe:** MRO, simülatör, eğitim ve dispatch Kademe 1'dir. Yer İşletme ve Güvenlik Direktörü, 12 ayda 4 uçuşa ulaşan istasyonu elle bildirir; sistem Kademe 2 değerlendirme işi açar. Kademe 3 listeye yalnız "Kullanılmaz" statüsüyle girer.

## 8. Bulgu kuralları

İlk dört kural iç denetim bulgularını da kapsar; çünkü bugünkü kod P-QM-007'den ayrılıyor.

| Kural | Bugün | Yeni |
|---|---|---|
| Ek süre | Seviye 1'e de verilebiliyor, tekrarlanabiliyor, karar gününden itibaren tam seviye süresi kadar uzayabiliyor | Seviye 1'e verilmez. Seviye 2'ye bir kez, süre dolmadan yapılan yazılı taleple, kabul edilmiş CAP varsa ve ilk sürenin en fazla yarısı kadar verilir. Süre verilmiş gözlemde aynı kural uygulanır |
| Süresi geçen Seviye 2 | SM'ye haftalık bildirim; seviye aynı kalıyor | Son günün ertesi günü Seviye 1'e yükselir, yeni süre verilmez, SM'ye hemen bildirilir |
| Etkinlik | Kapatmayla birlikte | Kapatmadan sonra ayrı iş: Seviye 1'de 3 ay sonra, Seviye 2'de sonraki planlı denetimde ve en geç 12 ay içinde. Etkisizse önceki kayda bağlı yeni NCR açılır |
| Numara | DNT- ve BLG- | REP-QM-[Yıl]-[Sıra] ve NCR-[Yıl]-[Sıra]; sıra her yıl 1'den başlar, en az iki hanelidir |
| Tebliğ (yalnız sağlayıcı) | Kayıt anı | Sağlayıcının teslim aldığının teyit edildiği tarih; süre ertesi gün başlar |
| Tekrar (yalnız sağlayıcı) | Saha ve madde | Hizmet kaydı ve madde |

- SHGM ve diğer dış denetim bulguları otomatik yükseltilmez; bu bulgularda denetleyen kuruluşun seviye ve süresi geçerlidir (P-QM-007 5.9(4)).
- Son gün gelmeden karar verilmemiş ek süre talebi yükseltmeyi durdurmaz. Direktör'e 7 gün kala ve son gün hatırlatma gider.
- Teslim teyidi beklenen bulguda süre başlamaz, ancak Seviye 1 işareti ve SM bildirimi hemen çalışır. 3 iş gününde teyit yoksa Direktör uyarılır.
- Sağlayıcı bulgusunun sahibi sahanın direktörüdür. Kök neden ve planı sağlayıcı hazırlar; saha direktörü veya Direktör sisteme girer ve sağlayıcının belgesini ekler.
- MMA'nın kendi sürecinden doğan eksiklik için bağlı bir iç NCR açılabilir (5.9(4)).
- REP-QM numarası denetim planlanırken verilir. İptal edilen denetimin numarası yeniden kullanılmaz.

**Süre örneği (kabul testi):** Tebliğ 01.03.2027 ise Seviye 1 son günü 11.03.2027, Seviye 2 son günü 30.05.2027, en geç ek süre 14.07.2027'dir.

**Geçiş:** Yükseltme açılmadan önce süresi geçmiş mevcut Seviye 2 bulguları listelenir. Direktör listeyi gözden geçirip özelliği açar; geçmiş bulgular habersiz yükselmez.

## 9. Ekranlar

SMS-QMS menüsüne tek madde eklenir: **Hizmet sağlayıcılar**. Modülün kendi menüsünde sekiz ekran vardır.

| Ekran | Adres | İçerik |
|---|---|---|
| Genel bakış | `/saglayicilar` | Kullanıcının kararını bekleyenler; dört sayı (onaylı firma, hizmet alınmayan, açık bulgu, planlı denetim); onaylı MRO'su olmayan uçaklar; önümüzdeki 90 gün: denetim, onay, sözleşme ve bulgu son günleri. Gecikenler en üsttedir |
| Onaylı liste | `/saglayicilar/onayli` | Yalnız hizmet alınabilen kayıtlar: firma, hizmet, ülke ve istasyon, otorite ve geçerlilik, sözleşme bitişi, son ve sonraki denetim, uçaklar |
| Denetim takvimi | `/saglayicilar/takvim` | Seçilen yıl için firma × 12 ay, denetimin son günü işaretli; altında yapılacak denetimler ve henüz planlanmayanlar; planlama formu |
| Denetimler | `/saglayicilar/denetimler` | Bütün sağlayıcı denetimleri; arama, hizmet ve durum süzgeci, rapor |
| Bulgular | `/saglayicilar/bulgular` | Sağlayıcı bulguları: kalan gün, teslim teyidi, kök neden, düzeltici faaliyet, kanıt, kapatma, etkinlik tarihi |
| Uçak ve MRO | `/saglayicilar/ucaklar` | Uçak başına asıl ve yedek MRO, kapsanma durumu |
| Belgeler | `/saglayicilar/belgeler` | Bütün sağlayıcı belgeleri; hizmet ve tür süzgeci, eski sürümleri gösterme |
| Firmalar | `/saglayicilar/firmalar` | Adaylar ve hizmet alınmayanlar dahil bütün kayıtlar, durumun nedeni, yeni firma |

**Firma sayfası** (`/saglayicilar/firmalar/[id]`): karar bekliyorsa üstte tek karar kutusu; altında Genel, Denetimler, Bulgular, Belgeler ve Statü geçmişi sekmeleri. Onay teyitleri, F-FO-024 bildirimleri ve esas alınan raporlar Genel sekmesindedir.

**Kayıtlar tektir:** Sağlayıcı denetimi ve bulgusu mevcut tablolarda durur. Denetim mevcut `/denetim/[id]`, rapor `/denetim/[id]/rapor` sayfasında açılır; bu sayfalar sağlayıcı bilgisi, yöntem ve rapor onayıyla genişler. Mevcut `/denetim` ve `/bulgular` listeleri sağlayıcı kayıtlarını da kaynak süzgeciyle gösterir; F-QM-007'nin tek liste şartı böyle korunur.

**Statünün görünümü (K8):**

- Listelerde üç durum yazılır: "Onaylı listede", "Aday", "Hizmet alınmaz". Son ikisinin nedeni yanında görünür.
- Onaylı, Koşullu ve Askıda gibi F-QM-010 statüleri yalnız firma sayfasında ve F-QM-010 çıktısında yer alır.
- Madde 9(5) kapsamında raporu esas alınan firmada denetim sütununda "Rapor esas alınır" yazar.
- Karar kutusu soru sorar: "Onaylı listeye alınsın mı?", "Askıya alınsın mı?", "Askıdan çıksın mı?", "Onay hâlâ geçerli mi?". Dayanak madde kutunun altında küçük yazıyla durur.

**Denetimi yapma:** Kontrol listesinin bütün maddeleri tek sayfada, bölümlere ayrılmış olarak görünür. Her maddede dört yanıt düğmesi, not ve dosya alanı vardır. Yanıt verildikçe kaydedilir; denetçi çıkıp kaldığı yerden sürdürebilir. Tamamlanan madde sayısı ekranda sabit kalır; "Denetimi bitir" eksik maddeleri numarasıyla gösterir ve ilkine götürür.

**Uçak ve MRO:**

- Yalnız onaylı listedeki bakım kayıtları seçilebilir. Asıl ve yedek aynı kayıt olamaz.
- Seçili MRO sonradan listeden düşerse eşleşme silinmez; uçak "Onaylı MRO yok" olur ve Genel bakış'ta görünür. Yedek MRO kendiliğinden asıl olmaz; değişikliği yetkili kişi yapar.
- Ekran üs, hat ve motor bakımını ayırmaz. "Kapsanıyor" ifadesi yalnız asıl MRO'nun onaylı listede olduğunu gösterir; CAME Madde 5.4 listesinin yerine geçmez.

**Tasarım ilkeleri:** SMS-QMS'in yazı tipi, renkleri ve bileşenleri kullanılır; ACASS'ın renkleri ve koyu menüsü alınmaz. Durum renkle birlikte yazıyla gösterilir. Telefonda tablolar kart listesine dönüşür, takvim kendi içinde yana kayar. Metin kontrastı en az 4,5:1'dir ve bütün işlemler klavyeyle yapılabilir.

**ACASS'tan alınmayanlar:** onaylı listede bütün firmaların görünmesi, denetim sonucunun elle seçilmesi, plan tablosunda serbest düzenleme, denetim silme, grafikler, dosyayla içe ve dışa veri aktarma.

**Taslaktan farklar:** Taslakta olmayıp yapılacak olanlar: "Seviye 1'i hemen bildir" düğmesi, iptal nedeni listesi, sözleşmenin SHGM onayı, 90 günlük listede sözleşme bitişi, saha direktörü görünümü, 26 sütunlu F-QM-010 çıktısı ve gerçek dosya yükleme.

**Çıktılar:** F-QM-013 ve F-QM-008 yazdırılabilir sayfa (tarayıcıdan PDF), F-QM-010 yazdırılabilir sayfa (A3 yatay) ve CSV olur. F-QM-010 çıktısı ekrandaki sade liste değil, formun 26 sütunudur; statüler ve askıdaki kayıtlar dahildir. Bu çıktıyı Direktör, SM ve kendi sahası için saha direktörü alır. Boş F-QM-012 indirilebilir. Çıktılar imza alanı içerir; sistem "e-imzalı" ifadesi kullanmaz.

## 10. Yetkiler

| Rol | Yapabildiği |
|---|---|
| Direktör | Bütün ekranlar ve kayıtlar; planlama, belge ekleme, statü kararı, rapor onayı, ek süre, bulgu kapatma, askıdan çıkış önerisi |
| Sorumlu Müdür | Bütün ekranları görme; askıdan çıkışı ve listeden çıkarmayı onaylama; istisnai kaldırma |
| Saha direktörü | Kendi sahasındaki sağlayıcıları görme; yeni sağlayıcı bildirme; sözleşme bilgisi ve belgesi, CAP ve ek süre talebi girme. Sürekli Uçuşa Elverişlilik Direktörü ayrıca uçak ve MRO eşleşmesini değiştirir (Direktör de değiştirebilir) |
| Baş denetçi | Atandığı denetimin formu, kanıtı, bulgusu ve raporu |
| Diğer personel | Yalnız onaylı liste: firma, hizmet, ülke ve istasyon, otorite ve geçerlilik. Statü, sözleşme, denetim ve bulgu bilgisi görünmez |

Kurallar veritabanında zorlanır; ekran yalnız erken uyarı verir. Mevcut iki adımlı giriş ve etkin kullanıcı koşulları yeni tablolara da uygulanır. Dosyalar özel depoda tutulur ve bağlı olduğu kaydı görebilen kişiye açılır.

## 11. Hata durumları

- Kural ihlali kaydedilmez; mesaj nedeni ve maddeyi söyler.
- Günlük tarama aynı gün ikinci kez çalışırsa ikinci bildirim veya öneri oluşmaz.
- Tarama bir gün çalışmazsa sonraki çalışmada tarihleri baştan hesaplar.
- İki kişi aynı statü önerisine aynı anda karar verirse ilk karar geçerlidir, ikinci kişi uyarılır.
- Belge yüklemesi yarıda kalırsa belge kaydı oluşmaz.
- Uçağa MRO seçilirken kayıt o anda listeden düşmüşse seçim kaydedilmez ve nedeni gösterilir.
- Tatil takvimi girilmemiş yılda iş günü yalnız hafta sonuna göre hesaplanır ve ekranda uyarı çıkar.

## 12. Uygulama sırası

Her paket ayrı plan, ayrı PR ve ayrı kabul testidir.

1. **Bulgu kuralları:** ek süre, yükseltme, etkinlik, numaralar. ⚠ Çalışan modülü değiştirir; geçiş listesi bu paketin parçasıdır.
2. **Sağlayıcı kaydı:** dört saha, tablolar, modül menüsü, Onaylı liste, Firmalar, firma sayfası, Belgeler, onay süresi, elle statü kararı, F-QM-010 çıktısı.
3. **Denetim bağlantısı:** Denetim takvimi, Denetimler ve Bulgular ekranları; yöntem ve aralık kuralları, S sonucu, rapor onayı, teslim teyidi, F-QM-013 ve F-QM-008 çıktıları. ⚠ `audits` ve `findings` kurallarına dokunur.
4. **Kontrol listeleri:** CL-QM-018–021'in soru bankasına yüklenmesi. Açık `ops1-soru-bankasi` dalı önce sonuçlandırılır.
5. **Statü önerileri ve Genel bakış:** öneri kuralları, bildirimler, 90 günlük liste.
6. **Uçak ve MRO:** uçak kaydı, eşleşme, Genel bakış uyarısı; bütün modülün uçtan uca kabul testi.

Genel bakış 5. pakette geldiği için o zamana kadar modül Onaylı liste ile açılır.

## 13. Test

- **Veritabanı (pgTAP):** Bölüm 5–9'daki her kural için izin verilen ve reddedilen birer durum; süre örneği; yetkiler; iç denetim aralığının sağlayıcı denetiminden etkilenmediği; mevcut testlerin tamamı.
- **Birim (Vitest):** iş günü, yöntem uygunluğu, etiketler, çıktılar.
- **Kabul senaryoları:** (1) MRO'nun ilk değerlendirmeden Onaylı'ya geçmesi, (2) Seviye 1 ve askıdan SM onayıyla çıkış, (3) onay tarihi dolup belgenin 6. iş gününde gelmesi, (4) Seviye 2'nin yükselmesi, (5) Kademe 2 FBO'nun canlı görüntülü denetimi, (6) onaysız dispatch sağlayıcısında yazılı denetimin reddi, (7) asıl MRO askıya alınınca uçağın "Onaylı MRO yok" olması, (8) SHGM onayı girilmeyen bakım sözleşmesinde firmanın onaylı listede görünmemesi, (9) diğer personelin yalnız onaylı listeye ulaşabilmesi.

## 14. Prosedürde yapılacak değişiklikler

Yazılım bu kuralları uygulamaya başlamadan önce ilgili değişiklik yayımlanmalıdır.

| Madde | Değişiklik | Karar |
|---|---|---|
| P-QM-013 5.4, Kademe 2 satırı | "Hizmet başlangıcından itibaren 12 ay içinde canlı görüntü bağlantısıyla veya yerinde denetim yapılır" eklenir; "Yerinde denetim yalnız 5.6(5)'teki durumlarda" ifadesi çıkarılır | K2 |
| P-QM-013 5.10 | Onay tarihi dolduğunda geçerlilik teyidi, 10 iş günü ve askı önerisi eklenir | K3 |
| P-QM-013 5.6 | Yapılamayan denetimin statüyü kendiliğinden değiştirmediği, kararın Direktör'de olduğu yazılır | K4 |
| P-QM-013 5.10(2) | Olağan askıdan çıkış: Direktör önerisi, SM onayı, Koşullu statü | K5 |
| P-QM-007 5.10(4) | Yükselen bulguya yeni süre verilmediği yazılır | K6 |

NCR- ön eki için P-QM-007 5.8(3)'teki "her yıl 1'den başlayan sıra numarası" yeterlidir; istenirse biçim de yazılabilir.

## 15. Başlamadan önce gerekenler

- CL-QM-018–021 kaynak dosyalarında `durum: "Taslak"` yazıyor. Listeler sisteme pasif yüklenir; Direktör yürürlük onayını teyit edince etkinleştirir.
- Dört sahanın direktörlerinin ve denetçilerin sistemde kullanıcı hesabı bulunmalıdır.
- Uçakların tescil ve tipleri ile asıl ve yedek MRO bilgisi Sürekli Uçuşa Elverişlilik Direktörü'nden alınır.
- Onay sonrasında bu doküman `sms-qms` deposunun `docs/superpowers/specs` klasörüne de konur.
