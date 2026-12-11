# UAT: Plan 1 Çekirdek Altyapı

**Uygulayan:** ______  **Tarih:** ______  **Sürüm (git commit):** ______  **Ortam (yerel / staging):** ______

İş eylemleri (işi tamamlama, görüntüleme) uygulama üzerinden, ilgili kullanıcının kendi oturumuyla
yapılır. SQL Editor yalnızca **hazırlık** (test verisi, rol atama) ve **doğrulama** (audit kaydını okuma)
için kullanılır; SQL Editor `postgres` rolüyle çalıştığı için RLS'i atlar ve iş kuralı kanıtı sayılmaz.

## Test hesapları hazırlığı

1. Supabase Studio (yerelde http://127.0.0.1:54323) > Authentication > **Add user** ile iki kullanıcı
   oluşturun ("Auto Confirm User" işaretli):
   - `yonetici@ornek.local` (safety manager rolünde yönetici)
   - `pilot@ornek.local` (flight crew)
2. Kullanıcılar oluşturulunca profilleri otomatik olarak **pasif** açılır. Doğrulayın:

```sql
select email, full_name, active from public.profiles where email like '%@ornek.local';
```

3. Profilleri aktifleştirin, rolleri ve yöneticiyi atayın (SQL Editor, hazırlık adımı):

```sql
update public.profiles set active = true, full_name = 'Yönetici Test' where email = 'yonetici@ornek.local';
update public.profiles set active = true, full_name = 'Pilot Test',
       manager_id = (select id from public.profiles where email = 'yonetici@ornek.local')
 where email = 'pilot@ornek.local';
insert into public.user_roles (user_id, role)
select id, 'safety_manager'::app_role from public.profiles where email = 'yonetici@ornek.local'
union all
select id, 'flight_crew'::app_role from public.profiles where email = 'pilot@ornek.local'
on conflict do nothing;
```

4. Test işlerini oluşturun (Plan 2+ iş ekranları gelene kadar hazırlık adımıdır):

```sql
insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
select 'action', t.title, 'uat', gen_random_uuid(), p.id, current_date + t.d
from public.profiles p,
     (values ('UAT gecikmiş', -1), ('UAT bugün', 0), ('UAT 7 gün', 7), ('UAT 30 gün', 30)) as t(title, d)
where p.email = 'pilot@ornek.local';

insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
select 'action', 'UAT yönetici işi', 'uat', gen_random_uuid(), id, current_date + 3
from public.profiles where email = 'yonetici@ornek.local';
```

5. API senaryoları (12-15) için `.env.local` değerleri ve `curl` gerekir. `ANON` = anon anahtarı,
   `URL` = `NEXT_PUBLIC_SUPABASE_URL`.

## Senaryolar

| # | Senaryo | Beklenen | Sonuç (Geçti/Kaldı) | Not | Kanıt / ekran görüntüsü |
|---|---|---|---|---|---|
| 1 | Oturum açmadan /tasks adresine git | /login'e yönlendirilir | | | |
| 2 | `pilot@ornek.local` ile doğru şifreyle giriş yap | /mfa açılır, ilk girişte QR görünür | | | |
| 3 | Yanlış MFA kodu gir | "Kod hatalı veya süresi doldu." mesajı, /tasks açılmaz | | | |
| 4 | Doğru MFA kodu gir | /tasks açılır | | | |
| 5 | Pilot olarak /tasks ekranına bak | Kartlar Gecikmiş 1 / Bugün 1 / 7 gün içinde 1 / Zamanında 1; tabloda 4 satır, doğru etiketler | | | |
| 6 | Pilot olarak "UAT bugün" satırında **Tamamlandı** düğmesine bas | Satır listeden düşer, "Bugün" sayacı 0 olur | | | |
| 7 | SQL Editor'da (doğrulama): `select actor_id, db_role, jwt_role, aal, old_data->>'state', new_data->>'state' from audit_log where table_name='due_items' and new_data->>'title'='UAT bugün' order by id desc limit 1;` | `actor_id` = pilotun kullanıcı id'si (`select id from profiles where email='pilot@ornek.local'`), `db_role` = `authenticated`, `aal` = `aal2`, `open` → `done`; `completed_at` dolu | | | |
| 8 | Pilot olarak /tasks ekranında "UAT yönetici işi" aranır | Görünmez (yalnızca kendi işleri listelenir) | | | |
| 9 | SQL Editor'da `update audit_log set action='X';` çalıştır | "audit_log is append-only" hatası | | | |
| 10 | SQL Editor'da `select scan_due_items();` iki kez çalıştır | İlki >0, ikincisi 0 döner | | | |
| 11 | SQL Editor'da `select reason, recipient_id from notifications where for_date = current_date;` | "UAT gecikmiş" için pilota `overdue`, yöneticiye `escalation` satırı var | | | |
| 12 | **Sahip vade tarihini değiştiremez (API):** Tarayıcı geliştirici araçlarında pilot oturumunun erişim belirtecini (`sb-...-auth-token` çerezindeki `access_token`) alın ve `curl -X PATCH "$URL/rest/v1/due_items?title=eq.UAT%2030%20g%C3%BCn" -H "apikey: $ANON" -H "Authorization: Bearer <pilot aal2 token>" -H "Content-Type: application/json" -d '{"due_date":"2030-01-01"}'` | HTTP 403, "Yalnızca yönetici vade, sorumlu veya içerik değiştirebilir"; vade değişmez | | | |
| 13 | **Başkasının işini göremez (API):** Aynı token ile `curl "$URL/rest/v1/due_items?select=title" -H "apikey: $ANON" -H "Authorization: Bearer <pilot aal2 token>"` | Yalnızca pilotun işleri döner; "UAT yönetici işi" yok | | | |
| 14 | **aal1 token reddedilir (API):** Yeni oturumda yalnızca şifreyle giriş yapın (MFA adımını tamamlamadan) ve token'ı alın: `curl -X POST "$URL/auth/v1/token?grant_type=password" -H "apikey: $ANON" -H "Content-Type: application/json" -d '{"email":"pilot@ornek.local","password":"<şifre>"}'`; dönen `access_token` ile `curl "$URL/rest/v1/due_items?select=title" ...` ve `curl "$URL/rest/v1/profiles?select=email" ...` | Her iki sorgu da `[]` döner (aal1 oturumu veritabanında hiçbir satırı göremez) | | | |
| 15 | **Kayıt kapalı:** `curl -X POST "$URL/auth/v1/signup" -H "apikey: $ANON" -H "Content-Type: application/json" -d '{"email":"yeni@ornek.local","password":"Gecici-Sifre-123"}'` | HTTP 422 / "Signups not allowed for this instance"; `profiles` tablosunda yeni satır yok | | | |
| 16 | Yönetici olarak giriş yap (MFA kurulumu dahil), /tasks | Yalnızca kendi işi ("UAT yönetici işi") listelenir | | | |
| 17 | /api/cron/send-notifications uç noktasını doğru `Authorization: Bearer <CRON_SECRET>` ile çağır | HTTP 200, `{"sent":N,"failed":0,...}`; e-postalar Resend üzerinden gelir, `sent_at` dolar (gönderim hatasında HTTP 500 ve `attempts` artar) | | | |
| 18 | Aynı uç noktayı yanlış CRON_SECRET ile çağır | HTTP 401 | | | |

**Temizlik (yerel):** `npx supabase db reset`. Paylaşılan ortamda test hesapları silinmez; `active = false` yapılır.

**Onay:** Tüm senaryolar geçti / Açık kalan maddeler: ______
**İmza:** ______
