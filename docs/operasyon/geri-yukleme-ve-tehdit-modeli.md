# Geri Yükleme Prosedürü ve Audit Log Tehdit Modeli

Bu belge, `audit_log` değişmezliğinin (SHGM kanıtı) veri geri yükleme sırasında nasıl korunacağını ve
değişmezliğin sınırlarını tanımlar.

## 1. Arka plan: tetikleyiciler nasıl çalışır?

- `audit_log` üzerindeki `audit_log_no_update_delete`, `audit_log_no_truncate` ve
  `audit_log_insert_guard` tetikleyicileri ile denetlenen tablolardaki `audit_<tablo>` tetikleyicileri
  **ALWAYS** modunda etkindir.
- ALWAYS tetikleyiciler `session_replication_role = replica` altında da çalışır. Yani
  `pg_restore --disable-triggers`, mantıksal çoğaltma veya `set session_replication_role = replica`
  kullanan herhangi bir araç:
  - `audit_log`'a satır **yazamaz** ("audit_log is append-only"),
  - denetlenen tablolara yazarken **yeni audit satırları üretir** (geri yüklenen her satır için bir
    INSERT kaydı).
- Bu davranış pgTAP testleriyle doğrulanır (`supabase/tests/02_audit_log.test.sql`,
  `supabase/tests/07_provisioning_audit_actor.test.sql`).

Sonuç: Veri geri yüklemesi standart araçlarla "sessizce" yapılamaz; bilinçli, kayıt altına alınmış bir
bakım işlemi gerekir.

## 2. Geri yükleme prosedürü (runbook)

Tercih edilen yöntem Supabase'in kendi **PITR / günlük yedekten proje geri yüklemesidir**: veritabanı
fiziksel olarak geri döner, tetikleyici sorunu yaşanmaz. Aşağıdaki prosedür yalnızca **kısmi / mantıksal**
geri yükleme (belirli tablolara `pg_dump` çıktısından veri yükleme) gerektiğinde uygulanır.

### 2.1 Hazırlık

1. Değişiklik talebi açın: gerekçe, kapsam (tablolar, zaman aralığı), onaylayan (accountable manager
   veya compliance manager), bakım penceresi.
2. Kullanıcılara bakım penceresini duyurun; Vercel'de bakım moduna alın veya cron'u geçici olarak
   durdurun (`select cron.unschedule('scan-due-items');` ve Vercel cron'u devre dışı).
3. Geri yükleme öncesi tam yedek alın (`pg_dump` veya Supabase yedeği) ve `audit_log`'un o anki
   dışa aktarımını saklayın (bkz. Bölüm 3).

### 2.2 Uygulama (tablo sahibi / `postgres` rolüyle, bakım penceresinde)

```sql
begin;

-- Yalnızca geri yüklenecek tablolar; audit_log'un tetikleyicilerine dokunulmaz.
-- "trigger all" yerine "trigger user": Supabase'de postgres süper kullanıcı değildir ve
-- yabancı anahtar (RI) sistem tetikleyicilerini kapatamaz ("permission denied: ... is a system trigger").
-- "user" tüm kullanıcı tetikleyicilerini (audit_<tablo>, ts_<tablo>, iş kuralı korumaları) kapatır;
-- yabancı anahtar denetimi açık kalır, bu yüzden üst tablolar önce yüklenir.
alter table public.<tablo> disable trigger user;

-- Veriyi yükleyin (COPY / INSERT ... ). audit_log'a veri YÜKLENMEZ.

alter table public.<tablo> enable trigger user;
-- enable trigger user, ALWAYS modunu ORIGIN'e çevirir; audit tetikleyicisini yeniden ALWAYS yapın:
alter table public.<tablo> enable always trigger audit_<tablo>;

commit;
```

Notlar:

- `audit_log` tablosunun kendi tetikleyicileri **hiçbir koşulda** devre dışı bırakılmaz ve `audit_log`'a
  geri yükleme yapılmaz. Eski audit kayıtları gerekiyorsa ayrı bir arşiv tablosuna/dosyasına alınır.
- `disable trigger user` yalnızca tablo sahibi tarafından çalıştırılabilir; uygulama rolleri
  (`anon`, `authenticated`, `service_role`) bunu yapamaz.
- Yükleme sırasında sunucu zaman damgası (`ts_<tablo>`) tetikleyicisi de kapalı olduğu için yedekteki
  `created_at`/`updated_at` korunur; bu istenen davranıştır.

### 2.3 Kapanış ve geri yükleme notu

1. Tetikleyicilerin doğru modda olduğunu doğrulayın:

```sql
select tgrelid::regclass, tgname, tgenabled   -- 'A' = ALWAYS, 'O' = ORIGIN, 'D' = devre dışı
from pg_trigger
where not tgisinternal and tgrelid::regclass::text in ('<tablo>', 'audit_log');
```

   `audit_*` ve `audit_log_*` tetikleyicileri `A`, diğerleri `O` olmalıdır.
2. Geri yükleme notunu audit izine düşürün: denetlenen bir tabloya, geri yüklemeyi açıklayan bir kayıt
   ekleyin veya (Plan 2+ ile gelecek) olay/değişiklik kaydı modülüne girin. Not; değişiklik talebi
   numarasını, kapsamı, yükleyen kişiyi, başlangıç/bitiş zamanını ve yüklenen satır sayısını içerir.
3. `cron.schedule('scan-due-items', '0 5 * * *', $$select public.scan_due_items()$$)` ile cron'u yeniden
   başlatın; Vercel cron'u açın.
4. `npm run test:db` eşdeğeri kontrolleri (veya UAT 7. senaryosu) üretimde salt okunur olarak doğrulayın.

## 3. Tehdit modeli

**Korunan:** `audit_log`, tüm uygulama rollerine karşı değişmezdir. `anon`, `authenticated` ve
`service_role` audit kaydını ekleyemez, değiştiremez, silemez veya tabloyu boşaltamaz; tetikleyici veya
şema yardımcı fonksiyonlarını çağıramaz (`supabase/tests/05_privilege_baseline.test.sql`). Değişiklikler
`actor_id`, `db_role`, `jwt_role` ve `aal` ile kimliklendirilir; SQL Editor, servis anahtarı veya
pg_cron ile yapılan değişiklikler de `db_role` ile ayırt edilir. `session_replication_role = replica`
ile tetikleyicileri atlatmak mümkün değildir.

**Korunmayan:** Veritabanı sahibi (`postgres` / `supabase_admin`, yani Supabase Dashboard veya
veritabanı parolasına erişimi olan kişi) tetikleyicileri devre dışı bırakabilir, tabloyu değiştirebilir
veya silebilir. Bu, PostgreSQL'in ayrıcalık modelinin doğal sınırıdır ve yalnızca veritabanı içi
önlemlerle kapatılamaz.

**Azaltıcı önlemler:**

- Dashboard ve veritabanı parolası erişimi en az kişiyle (tercihen 2) sınırlı, MFA zorunlu; erişim
  listesi periyodik gözden geçirilir.
- Supabase platform denetim günlükleri (Pro/Team planında) ve PITR, sahip düzeyindeki müdahalenin
  sonradan tespitine yardım eder.
- **Önerilen (ertelendi):** `audit_log`'un günlük dışa aktarımı (ör. önceki günün satırları, satır
  sayısı ve SHA-256 özetiyle) Supabase dışında, yazma-bir-kez (WORM / object lock) özellikli bir
  depolamada saklanır. Günlük özetlerin karşılaştırılması, sahip düzeyinde yapılan geriye dönük
  değişikliği tespit edilebilir kılar. Bu iş Plan 1 kapsamı dışındadır ve ayrı bir görev olarak
  planlanacaktır.
