# Compliance Monitoring Modülü: Tasarım Önerisi

**Tarih:** 2026-12-17
**Durum:** Onaylandı (17.12.2026); PR 1 (#31) ve PR 2 (#32) birleşti, PR 3 uyum matrisi bağlantısı ve çıktılar
**Dayanak:** Kapsam dokümanı §3.5 ve §4.1; SHT-UYUMLULUK İZLEME Rev.00 (Madde 7, 9, 10); SHT-DENETİM Değ.06 (Madde 10, 11)

## 1. Amaç

Uyumluluk izleme programını (yıllık denetim planı, denetimler, kontrol formları, bulgular, CAP) yazılımda kayıt ve kanıt olarak tutmak. Gereklilik kütüphanesindeki maddelere bağlanır; böylece uyum matrisi "el kitabında karşılanıyor mu" sorusunun yanında "denetlendi mi, açık bulgu var mı" sorusunu da yanıtlar.

## 2. Mevzuattan gelen iş kuralları (veritabanında zorlanır)

| Kural | Kaynak |
|---|---|
| Denetim planı en az 12 aylık dönemi kapsar, sorumlu müdür bilgisi dahilinde onaylanır | SHT-UYUMLULUK İZLEME 9(2) |
| Planlanıp yapılamayan denetim en geç 3 ay içinde yeniden planlanır; süresiz erteleme/iptal yalnız gerekçeyle | 9(4) |
| Plan revizyonu SHGM'ye 3 aylık periyotlarla bildirilir (vade motorunda "otorite raporu") | 9(4) |
| Her denetim sahası en geç 24 ayda bir denetlenir; aşılacaksa uyarı | 9(5) |
| Denetçi kendi idari sorumluluğundaki sahayı denetleyemez | 9(7) |
| Denetçi yalnız yetkili olduğu sahalarda atanabilir | 9(8) |
| Kontrol formu soruları mevzuat maddelerine bağlıdır | 9(10), kapsam §3.5 |
| Bulgu seviyeleri: Seviye 1, Seviye 2, Gözlem | SHT-DENETİM 10(1) |
| Azami kapatma süresi: Seviye 1 en çok 10 gün, Seviye 2 en çok 90 gün, Gözlem süresiz (varsayılan; tablo üzerinden ayarlanabilir) | SHT-DENETİM 11(1), 12(3) |
| Ek süre yalnız gerekçeli ve uyum yöneticisi onaylı; yeni vade seviyenin azami süresini aşamaz | 9(15), SHT-DENETİM 12(3) |
| Süresinde kapanmayan bulgu sorumlu müdüre eskale edilir ve yönetim değerlendirmesi listesine düşer | 9(16) |
| CAP: kök neden, düzeltme, düzeltici ve önleyici faaliyet; etkinlik doğrulaması olmadan bulgu kapanmaz | 9(17), kapsam §3.5 |
| Tekrarlayan bulgu: aynı maddeye ve sahaya ait önceki bulgu (24 ay) otomatik bağlanır | kapsam §3.5, SHT-DENETİM 10(4) |
| Kayıtlar silinmez; tüm değişiklikler audit log'da | 9(18), kapsam §1 kural 3 |

## 3. Veri modeli

```
denetim_sahasi (kod, ad, sorumlu yönetici, azami aralık 24 ay)
denetci_yetkisi (denetçi ↔ saha)
denetim_programi (dönem başı/sonu ≥ 12 ay, durum: taslak → onaylı, onaylayan sorumlu müdür)
  └─ denetim (saha, tür: planlı/plansız/takip/tedarikçi, planlanan tarih, baş denetçi,
              durum: planlandı → duyuruldu → yürütülüyor → raporlandı → kapandı | ertelendi | iptal)
       └─ kontrol formu satırı (madde ↔ soru, sonuç: uygun / uygunsuz / uygulanmaz / gözlem, kanıt notu)
            └─ bulgu (seviye, madde, saha, sorumlu, tebliğ tarihi = sunucu, vade = tebliğ + azami süre,
                      tekrar_eden → önceki bulgu, durum: açık → CAP bekliyor → CAP onaylı → doğrulama → kapandı)
                 ├─ CAP (kök neden, düzeltme, düzeltici, önleyici, sorumlu, hedef tarih, onay)
                 └─ ek süre talebi (gerekçe, istenen tarih, karar, karar veren)
kontrol_formu_sablonu (saha başına; sorular madde kimliğine bağlı)
```

Bulgu denetim olmadan da açılabilir (uygunsuzluk raporu, 9(14)); bu durumda kaynak "uygunsuzluk raporu" olur.

Vade motoru bağlantıları: bulgu vadesi → `due_items` (kind `cap`, sahibi birim yöneticisi); plan revizyonu bildirimi → `authority_report`; 24 ay sınırına 60 gün kala saha uyarısı. Mevcut 7 gün / vade günü / gecikme e-postaları ve üst yöneticiye eskalasyon olduğu gibi çalışır.

Yetki: uyum yöneticisi ve admin program, saha, form ve bulgu yönetir; sorumlu müdür programı onaylar ve her şeyi görür; birim yöneticisi kendi bulgusunun CAP'ini ve ek süre talebini yazar; denetçi yalnız atandığı denetimin formunu doldurur ve bulgu açar.

## 4. Ekranlar

- **/denetim**: yıllık program ve takvim; saha bazında son denetim tarihi ve 24 ay uyarısı.
- **/denetim/[id]**: kontrol formu yürütme; uygunsuz satırdan tek tıkla bulgu.
- **/bulgular**: seviye, saha, durum ve vade durumuna göre liste; pano sayıları bu listeyle aynı sorgudan gelir.
- **/bulgular/[id]**: CAP, ek süre, etkinlik doğrulaması, kapatma; tekrar eden bulgu bağlantısı.
- **/uyum** eklentisi: madde ayrıntısında son denetim ve açık bulgu sayısı; "açık bulgusu olan maddeler" süzgeci.

## 5. Teslim sırası (3 PR)

1. **Bulgu ve CAP çekirdeği:** sahalar, bulgular, seviye vade kuralları, ek süre, CAP, etkinlik doğrulaması, tekrar tespiti, vade motoru bağlantısı, /bulgular ekranları. Denetim olmadan da (uygunsuzluk raporu olarak) kullanılabilir.
2. **Program, denetim ve kontrol formu:** program onayı, denetçi yetkisi ve bağımsızlık kuralı, 3 ay yeniden planlama, 24 ay kuralı, madde bağlı form şablonları, /denetim ekranları, plan revizyonu otorite raporu.
3. **Uyum matrisi bağlantısı ve çıktılar:** /uyum'da denetim/bulgu bilgisi, bulgu listesi ve denetim raporu Excel/PDF çıktısı.

Her PR pgTAP (veritabanı kuralları) ve Vitest testleriyle gelir; modül sonunda UAT senaryoları `docs/uat/` altına yazılır.

## 6. Kapsam dışı (bu modülde)

Yönetim değerlendirme toplantıları (Madde 10) ve denetçi eğitim kayıtları (Madde 11) Training ve SMS toplantı modülleriyle birlikte Faz 1b/1c'de ele alınır. Yapay zekâ ile kontrol formu sorusu önerisi Faz 1b'deki eşleme önerisiyle birlikte gelir.

## 7. Onay bekleyen kararlar

1. Seviye süreleri SHT-DENETİM'deki SHGM azami sürelerini (10 / 90 gün) mi kullansın, yoksa CMM'de daha kısa iç süreler mi tanımlanacak?
2. Teslim sırası (önce bulgu/CAP) uygun mu?
