# UAT: Plan 2 Gereklilik Kütüphanesi

**Uygulayan:** ______  **Tarih:** ______  **Sürüm (git commit):** ______  **Ortam (yerel / staging):** ______

İş eylemleri uygulamada, ilgili kullanıcının kendi oturumuyla yapılır. SQL Editor yalnızca hazırlık ve
doğrulama içindir; `postgres` rolüyle çalıştığı için RLS'i atlar ve madde doğrulayamaz.

Kapsam notu: bu sürümde 4 çekirdek SHGM mevzuatı yüklüdür (SHY-SMS, SHT-SMS, SHT-UYUMLULUK İZLEME, SHY-6A; toplam 217 madde).
SHT-OPS (Değ. 22.09.2026, 1158 madde, örneklem 116) de aynı döngüyle yüklenir; senaryolar onun için de geçerlidir.

## Hazırlık

0. Kodu ve veritabanını güncelleyin (Plan 2 yeni tablolar ve paketler getirir):

```
git pull
npm install
npx supabase migration up   # yerel: yeni migration'ları uygular, mevcut verileri ve hesapları korur
# barındırılan Supabase: npx supabase db push
```

`regulation_revision_stats ... schema cache` hatası bu adımın atlandığını gösterir.

1. Plan 1 UAT hesapları hazır olmalı (`yonetici@ornek.local`, `pilot@ornek.local`).
2. Yöneticiye uyum yöneticisi rolü ekleyin (SQL Editor):

```sql
insert into public.user_roles (user_id, role)
select id, 'compliance_manager'::app_role from public.profiles where email = 'yonetici@ornek.local'
on conflict do nothing;
```

3. Terminalde örnek ve çekirdek mevzuatı yükleyin ve ajan kontrol sonuçlarını kaydedin:

```
npm run import:regulation -- regulations/fixtures/ornek-talimat-rev0.json
npm run record:ai-check -- regulations/fixtures/ornek-talimat-rev0.ai-check.json
for f in regulations/data/shgm/*/*.json; do case "$f" in *.ai-check.json|*.second-check.json|*.applicability.json) ;; *) npm run import:regulation -- "$f";; esac; done
for f in regulations/data/shgm/*/*.ai-check.json; do npm run record:ai-check -- "$f"; done
for f in regulations/data/shgm/*/*.second-check.json; do npm run record:second-check -- "$f"; done
for f in regulations/data/shgm/*/*.applicability.json; do npm run record:applicability -- "$f"; done
```

Örneklem maddeleri insan yerine ikinci bir bağımsız ajanla kontrol edilir; insan yalnızca revizyonu yürürlüğe alır (ikinci ajan uyumsuz bulursa madde insana kalır).

Kontrol dosyaları `content_sha256` ile kontrol edilen metne bağlıdır; `record:ai-check` metin farklıysa reddeder. Mevzuat JSON'u değişir ve doğrulama ajanı yeniden çalıştırılırsa, `record`tan önce damgalayın: `npm run stamp:ai-check -- <dosya.ai-check.json> <mevzuat.json>`.

## Senaryolar

| # | Senaryo | Beklenen | Sonuç (Geçti/Kaldı) | Not | Kanıt |
|---|---|---|---|---|---|
| 1 | Yönetici olarak üst menüden **Mevzuat** | 6 satır (SHT-ORNEK + 5 mevzuat), hepsi Taslak; "Ajan bekliyor" 0; "İnceleme bekliyor" SHT-ORNEK için 4 (ikinci ajan dosyası yok), diğer mevzuatlarda 0 (örneklem ikinci ajanca kapatıldı); "2. ajan kontrolü" kartı örneklem sayısını gösterir | | | |
| 2 | SHT-ORNEK satırına tıkla | 4 madde; `Madde 2(1)` girintili; Madde 3 "Ajan: uyumsuz" ve ajan notu görünür; İnceleme bekliyor 4; "Yürürlüğe al" pasif ve "Önce incelemedeki 4 madde doğrulanmalı veya reddedilmeli." ipucu görünür | | | |
| 3 | SQL Editor: `update requirements set verification = 'verified' where verification = 'unverified';` | "Madde yalnızca oturum açmış bir kişi tarafından doğrulanabilir" hatası | | | |
| 4 | Madde 3'ü gerekçesiz **Reddet** | "Ret için gerekçe yazın." | | | |
| 5 | Madde 3'ü gerekçeyle reddet, diğer üçünü **Doğrula** | Sayaçlar: İnceleme bekliyor 0, Kabul edildi 3, Reddedildi 1; "Yürürlüğe al" etkinleşir (kabul edilmiş madde yoksa düğme pasif kalır ve "Kabul edilmiş madde yok." yazar) | | | |
| 6 | SQL Editor: `select ref, ai_check, needs_human_review, verification, verified_by = (select id from profiles where email='yonetici@ornek.local') as ben from requirements r join regulation_revisions v on v.id = r.revision_id join regulations g on g.id = v.regulation_id where g.code = 'SHT-ORNEK' order by sort_order;` | Ajan sonuçları dosyayla aynı; incelenen satırlarda `ben = true` | | | |
| 7 | Madde 1 için uygulanabilirlik "Uygulanmaz", gerekçesiz Kaydet | "Uygulanmaz kararı için gerekçe yazın." | | | |
| 8 | Gerekçe yazıp kaydet; Madde 2'yi "Uygulanır" yap | Rozetler değişir; listede Uygulanır 1 | | | |
| 9 | **Yürürlüğe al** | Durum "Yürürlükte"; doğrulama düğmeleri kaybolur; uygulanabilirlik formu kalır | | | |
| 10 | SQL Editor: `update requirements set body = 'x' where ref = 'Madde 1' and revision_id = (select id from regulation_revisions where label = 'Rev.0' and regulation_id = (select id from regulations where code = 'SHT-ORNEK'));` | "Yürürlükteki veya eski revizyonun madde metni değiştirilemez" | | | |
| 11 | Terminal: `npm run import:regulation -- regulations/fixtures/ornek-talimat-rev1.json` | "4 madde yüklendi: 1 yeni, 1 değişmiş, 2 aynı"; "bulunmayan maddeler: Madde 3" | | | |
| 12 | Rev.1 sayfası | Rozetler: Madde 1 Aynı, Madde 2 Değişti, Madde 2(1) Aynı, Madde 4 Yeni; "Ajan bekliyor 4"; "Yürürlüğe al" pasif ve "4 madde ajan kontrolü bekliyor." ipucu görünür | | | |
| 13 | Terminal: `npm run record:ai-check -- regulations/fixtures/ornek-talimat-rev1.ai-check.json` | "4 uyumlu, 0 uyumsuz; örneklem 3"; sayfada İnceleme bekliyor 3 | | | |
| 14 | Örneklemdeki 3 maddeyi doğrula, **Yürürlüğe al** | Örneklem dışındaki madde doğrulanmadan kabul sayılır; listede SHT-ORNEK Rev.1 (Yürürlükte), Rev.0 listede yok | | | |
| 15 | **Görevlerim** | "SHT-ORNEK Rev.1 yürürlüğe alındı: …" işi; vade = Rev.1 yürürlük tarihi veya bugün + 14 (hangisi geç ise) | | | |
| 16 | Rev.1 sayfasında **İncelemeyi tamamla** | Düğme kaybolur; Görevlerim'den iş düşer | | | |
| 17 | Pilot olarak (gizli pencere) **Mevzuat** | Liste ve maddeler görünür; hiçbir düzenleme düğmesi/formu yok | | | |
| 18 | Pilot olarak **Çıkış** | /login sayfasına döner; /mevzuat adresi tekrar /login'e yönlendirir | | | |
| 19 | Her gerçek mevzuatta (SHT-OPS dahil) "2. ajan kontrolü" kartını ve 2. ajan rozetlerini gör, sonra **Yürürlüğe al** | İnceleme bekliyor 0 olduğu için düğme etkin; 5 mevzuat Yürürlükte. İkinci ajan bir maddeyi uyumsuz bulsaydı o madde "İnceleme bekliyor"da kalır ve insan kararı gerekirdi | | | |
| 20 | Uygulanabilirlik önerisi yüklü bir revizyonda (`record:applicability` çalıştırılmış) sayfayı aç | "Uygulanabilirlik önerileri" paneli bölüm başına "öneri bekleyen: X; uygulanır Y / uygulanmaz Z" gösterir; maddelerde "Öneri: uygulanır/uygulanmaz" rozeti ve gerekçe görünür; "Öneri bekliyor" kartı sayıyla uyuşur | | | |
| 21 | "Uygulanmaz önerilen" süzgecini aç, bir maddeyi elle **Uygulanır** yapıp Kaydet | Liste yalnız uygulanmaz önerilen, karar bekleyen maddeleri gösterir; elle verilen karar kaydedilir, madde süzgeçten ve panel sayısından düşer | | | |
| 22 | Bir bölümde **Bölümü onayla** | "N madde karara bağlandı"; o bölüm panelden kalkar, maddeler önerilen karar ve gerekçeyle "Uygulanır/Uygulanmaz" olur; adım 21'deki elle karar değişmez | | | |
| 23 | **Tüm önerileri onayla (N)** | Kalan öneriler karara bağlanır, düğme pasifleşir ("Onay bekleyen öneri yok"); bir maddeyi tek tek "Karar bekliyor"a geri alıp tekrar karar verebilirsiniz | | | |

**Temizlik (yerel):** `npx supabase db reset`.

**Onay:** Tüm senaryolar geçti / Açık kalan maddeler: ______
**İmza:** ______
