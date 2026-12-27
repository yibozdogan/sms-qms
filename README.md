# SMS-QMS

Havacılık işletmesi için Emniyet Yönetim Sistemi (SMS) ve Kalite Yönetim Sistemi (QMS) uygulaması.
Next.js (App Router, TypeScript) + Supabase (PostgreSQL, Auth, RLS). İş kuralları mümkün olduğunca
veritabanında (tetikleyiciler, görünümler, RLS) uygulanır; audit log ve iki adımlı doğrulama (TOTP)
SHGM'ye sunulacak kanıtın parçasıdır.

Plan ve kapsam: `docs/superpowers/plans/`, `docs/superpowers/specs/`.
Operasyon: `docs/operasyon/geri-yukleme-ve-tehdit-modeli.md`. Kabul testi: `docs/uat/`.

## Yerel geliştirme

### Gereksinimler

- Node.js 20 veya üzeri (npm ile)
- Docker (Docker Desktop veya Docker Engine); yerel Supabase yığını konteynerlerde çalışır

### Kurulum

```bash
npm install
npx supabase start          # yerel Supabase yığınını başlatır, migration'ları uygular
npx supabase status         # API URL, anon ve service_role anahtarlarını gösterir
cp .env.example .env.local  # değerleri aşağıdaki tabloya göre doldurun
npm run dev                 # http://localhost:3000
```

| Değişken | Açıklama |
|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | Yerelde `http://127.0.0.1:54321` |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | `supabase status` çıktısındaki anon anahtarı |
| `SUPABASE_SERVICE_ROLE_KEY` | service_role anahtarı (yalnızca sunucuda; istemciye gönderilmez) |
| `RESEND_API_KEY` | Resend API anahtarı (bildirim e-postaları) |
| `MAIL_FROM` | Gönderen, ör. `SMS-QMS <bildirim@alanadiniz.com>` |
| `CRON_SECRET` | Cron uç noktası için gizli anahtar (`Authorization: Bearer <CRON_SECRET>`) |
| `APP_URL` | E-postalardaki bağlantılar için uygulama adresi |

Kayıt (signup) kapalıdır. Yerelde kullanıcıyı Supabase Studio'dan (http://127.0.0.1:54323,
Authentication > Add user) oluşturun; profil otomatik olarak **pasif** açılır. Aktifleştirme ve rol
atama için aşağıdaki "İlk admin" SQL'ine bakın.

### Testler

```bash
npm test                    # Vitest birim testleri
npm run test:db             # pgTAP veritabanı testleri (yerel yığın çalışıyor olmalı)
npx supabase db reset       # veritabanını sıfırlayıp tüm migration'ları yeniden uygular
```

Yeni klonda tip kontrolünden önce Next.js rota tiplerini üretin:

```bash
npx next typegen && npx tsc --noEmit
npm run build
```

## Mevzuat (gereklilik kütüphanesi)

Ayrıştırılmış mevzuat `regulations/data/<otorite>/<kod>/<revizyon>.json` dosyalarındadır (ör. `regulations/data/shgm/shy-6a/konsolide-26-07-2024.json`). Biçim ve kurallar: `src/lib/regulations/file.ts`, ayrıştırma notları ve ajan doğrulama sonuçları: `regulations/data/README.md`. Bu sürümde 4 çekirdek SHGM mevzuatı (SHY-SMS, SHT-SMS, SHT-UYUMLULUK İZLEME, SHY-6A; 217 madde) yüklüdür; SHT-OPS ayrı bir adımda eklenecektir. Veriler `regulations/tools/` altındaki betiklerle (`parse.py`, `build.py`) kaynak belgelerden üretilmiş, doğrulama ajanı talimatı örneği aynı klasördedir.

```bash
npm run validate:regulations -- regulations/data          # tüm dosyaları doğrula
npm run import:regulation -- <dosya.json>                 # taslak revizyon olarak yükle
npm run import:regulation -- <dosya.json> --replace       # taslağı yeniden yükle
npm run stamp:ai-check -- <dosya.ai-check.json> <mevzuat.json>  # kontrol dosyasını metnin parmak iziyle damgala
npm run record:ai-check -- <dosya.ai-check.json>          # doğrulama ajanının sonuçlarını kaydet
npm run record:second-check -- <dosya.second-check.json>  # örneklemin ikinci ajan sonuçlarını kaydet
npm run record:applicability -- <dosya.applicability.json>  # ajanın uygulanabilirlik önerilerini kaydet
```

Tüm çekirdek mevzuatı yerel veritabanına yüklemek için:

```bash
for f in regulations/data/shgm/*/*.json; do case "$f" in *.ai-check.json|*.second-check.json|*.applicability.json) ;; *) npm run import:regulation -- "$f";; esac; done
for f in regulations/data/shgm/*/*.ai-check.json; do npm run record:ai-check -- "$f"; done
for f in regulations/data/shgm/*/*.second-check.json; do npm run record:second-check -- "$f"; done
for f in regulations/data/shgm/*/*.applicability.json; do npm run record:applicability -- "$f"; done
```

İş akışı: içe aktarılan her madde **ajan bekliyor** durumunda başlar. Bağımsız bir doğrulama ajanı her maddeyi
kaynak metinle karşılaştırır; ajan dosyayı yazınca `stamp:ai-check` kontrol dosyasına baktığı metnin `content_sha256`
parmak izini ekler ve sonuç `record:ai-check` ile kaydedilir (parmak izi veritabanındaki metinle uyuşmazsa kayıt reddedilir). Uyumsuz bulunan maddeler ve uyumlu
maddelerden %10'luk örneklem (revizyon başına en az 3) **inceleme bekliyor** olarak işaretlenir. Uyum yöneticisi
(veya admin / sorumlu müdür) Mevzuat ekranında yalnızca bunları doğrular veya gerekçeyle reddeder, uygulanabilirliği
belirler ve revizyonu tek onayla yürürlüğe alır (ajan kontrolü veya inceleme bekleyen madde varken ya da hiç kabul
edilmiş madde yokken "Yürürlüğe al" pasiftir). Yeni revizyon yürürlüğe girince önceki revizyon "eski" olur ve uyum
yöneticisine gözden geçirme işi açılır. Yürürlüğe alınmış revizyonun metni değiştirilemez.

Örneklem seçimi `content_sha256` ile deterministiktir; örneklem maddeleri insan yerine ikinci bir bağımsız ajanla kontrol edilir (`record:second-check`); insan yalnızca revizyonu "Yürürlüğe al" ile yürürlüğe alır, ikinci ajan uyumsuz bulursa o madde insan incelemesine kalır.
Uygulanabilirlik önerisi: bir ajan, işletme profiline (`regulations/profile/aeroglobe.md`) göre her madde için "uygulanır / uygulanmaz" önerisini ve kısa gerekçesini yazar (`record:applicability`); öneri karar değildir, madde onaylanana kadar "Karar bekliyor" kalır. Uyum yöneticisi önerileri mevzuat ekranındaki "Uygulanabilirlik önerileri" panelinden bölüm bazında ("Bölümü onayla") ya da tümünü birden onaylar; "Uygulanmaz önerilen" süzgeciyle dışlamaları önce tarayabilir ve tek tek değiştirebilir. Toplu onay yalnız karar bekleyen maddeleri etkiler, verilmiş insan kararını ezmez.

Elle uygulama senaryoları: `docs/uat/plan2-gereklilik-kutuphanesi-uat.md`.

## Compliance Monitoring (bulgular)

`/bulgular`: denetim sahaları, bulgular (Seviye 1 / Seviye 2 / Gözlem), CAP, ek süre, yükseltme ve etkinlik değerlendirmesi. Seviye bazlı azami süreler `finding_level_rules` tablosundadır (varsayılan SHT-DENETİM 11(1): 10 / 90 gün, gözlem süresiz). Vade sunucuda tebliğ gününden hesaplanır, ek süre Seviye 1'e verilmez; Seviye 2'ye ve süreli gözleme bir kez, süre dolmadan, CAP kabul edildikten sonra ve ilk sürenin en fazla yarısı kadar, talep edenden farklı bir uyum yöneticisi veya sorumlu müdür onayıyla verilir (otorite bulgularında denetleyen kuruluşun süresi geçerlidir). Süresi geçen Seviye 2, uyum yöneticisi kuralı `/bulgular/yukseltme` ekranından açtıktan sonra ertesi gün Seviye 1'e yükselir (`run_finding_rules`, her gün 05:05 UTC); otorite ve tedarikçi denetimi bulguları yükselmez. Kapanan Seviye 1'in etkinliği 3 ay sonra, Seviye 2'ninki sonraki planlı denetimde ve en geç 12 ayda değerlendirilir (`record_effectiveness`). Numaralar `NCR-YYYY-NN` ve `REP-QM-YYYY-NN` biçimindedir; eski BLG/DNT numaraları değişmez. Aynı sahada aynı mevzuat maddesine (revizyondan bağımsız) 24 ay içinde açılan bulgu tekrar eden olarak bağlanır. Durum geçişleri yalnız `submit_cap`, `review_cap`, `mark_cap_implemented`, `verify_finding`, `decide_extension` fonksiyonlarıyla yapılır. `/denetim`: uyumluluk izleme programı (en az 12 aylık dönem, sorumlu müdür onayı; onayla her çeyrek için SHGM'ye plan revizyonu bildirimi işi), denetimler (denetçi yetkisi ve bağımsızlığı, ilk plandan en çok 3 ay gerekçeli erteleme, gerekçeli iptal), saha bazında 24 ay sınırı ve `/denetim/formlar` altında madde bağlı kontrol formları. Denetim başlarken form kopyalanır; her uygunsuzluk/gözlem bir bulguya bağlanmadan rapor kapanmaz.

Uyum matrisinde her maddenin altında son denetim tarihi ve açık bulgu sayısı görünür (`requirement_cm_status`, mevzuat kodu + madde numarasıyla eşlenir), "Denetim / bulgu" süzgeciyle açık bulgusu olan / denetlenmiş / denetlenmemiş maddeler listelenir. Bulgu listesi `/bulgular/disa-aktar` ile CSV (Excel) olarak, denetim raporu `/denetim/[id]/rapor` üzerinden PDF olarak alınır. Süresinde kapanmayan bulgular her pazartesi sorumlu müdüre bildirilir (`escalate_overdue_findings`, 9(16)).

Tasarım: `docs/superpowers/specs/2026-12-17-compliance-monitoring-design.md`, kabul testleri: `docs/uat/cm1-bulgu-cap-uat.md`, `docs/uat/cm2-denetim-programi-uat.md`.

### Hizmet sağlayıcılar

`/saglayicilar`: P-QM-013 kapsamındaki bakım, simülatör, eğitim, yer hizmeti, FBO ve dispatch sağlayıcıları. Onaylı liste elle düzenlenmez: statüsü Onaylı veya Koşullu olan ve "Yeni hizmet alınmaz" nedeni bulunmayan hizmetler kendiliğinden görünür (`provider_service_blocks`, `provider_service_listed`). Statü kararını Emniyet ve Uyumluluk İzleme Direktörü verir (`decide_provider_status`); operasyona etkisi olan karar aynı gün sorumlu müdüre gider (`decide_provider_operation`). Onay süreleri `run_provider_rules` ile her gün 04:55 UTC'de izlenir; süre dolunca güncel belge için 10 iş günü tanınır. İlk kullanımda Direktör `/saglayicilar/ayarlar` ekranında dört sahanın sorumlusunu ve yılın dini bayramlarını girer. Belgeler özel `provider-documents` deposundadır. F-QM-010 yazdırılabilir sayfa ve CSV olarak alınır.

Modül Genel bakış ile açılır (`/saglayicilar`): kişinin bekleyen kararları, dört sayı ve önümüzdeki 90 gün. Yönetici veya saha direktörü olmayan personel onaylı listeye yönlenir. Sistem statü önerir, değiştirmez: `provider_reasons` geçerli nedenleri kayıtlardan hesaplar, `provider_suggestion_rows` yanıtlanmamış olanlardan en ağır statüyü seçer, `sync_provider_suggestions` hizmet başına tek iş açar (kayıt değişince aynı anda, süreye bağlı olanlar günlük taramada). Direktör kararı `decide_provider_suggestion`, gerekçeli ret `reject_provider_suggestion` ile verilir; yanıtlanan nedenin anahtarı `provider_reason_answers` tablosunda kalır ve aynı neden yeniden sorulmaz. Öneri doğurmayan açık nedenler de karar kutusunda görünür (`provider_open_reasons`); ekranda görünmeyen bir neden varken karar kaydedilmez. Onayın askıya alınması, iptali, kapsam dışı hizmet, erişimin reddi ve ciddi emniyet olayı firma sayfasındaki "Hizmeti durduran olaylar" bölümüne girilir (`provider_incidents`); kayıt hizmeti listeden hemen düşürür. Biten her çeyreğin raporu (`/saglayicilar/rapor`) Sorumlu Müdür'e iş olur.

Modül, Denetim başlığının Tedarikçi denetimi sekmesidir; iç denetimler İç denetim sekmesindedir. Sağlayıcı denetimleri ayrı tabloda değildir: `audits` ve `findings` satırları `provider_service_id` ile hizmete bağlanır. Direktör `/saglayicilar/takvim` ekranında planlar; uygun olmayan yöntemi veritabanı nedeniyle reddeder (`provider_audit_method_error`). Kontrol listesi `/denetim/[id]` sayfasında tek ekranda doldurulur ve kendiliğinden kaydedilir. Madde başka bir ekranda değiştiyse üzerine yazılmaz, kullanıcıya iki yanıt gösterilir. "Denetimi bitir" her "Uygun değil" için bir NCR açar; bulgu süresi firmanın teslim aldığı teyit edilince başlar. Onaylanan F-QM-013 değişmez (`audit_report_revisions`), düzeltme yeni revizyondur. Denetim başlatılabilmesi için sahanın etkin bir kontrol listesi ve yetkili denetçisi olmalıdır (`/denetim/formlar`). Takvim ay ay açılır; Yıl düğmesi firma ve ay tablosunu gösterir. Boş F-QM-012 bu depoda tutulmaz; Direktör `/saglayicilar/ayarlar` ekranından özel `provider-forms` deposuna yükler.

### Tedarikçi denetimi kontrol listeleri

CL-QM-018 (bakım), 019 (simülatör ve eğitim), 020 (yer hizmetleri ve FBO) ve 021 (dispatch) soru bankasında değil, her revizyonu ayrı kayıt olan kontrollü listelerdir (`checklist_templates.document_code`, `document_revision`). Direktör `/denetim/formlar` ekranında listenin Türkçe `.md` kaynağını yükler (`load_checklist_documents`); liste pasif gelir, birlikte seçilenlerden biri reddedilirse hiçbiri kaydolmaz. Onay kaydını yazıp yürürlüğü teyit edince etkinleşir (`activate_checklist_document`). Yürürlüğe girmiş revizyon değişmez, değişiklik daha yüksek revizyon numarasıyla yüklenir. Denetim başladığı revizyonla biter ve F-QM-013'te o revizyon yazar. Maddenin dayanağı serbest metindir, çünkü mevzuat kütüphanesinde bulunmayan belgelere ve sözleşmeye de dayanır; bulguya ve F-QM-008'e aynen geçer. Liste metinleri şirket içi belgedir, **bu depoya konmaz**.

Kabul testleri: `docs/uat/cm8-kontrol-listeleri-uat.md`.

### Kontrol formu soru bankası

Sorular `regulations/checklists/*.json` dosyalarında konu (saha kodu) altında tutulur; her soru birden fazla mevzuat maddesine,
farklı yetki alanlarından da (SHGM, EASA, FAA...) bağlanabilir ("tek soru, çok referans"). Dosya servis rolüyle yüklenir;
referanslar mevzuatın **yürürlükteki** revizyonundaki maddeye bağlanır, yürürlüğe alınmamış mevzuata referans verilemez:

```bash
npm run import:question-bank -- regulations/checklists/sms-erp.json   # anahtara (SMS-01...) göre ekler/günceller
npm run import:question-bank -- regulations/checklists/ops1.json      # Uçuş operasyonu (OPS-01...)
```

`/denetim/formlar/banka` bankayı gösterir (uyum yöneticisi soru ve referans ekler, pasifleştirir; eski revizyona bağlı referans sarı görünür).
`/denetim/formlar/yeni?saha=…` bankadan soruları (tümü ya da seçilenler) ve referansları gösterilecek otoriteleri seçip formu oluşturur
(`create_checklist_template`); sahanın önceki etkin formu pasifleşir. Denetim başlarken bankadaki güncel soru, kontrol noktaları, beklenen kanıt ve
formun otoritelerine ait referanslar denetime kopyalanır (`audit_checklist_item_refs`); uyum matrisi madde özeti tüm referanslardan sayılır.
Kabul testleri: `docs/uat/cm4-soru-bankasi-uat.md`.

## Veritabanı kuralları (özet)

- Her yeni iş tablosu `select public.enable_audit('public.<tablo>');` ile audit'e bağlanır;
  `created_at`/`updated_at` taşıyanlar ayrıca `enable_server_timestamps()` ile bağlanır.
- Her yeni tabloya `to authenticated` RESTRICTIVE `public.is_aal2()` politikası eklenir
  (iki adımlı doğrulama veritabanında da zorunludur).
- SECURITY DEFINER fonksiyonlar `set search_path = public, pg_temp` kullanır ve şema adlarını açıkça yazar;
  EXECUTE hakkı `public, anon, authenticated, service_role`'dan alınıp yalnızca gereken role verilir.
- RLS'in kullandığı yardımcı fonksiyonlar `public` dışındaki bir şemadaysa açıkça `GRANT EXECUTE` gerekir (küresel varsayılan EXECUTE iptali fail-closed çalışır).
- Değişiklikler yeni migration dosyasıyla yapılır; uygulanmış migration düzenlenmez.

## Yayına alma kontrol listesi

### Supabase (barındırılan)

- [ ] Proje **AB (Frankfurt, eu-central-1)** bölgesinde açıldı.
- [ ] **Pro plan** (TOTP MFA ve günlük yedek/PITR için).
- [ ] Authentication > Multi-Factor: **TOTP etkin** (enroll + verify).
- [ ] Authentication > Providers/Settings: **yeni kayıtlar (signups) kapalı**, anonim giriş kapalı.
- [ ] Database > Extensions: **pg_cron etkin** (migration `create extension pg_cron` çalıştırır).
- [ ] Migration'lar uygulandı: `npx supabase link --project-ref <ref>` ve `npx supabase db push`.
- [ ] SQL Editor'da `show timezone;` sonucu **Europe/Istanbul** (migration `alter database ... set timezone` uygular; yeni bağlantıda doğrulayın).
- [ ] `select jobname, schedule from cron.job;` içinde `scan-due-items` (`0 5 * * *`, UTC 05:00 = İstanbul 08:00).
- [ ] Aynı listede `run-provider-rules` (`55 4 * * *`, UTC 04:55 = İstanbul 07:55); Storage'da özel `provider-documents` deposu var.
- [ ] Storage'da özel `provider-forms` deposu var ve güncel boş F-QM-012 yüklendi.
- [ ] **PITR veya günlük yedekler** açık; geri yükleme prosedürü: `docs/operasyon/geri-yukleme-ve-tehdit-modeli.md`.
- [ ] **KVKK kararı** (veri yerleşimi, açık rıza/aydınlatma, veri işleyen sözleşmesi) verildi ve kayda alındı.
- [ ] Auth > URL Configuration: Site URL ve izinli yönlendirme adresleri `APP_URL` ile uyumlu.

### Personel çıkışı

- [ ] Personel ayrıldığında: profili pasif yap VE Auth kullanıcısını yasakla (Supabase Dashboard → Authentication → Ban user, ya da `auth.admin.updateUserById(id, { ban_duration: '876000h' })`).

### Vercel

- [ ] Ortam değişkenleri (Production): `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`,
      `SUPABASE_SERVICE_ROLE_KEY`, `CRON_SECRET`, `RESEND_API_KEY`, `MAIL_FROM`, `APP_URL`.
- [ ] `vercel.json` cron: `/api/cron/send-notifications` her gün `15 5 * * *` (UTC). Vercel Cron
      `CRON_SECRET`'ı `Authorization: Bearer` başlığıyla gönderir.
- [ ] **Hobby plan uyarısı:** Hobby'de günlük cron belirtilen saat içinde herhangi bir dakikada
      çalışabilir; 05:15'ten önce tetiklenirse 05:00 taramasıyla yarışabilir. **Pro plan** kullanın veya
      gönderimi daha geç bir saate (ör. `0 6 * * *`) taşıyın.
- [ ] Uç nokta başarısız gönderimde HTTP 500 döner; Vercel cron günlüklerinde hata olarak izlenir.

### Resend

- [ ] Gönderen alan adı Resend'de **doğrulandı** (SPF, DKIM, isteğe bağlı DMARC DNS kayıtları).
- [ ] `MAIL_FROM` doğrulanmış alan adını kullanıyor; deneme e-postası alındı.

### İlk admin (bootstrap)

1. Supabase Dashboard > Authentication > Add user ile admin kullanıcısını oluşturun
   (signup kapalı; profil otomatik **pasif** açılır).
2. SQL Editor'da (postgres rolü) aktifleştirip admin rolü verin:

```sql
update public.profiles
   set active = true, full_name = 'Ad Soyad'
 where email = 'admin@alanadiniz.com';

insert into public.user_roles (user_id, role)
select id, 'admin' from public.profiles where email = 'admin@alanadiniz.com';
```

3. Admin ilk girişte TOTP kurar. Diğer kullanıcılar aynı şekilde oluşturulur; aktifleştirme, rol ve
   yönetici (`manager_id`) atamasını admin yapar. Bu işlemler audit log'a `db_role` ile kaydedilir.
