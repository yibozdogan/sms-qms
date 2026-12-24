# Hizmet Sağlayıcılar, Paket 1: Bulgu Kuralları Uygulama Planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** SMS-QMS'teki bulgu kurallarını P-QM-007 ve P-QM-003 ile aynı hâle getirmek: ek süre sınırları, Seviye 2'nin yükselmesi, kapanıştan sonra etkinlik değerlendirmesi ve yeni numaralar.

**Architecture:** Kurallar bugünkü gibi veritabanında (tetikleyici ve SECURITY DEFINER fonksiyon) uygulanır; ekran yalnız gösterir ve fonksiyonları çağırır. Yükseltme günlük bir pg_cron işidir ve kapalı gelir; Direktör etkilenecek bulguları görüp açar. Kapanmış bulgu değiştirilemediği için etkinlik değerlendirmesi ayrı tabloda tutulur.

**Tech Stack:** Next.js 16.5.1, React 19.3.1, TypeScript, Tailwind 4, Supabase (PostgreSQL 17, RLS, pg_cron), pgTAP, Vitest.

**Tasarım:** `docs/superpowers/specs/2026-12-24-hizmet-saglayici-modulu-design.md`, Bölüm 8.

## Global Constraints

- Depo: `~/sms-qms`. İş ayrı dalda yapılır: `paket1-bulgu-kurallari`. `.transfer/` ve `supabase/snippets/` kullanıcıya aittir; eklenmez, silinmez.
- Kod yazmadan önce `AGENTS.md` ve `node_modules/next/dist/docs/` içindeki ilgili bölüm okunur; bu Next.js sürümünde bilinen kullanımlar değişmiştir.
- Ek süre: Seviye 1'e verilmez. Seviye 2'ye ve süreli gözleme **bir kez**, süre dolmadan, kabul edilmiş CAP ile ve ilk sürenin **en fazla yarısı** kadar verilir.
- Yükseltme: son günün **ertesi günü**, **yeni süre verilmeden**. `otorite_denetimi` bulguları yükselmez.
- Etkinlik: Seviye 1'de kapanıştan **3 ay** sonra; Seviye 2'de sonraki planlı denetimde ve en geç **12 ay** içinde; gözlemde yok.
- Numara: `REP-QM-[Yıl]-[Sıra]`, `NCR-[Yıl]-[Sıra]`; sıra her yıl 1'den başlar, en az iki hanelidir. Eski `DNT-` ve `BLG-` numaraları değişmez.
- Yeni tabloda aal2 ve etkin kullanıcı için RESTRICTIVE politika, `enable_server_timestamps` ve `enable_audit` bulunur. Yeni fonksiyonlarda EXECUTE yetkisi önce geri alınır, sonra yalnız gereken role verilir.
- Arayüz metinleri ve veritabanı hata mesajları Türkçedir; iş kuralı hataları `23514` veya `42501` koduyla verilir.
- Yerel veritabanında gerçek deneme kayıtları vardır: **`supabase db reset` çalıştırılmaz**, yalnız `npx supabase migration up` kullanılır.
- Canlıya alma, birleştirme ve kuralı canlıda açma bu planın dışındadır; kullanıcının onayı gerekir (en sondaki bölüm).

## Planlarken verilen kararlar

| Konu | Karar | Neden |
|---|---|---|
| Etkinlik alanları | `findings` yerine `finding_effectiveness_checks` tablosu | Kapanmış bulgu kilitlidir; kilidi delmek denetim izini zayıflatır |
| Yarım süre | Tam güne aşağı yuvarlanır (11 gün → 5 gün) | "En fazla yarısı" sınırı aşılmaz |
| Otorite bulgularında ek süre | Bugünkü kural sürer; yeni sınırlar uygulanmaz | Süreyi denetleyen kuruluş belirler (P-QM-007 5.9(4)) |
| Ek süreye karar veren | Bugünkü gibi uyum yöneticisi veya sorumlu müdür, talep eden hariç | Yetki değişikliği bu paketin konusu değil |
| REP-QM yılı | Denetimin planlandığı yıl; tarih sonradan değişse de numara değişmez | Aralıkta planlanan gelecek yıl denetimi o yılın sırasına girer |
| Süresi geçmiş bulguda CAP | Hedef tarih vadeden sonra olabilir; vade değişmez, bulgu gecikmiş kalır | Aksi hâlde ek süre verilmeyen bulguya plan sunulamaz |
| Süresi geçen Seviye 1 | Sorumlu müdüre ilk gün bildirilir, haftalık bildirim sürer | P-QM-007 5.10(1) |
| Eski kapanmış bulgular | Etkinlik işi açılmaz | Kural yalnız ileriye dönük uygulanır |

## Dosya haritası

| Dosya | Görevi |
|---|---|
| `supabase/migrations/20261225000001_record_numbers.sql` | REP-QM ve NCR numaraları |
| `supabase/migrations/20261225000002_extension_rules.sql` | Ek süre sınırları |
| `supabase/migrations/20261225000003_level_escalation.sql` | Yükseltme, bildirimler, kuralı açma |
| `supabase/migrations/20261225000004_due_kind_effectiveness.sql` | Yeni vadeli iş türü (enum ayrı işlem ister) |
| `supabase/migrations/20261225000005_effectiveness.sql` | Etkinlik değerlendirmesi, `findings_status` görünümü |
| `supabase/tests/20…23_*.test.sql` | Her kuralın izin verilen ve reddedilen durumu |
| `src/lib/findings/*`, `src/lib/notifications/*` | Etiket, sorgu, CSV, e-posta konusu |
| `src/app/bulgular/*`, `src/app/denetim/[id]/page.tsx` | Ekranlar |

## Task 0: Dalı hazırlayın

- [ ] **Step 1: Dalı açın**

```bash
cd ~/sms-qms && git fetch origin && git switch -c paket1-bulgu-kurallari origin/main
```

- [ ] **Step 2: Başlangıç durumunu görün**

```bash
npm test
```

```bash
npm run test:db
```

Beklenen: Vitest'te 188 test geçer. Veritabanı testleri boş veritabanı varsayar; mevzuat ve soru bankası yüklü yerel veritabanında 02, 09, 10, 13, 14, 15 ve 17 numaralı dosyalar baştan başarısızdır. Asıl kontrol aynı şemanın boş kopyasında yapılır (19 dosyanın tamamı geçer); yerelde yalnız listeye yeni hata eklenmediğine bakılır.

- [ ] **Step 3: Tasarımı ve planı depoya koyun**

```bash
cp "/Users/bozjet/Library/CloudStorage/Dropbox/A000_Aeroglobe/MMA Aero web/docs/superpowers/specs/2026-12-24-hizmet-saglayici-modulu-design.md" docs/superpowers/specs/
```

```bash
cp "/Users/bozjet/Library/CloudStorage/Dropbox/A000_Aeroglobe/MMA Aero web/docs/superpowers/plans/2026-12-24-hizmet-saglayici-paket1-bulgu-kurallari.md" docs/superpowers/plans/
```

```bash
git add docs/superpowers
```

```bash
git commit -m "docs: hizmet sağlayıcı modülü tasarımı ve paket 1 planı" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Task 1: Yeni numaralar

Yeni denetimler REP-QM, yeni bulgular NCR numarası alır. `lpad(…, 2)` 100'ü "10" yapacağı için kullanılmaz.

**Files:**
- Create: `supabase/migrations/20261225000001_record_numbers.sql`
- Test: `supabase/tests/20_record_numbers.test.sql` (yeni), `supabase/tests/05_privilege_baseline.test.sql`, `supabase/tests/14_findings_cap.test.sql` (değişir)

**Interfaces:**
- Consumes: yok
- Produces: `public.record_seq(n integer) returns text`

- [ ] **Step 1: Başarısız testi yazın**

`supabase/tests/20_record_numbers.test.sql` dosyasını oluşturun:

````sql
begin;
select plan(7);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c1000000-0000-0000-0000-000000000001', 'cm@num.test'), ('c1000000-0000-0000-0000-000000000002', 'am@num.test'), ('c1000000-0000-0000-0000-000000000003', 'sahip@num.test'), ('c1000000-0000-0000-0000-000000000004', 'denetci@num.test');
update public.profiles set active = true where id::text like 'c1000000-%';
insert into public.user_roles (user_id, role) values
  ('c1000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c1000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c1000000-0000-0000-0000-000000000003', 'post_holder'), ('c1000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c1000000-0000-0000-0000-000000000009', 'T-NUM', 'Test sahası', 'c1000000-0000-0000-0000-000000000003');
insert into public.auditor_authorizations (auditor_id, area_id) values ('c1000000-0000-0000-0000-000000000004', 'c1000000-0000-0000-0000-000000000009');
-- Önceki dönemin numaraları (tetikleyici kapalıyken yazılır).
alter table public.findings disable trigger findings_before_insert;
alter table public.audits disable trigger audits_guard;
insert into public.findings (number, source, area_id, level, title, description, owner_id, original_due_date, due_date) values
  ('BLG-' || to_char(public.istanbul_today(), 'YYYY') || '-007', 'denetim', 'c1000000-0000-0000-0000-000000000009', 'seviye_2', 'Eski', 'x', 'c1000000-0000-0000-0000-000000000003', public.istanbul_today(), public.istanbul_today()),
  ('NCR-' || to_char(public.istanbul_today(), 'YYYY') || '-99', 'denetim', 'c1000000-0000-0000-0000-000000000009', 'seviye_2', 'Doksan dokuz', 'x', 'c1000000-0000-0000-0000-000000000003', public.istanbul_today(), public.istanbul_today());
insert into public.audits (number, area_id, type, title, planned_date, original_planned_date, lead_auditor_id) values
  ('DNT-2030-004', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Eski', '2030-01-10', '2030-01-10', 'c1000000-0000-0000-0000-000000000004');
alter table public.findings enable trigger findings_before_insert;
alter table public.audits enable trigger audits_guard;

select is(public.record_seq(1), '01', 'sıra en az iki hanelidir');
select is(public.record_seq(100), '100', 'yüzden sonra rakam kesilmez');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id) values
  ('c1000000-0000-0000-0000-000000000005', 'denetim', 'c1000000-0000-0000-0000-000000000009', 'seviye_2', 'Yeni', 'x', 'c1000000-0000-0000-0000-000000000003');
select is((select number from public.findings where id = 'c1000000-0000-0000-0000-000000000005'), 'NCR-' || to_char(public.istanbul_today(), 'YYYY') || '-100',
  'bulgu yıl içindeki NCR sırasından devam eder, BLG numaraları sıraya girmez');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('c1000000-0000-0000-0000-000000000006', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Bir', '2030-02-01', 'c1000000-0000-0000-0000-000000000004'),
  ('c1000000-0000-0000-0000-000000000007', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'İki', '2030-03-01', 'c1000000-0000-0000-0000-000000000004'),
  ('c1000000-0000-0000-0000-000000000008', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Ertesi yıl', '2031-01-05', 'c1000000-0000-0000-0000-000000000004');
select results_eq($$ select number from public.audits where area_id = 'c1000000-0000-0000-0000-000000000009' and number like 'REP%' order by number $$,
  $$ values ('REP-QM-2030-01'), ('REP-QM-2030-02'), ('REP-QM-2031-01') $$, 'denetim, planlandığı yılın REP-QM sırasını alır; sıra her yıl 1''den başlar');
select public.cancel_audit('c1000000-0000-0000-0000-000000000007', 'Süreç kaldırıldı');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('c1000000-0000-0000-0000-000000000005', 'c1000000-0000-0000-0000-000000000009', 'plansiz', 'Üç', '2030-04-01', 'c1000000-0000-0000-0000-000000000004');
select is((select number from public.audits where id = 'c1000000-0000-0000-0000-000000000005'), 'REP-QM-2030-03', 'iptal edilen denetimin numarası yeniden kullanılmaz');
update public.audits set planned_date = '2030-02-15', reschedule_reason = 'Program' where id = 'c1000000-0000-0000-0000-000000000006';
select is((select number from public.audits where id = 'c1000000-0000-0000-0000-000000000006'), 'REP-QM-2030-01', 'tarih değişince numara değişmez');
select is((select count(*)::int from public.findings where number like 'BLG-%-007') + (select count(*)::int from public.audits where number = 'DNT-2030-004'), 2,
  'eski numaralar değişmez');

select * from finish();
rollback;
````

Mevcut testlerin beklentisini yeni kurala göre güncelleyin. Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/supabase/tests/05_privilege_baseline.test.sql b/supabase/tests/05_privilege_baseline.test.sql
--- a/supabase/tests/05_privilege_baseline.test.sql
+++ b/supabase/tests/05_privilege_baseline.test.sql
@@ -50,7 +50,7 @@ select is(
 select is(
   (select array_agg(distinct proname::text order by proname::text) from app_functions
     where has_function_privilege('authenticated', oid, 'EXECUTE')),
-  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'evidence_path_item', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
+  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'evidence_path_item', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'record_seq', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
   'authenticated yalnızca izinli yardımcı fonksiyonları çalıştırabilir'
 );
 select is(
diff --git a/supabase/tests/14_findings_cap.test.sql b/supabase/tests/14_findings_cap.test.sql
--- a/supabase/tests/14_findings_cap.test.sql
+++ b/supabase/tests/14_findings_cap.test.sql
@@ -42,7 +42,7 @@ select lives_ok($$ insert into public.findings (id, source, area_id, requirement
   ('a5000000-0000-0000-0000-000000000001', 'denetim', 'f4000000-0000-0000-0000-000000000001', 'e4000000-0000-0000-0000-000000000001',
    'seviye_1', 'Uçuş planı imzasız', 'Üç uçuşta OFP kaptan imzası yok', 'a4000000-0000-0000-0000-000000000003') $$,
   'uyum yöneticisi seviye 1 bulgu açar');
-select results_eq($$ select status::text, due_date, original_due_date, raised_by, number ~ '^BLG-[0-9]{4}-001$'
+select results_eq($$ select status::text, due_date, original_due_date, raised_by, number ~ '^NCR-[0-9]{4}-01$'
   from public.findings where id = 'a5000000-0000-0000-0000-000000000001' $$,
   $$ values ('acik', public.istanbul_today() + 10, public.istanbul_today() + 10, 'a4000000-0000-0000-0000-000000000001'::uuid, true) $$,
   'vade seviye 1 azami süresiyle (10 gün) sunucuda hesaplanır, numara ve açan kişi atanır');
````

- [ ] **Step 2: Testin başarısız olduğunu görün**

```bash
npm run test:db
```

Beklenen: `20_record_numbers` "function public.record_seq(integer) does not exist" ile durur; `14_findings_cap` 3. test ve `05_privilege_baseline` 7. test başarısız olur. Diğer dosyalar geçer.

- [ ] **Step 3: Migrasyonu yazın**

`supabase/migrations/20261225000001_record_numbers.sql` dosyasını oluşturun:

````sql
-- Yeni denetimler REP-QM-[Yıl]-[Sıra], yeni bulgular NCR-[Yıl]-[Sıra] numarası alır (P-QM-007 5.8(1), 5.8(3)).
-- Eski DNT- ve BLG- numaraları değişmez.

-- En az iki hane; lpad 100'den sonra rakam keseceği için kullanılmaz.
create or replace function public.record_seq(n integer)
returns text language sql immutable set search_path = public, pg_temp as $$
  select case when n < 10 then '0' || n else n::text end;
$$;
revoke execute on function public.record_seq(integer) from public, anon;
-- audits_guard çağıranın yetkisiyle çalışır (SECURITY INVOKER); çağıran bu saf yardımcıyı da çalıştırabilmelidir.
grant execute on function public.record_seq(integer) to authenticated, service_role;

create or replace function public.findings_before_insert()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  yr text := to_char(now() at time zone 'Europe/Istanbul', 'YYYY');
  seq integer;
  today date := public.istanbul_today();
  max_due date;
  req_regulation uuid;
  req_ref text;
begin
  -- Yıl içinde sıra numarası; eşzamanlı eklemeler için yıl bazında kilit.
  perform pg_advisory_xact_lock(hashtext('findings_number_' || yr));
  select coalesce(max(split_part(number, '-', 3)::int), 0) + 1 into seq
    from public.findings where number like 'NCR-' || yr || '-%';
  new.number := format('NCR-%s-%s', yr, public.record_seq(seq));

  new.notified_at := now();
  new.raised_by := auth.uid();
  new.status := 'acik';
  new.closed_at := null;
  new.closed_by := null;
  new.closure_note := null;

  max_due := public.finding_max_due(new.level, today);
  if new.level = 'gozlem' then
    if new.due_date is not null and new.due_date < today then
      raise exception 'Vade bugünden önce olamaz' using errcode = '23514';
    end if;
  elsif new.due_date is null then
    new.due_date := max_due;
  elsif new.due_date < today then
    raise exception 'Vade bugünden önce olamaz' using errcode = '23514';
  elsif new.due_date > max_due then
    raise exception 'Vade, seviyenin azami süresini (% gün) aşamaz', max_due - today using errcode = '23514';
  end if;
  new.original_due_date := new.due_date;

  -- Tekrar eden bulgu: aynı sahada, aynı mevzuat maddesine (revizyondan bağımsız) son 24 ayda açılmış önceki bulgu.
  new.repeat_of_id := null;
  if new.requirement_id is not null then
    select rv.regulation_id, q.ref into req_regulation, req_ref
      from public.requirements q join public.regulation_revisions rv on rv.id = q.revision_id
     where q.id = new.requirement_id;
    select f.id into new.repeat_of_id
      from public.findings f
      join public.requirements q on q.id = f.requirement_id
      join public.regulation_revisions rv on rv.id = q.revision_id
     where f.area_id = new.area_id
       and rv.regulation_id = req_regulation and q.ref = req_ref
       and f.notified_at >= now() - interval '24 months'
     order by f.notified_at desc
     limit 1;
  end if;
  return new;
end $$;

create or replace function public.audits_guard()
returns trigger language plpgsql security invoker set search_path = public, pg_temp as $$
declare
  yr text := to_char(new.planned_date, 'YYYY'); -- rapor numarası denetimin planlandığı yılın sırasından gelir
  seq integer;
  area public.audit_areas;
  prog public.audit_programs;
begin
  select * into area from public.audit_areas where id = new.area_id;

  if tg_op = 'INSERT' then
    perform pg_advisory_xact_lock(hashtext('audits_number_' || yr));
    select coalesce(max(split_part(number, '-', 4)::int), 0) + 1 into seq
      from public.audits where number like 'REP-QM-' || yr || '-%';
    new.number := format('REP-QM-%s-%s', yr, public.record_seq(seq));
    new.status := 'planlandi';
    new.original_planned_date := new.planned_date;
    new.reschedule_reason := null;
    new.started_at := null; new.reported_at := null; new.report_summary := null; new.cancel_reason := null;
    if new.planned_date < public.istanbul_today() then
      raise exception 'Denetim geçmiş tarihe planlanamaz' using errcode = '23514';
    end if;
  else
    if new.number is distinct from old.number or new.original_planned_date is distinct from old.original_planned_date
       or new.program_id is distinct from old.program_id or new.area_id is distinct from old.area_id or new.type is distinct from old.type then
      raise exception 'Denetimin numarası, programı, sahası ve türü değiştirilemez' using errcode = '42501';
    end if;
    if old.status in ('raporlandi', 'iptal') and current_user in ('authenticated', 'anon') then
      raise exception 'Raporlanmış veya iptal edilmiş denetim değiştirilemez' using errcode = '42501';
    end if;
    -- 9(4): yapılamayan denetim en geç 3 ay içinde yeniden planlanır; gerekçe zorunlu.
    if new.planned_date is distinct from old.planned_date then
      if old.status <> 'planlandi' then
        raise exception 'Yalnız planlanmış denetimin tarihi değişir' using errcode = '23514';
      end if;
      if new.planned_date > (old.original_planned_date + interval '3 months')::date then
        raise exception 'Denetim ilk planlanan tarihten en çok 3 ay sonraya ertelenebilir (en geç %)',
          to_char((old.original_planned_date + interval '3 months')::date, 'DD.MM.YYYY') using errcode = '23514';
      end if;
      if new.planned_date < public.istanbul_today() then
        raise exception 'Denetim geçmiş tarihe planlanamaz' using errcode = '23514';
      end if;
      if nullif(btrim(new.reschedule_reason), '') is null or new.reschedule_reason is not distinct from old.reschedule_reason then
        raise exception 'Tarih değişikliği için gerekçe yazın' using errcode = '23514';
      end if;
    end if;
  end if;

  -- 9(7), 9(8): denetçi yetkili olmalı ve kendi idari sorumluluğundaki sahayı denetleyemez.
  if tg_op = 'INSERT' or new.lead_auditor_id is distinct from old.lead_auditor_id then
    if new.lead_auditor_id = area.manager_id then
      raise exception 'Denetçi kendi idari sorumluluğundaki sahayı denetleyemez (SHT-UYUMLULUK İZLEME 9(7))' using errcode = '23514';
    end if;
    if not exists (select 1 from public.auditor_authorizations z
                    where z.auditor_id = new.lead_auditor_id and z.area_id = new.area_id and z.active) then
      raise exception 'Baş denetçinin bu sahada denetçi yetkisi yok (SHT-UYUMLULUK İZLEME 9(8))' using errcode = '23514';
    end if;
  end if;

  if new.program_id is not null then
    select * into prog from public.audit_programs where id = new.program_id;
    if tg_op = 'INSERT' and (new.planned_date < prog.period_start or new.planned_date > prog.period_end) then
      raise exception 'Planlanan tarih program dönemi içinde olmalı' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
````

- [ ] **Step 4: Uygulayın ve bütün veritabanı testlerini çalıştırın**

```bash
npx supabase migration up
```

```bash
npm run test:db
```

Beklenen: 20 test dosyasının tamamı geçer (`All tests successful`).

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261225000001_record_numbers.sql supabase/tests/20_record_numbers.test.sql supabase/tests/05_privilege_baseline.test.sql supabase/tests/14_findings_cap.test.sql
```

```bash
git commit -m "feat: REP-QM ve NCR numaraları" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Task 2: Ek süre sınırları

Kural hem talepte hem kararda denetlenir; talep ile karar arasında süre dolabilir. CAP koşulu yalnız kararda aranır, çünkü talep CAP değerlendirilirken yapılabilir.

**Files:**
- Create: `supabase/migrations/20261225000002_extension_rules.sql`
- Test: `supabase/tests/21_extension_rules.test.sql` (yeni), `supabase/tests/05_privilege_baseline.test.sql`, `supabase/tests/14_findings_cap.test.sql` (değişir)

**Interfaces:**
- Consumes: `public.finding_max_due(level, date)` (mevcut)
- Produces: `public.finding_extension_limit(p_original_due date, p_notified timestamptz) returns date`; `public.assert_extension_allowed(f public.findings) returns void`

- [ ] **Step 1: Başarısız testi yazın**

`supabase/tests/21_extension_rules.test.sql` dosyasını oluşturun:

````sql
begin;
select plan(15);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c2000000-0000-0000-0000-000000000001', 'cm@eks.test'), ('c2000000-0000-0000-0000-000000000002', 'am@eks.test'), ('c2000000-0000-0000-0000-000000000003', 'sahip@eks.test'), ('c2000000-0000-0000-0000-000000000004', 'denetci@eks.test');
update public.profiles set active = true where id::text like 'c2000000-%';
insert into public.user_roles (user_id, role) values
  ('c2000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c2000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c2000000-0000-0000-0000-000000000003', 'post_holder'), ('c2000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c2000000-0000-0000-0000-000000000009', 'T-EKS', 'Test sahası', 'c2000000-0000-0000-0000-000000000003');

-- Tasarımdaki süre örneği: tebliğ 01.03.2027.
select is(public.finding_max_due('seviye_1', '2027-03-01'), '2027-03-11'::date, 'Seviye 1 son günü 11.03.2027');
select is(public.finding_max_due('seviye_2', '2027-03-01'), '2027-05-30'::date, 'Seviye 2 son günü 30.05.2027');
select is(public.finding_extension_limit('2027-05-30', '2027-03-01 10:00+03'), '2027-07-14'::date, 'en geç ek süre 14.07.2027');
select is(public.finding_extension_limit('2027-03-12', '2027-03-01 23:30+03'), '2027-03-17'::date, 'tek günlü sürede yarım gün aşağı yuvarlanır');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id, due_date) values
  ('d2000001-0000-0000-0000-000000000000', 'denetim', 'c2000000-0000-0000-0000-000000000009', 'seviye_1', 'S1', 'x', 'c2000000-0000-0000-0000-000000000003', null),
  ('d2000002-0000-0000-0000-000000000000', 'denetim', 'c2000000-0000-0000-0000-000000000009', 'seviye_2', 'S2', 'x', 'c2000000-0000-0000-0000-000000000003', null),
  ('d2000003-0000-0000-0000-000000000000', 'uygunsuzluk_raporu', 'c2000000-0000-0000-0000-000000000009', 'gozlem', 'Süreli gözlem', 'x', 'c2000000-0000-0000-0000-000000000003', public.istanbul_today() + 20),
  ('d2000004-0000-0000-0000-000000000000', 'otorite_denetimi', 'c2000000-0000-0000-0000-000000000009', 'seviye_1', 'SHGM S1', 'x', 'c2000000-0000-0000-0000-000000000003', public.istanbul_today() + 5),
  ('d2000005-0000-0000-0000-000000000000', 'denetim', 'c2000000-0000-0000-0000-000000000009', 'seviye_2', 'Süresi geçen', 'x', 'c2000000-0000-0000-0000-000000000003', null);
reset role;
update public.findings set due_date = public.istanbul_today() - 1 where id = 'd2000005-0000-0000-0000-000000000000';
set local role authenticated;

select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000001-0000-0000-0000-000000000000', public.istanbul_today() + 12, 'x') $$, '23514', 'Seviye 1 bulguya ek süre verilmez (P-QM-007 5.10(1))', 'Seviye 1''e ek süre istenemez');
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000005-0000-0000-0000-000000000000', public.istanbul_today() + 12, 'x') $$, '23514', 'Süresi dolmuş bulguya ek süre verilmez (P-QM-007 5.10(2))', 'süre dolduktan sonra istenemez');
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000002-0000-0000-0000-000000000000', public.istanbul_today() + 136, 'x') $$, '23514', null, 'ilk sürenin yarısından fazlası istenemez');
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000003-0000-0000-0000-000000000000', public.istanbul_today() + 31, 'x') $$, '23514', null, 'süre verilmiş gözlemde de yarı sınırı geçerlidir');
select lives_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000004-0000-0000-0000-000000000000', public.istanbul_today() + 10, 'x') $$, 'otorite bulgusunda denetleyen kuruluşun verdiği süre kaydedilebilir');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d2000002-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 80);
select public.submit_cap('d2000002-0000-0000-0000-000000000000');
select lives_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000002-0000-0000-0000-000000000000', public.istanbul_today() + 135, 'x') $$, 'ilk sürenin yarısı kadar istenebilir');

select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.decide_extension((select id from public.finding_extensions where finding_id = 'd2000002-0000-0000-0000-000000000000'), true, null) $$,
  '23514', 'Ek süre için önce CAP kabul edilmelidir (P-QM-007 5.10(2))', 'CAP kabul edilmeden onaylanamaz');
select public.review_cap('d2000002-0000-0000-0000-000000000000', true, null);
select lives_ok($$ select public.decide_extension((select id from public.finding_extensions where finding_id = 'd2000002-0000-0000-0000-000000000000'), true, null) $$, 'CAP kabulünden sonra onaylanır');
select is((select due_date from public.findings where id = 'd2000002-0000-0000-0000-000000000000'), public.istanbul_today() + 135, 'vade uzar');
select lives_ok($$ select public.decide_extension((select id from public.finding_extensions where finding_id = 'd2000004-0000-0000-0000-000000000000'), true, null) $$, 'otorite bulgusu CAP koşulu olmadan uzar');

select set_config('request.jwt.claims', '{"sub":"c2000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values ('d2000002-0000-0000-0000-000000000000', public.istanbul_today() + 136, 'x') $$, '23514', 'Bu bulguya daha önce ek süre verildi; ikinci kez verilmez (P-QM-007 5.10(2))', 'ikinci ek süre istenemez');

select * from finish();
rollback;
````

Mevcut testlerin beklentisini yeni kurala göre güncelleyin. Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/supabase/tests/05_privilege_baseline.test.sql b/supabase/tests/05_privilege_baseline.test.sql
--- a/supabase/tests/05_privilege_baseline.test.sql
+++ b/supabase/tests/05_privilege_baseline.test.sql
@@ -50,7 +50,7 @@ select is(
 select is(
   (select array_agg(distinct proname::text order by proname::text) from app_functions
     where has_function_privilege('authenticated', oid, 'EXECUTE')),
-  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'evidence_path_item', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'record_seq', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
+  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'evidence_path_item', 'finding_extension_limit', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'record_seq', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
   'authenticated yalnızca izinli yardımcı fonksiyonları çalıştırabilir'
 );
 select is(
@@ -63,6 +63,7 @@ select is(
                       'findings_before_insert', 'findings_before_update', 'findings_sync_due_item', 'due_items_finding_guard',
                       'corrective_actions_guard', 'finding_extensions_before_insert', 'finding_max_due',
                       'audits_guard', 'audits_sync_due_item', 'audit_programs_guard', 'audit_checklist_items_guard', 'findings_audit_guard', 'audit_evidence_files_guard',
+                      'assert_extension_allowed',
                       'requirement_authority_code')),
   null, 'service_role şema/tetikleyici fonksiyonlarını çalıştıramaz'
 );
diff --git a/supabase/tests/14_findings_cap.test.sql b/supabase/tests/14_findings_cap.test.sql
--- a/supabase/tests/14_findings_cap.test.sql
+++ b/supabase/tests/14_findings_cap.test.sql
@@ -158,23 +158,27 @@ select throws_ok($$ update public.findings set title = 'x' where id = 'a5000000-
 select lives_ok($$ select public.verify_finding('a5000000-0000-0000-0000-000000000002', true, 'Düzenleme yapıldı') $$,
   'gözlem CAP olmadan gerekçeyle kapatılır');
 
--- Ek süre
+-- Ek süre (sınırların tamamı 21_extension_rules testinde)
 select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
 select throws_ok($$ insert into public.finding_extensions (finding_id, requested_due_date, reason) values
   ('a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 20, 'x') $$,
   '23514', 'İstenen vade mevcut vadeden sonra olmalı', 'ek süre mevcut vadeden sonra olmalı');
+insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
+  ('a5000000-0000-0000-0000-000000000003', 'k', 'd', 'f', 'ö', public.istanbul_today() + 30);
+select public.submit_cap('a5000000-0000-0000-0000-000000000003');
 insert into public.finding_extensions (id, finding_id, requested_due_date, reason) values
-  ('a6000000-0000-0000-0000-000000000001', 'a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 120, 'Eğitim takvimi');
+  ('a6000000-0000-0000-0000-000000000001', 'a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 40, 'Eğitim takvimi');
 select throws_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000001', true, null) $$,
   '42501', null, 'sorumlu kendi ek süresine karar veremez');
 
 select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
 select throws_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000001', true, null) $$,
-  '23514', null, 'yeni vade seviyenin azami süresini (90 gün) aşamaz');
-select lives_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000001', false, 'Seviye 2 için 90 günü aşar') $$,
+  '23514', 'Ek süre için önce CAP kabul edilmelidir (P-QM-007 5.10(2))', 'CAP kabul edilmeden ek süre verilmez');
+select lives_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000001', false, 'Önce CAP değerlendirilecek') $$,
   'uyum yöneticisi talebi gerekçeyle reddeder');
+select public.review_cap('a5000000-0000-0000-0000-000000000003', true, null);
 insert into public.finding_extensions (id, finding_id, requested_due_date, reason) values
-  ('a6000000-0000-0000-0000-000000000002', 'a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 60, 'Tedarikçi bekleniyor');
+  ('a6000000-0000-0000-0000-000000000002', 'a5000000-0000-0000-0000-000000000003', public.istanbul_today() + 45, 'Tedarikçi bekleniyor');
 select throws_ok($$ select public.decide_extension('a6000000-0000-0000-0000-000000000002', true, null) $$,
   '42501', 'Ek süre talebini talep eden kişi onaylayamaz', 'talep eden kişi onaylayamaz');
 
@@ -183,7 +187,7 @@ select lives_ok($$ select public.decide_extension('a6000000-0000-0000-0000-00000
 select results_eq($$ select f.due_date, f.original_due_date, s.extended, d.due_date from public.findings f
   join public.findings_status s on s.id = f.id join public.due_items d on d.source_id = f.id and d.state = 'open'
   where f.id = 'a5000000-0000-0000-0000-000000000003' $$,
-  $$ values (public.istanbul_today() + 60, public.istanbul_today() + 30, true, public.istanbul_today() + 60) $$,
+  $$ values (public.istanbul_today() + 45, public.istanbul_today() + 30, true, public.istanbul_today() + 45) $$,
   'vade ve vade işi uzar, ilk vade korunur');
 
 -- aal1 oturum hiçbir şey görmez
````

- [ ] **Step 2: Testin başarısız olduğunu görün**

```bash
npm run test:db
```

Beklenen: `21_extension_rules` "function public.finding_extension_limit(unknown, unknown) does not exist" ile durur; `14_findings_cap` 43. test ve `05_privilege_baseline` 7. test başarısız olur. Diğer dosyalar geçer.

- [ ] **Step 3: Migrasyonu yazın**

`supabase/migrations/20261225000002_extension_rules.sql` dosyasını oluşturun:

````sql
-- Ek süre kuralları (P-QM-007 5.9, 5.10(1)-(3)): Seviye 1'e verilmez; Seviye 2'ye ve süre verilmiş gözleme bir kez,
-- süre dolmadan, kabul edilmiş CAP ile ve ilk sürenin en fazla yarısı kadar verilir.
-- Otorite denetimi bulgularında denetleyen kuruluşun süresi geçerli olduğu için önceki kural sürer (5.9(4)).

-- İlk süre tebliğ gününden ilk vadeye kadardır; yarısı tam güne aşağı yuvarlanır.
create or replace function public.finding_extension_limit(p_original_due date, p_notified timestamptz)
returns date language sql immutable set search_path = public, pg_temp as $$
  select p_original_due + (p_original_due - (p_notified at time zone 'Europe/Istanbul')::date) / 2;
$$;
revoke execute on function public.finding_extension_limit(date, timestamptz) from public, anon;
grant execute on function public.finding_extension_limit(date, timestamptz) to authenticated, service_role;

create or replace function public.assert_extension_allowed(f public.findings)
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if f.level = 'seviye_1' then
    raise exception 'Seviye 1 bulguya ek süre verilmez (P-QM-007 5.10(1))' using errcode = '23514';
  end if;
  if f.due_date < public.istanbul_today() then
    raise exception 'Süresi dolmuş bulguya ek süre verilmez (P-QM-007 5.10(2))' using errcode = '23514';
  end if;
  if exists (select 1 from public.finding_extensions e where e.finding_id = f.id and e.decision = 'onaylandi') then
    raise exception 'Bu bulguya daha önce ek süre verildi; ikinci kez verilmez (P-QM-007 5.10(2))' using errcode = '23514';
  end if;
end $$;
revoke execute on function public.assert_extension_allowed(public.findings) from public, anon, authenticated, service_role;

create or replace function public.finding_extensions_before_insert()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  select * into f from public.findings where id = new.finding_id;
  if f.id is null or f.status = 'kapandi' then
    raise exception 'Ek süre yalnız açık bulgu için istenir' using errcode = '23514';
  end if;
  if f.due_date is null then
    raise exception 'Vadesi olmayan bulgu için ek süre istenmez' using errcode = '23514';
  end if;
  if f.source <> 'otorite_denetimi' then
    perform public.assert_extension_allowed(f);
    if new.requested_due_date > public.finding_extension_limit(f.original_due_date, f.notified_at) then
      raise exception 'Ek süre ilk sürenin yarısını aşamaz (en geç %)',
        to_char(public.finding_extension_limit(f.original_due_date, f.notified_at), 'DD.MM.YYYY') using errcode = '23514';
    end if;
  end if;
  if new.requested_due_date <= f.due_date then
    raise exception 'İstenen vade mevcut vadeden sonra olmalı' using errcode = '23514';
  end if;
  new.requested_by := auth.uid();
  new.previous_due_date := f.due_date;
  new.decision := 'bekliyor';
  new.decided_by := null;
  new.decided_at := null;
  new.decision_note := null;
  return new;
end $$;

create or replace function public.decide_extension(p_extension uuid, p_approve boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  e public.finding_extensions;
  f public.findings;
  max_due date;
begin
  if not (public.is_cm_editor() or public.has_role('accountable_manager')) then
    raise exception 'Ek süre kararını uyum yöneticisi veya sorumlu müdür verir' using errcode = '42501';
  end if;
  select * into e from public.finding_extensions where id = p_extension for update;
  if e.id is null or e.decision <> 'bekliyor' then
    raise exception 'Karar bekleyen ek süre talebi yok' using errcode = '23514';
  end if;
  if e.requested_by = auth.uid() then
    raise exception 'Ek süre talebini talep eden kişi onaylayamaz' using errcode = '42501';
  end if;
  if not p_approve and nullif(btrim(p_note), '') is null then
    raise exception 'Ret gerekçesi zorunludur' using errcode = '23514';
  end if;
  select * into f from public.findings where id = e.finding_id for update;
  if f.status = 'kapandi' then
    raise exception 'Kapanmış bulgu için ek süre verilemez' using errcode = '23514';
  end if;
  if p_approve then
    if f.source = 'otorite_denetimi' then
      -- SHGM ve diğer dış denetimlerde süreyi denetleyen kuruluş belirler (P-QM-007 5.9(4)); üst sınır SHT-DENETİM 12(3).
      max_due := public.finding_max_due(f.level, public.istanbul_today());
    else
      perform public.assert_extension_allowed(f);
      if not exists (select 1 from public.corrective_actions c
                      where c.finding_id = f.id and c.status in ('onaylandi', 'uygulandi')) then
        raise exception 'Ek süre için önce CAP kabul edilmelidir (P-QM-007 5.10(2))' using errcode = '23514';
      end if;
      max_due := public.finding_extension_limit(f.original_due_date, f.notified_at);
    end if;
    if max_due is not null and e.requested_due_date > max_due then
      raise exception 'Yeni vade azami ek süreyi aşamaz (en geç %)', to_char(max_due, 'DD.MM.YYYY') using errcode = '23514';
    end if;
    if f.due_date is not null and e.requested_due_date <= f.due_date then
      raise exception 'Yeni vade mevcut vadeden sonra olmalı' using errcode = '23514';
    end if;
    update public.findings set due_date = e.requested_due_date where id = f.id;
  end if;
  update public.finding_extensions
     set decision = case when p_approve then 'onaylandi'::public.extension_decision else 'reddedildi'::public.extension_decision end,
         decided_by = auth.uid(), decided_at = now(), decision_note = nullif(btrim(p_note), '')
   where id = e.id;
end $$;
````

- [ ] **Step 4: Uygulayın ve bütün veritabanı testlerini çalıştırın**

```bash
npx supabase migration up
```

```bash
npm run test:db
```

Beklenen: 21 test dosyasının tamamı geçer (`All tests successful`).

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261225000002_extension_rules.sql supabase/tests/21_extension_rules.test.sql supabase/tests/05_privilege_baseline.test.sql supabase/tests/14_findings_cap.test.sql
```

```bash
git commit -m "feat: ek süre kuralları P-QM-007 5.10 ile uyumlu" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Task 3: Seviye 2 yükseltmesi

Kural kapalı gelir. Direktör listeyi onaylayınca listedeki bulgular hemen yükselir; ekranda görmediği bir bulgu varsa işlem durur. Cron 05:05 UTC'de çalışır: vade taramasından (05:00) sonra, e-posta gönderiminden (05:15) önce.

**Files:**
- Create: `supabase/migrations/20261225000003_level_escalation.sql`
- Test: `supabase/tests/22_level_escalation.test.sql` (yeni), `supabase/tests/05_privilege_baseline.test.sql` (değişir)

**Interfaces:**
- Consumes: `finding_extensions`, `due_items`, `notifications` (mevcut)
- Produces: `findings.escalated_at timestamptz`; tablo `finding_rule_settings(escalation_enabled_at, escalation_enabled_by)`; görünüm `findings_to_escalate(id, number, title, owner_id, due_date)`; `enable_level_escalation(p_reviewed uuid[]) returns integer`; `run_finding_rules() returns integer`; bildirim nedenleri `level_raised`, `extension_pending`

- [ ] **Step 1: Başarısız testi yazın**

`supabase/tests/22_level_escalation.test.sql` dosyasını oluşturun:

````sql
begin;
select plan(21);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c3000000-0000-0000-0000-000000000001', 'cm@yuk.test'), ('c3000000-0000-0000-0000-000000000002', 'am@yuk.test'), ('c3000000-0000-0000-0000-000000000003', 'sahip@yuk.test'), ('c3000000-0000-0000-0000-000000000004', 'denetci@yuk.test');
update public.profiles set active = true where id::text like 'c3000000-%';
insert into public.user_roles (user_id, role) values
  ('c3000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c3000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c3000000-0000-0000-0000-000000000003', 'post_holder'), ('c3000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c3000000-0000-0000-0000-000000000009', 'T-YUK', 'Test sahası', 'c3000000-0000-0000-0000-000000000003');
insert into public.finding_level_rules (level, max_days) values ('seviye_1', 10), ('seviye_2', 90), ('gozlem', null) on conflict do nothing;
-- Yerel veritabanındaki gerçek kayıtlar sonucu etkilemesin (işlem sonunda geri alınır).
update public.finding_rule_settings set escalation_enabled_at = null, escalation_enabled_by = null;
update public.findings set due_date = public.istanbul_today() + 30 where level = 'seviye_2' and status <> 'kapandi' and due_date < public.istanbul_today();
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id, due_date) values
  ('d3000001-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Geçmiş 1', 'x', 'c3000000-0000-0000-0000-000000000003', null),
  ('d3000002-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Bugün dolan', 'x', 'c3000000-0000-0000-0000-000000000003', public.istanbul_today()),
  ('d3000003-0000-0000-0000-000000000000', 'otorite_denetimi', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'SHGM', 'x', 'c3000000-0000-0000-0000-000000000003', null),
  ('d3000004-0000-0000-0000-000000000000', 'uygunsuzluk_raporu', 'c3000000-0000-0000-0000-000000000009', 'gozlem', 'Süreli gözlem', 'x', 'c3000000-0000-0000-0000-000000000003', public.istanbul_today() + 5),
  ('d3000005-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Sonradan geçen', 'x', 'c3000000-0000-0000-0000-000000000003', null),
  ('d3000006-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_2', 'Yedi gün kalan', 'x', 'c3000000-0000-0000-0000-000000000003', public.istanbul_today() + 7);
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
insert into public.finding_extensions (finding_id, requested_due_date, reason) values
  ('d3000001-0000-0000-0000-000000000000', public.istanbul_today() + 100, 'Bekleyen'), ('d3000006-0000-0000-0000-000000000000', public.istanbul_today() + 9, 'Yedi gün kala');
reset role;
select set_config('request.jwt.claims', '', true);
update public.findings set due_date = public.istanbul_today() - 1 where id in ('d3000001-0000-0000-0000-000000000000', 'd3000003-0000-0000-0000-000000000000', 'd3000004-0000-0000-0000-000000000000');

-- Kural kapalıyken yalnız hatırlatma çalışır.
select is(public.run_finding_rules(), 0, 'kural açılmadan bulgu yükselmez');
select is((select level::text from public.findings where id = 'd3000001-0000-0000-0000-000000000000'), 'seviye_2', 'süresi geçmiş bulgu habersiz yükselmez');
select results_eq($$ select n.recipient_id from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id::text like 'c3000000-%' and n.reason = 'extension_pending' and d.source_id = 'd3000006-0000-0000-0000-000000000000' $$, $$ values ('c3000000-0000-0000-0000-000000000001'::uuid) $$, 'karar bekleyen ek süre 7 gün kala Direktör''e hatırlatılır');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.enable_level_escalation(array['d3000001-0000-0000-0000-000000000000']::uuid[]) $$, '42501', null, 'bulgu sahibi kuralı açamaz');
select throws_ok($$ select public.run_finding_rules() $$, '42501', null, 'kullanıcı günlük kuralı çalıştıramaz');
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.enable_level_escalation(array['d3000001-0000-0000-0000-000000000000']::uuid[]) $$, '42501', null, 'sorumlu müdür kuralı açamaz');
select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select results_eq($$ select id from public.findings_to_escalate where owner_id = 'c3000000-0000-0000-0000-000000000003' $$, $$ values ('d3000001-0000-0000-0000-000000000000'::uuid) $$,
  'liste yalnız süresi geçmiş iç Seviye 2 bulguları içerir');
select throws_ok($$ select public.enable_level_escalation('{}'::uuid[]) $$, '23514', 'Liste değişti; sayfayı yenileyip yeniden inceleyin', 'görülmeyen bulgu varken kural açılmaz');
select is(public.enable_level_escalation(array(select id from public.findings_to_escalate)), 1, 'Direktör listeyi onaylayınca bulgu yükselir');
select throws_ok($$ select public.enable_level_escalation('{}'::uuid[]) $$, '23514', 'Yükseltme kuralı zaten açık', 'kural ikinci kez açılmaz');
select results_eq($$ select level::text, due_date, escalated_at is not null, status::text from public.findings where id = 'd3000001-0000-0000-0000-000000000000' $$,
  $$ values ('seviye_1', public.istanbul_today() - 1, true, 'acik') $$, 'Seviye 1 olur, yeni süre verilmez');
select results_eq($$ select decision::text, decided_by, decision_note from public.finding_extensions where finding_id = 'd3000001-0000-0000-0000-000000000000' $$,
  $$ values ('reddedildi', null::uuid, 'Süre karar verilmeden doldu; bulgu Seviye 1''e yükseldi.') $$, 'karar bekleyen talep yükseltmeyi durdurmaz ve kapanır');
select throws_ok($$ update public.findings set level = 'seviye_2' where id = 'd3000001-0000-0000-0000-000000000000' $$, '23514', 'Süresi geçtiği için yükseltilmiş bulgunun seviyesi değiştirilemez', 'yükseltme elle geri alınamaz');
select throws_ok($$ update public.findings set escalated_at = null where id = 'd3000001-0000-0000-0000-000000000000' $$, '42501', null, 'yükseltme zamanı kullanıcı tarafından değiştirilemez');

select set_config('request.jwt.claims', '{"sub":"c3000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d3000001-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 3);
select lives_ok($$ select public.submit_cap('d3000001-0000-0000-0000-000000000000') $$, 'süresi geçmiş bulgunun CAP''i yine sunulabilir');

reset role;
select set_config('request.jwt.claims', '', true);
select results_eq($$ select n.recipient_id from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id::text like 'c3000000-%' and n.reason = 'level_raised' and d.source_id = 'd3000001-0000-0000-0000-000000000000' order by 1 $$, $$ values ('c3000000-0000-0000-0000-000000000001'::uuid), ('c3000000-0000-0000-0000-000000000002'::uuid) $$, 'sorumlu müdüre ve Direktör''e hemen bildirilir');
update public.findings set due_date = public.istanbul_today() - 1 where id = 'd3000005-0000-0000-0000-000000000000';
select is(public.run_finding_rules(), 1, 'kural açıkken günlük tarama süresi geçen bulguyu yükseltir');
select is(public.run_finding_rules(), 0, 'aynı gün ikinci çalışma yeni işlem yapmaz');
select results_eq($$ select level::text from public.findings where id in ('d3000002-0000-0000-0000-000000000000', 'd3000003-0000-0000-0000-000000000000', 'd3000004-0000-0000-0000-000000000000') order by id $$,
  $$ values ('seviye_2'), ('seviye_2'), ('gozlem') $$, 'son günü bugün olan, otorite bulgusu ve gözlem yükselmez');
select is((select count(*)::int from cron.job where jobname = 'run-finding-rules'), 1, 'günlük iş tanımlı');

-- Süresi geçen Seviye 1, sorumlu müdüre ilk gün bir kez bildirilir (haftalık bildirim ayrıca sürer).
insert into public.findings (id, source, area_id, level, title, description, owner_id) values
  ('d3000007-0000-0000-0000-000000000000', 'denetim', 'c3000000-0000-0000-0000-000000000009', 'seviye_1', 'Geciken S1', 'x', 'c3000000-0000-0000-0000-000000000003');
update public.findings set due_date = public.istanbul_today() - 1 where id = 'd3000007-0000-0000-0000-000000000000';
select public.run_finding_rules();
select public.run_finding_rules();
select results_eq($$ select n.recipient_id, count(*)::int from public.notifications n join public.due_items d on d.id = n.due_item_id
  where n.recipient_id::text like 'c3000000-%' and n.reason = 'escalation' and d.source_id = 'd3000007-0000-0000-0000-000000000000' group by 1 $$,
  $$ values ('c3000000-0000-0000-0000-000000000002'::uuid, 1) $$, 'süresi geçen Seviye 1 sorumlu müdüre ilk gün bildirilir');

select * from finish();
rollback;
````

Mevcut testlerin beklentisini yeni kurala göre güncelleyin. Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/supabase/tests/05_privilege_baseline.test.sql b/supabase/tests/05_privilege_baseline.test.sql
--- a/supabase/tests/05_privilege_baseline.test.sql
+++ b/supabase/tests/05_privilege_baseline.test.sql
@@ -50,7 +50,7 @@ select is(
 select is(
   (select array_agg(distinct proname::text order by proname::text) from app_functions
     where has_function_privilege('authenticated', oid, 'EXECUTE')),
-  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'evidence_path_item', 'finding_extension_limit', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'record_seq', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
+  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'enable_level_escalation', 'evidence_path_item', 'finding_extension_limit', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'record_seq', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
   'authenticated yalnızca izinli yardımcı fonksiyonları çalıştırabilir'
 );
 select is(
@@ -63,7 +63,7 @@ select is(
                       'findings_before_insert', 'findings_before_update', 'findings_sync_due_item', 'due_items_finding_guard',
                       'corrective_actions_guard', 'finding_extensions_before_insert', 'finding_max_due',
                       'audits_guard', 'audits_sync_due_item', 'audit_programs_guard', 'audit_checklist_items_guard', 'findings_audit_guard', 'audit_evidence_files_guard',
-                      'assert_extension_allowed',
+                      'assert_extension_allowed', 'escalate_level2_findings',
                       'requirement_authority_code')),
   null, 'service_role şema/tetikleyici fonksiyonlarını çalıştıramaz'
 );
````

- [ ] **Step 2: Testin başarısız olduğunu görün**

```bash
npm run test:db
```

Beklenen: `22_level_escalation` "relation \"public.finding_rule_settings\" does not exist" ile durur; `05_privilege_baseline` 7. test başarısız olur. Diğer dosyalar geçer.

- [ ] **Step 3: Migrasyonu yazın**

`supabase/migrations/20261225000003_level_escalation.sql` dosyasını oluşturun:

````sql
-- Süresinde kapatılamayan Seviye 2 bulgu Seviye 1'e yükselir, yeni süre verilmez, sorumlu müdüre hemen bildirilir
-- (P-QM-007 5.10(4), K6). Otorite denetimi bulguları yükseltilmez (5.9(4)).
-- Kural kapalı gelir: Direktör, süresi geçmiş mevcut bulguların listesini görüp açar.

alter table public.findings add column escalated_at timestamptz;

create table public.finding_rule_settings (
  id boolean primary key default true check (id),
  escalation_enabled_at timestamptz,
  escalation_enabled_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((escalation_enabled_at is null) = (escalation_enabled_by is null))
);
insert into public.finding_rule_settings default values;
alter table public.finding_rule_settings enable row level security;
revoke all on public.finding_rule_settings from anon;
revoke insert, update, delete, truncate on public.finding_rule_settings from authenticated;
create policy finding_rule_settings_aal2 on public.finding_rule_settings as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy finding_rule_settings_active on public.finding_rule_settings as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());
create policy finding_rule_settings_select on public.finding_rule_settings for select to authenticated using (public.is_manager());
select public.enable_server_timestamps('public.finding_rule_settings');
select public.enable_audit('public.finding_rule_settings');

-- Yükseltilecek bulgular tek yerden tanımlanır: ekran, açma işlemi ve günlük kural aynı listeyi kullanır.
create view public.findings_to_escalate with (security_invoker = true) as
select f.id, f.number, f.title, f.owner_id, f.due_date
  from public.findings f
 where f.level = 'seviye_2' and f.status <> 'kapandi' and f.source <> 'otorite_denetimi'
   and f.escalated_at is null and f.due_date < public.istanbul_today();
revoke all on public.findings_to_escalate from anon;
revoke insert, update, delete, truncate on public.findings_to_escalate from authenticated;
grant select on public.findings_to_escalate to authenticated;

alter table public.notifications drop constraint notifications_reason_check;
alter table public.notifications add constraint notifications_reason_check
  check (reason in ('due_in_7', 'due_today', 'overdue', 'escalation', 'level_raised', 'extension_pending'));

-- Yükseltmede kapanan talepte karar veren kişi yoktur; karar zamanı ve gerekçesi yine zorunludur.
alter table public.finding_extensions drop constraint finding_extensions_check;
alter table public.finding_extensions add constraint finding_extensions_check
  check (decision = 'bekliyor' or (decided_at is not null and (decided_by is not null or decision = 'reddedildi')));

create or replace function public.findings_before_update()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.number is distinct from old.number or new.notified_at is distinct from old.notified_at
     or new.raised_by is distinct from old.raised_by or new.source is distinct from old.source
     or new.original_due_date is distinct from old.original_due_date
     or new.repeat_of_id is distinct from old.repeat_of_id then
    raise exception 'Bulgunun numarası, kaynağı, tebliğ zamanı ve tekrar bağlantısı değiştirilemez' using errcode = '42501';
  end if;
  if old.status = 'kapandi' then
    raise exception 'Kapanmış bulgu değiştirilemez' using errcode = '42501';
  end if;
  if old.escalated_at is not null and (new.level, new.escalated_at) is distinct from (old.level, old.escalated_at) then
    raise exception 'Süresi geçtiği için yükseltilmiş bulgunun seviyesi değiştirilemez' using errcode = '23514';
  end if;
  -- Süre aşımıyla yükseltme (run_finding_rules): yeni süre verilmez, vade olduğu gibi kalır (K6).
  if new.level is distinct from old.level and new.escalated_at is null then
    if old.status <> 'acik' then
      raise exception 'Seviye yalnız CAP sunulmadan önce değiştirilebilir' using errcode = '23514';
    end if;
    if exists (select 1 from public.finding_extensions e where e.finding_id = old.id and e.decision = 'onaylandi') then
      raise exception 'Ek süre verilmiş bulgunun seviyesi değiştirilemez' using errcode = '23514';
    end if;
    -- Yeni seviyenin süresi tebliğ gününden yeniden hesaplanır.
    new.due_date := public.finding_max_due(new.level, (old.notified_at at time zone 'Europe/Istanbul')::date);
    new.original_due_date := new.due_date;
  end if;
  if new.level <> 'gozlem' and new.due_date is null then
    raise exception 'Seviye 1 ve 2 bulgunun vadesi olmalı' using errcode = '23514';
  end if;
  return new;
end $$;

create or replace function public.submit_cap(p_finding uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
  c public.corrective_actions;
begin
  select * into f from public.findings where id = p_finding for update;
  if f.id is null or not (f.owner_id = auth.uid() or public.is_cm_editor()) then
    raise exception 'CAP''i yalnız bulgunun sorumlusu veya uyum yöneticisi sunar' using errcode = '42501';
  end if;
  if f.status <> 'acik' then
    raise exception 'CAP yalnız açık bulgu için sunulur' using errcode = '23514';
  end if;
  select * into c from public.corrective_actions where finding_id = p_finding for update;
  if c.id is null or c.status not in ('taslak', 'reddedildi') then
    raise exception 'Sunulacak CAP taslağı yok' using errcode = '23514';
  end if;
  if nullif(btrim(c.root_cause), '') is null or nullif(btrim(c.correction), '') is null
     or nullif(btrim(c.corrective_action), '') is null or nullif(btrim(c.preventive_action), '') is null
     or c.target_date is null then
    raise exception 'Kök neden, düzeltme, düzeltici faaliyet, önleyici faaliyet ve hedef tarih zorunludur' using errcode = '23514';
  end if;
  if c.target_date < public.istanbul_today() then
    raise exception 'Hedef tarih bugünden önce olamaz' using errcode = '23514';
  end if;
  -- Süresi geçmiş bulguda ek süre verilmediği için CAP'in sunulabilmesi gerekir; vade değişmez, bulgu gecikmiş kalır.
  if f.due_date >= public.istanbul_today() and c.target_date > f.due_date then
    raise exception 'Hedef tarih bulgunun vadesini (%) aşamaz; gerekirse ek süre isteyin', to_char(f.due_date, 'DD.MM.YYYY') using errcode = '23514';
  end if;
  update public.corrective_actions
     set status = 'onay_bekliyor', submitted_at = now(), reviewed_by = null, reviewed_at = null
   where id = c.id;
  update public.findings set status = 'cap_onay_bekliyor' where id = p_finding;
end $$;

create or replace function public.escalate_level2_findings()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f record;
  n integer := 0;
begin
  for f in
    select x.id from public.findings x
     where x.id in (select t.id from public.findings_to_escalate t) order by x.number for update
  loop
    update public.finding_extensions
       set decision = 'reddedildi', decided_at = now(),
           decision_note = 'Süre karar verilmeden doldu; bulgu Seviye 1''e yükseldi.'
     where finding_id = f.id and decision = 'bekliyor';
    update public.findings set level = 'seviye_1', escalated_at = now() where id = f.id;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date)
    select d.id, ur.user_id, 'level_raised', public.istanbul_today()
      from public.due_items d
      join public.user_roles ur on ur.role in ('accountable_manager', 'compliance_manager')
      join public.profiles p on p.id = ur.user_id and p.active
     where d.source_table = 'findings' and d.source_id = f.id and d.state = 'open'
    on conflict do nothing;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function public.escalate_level2_findings() from public, anon, authenticated, service_role;

-- Günlük kural: (1) karar bekleyen ek süre için 7 gün kala ve son gün Direktör'e hatırlatma, (2) süresi geçen Seviye 1 için
-- sorumlu müdüre ilk gün bildirim (5.10(1); haftalık bildirim sürer), (3) kural açıksa yükseltme.
create or replace function public.run_finding_rules()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
begin
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select d.id, ur.user_id, 'extension_pending', today
    from public.finding_extensions e
    join public.due_items d on d.source_table = 'findings' and d.source_id = e.finding_id and d.state = 'open'
    join public.user_roles ur on ur.role = 'compliance_manager'
    join public.profiles p on p.id = ur.user_id and p.active
   where e.decision = 'bekliyor' and d.due_date in (today, today + 7)
  on conflict do nothing;

  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select d.id, ur.user_id, 'escalation', today
    from public.findings f
    join public.due_items d on d.source_table = 'findings' and d.source_id = f.id and d.state = 'open'
    join public.user_roles ur on ur.role = 'accountable_manager'
    join public.profiles p on p.id = ur.user_id and p.active
   where f.level = 'seviye_1' and f.status <> 'kapandi' and f.due_date < today and f.escalated_at is null
     and not exists (select 1 from public.notifications n where n.due_item_id = d.id and n.recipient_id = ur.user_id
                      and n.reason = 'escalation' and n.for_date > f.due_date)
  on conflict do nothing;

  if not exists (select 1 from public.finding_rule_settings where escalation_enabled_at is not null) then
    return 0;
  end if;
  return public.escalate_level2_findings();
end $$;
revoke execute on function public.run_finding_rules() from public, anon, authenticated;
grant execute on function public.run_finding_rules() to service_role;

-- Direktör ekranda gördüğü listeyi onaylayarak kuralı açar; liste arada değiştiyse işlem durur.
create or replace function public.enable_level_escalation(p_reviewed uuid[])
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Yükseltme kuralını yalnız Emniyet ve Uyumluluk İzleme Direktörü açar' using errcode = '42501';
  end if;
  perform 1 from public.finding_rule_settings where escalation_enabled_at is null for update;
  if not found then
    raise exception 'Yükseltme kuralı zaten açık' using errcode = '23514';
  end if;
  if exists (select 1 from public.findings_to_escalate t where t.id <> all (coalesce(p_reviewed, '{}'::uuid[]))) then
    raise exception 'Liste değişti; sayfayı yenileyip yeniden inceleyin' using errcode = '23514';
  end if;
  update public.finding_rule_settings set escalation_enabled_at = now(), escalation_enabled_by = auth.uid() where id;
  return public.escalate_level2_findings();
end $$;
revoke execute on function public.enable_level_escalation(uuid[]) from public, anon, service_role;
grant execute on function public.enable_level_escalation(uuid[]) to authenticated;

-- Vade taramasından (05:00 UTC) sonra, e-posta gönderiminden (05:15 UTC) önce.
select cron.schedule('run-finding-rules', '5 5 * * *', $$select public.run_finding_rules()$$);
````

- [ ] **Step 4: Uygulayın ve bütün veritabanı testlerini çalıştırın**

```bash
npx supabase migration up
```

```bash
npm run test:db
```

Beklenen: 22 test dosyasının tamamı geçer (`All tests successful`).

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261225000003_level_escalation.sql supabase/tests/22_level_escalation.test.sql supabase/tests/05_privilege_baseline.test.sql
```

```bash
git commit -m "feat: süresi geçen Seviye 2 bulgu Seviye 1 olur" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Task 4: Etkinlik değerlendirmesi

Kapatma artık yalnız uygulamayı doğrular. Etkinlik ayrı kayıt ve ayrı vadeli iştir; sahaya planlı denetim eklenince, ertelenince veya iptal edilince Seviye 2'nin tarihi kendiliğinden değişir.

**Files:**
- Create: `supabase/migrations/20261225000004_due_kind_effectiveness.sql`
- Create: `supabase/migrations/20261225000005_effectiveness.sql`
- Test: `supabase/tests/23_effectiveness.test.sql` (yeni), `supabase/tests/05_privilege_baseline.test.sql`, `supabase/tests/14_findings_cap.test.sql` (değişir)

**Interfaces:**
- Consumes: `findings.escalated_at` (Task 3), `finding_extension_limit` (Task 2)
- Produces: tablo `finding_effectiveness_checks`; `record_effectiveness(p_finding uuid, p_effective boolean, p_note text, p_level finding_level default null) returns uuid`; `findings_status` görünümüne `escalated_at, extension_limit, effectiveness_due_on, effectiveness_result, effectiveness_note, effectiveness_at, follow_up_id, follow_up_number`

- [ ] **Step 1: Başarısız testi yazın**

`supabase/tests/23_effectiveness.test.sql` dosyasını oluşturun:

````sql
begin;
select plan(20);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('c4000000-0000-0000-0000-000000000001', 'cm@etk.test'), ('c4000000-0000-0000-0000-000000000002', 'am@etk.test'), ('c4000000-0000-0000-0000-000000000003', 'sahip@etk.test'), ('c4000000-0000-0000-0000-000000000004', 'denetci@etk.test');
update public.profiles set active = true where id::text like 'c4000000-%';
insert into public.user_roles (user_id, role) values
  ('c4000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c4000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c4000000-0000-0000-0000-000000000003', 'post_holder'), ('c4000000-0000-0000-0000-000000000004', 'staff');
insert into public.audit_areas (id, code, name, manager_id) values ('c4000000-0000-0000-0000-000000000009', 'T-ETK', 'Test sahası', 'c4000000-0000-0000-0000-000000000003');
insert into public.auditor_authorizations (auditor_id, area_id) values ('c4000000-0000-0000-0000-000000000004', 'c4000000-0000-0000-0000-000000000009');
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"c4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.findings (id, source, area_id, level, title, description, owner_id) values
  ('d4000001-0000-0000-0000-000000000000', 'denetim', 'c4000000-0000-0000-0000-000000000009', 'seviye_1', 'Bir', 'x', 'c4000000-0000-0000-0000-000000000003'),
  ('d4000002-0000-0000-0000-000000000000', 'denetim', 'c4000000-0000-0000-0000-000000000009', 'seviye_2', 'İki', 'x', 'c4000000-0000-0000-0000-000000000003'),
  ('d4000003-0000-0000-0000-000000000000', 'uygunsuzluk_raporu', 'c4000000-0000-0000-0000-000000000009', 'gozlem', 'Gözlem', 'x', 'c4000000-0000-0000-0000-000000000003');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d4000001-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 5);
select public.submit_cap('d4000001-0000-0000-0000-000000000000'); select public.review_cap('d4000001-0000-0000-0000-000000000000', true, null); select public.mark_cap_implemented('d4000001-0000-0000-0000-000000000000', 'yapıldı'); select public.verify_finding('d4000001-0000-0000-0000-000000000000', true, 'Kanıt görüldü');
insert into public.corrective_actions (finding_id, root_cause, correction, corrective_action, preventive_action, target_date) values
  ('d4000002-0000-0000-0000-000000000000', 'k', 'd', 'f', 'ö', public.istanbul_today() + 5);
select public.submit_cap('d4000002-0000-0000-0000-000000000000'); select public.review_cap('d4000002-0000-0000-0000-000000000000', true, null); select public.mark_cap_implemented('d4000002-0000-0000-0000-000000000000', 'yapıldı'); select public.verify_finding('d4000002-0000-0000-0000-000000000000', true, 'Kanıt görüldü');
select public.verify_finding('d4000003-0000-0000-0000-000000000000', true, 'Kapandı');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000001-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '3 months')::date, 'Seviye 1 kapanıştan 3 ay sonra değerlendirilir');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000002-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '12 months')::date, 'planlı denetim yoksa Seviye 2 en geç 12 ayda değerlendirilir');
select is((select count(*)::int from public.finding_effectiveness_checks where finding_id = 'd4000003-0000-0000-0000-000000000000'), 0, 'gözlem için değerlendirme açılmaz');
select results_eq($$ select d.kind::text, d.due_date, d.state::text from public.due_items d join public.finding_effectiveness_checks c on c.id = d.source_id where c.finding_id = 'd4000001-0000-0000-0000-000000000000' $$,
  $$ values ('effectiveness', (public.istanbul_today() + interval '3 months')::date, 'open') $$, 'değerlendirme için vadeli iş açılır');

insert into public.audit_programs (id, title, period_start, period_end) values
  ('c4000000-0000-0000-0000-000000000005', 'P', public.istanbul_today(), (public.istanbul_today() + interval '1 year' - interval '1 day')::date);
insert into public.audits (id, program_id, area_id, type, title, planned_date, lead_auditor_id) values
  ('c4000000-0000-0000-0000-000000000006', 'c4000000-0000-0000-0000-000000000005', 'c4000000-0000-0000-0000-000000000009', 'planli', 'Yıllık', public.istanbul_today() + 60, 'c4000000-0000-0000-0000-000000000004');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000002-0000-0000-0000-000000000000'), public.istanbul_today() + 60, 'Seviye 2 sahanın sonraki planlı denetimine çekilir');
update public.audits set planned_date = public.istanbul_today() + 70, reschedule_reason = 'Program' where id = 'c4000000-0000-0000-0000-000000000006';
select is((select d.due_date from public.due_items d join public.finding_effectiveness_checks c on c.id = d.source_id where c.finding_id = 'd4000002-0000-0000-0000-000000000000'), public.istanbul_today() + 70, 'denetim ertelenince iş de kayar');
select public.cancel_audit('c4000000-0000-0000-0000-000000000006', 'Süreç kaldırıldı');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000002-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '12 months')::date, 'denetim iptal edilince 12 ay sınırına döner');
select is((select due_date from public.finding_effectiveness_checks where finding_id = 'd4000001-0000-0000-0000-000000000000'), (public.istanbul_today() + interval '3 months')::date, 'Seviye 1 tarihi denetimden etkilenmez');

select throws_ok($$ update public.finding_effectiveness_checks set result = 'etkin' $$, '42501', null, 'sonuç doğrudan yazılamaz');
select throws_ok($$ update public.due_items set state = 'done' where kind = 'effectiveness' $$, '42501', null, 'değerlendirme işi Görevlerim''den kapatılamaz');
select throws_ok($$ select public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, ' ') $$, '23514', null, 'açıklama zorunludur');
select throws_ok($$ select public.record_effectiveness('d4000002-0000-0000-0000-000000000000', false, 'Tekrarlıyor') $$, '23514', 'Yeni bulgunun seviyesini seçin (Seviye 1 veya Seviye 2)', 'etkisiz sonuçta seviye zorunludur');
select set_config('request.jwt.claims', '{"sub":"c4000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select throws_ok($$ select public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, 'Tamam') $$, '42501', null, 'bulgu sahibi değerlendiremez');
select set_config('request.jwt.claims', '{"sub":"c4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select is(public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, 'Tekrar yok'), null, 'etkin sonuç yeni bulgu açmaz');
select is((select d.state::text from public.due_items d join public.finding_effectiveness_checks c on c.id = d.source_id where c.finding_id = 'd4000001-0000-0000-0000-000000000000'), 'done', 'sonuç girilince iş kapanır');
select throws_ok($$ select public.record_effectiveness('d4000001-0000-0000-0000-000000000000', true, 'Yine') $$, '23514', 'Bekleyen etkinlik değerlendirmesi yok', 'değerlendirme bir kez yapılır');
select isnt(public.record_effectiveness('d4000002-0000-0000-0000-000000000000', false, 'Aynı eksik üç kayıtta görüldü', 'seviye_1'), null, 'etkisiz sonuç yeni NCR açar');
select results_eq($$ select n.level::text, n.repeat_of_id, n.status::text, s.follow_up_number = n.number
  from public.findings_status s join public.findings n on n.id = s.follow_up_id where s.id = 'd4000002-0000-0000-0000-000000000000' $$,
  $$ values ('seviye_1', 'd4000002-0000-0000-0000-000000000000'::uuid, 'acik', true) $$, 'yeni NCR önceki bulguya bağlanır');
select is((select status::text from public.findings where id = 'd4000002-0000-0000-0000-000000000000'), 'kapandi', 'önceki bulgu kapalı kalır');
insert into public.findings (id, source, area_id, level, title, description, owner_id) values ('d4000004-0000-0000-0000-000000000000', 'denetim', 'c4000000-0000-0000-0000-000000000009', 'seviye_2', 'Bağımsız', 'x', 'c4000000-0000-0000-0000-000000000003');
select is((select repeat_of_id from public.findings where id = 'd4000004-0000-0000-0000-000000000000'), null, 'sonraki bağımsız bulgu eskisine bağlanmaz');

select * from finish();
rollback;
````

Mevcut testlerin beklentisini yeni kurala göre güncelleyin. Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/supabase/tests/05_privilege_baseline.test.sql b/supabase/tests/05_privilege_baseline.test.sql
--- a/supabase/tests/05_privilege_baseline.test.sql
+++ b/supabase/tests/05_privilege_baseline.test.sql
@@ -50,7 +50,7 @@ select is(
 select is(
   (select array_agg(distinct proname::text order by proname::text) from app_functions
     where has_function_privilege('authenticated', oid, 'EXECUTE')),
-  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'enable_level_escalation', 'evidence_path_item', 'finding_extension_limit', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'record_seq', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
+  array['accept_applicability_suggestions', 'accept_applicability_suggestions_by_ids', 'approve_audit_program', 'can_add_evidence', 'can_see_audit', 'can_see_finding', 'cancel_audit', 'correct_requirement_texts', 'create_checklist_template', 'decide_extension', 'enable_level_escalation', 'evidence_path_item', 'finding_extension_limit', 'has_role', 'is_aal2', 'is_active_user', 'is_cm_editor', 'is_finding_owner', 'is_lead_auditor', 'is_library_editor', 'is_manager', 'istanbul_today', 'mark_cap_implemented', 'my_due_counts', 'record_effectiveness', 'record_seq', 'report_audit', 'review_cap', 'start_audit', 'submit_cap', 'verify_finding'],
   'authenticated yalnızca izinli yardımcı fonksiyonları çalıştırabilir'
 );
 select is(
@@ -63,7 +63,7 @@ select is(
                       'findings_before_insert', 'findings_before_update', 'findings_sync_due_item', 'due_items_finding_guard',
                       'corrective_actions_guard', 'finding_extensions_before_insert', 'finding_max_due',
                       'audits_guard', 'audits_sync_due_item', 'audit_programs_guard', 'audit_checklist_items_guard', 'findings_audit_guard', 'audit_evidence_files_guard',
-                      'assert_extension_allowed', 'escalate_level2_findings',
+                      'assert_extension_allowed', 'escalate_level2_findings', 'effectiveness_due', 'audits_sync_effectiveness', 'effectiveness_sync_due_item', 'findings_follow_up_link',
                       'requirement_authority_code')),
   null, 'service_role şema/tetikleyici fonksiyonlarını çalıştıramaz'
 );
diff --git a/supabase/tests/14_findings_cap.test.sql b/supabase/tests/14_findings_cap.test.sql
--- a/supabase/tests/14_findings_cap.test.sql
+++ b/supabase/tests/14_findings_cap.test.sql
@@ -148,7 +148,7 @@ select lives_ok($$ select public.mark_cap_implemented('a5000000-0000-0000-0000-0
 
 select set_config('request.jwt.claims', '{"sub":"a4000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
 select lives_ok($$ select public.verify_finding('a5000000-0000-0000-0000-000000000001', true, '10 OFP örneklendi, tümü imzalı') $$,
-  'uyum yöneticisi etkinliği doğrular');
+  'uyum yöneticisi uygulamayı doğrular ve bulguyu kapatır');
 select results_eq($$ select f.status::text, f.closed_by, d.state::text from public.findings f
   join public.due_items d on d.source_id = f.id where f.id = 'a5000000-0000-0000-0000-000000000001' $$,
   $$ values ('kapandi', 'a4000000-0000-0000-0000-000000000001'::uuid, 'done') $$, 'bulgu kapanır, CAP işi tamamlanır');
````

- [ ] **Step 2: Testin başarısız olduğunu görün**

```bash
npm run test:db
```

Beklenen: `23_effectiveness` "relation \"public.finding_effectiveness_checks\" does not exist" ile durur; `05_privilege_baseline` 7. test başarısız olur. Diğer dosyalar geçer.

- [ ] **Step 3: Migrasyonu yazın**

`supabase/migrations/20261225000004_due_kind_effectiveness.sql` dosyasını oluşturun:

````sql
-- Kapanan bulgunun etkinlik değerlendirmesi için vadeli iş türü. Yeni enum değeri eklendiği işlemde
-- kullanılamadığından ayrı migrasyondadır.
alter type public.due_kind add value if not exists 'effectiveness';
````

`supabase/migrations/20261225000005_effectiveness.sql` dosyasını oluşturun:

````sql
-- Etkinlik değerlendirmesi kapatmadan ayrılır (P-QM-003 5.10): Seviye 1'de kapanıştan 3 ay sonra, Seviye 2'de sahanın
-- sonraki planlı denetiminde ve en geç 12 ay içinde. Gözlem ayrıca değerlendirilmez.
-- Kapanmış bulgu değişmez; değerlendirme ayrı kayıttır. Etkisizse önceki bulguya bağlı yeni NCR açılır.

create type public.effectiveness_result as enum ('etkin', 'etkisiz');

create table public.finding_effectiveness_checks (
  id uuid primary key default gen_random_uuid(),
  finding_id uuid not null unique references public.findings(id),
  due_date date not null,
  result public.effectiveness_result,
  note text,
  evaluated_by uuid references public.profiles(id),
  evaluated_at timestamptz,
  follow_up_id uuid unique references public.findings(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((result is null) = (evaluated_at is null)),
  check (result is null or (evaluated_by is not null and nullif(btrim(note), '') is not null)),
  check (follow_up_id is null or result = 'etkisiz')
);
alter table public.finding_effectiveness_checks enable row level security;
revoke all on public.finding_effectiveness_checks from anon;
revoke insert, update, delete, truncate on public.finding_effectiveness_checks from authenticated;
create policy finding_effectiveness_checks_aal2 on public.finding_effectiveness_checks as restrictive for all to authenticated
  using (public.is_aal2()) with check (public.is_aal2());
create policy finding_effectiveness_checks_active on public.finding_effectiveness_checks as restrictive for all to authenticated
  using (public.is_active_user()) with check (public.is_active_user());
create policy finding_effectiveness_checks_select on public.finding_effectiveness_checks for select to authenticated
  using (public.can_see_finding(finding_id));
select public.enable_server_timestamps('public.finding_effectiveness_checks');
select public.enable_audit('public.finding_effectiveness_checks');

-- Raporlanan denetim listede kalır: değerlendirme o denetimde yapılmalıydı, tarih bir sonrakine kaymaz.
create or replace function public.effectiveness_due(p_level public.finding_level, p_area uuid, p_closed date)
returns date language sql stable security definer set search_path = public, pg_temp as $$
  select case when p_level = 'seviye_1' then (p_closed + interval '3 months')::date
    else least((p_closed + interval '12 months')::date,
               (select min(a.planned_date) from public.audits a
                 where a.area_id = p_area and a.type = 'planli' and a.status <> 'iptal' and a.planned_date > p_closed)) end;
$$;
revoke execute on function public.effectiveness_due(public.finding_level, uuid, date) from public, anon, authenticated, service_role;

create or replace function public.audits_sync_effectiveness()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.finding_effectiveness_checks c
     set due_date = public.effectiveness_due(f.level, f.area_id, (f.closed_at at time zone 'Europe/Istanbul')::date)
    from public.findings f
   where f.id = c.finding_id and f.area_id = new.area_id and f.level = 'seviye_2' and c.result is null
     and c.due_date is distinct from public.effectiveness_due(f.level, f.area_id, (f.closed_at at time zone 'Europe/Istanbul')::date);
  return null;
end $$;
create trigger audits_sync_effectiveness after insert or update of planned_date, status on public.audits
  for each row when (new.type = 'planli') execute function public.audits_sync_effectiveness();
revoke execute on function public.audits_sync_effectiveness() from public, anon, authenticated, service_role;

-- Değerlendirme işi etkin uyum yöneticisine açılır; tarih değişince eşitlenir, sonuç girilince kapanır.
create or replace function public.effectiveness_sync_due_item()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  owner uuid;
begin
  if tg_op = 'INSERT' then
    select ur.user_id into owner from public.user_roles ur join public.profiles p on p.id = ur.user_id
     where p.active and ur.role = 'compliance_manager' order by p.created_at, p.id limit 1;
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    select 'effectiveness', format('%s etkinlik değerlendirmesi: %s', f.number, f.title),
           'finding_effectiveness_checks', new.id, coalesce(owner, f.closed_by), new.due_date
      from public.findings f where f.id = new.finding_id;
  elsif new.result is not null then
    update public.due_items set state = 'done'
     where source_table = 'finding_effectiveness_checks' and source_id = new.id and state = 'open';
  else
    update public.due_items set due_date = new.due_date
     where source_table = 'finding_effectiveness_checks' and source_id = new.id and state = 'open';
  end if;
  return null;
end $$;
create trigger effectiveness_sync_due_item after insert or update on public.finding_effectiveness_checks
  for each row execute function public.effectiveness_sync_due_item();
revoke execute on function public.effectiveness_sync_due_item() from public, anon, authenticated, service_role;

create or replace function public.due_items_finding_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if old.source_table in ('findings', 'audits', 'finding_effectiveness_checks') and current_user in ('authenticated', 'anon')
     and (new.state, new.due_date, new.owner_id) is distinct from (old.state, old.due_date, old.owner_id) then
    raise exception 'Bulgu ve denetim işleri kendi ekranlarından yönetilir' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public.verify_finding(p_finding uuid, p_effective boolean, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  if not public.is_cm_editor() then
    raise exception 'Doğrulamayı yalnız uyum yöneticisi yapar' using errcode = '42501';
  end if;
  if nullif(btrim(p_note), '') is null then
    raise exception 'Doğrulama açıklaması zorunludur' using errcode = '23514';
  end if;
  select * into f from public.findings where id = p_finding for update;
  if f.id is null then
    raise exception 'Bulgu bulunamadı' using errcode = '23514';
  end if;
  if not (f.status = 'dogrulama_bekliyor' or (f.level = 'gozlem' and f.status = 'acik'
          and not exists (select 1 from public.corrective_actions c where c.finding_id = f.id and c.status <> 'taslak'))) then
    raise exception 'Bulgu doğrulama aşamasında değil' using errcode = '23514';
  end if;
  if p_effective then
    update public.findings
       set status = 'kapandi', closed_at = now(), closed_by = auth.uid(), closure_note = btrim(p_note)
     where id = p_finding;
    if f.level <> 'gozlem' then
      insert into public.finding_effectiveness_checks (finding_id, due_date)
      values (p_finding, public.effectiveness_due(f.level, f.area_id, public.istanbul_today()));
    end if;
  else
    if f.status <> 'dogrulama_bekliyor' then
      raise exception 'Yetersiz bulunacak uygulanmış CAP yok' using errcode = '23514';
    end if;
    update public.corrective_actions
       set status = 'reddedildi', reviewed_by = auth.uid(), reviewed_at = now(),
           review_note = 'Doğrulama: yetersiz. ' || btrim(p_note)
     where finding_id = p_finding;
    update public.findings set status = 'acik' where id = p_finding;
  end if;
end $$;

-- Yeni NCR'ın önceki bulguya bağlanması. findings_before_insert tekrar bağlantısını saha ve maddeden kendisi kurar;
-- bu tetikleyici ad sırasıyla ondan sonra çalışır ve yalnız record_effectiveness'in aynı işlemde açtığı bulguda
-- (sonucu "etkisiz", takip kaydı henüz boş) bağlantıyı önceki bulguya çevirir.
create or replace function public.findings_follow_up_link()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  previous uuid;
begin
  select c.finding_id into previous from public.finding_effectiveness_checks c
   where c.result = 'etkisiz' and c.follow_up_id is null;
  if previous is not null then
    new.repeat_of_id := previous;
  end if;
  return new;
end $$;
create trigger findings_follow_up_link before insert on public.findings
  for each row execute function public.findings_follow_up_link();
revoke execute on function public.findings_follow_up_link() from public, anon, authenticated, service_role;

-- Etkinse yalnız sonuç yazılır (null döner); etkisizse yeni NCR'ın kimliği döner.
create or replace function public.record_effectiveness(p_finding uuid, p_effective boolean, p_note text, p_level public.finding_level default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
  c public.finding_effectiveness_checks;
  new_id uuid;
begin
  if not public.is_cm_editor() then
    raise exception 'Etkinliği yalnız uyum yöneticisi değerlendirir' using errcode = '42501';
  end if;
  if p_effective is null then
    raise exception 'Etkinlik sonucunu seçin' using errcode = '23514';
  end if;
  if nullif(btrim(p_note), '') is null then
    raise exception 'Etkinlik değerlendirmesinin açıklaması zorunludur' using errcode = '23514';
  end if;
  select * into c from public.finding_effectiveness_checks where finding_id = p_finding for update;
  if c.id is null or c.result is not null then
    raise exception 'Bekleyen etkinlik değerlendirmesi yok' using errcode = '23514';
  end if;
  if not p_effective and (p_level is null or p_level = 'gozlem') then
    raise exception 'Yeni bulgunun seviyesini seçin (Seviye 1 veya Seviye 2)' using errcode = '23514';
  end if;
  update public.finding_effectiveness_checks
     set result = case when p_effective then 'etkin'::public.effectiveness_result else 'etkisiz'::public.effectiveness_result end,
         note = btrim(p_note), evaluated_by = auth.uid(), evaluated_at = now()
   where id = c.id;
  if p_effective then
    return null;
  end if;
  select * into f from public.findings where id = p_finding;
  insert into public.findings (source, area_id, requirement_id, level, title, description, owner_id)
  values ('uygunsuzluk_raporu', f.area_id, f.requirement_id, p_level, 'Etkisiz düzeltici faaliyet: ' || f.title,
          format('%s numaralı bulgunun düzeltici faaliyeti etkisiz bulundu. %s', f.number, btrim(p_note)), f.owner_id)
  returning id into new_id;
  update public.finding_effectiveness_checks set follow_up_id = new_id where id = c.id;
  return new_id;
end $$;
revoke execute on function public.record_effectiveness(uuid, boolean, text, public.finding_level) from public, anon, service_role;
grant execute on function public.record_effectiveness(uuid, boolean, text, public.finding_level) to authenticated;

-- Yeni alanlar sona eklenir; mevcut kolon sırası korunur.
create or replace view public.findings_status with (security_invoker = true) as
select f.id, f.number, f.source, f.area_id, f.requirement_id, f.level, f.title, f.description, f.evidence, f.owner_id,
  f.raised_by, f.notified_at, f.original_due_date, f.due_date, f.status, f.repeat_of_id, f.closed_at, f.closed_by,
  f.closure_note, f.created_at, f.updated_at,
  a.code as area_code,
  a.name as area_name,
  o.full_name as owner_name,
  case
    when f.status = 'kapandi' then 'closed'
    when f.due_date is null then 'no_due'
    when f.due_date < public.istanbul_today() then 'overdue'
    when f.due_date = public.istanbul_today() then 'due_today'
    when f.due_date <= public.istanbul_today() + 7 then 'due_soon'
    else 'on_track'
  end as due_status,
  (f.due_date is not null and f.original_due_date is not null and f.due_date > f.original_due_date) as extended,
  rf.code as regulation_code,
  q.ref as requirement_ref,
  rp.number as repeat_of_number,
  f.audit_id,
  au.number as audit_number,
  f.escalated_at,
  case when f.source <> 'otorite_denetimi' and f.level <> 'seviye_1'
    then public.finding_extension_limit(f.original_due_date, f.notified_at) end as extension_limit,
  ec.due_date as effectiveness_due_on,
  ec.result as effectiveness_result,
  ec.note as effectiveness_note,
  ec.evaluated_at as effectiveness_at,
  ec.follow_up_id,
  fu.number as follow_up_number
from public.findings f
join public.audit_areas a on a.id = f.area_id
join public.profiles o on o.id = f.owner_id
left join public.requirements q on q.id = f.requirement_id
left join public.regulation_revisions rv on rv.id = q.revision_id
left join public.regulations rf on rf.id = rv.regulation_id
left join public.findings rp on rp.id = f.repeat_of_id
left join public.audits au on au.id = f.audit_id
left join public.finding_effectiveness_checks ec on ec.finding_id = f.id
left join public.findings fu on fu.id = ec.follow_up_id;
````

- [ ] **Step 4: Uygulayın ve bütün veritabanı testlerini çalıştırın**

```bash
npx supabase migration up
```

```bash
npm run test:db
```

Beklenen: 23 test dosyasının tamamı geçer (`All tests successful`).

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261225000004_due_kind_effectiveness.sql supabase/migrations/20261225000005_effectiveness.sql supabase/tests/23_effectiveness.test.sql supabase/tests/05_privilege_baseline.test.sql supabase/tests/14_findings_cap.test.sql
```

```bash
git commit -m "feat: kapanıştan sonra etkinlik değerlendirmesi" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Task 5: Etiketler, CSV ve e-posta konuları

**Files:**
- Modify: `src/lib/findings/csv.ts`
- Modify: `src/lib/findings/labels.ts`
- Modify: `src/lib/findings/query.ts`
- Modify: `src/lib/notifications/dispatch.ts`
- Modify: `src/lib/notifications/supabase-repo.ts`
- Test: `src/lib/findings/csv.test.ts`, `src/lib/findings/labels.test.ts`, `src/lib/notifications/dispatch.test.ts`, `src/lib/notifications/supabase-repo.test.ts`

**Interfaces:**
- Consumes: Task 4'teki `findings_status` kolonları; Task 3'teki bildirim nedenleri
- Produces: `extensionBlocker(s: ExtensionState): string | null`; `EFFECTIVENESS_LABEL: Record<EffectivenessResult, string>`; `FindingRow` içinde `escalated_at`, `effectiveness_due_on`, `effectiveness_result`, `follow_up_number`

- [ ] **Step 1: Başarısız testleri yazın**

Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/src/lib/findings/csv.test.ts b/src/lib/findings/csv.test.ts
--- a/src/lib/findings/csv.test.ts
+++ b/src/lib/findings/csv.test.ts
@@ -3,10 +3,11 @@ import { findingsCsv } from "./csv";
 import type { FindingRow } from "./query";
 
 const base: FindingRow = {
-  id: "1", number: "BLG-2026-001", title: "OFP; imza \"eksik\"", description: "=HYPERLINK(\"x\")", level: "seviye_1", status: "acik",
+  id: "1", number: "NCR-2026-01", title: "OFP; imza \"eksik\"", description: "=HYPERLINK(\"x\")", level: "seviye_1", status: "acik",
   due_status: "overdue", due_date: "2026-12-27", original_due_date: "2026-12-27", notified_at: "2026-12-17T22:30:00+00:00", closed_at: null,
   source: "denetim", area_code: "OPS", owner_name: "Ali", regulation_code: "SHT-OPS", requirement_ref: "Madde 9", repeat_of_number: null,
-  extended: false, audit_number: "DNT-2026-001",
+  extended: false, audit_number: "REP-QM-2026-01",
+  escalated_at: "2026-12-27T22:30:00+00:00", effectiveness_due_on: "2027-03-28", effectiveness_result: "etkisiz", follow_up_number: "NCR-2027-04",
 };
 
 describe("findingsCsv", () => {
@@ -23,5 +24,7 @@ describe("findingsCsv", () => {
     expect(line).toContain("Seviye 1");
     expect(line).toContain("Gecikmiş");
   });
+  it("yükselme ve etkinlik bilgisini sona ekler", () =>
+    expect(line.endsWith(";28.12.2026;28.03.2027;Etkisiz;NCR-2027-04")).toBe(true));
   it("tebliğ zamanını İstanbul gününe göre yazar", () => expect(line).toContain(";18.12.2026;"));
 });
diff --git a/src/lib/findings/labels.test.ts b/src/lib/findings/labels.test.ts
--- a/src/lib/findings/labels.test.ts
+++ b/src/lib/findings/labels.test.ts
@@ -1,5 +1,5 @@
 import { describe, expect, it } from "vitest";
-import { countOpenByDue, parseFindingFilters } from "./labels";
+import { countOpenByDue, extensionBlocker, parseFindingFilters, type ExtensionState } from "./labels";
 
 describe("parseFindingFilters", () => {
   it("varsayılan olarak kapanmamış bulguları gösterir", () => {
@@ -37,3 +37,26 @@ describe("countOpenByDue", () => {
     ).toEqual({ overdue: 2, due_today: 0, due_soon: 0, on_track: 1, no_due: 1 });
   });
 });
+
+describe("extensionBlocker", () => {
+  const s2: ExtensionState = {
+    source: "denetim", level: "seviye_2", status: "acik", due_date: "2027-05-30", due_status: "on_track", hasPending: false, hasApproved: false,
+  };
+  it("süresi dolmamış Seviye 2'de ve süreli gözlemde istenebilir", () => {
+    expect(extensionBlocker(s2)).toBeNull();
+    expect(extensionBlocker({ ...s2, level: "gozlem", due_status: "due_today" })).toBeNull();
+  });
+  it("Seviye 1, ikinci talep ve dolmuş süre için nedeni söyler", () => {
+    expect(extensionBlocker({ ...s2, level: "seviye_1" })).toBe("Seviye 1 bulguya ek süre verilmez.");
+    expect(extensionBlocker({ ...s2, hasApproved: true })).toBe("Ek süre bir kez verilir; bu bulguda kullanıldı.");
+    expect(extensionBlocker({ ...s2, due_status: "overdue" })).toBe("Süre dolduğu için ek süre istenemez.");
+    expect(extensionBlocker({ ...s2, hasPending: true })).toBe("Karar bekleyen bir talep var.");
+  });
+  it("otorite bulgusunda denetleyen kuruluşun süresi geçerlidir", () => {
+    expect(extensionBlocker({ ...s2, source: "otorite_denetimi", level: "seviye_1", hasApproved: true, due_status: "overdue" })).toBeNull();
+  });
+  it("kapanmış veya vadesiz bulguda istenmez", () => {
+    expect(extensionBlocker({ ...s2, status: "kapandi" })).toBe("Bulgu kapandı.");
+    expect(extensionBlocker({ ...s2, due_date: null, due_status: "no_due" })).toBe("Vadesiz bulguda ek süre gerekmez.");
+  });
+});
diff --git a/src/lib/notifications/dispatch.test.ts b/src/lib/notifications/dispatch.test.ts
--- a/src/lib/notifications/dispatch.test.ts
+++ b/src/lib/notifications/dispatch.test.ts
@@ -24,6 +24,8 @@ describe("renderEmail", () => {
     expect(renderEmail({ ...base, reason: "due_today" }, APP).subject).toBe("Bugün vadesi doluyor: CAP-001 kök neden analizi");
     expect(renderEmail({ ...base, reason: "overdue" }, APP).subject).toBe("Vadesi geçti: CAP-001 kök neden analizi");
     expect(renderEmail({ ...base, reason: "escalation" }, APP).subject).toBe("Eskalasyon, ekibinizde vadesi geçen iş: CAP-001 kök neden analizi");
+    expect(renderEmail({ ...base, reason: "level_raised" }, APP).subject).toBe("Bulgu Seviye 1'e yükseldi: CAP-001 kök neden analizi");
+    expect(renderEmail({ ...base, reason: "extension_pending" }, APP).subject).toBe("Ek süre talebi karar bekliyor: CAP-001 kök neden analizi");
   });
 
   it("alıcıyı ve vade tarihini içerir", () => {
diff --git a/src/lib/notifications/supabase-repo.test.ts b/src/lib/notifications/supabase-repo.test.ts
--- a/src/lib/notifications/supabase-repo.test.ts
+++ b/src/lib/notifications/supabase-repo.test.ts
@@ -39,7 +39,7 @@ describe("SupabaseNotificationRepo.fetchPending", () => {
     vi.setSystemTime(new Date("2026-12-10T22:00:00Z")); // İstanbul'da 11.12.2026 01:00
     const { db, calls } = fakeDb();
     await new SupabaseNotificationRepo(db).fetchPending(10);
-    expect(calls).toContainEqual(["or", "reason.in.(overdue,escalation),for_date.gte.2026-12-11"]);
+    expect(calls).toContainEqual(["or", "reason.in.(overdue,escalation,level_raised),for_date.gte.2026-12-11"]);
   });
 
   it("satırları PendingNotification biçimine çevirir", async () => {
````

- [ ] **Step 2: Testlerin başarısız olduğunu görün**

```bash
npx vitest run src/lib/findings src/lib/notifications
```

Beklenen: `extensionBlocker is not a function` ve yeni CSV, e-posta konusu ve süzgeç beklentilerinde hata.

- [ ] **Step 3: Kodu yazın**

`level_raised` bildirimi süresi geçmiş sayılmaz: ilk gönderim başarısız olursa ertesi gün yeniden denenir. `extension_pending` ise yalnız o gün geçerlidir.

Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/src/lib/findings/csv.ts b/src/lib/findings/csv.ts
--- a/src/lib/findings/csv.ts
+++ b/src/lib/findings/csv.ts
@@ -1,4 +1,4 @@
-import { DUE_STATUS_LABEL, LEVEL_LABEL, SOURCE_LABEL, STATUS_LABEL, type Source } from "./labels";
+import { DUE_STATUS_LABEL, EFFECTIVENESS_LABEL, LEVEL_LABEL, SOURCE_LABEL, STATUS_LABEL, type Source } from "./labels";
 import type { FindingRow } from "./query";
 
 // Türkçe Excel ';' ayırıcı ve UTF-8 BOM ile açar; tarih ve metinler olduğu gibi yazılır.
@@ -18,7 +18,8 @@ const day = (ts: string | null) =>
   ts ? date(new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul" }).format(new Date(ts))) : "";
 
 const HEADER = ["No", "Seviye", "Durum", "Vade durumu", "Vade", "İlk vade", "Başlık", "Açıklama", "Saha", "Mevzuat", "Madde",
-  "Kaynak", "Denetim", "Sorumlu", "Tebliğ", "Kapanış", "Tekrar eden (önceki)"];
+  "Kaynak", "Denetim", "Sorumlu", "Tebliğ", "Kapanış", "Tekrar eden (önceki)",
+  "Seviye 1'e yükselme", "Etkinlik değerlendirme tarihi", "Etkinlik sonucu", "Yeni bulgu (etkisiz)"];
 
 export function findingsCsv(rows: FindingRow[]): string {
   const lines = [HEADER.map(cell).join(SEP)];
@@ -27,6 +28,7 @@ export function findingsCsv(rows: FindingRow[]): string {
       r.number, LEVEL_LABEL[r.level], STATUS_LABEL[r.status], DUE_STATUS_LABEL[r.due_status], date(r.due_date), date(r.original_due_date),
       r.title, r.description, r.area_code, r.regulation_code, r.requirement_ref, SOURCE_LABEL[r.source as Source] ?? r.source,
       r.audit_number, r.owner_name, day(r.notified_at), day(r.closed_at), r.repeat_of_number,
+      day(r.escalated_at), date(r.effectiveness_due_on), r.effectiveness_result ? EFFECTIVENESS_LABEL[r.effectiveness_result] : "", r.follow_up_number,
     ].map(cell).join(SEP));
   }
   return "\uFEFF" + lines.join("\r\n") + "\r\n";
diff --git a/src/lib/findings/labels.ts b/src/lib/findings/labels.ts
--- a/src/lib/findings/labels.ts
+++ b/src/lib/findings/labels.ts
@@ -18,10 +18,13 @@ export const STATUS_LABEL: Record<Status, string> = {
   acik: "Açık (CAP bekleniyor)",
   cap_onay_bekliyor: "CAP onay bekliyor",
   cap_uygulaniyor: "CAP uygulanıyor",
-  dogrulama_bekliyor: "Etkinlik doğrulaması bekliyor",
+  dogrulama_bekliyor: "Uygulama doğrulaması bekliyor",
   kapandi: "Kapandı",
 };
 
+export type EffectivenessResult = "etkin" | "etkisiz";
+export const EFFECTIVENESS_LABEL: Record<EffectivenessResult, string> = { etkin: "Etkin", etkisiz: "Etkisiz" };
+
 export const CAP_STATUS_LABEL: Record<string, string> = {
   taslak: "Taslak",
   onay_bekliyor: "Onay bekliyor",
@@ -41,6 +44,22 @@ export const DUE_STATUS_LABEL: Record<DueStatus, string> = {
   closed: "Kapandı",
 };
 
+export type ExtensionState = {
+  source: string; level: Level; status: Status; due_date: string | null; due_status: DueStatus; hasPending: boolean; hasApproved: boolean;
+};
+
+/** Ek süre istenemiyorsa ekranda gösterilecek neden, istenebiliyorsa null. Asıl denetim veritabanındadır (P-QM-007 5.10). */
+export function extensionBlocker(s: ExtensionState): string | null {
+  if (s.status === "kapandi") return "Bulgu kapandı.";
+  if (!s.due_date) return "Vadesiz bulguda ek süre gerekmez.";
+  if (s.hasPending) return "Karar bekleyen bir talep var.";
+  if (s.source === "otorite_denetimi") return null; // süreyi denetleyen kuruluş belirler (5.9(4))
+  if (s.level === "seviye_1") return "Seviye 1 bulguya ek süre verilmez.";
+  if (s.hasApproved) return "Ek süre bir kez verilir; bu bulguda kullanıldı.";
+  if (s.due_status === "overdue") return "Süre dolduğu için ek süre istenemez.";
+  return null;
+}
+
 export type FindingFilters = {
   durum: Status | "acik_tumu" | null; seviye: Level | null; vade: DueStatus | null; saha: string | null;
   /** Uyum matrisinden gelen madde süzgeci: mevzuat kodu ve madde numarası. */
diff --git a/src/lib/findings/query.ts b/src/lib/findings/query.ts
--- a/src/lib/findings/query.ts
+++ b/src/lib/findings/query.ts
@@ -1,15 +1,16 @@
 import type { SupabaseClient } from "@supabase/supabase-js";
-import type { DueStatus, FindingFilters, Level, Status } from "./labels";
+import type { DueStatus, EffectivenessResult, FindingFilters, Level, Status } from "./labels";
 
 export type FindingRow = {
   id: string; number: string; title: string; description: string; level: Level; status: Status; due_status: DueStatus;
   due_date: string | null; original_due_date: string | null; notified_at: string; closed_at: string | null; source: string;
   area_code: string; owner_name: string; regulation_code: string | null; requirement_ref: string | null;
   repeat_of_number: string | null; extended: boolean; audit_number: string | null;
+  escalated_at: string | null; effectiveness_due_on: string | null; effectiveness_result: EffectivenessResult | null; follow_up_number: string | null;
 };
 
 export const FINDING_COLUMNS =
-  "id, number, title, description, level, status, due_status, due_date, original_due_date, notified_at, closed_at, source, area_code, owner_name, regulation_code, requirement_ref, repeat_of_number, extended, audit_number";
+  "id, number, title, description, level, status, due_status, due_date, original_due_date, notified_at, closed_at, source, area_code, owner_name, regulation_code, requirement_ref, repeat_of_number, extended, audit_number, escalated_at, effectiveness_due_on, effectiveness_result, follow_up_number";
 
 /**
  * Liste, pano kartları ve dışa aktarım aynı sorguyu kullanır (spec sabit kural 4).
diff --git a/src/lib/notifications/dispatch.ts b/src/lib/notifications/dispatch.ts
--- a/src/lib/notifications/dispatch.ts
+++ b/src/lib/notifications/dispatch.ts
@@ -1,4 +1,4 @@
-export type NotificationReason = "due_in_7" | "due_today" | "overdue" | "escalation";
+export type NotificationReason = "due_in_7" | "due_today" | "overdue" | "escalation" | "level_raised" | "extension_pending";
 
 export type PendingNotification = {
   id: number;
@@ -36,6 +36,8 @@ const SUBJECT_PREFIX: Record<NotificationReason, string> = {
   due_today: "Bugün vadesi doluyor",
   overdue: "Vadesi geçti",
   escalation: "Eskalasyon, ekibinizde vadesi geçen iş",
+  level_raised: "Bulgu Seviye 1'e yükseldi",
+  extension_pending: "Ek süre talebi karar bekliyor",
 };
 
 function formatDate(iso: string): string {
diff --git a/src/lib/notifications/supabase-repo.ts b/src/lib/notifications/supabase-repo.ts
--- a/src/lib/notifications/supabase-repo.ts
+++ b/src/lib/notifications/supabase-repo.ts
@@ -18,8 +18,8 @@ export class SupabaseNotificationRepo implements NotificationRepo {
       .eq("due_items.state", "open")
       .is("sent_at", null)
       .lt("attempts", MAX_ATTEMPTS)
-      // Günü geçmiş "7 gün kaldı"/"bugün" hatırlatmaları gönderilmez; gecikme ve eskalasyon gönderilir.
-      .or(`reason.in.(overdue,escalation),for_date.gte.${istanbulToday()}`)
+      // Günü geçmiş "7 gün kaldı"/"bugün" hatırlatmaları gönderilmez; gecikme, eskalasyon ve seviye yükselmesi gönderilir.
+      .or(`reason.in.(overdue,escalation,level_raised),for_date.gte.${istanbulToday()}`)
       .order("attempts")
       .order("id")
       .limit(limit)
````

- [ ] **Step 4: Testleri çalıştırın**

```bash
npm test
```

Beklenen: 21 dosya, 193 test geçer.

- [ ] **Step 5: Commit**

```bash
git add src/lib
```

```bash
git commit -m "feat: bulgu etiketleri, CSV ve bildirim konuları" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Task 6: Ekranlar

**Files:**
- Create: `src/app/bulgular/yukseltme/page.tsx`
- Modify: `src/app/bulgular/[id]/page.tsx`
- Modify: `src/app/bulgular/actions.ts`
- Modify: `src/app/bulgular/page.tsx`
- Modify: `src/app/denetim/[id]/page.tsx`

**Interfaces:**
- Consumes: `extensionBlocker`, `EFFECTIVENESS_LABEL` (Task 5); `enable_level_escalation`, `findings_to_escalate`, `finding_rule_settings` (Task 3); `record_effectiveness` (Task 4)
- Produces: `recordEffectiveness`, `enableEscalation` sunucu işlemleri; `/bulgular/yukseltme` sayfası

- [ ] **Step 1: Sunucu işlemlerini ve mevcut ekranları güncelleyin**

Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/src/app/bulgular/[id]/page.tsx b/src/app/bulgular/[id]/page.tsx
--- a/src/app/bulgular/[id]/page.tsx
+++ b/src/app/bulgular/[id]/page.tsx
@@ -6,10 +6,11 @@ import { createClient } from "@/lib/supabase/server";
 import { AppNav } from "@/components/app-nav";
 import { formatDate } from "@/lib/format";
 import {
-  CAP_STATUS_LABEL, DUE_STATUS_LABEL, LEVEL_LABEL, SOURCE_LABEL, STATUS_LABEL, type DueStatus, type Level, type Source, type Status,
+  CAP_STATUS_LABEL, DUE_STATUS_LABEL, EFFECTIVENESS_LABEL, LEVEL_LABEL, SOURCE_LABEL, STATUS_LABEL, extensionBlocker,
+  type DueStatus, type EffectivenessResult, type Level, type Source, type Status,
 } from "@/lib/findings/labels";
 import { ActionForm } from "../action-form";
-import { decideExtension, markImplemented, requestExtension, reviewCap, saveCap, verifyFinding } from "../actions";
+import { decideExtension, markImplemented, recordEffectiveness, requestExtension, reviewCap, saveCap, verifyFinding } from "../actions";
 import { DUE_CLASS, LEVEL_CLASS } from "../styles";
 
 const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
@@ -23,6 +24,9 @@ type Finding = {
   due_status: DueStatus; extended: boolean; area_code: string; area_name: string; requirement_id: string | null;
   regulation_code: string | null; requirement_ref: string | null; repeat_of_id: string | null; repeat_of_number: string | null;
   closed_at: string | null; closure_note: string | null; audit_id: string | null; audit_number: string | null;
+  escalated_at: string | null; extension_limit: string | null;
+  effectiveness_due_on: string | null; effectiveness_result: EffectivenessResult | null; effectiveness_note: string | null;
+  effectiveness_at: string | null; follow_up_id: string | null; follow_up_number: string | null;
 };
 type Cap = {
   root_cause: string | null; correction: string | null; corrective_action: string | null; preventive_action: string | null;
@@ -81,6 +85,12 @@ async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
   const isOwner = f.owner_id === user.id;
   const canWriteCap = (isOwner || !!isCm) && f.status === "acik" && (!cap || cap.status === "taslak" || cap.status === "reddedildi");
   const pending = (extensions ?? []).find((e) => e.decision === "bekliyor");
+  const blocker = extensionBlocker({
+    source: f.source, level: f.level, status: f.status, due_date: f.due_date, due_status: f.due_status,
+    hasPending: !!pending, hasApproved: (extensions ?? []).some((e) => e.decision === "onaylandi"),
+  });
+  // Süresi geçmiş bulguda hedef tarih vadeden sonra olabilir; bulgu gecikmiş kalır.
+  const capLimit = f.due_status === "overdue" ? null : f.due_date;
   let requirementBody: string | null = null;
   if (f.requirement_id) {
     const { data } = await supabase.from("requirements").select("body").eq("id", f.requirement_id).maybeSingle();
@@ -99,6 +109,11 @@ async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
         </span>
       </div>
       <h2 className="mb-4 text-lg">{f.title}</h2>
+      {f.escalated_at && (
+        <p className="mb-4 rounded bg-red-50 p-3 text-sm text-red-800">
+          Süresinde kapanmadığı için {dateTime(f.escalated_at)} tarihinde Seviye 2&apos;den Seviye 1&apos;e yükseldi. Yeni süre verilmez.
+        </p>
+      )}
 
       <Section title="Bulgu">
         <dl className="grid grid-cols-[12rem_1fr] gap-x-4 gap-y-2">
@@ -117,8 +132,8 @@ async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
           </dd>
           {f.repeat_of_id && (
             <>
-              <dt className="text-slate-500">Tekrar eden bulgu</dt>
-              <dd><Link href={`/bulgular/${f.repeat_of_id}`} className="text-red-700 underline">{f.repeat_of_number}</Link> (aynı saha ve madde, son 24 ay)</dd>
+              <dt className="text-slate-500">Önceki bulgu</dt>
+              <dd><Link href={`/bulgular/${f.repeat_of_id}`} className="text-red-700 underline">{f.repeat_of_number}</Link></dd>
             </>
           )}
           <dt className="text-slate-500">Açıklama</dt><dd className="whitespace-pre-line">{f.description}</dd>
@@ -139,8 +154,8 @@ async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
                 <textarea name={k} rows={2} className={INPUT} defaultValue={cap?.[k] ?? ""} />
               </label>
             ))}
-            <label className="flex flex-col gap-1">Hedef tarih {f.due_date && <span className="text-xs text-slate-500">(en geç {formatDate(f.due_date)})</span>}
-              <input type="date" name="target_date" className={`${INPUT} max-w-xs`} defaultValue={cap?.target_date ?? ""} max={f.due_date ?? undefined} />
+            <label className="flex flex-col gap-1">Hedef tarih {capLimit && <span className="text-xs text-slate-500">(en geç {formatDate(capLimit)})</span>}
+              <input type="date" name="target_date" className={`${INPUT} max-w-xs`} defaultValue={cap?.target_date ?? ""} max={capLimit ?? undefined} />
             </label>
             <div className="flex gap-2">
               <button type="submit" name="intent" value="save" className={BTN2}>Taslağı kaydet</button>
@@ -181,17 +196,47 @@ async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
           <ActionForm action={verifyFinding} className="mt-4 space-y-2 border-t pt-3">
             <input type="hidden" name="finding_id" value={f.id} />
             <label className="flex flex-col gap-1">
-              {f.status === "dogrulama_bekliyor" ? "Etkinlik doğrulaması (örneklem, kayıt, gözlem)" : "Gözlemi kapatma gerekçesi"}
+              {f.status === "dogrulama_bekliyor" ? "Uygulama doğrulaması (görülen kanıt)" : "Gözlemi kapatma gerekçesi"}
               <textarea name="note" rows={3} className={INPUT} required />
             </label>
             <div className="flex gap-2">
-              <button type="submit" name="decision" value="effective" className={BTN}>Etkin, bulguyu kapat</button>
-              {f.status === "dogrulama_bekliyor" && <button type="submit" name="decision" value="ineffective" className={BTN2}>Etkisiz, CAP yenilensin</button>}
+              <button type="submit" name="decision" value="effective" className={BTN}>{f.status === "dogrulama_bekliyor" ? "Uygulandı, bulguyu kapat" : "Gözlemi kapat"}</button>
+              {f.status === "dogrulama_bekliyor" && <button type="submit" name="decision" value="ineffective" className={BTN2}>Yetersiz, CAP yenilensin</button>}
             </div>
           </ActionForm>
         )}
       </Section>
 
+      {f.effectiveness_due_on && (
+        <Section title="Etkinlik değerlendirmesi">
+          {f.effectiveness_result ? (
+            <p className="whitespace-pre-line">
+              <span className="font-medium">{EFFECTIVENESS_LABEL[f.effectiveness_result]}</span> · {dateTime(f.effectiveness_at)} · {f.effectiveness_note}
+              {f.follow_up_id && <> · Yeni bulgu: <Link href={`/bulgular/${f.follow_up_id}`} className="underline">{f.follow_up_number}</Link></>}
+            </p>
+          ) : (
+            <p>En geç {formatDate(f.effectiveness_due_on)} tarihinde değerlendirilir.</p>
+          )}
+          {!f.effectiveness_result && isCm && (
+            <ActionForm action={recordEffectiveness} className="mt-4 space-y-2 border-t pt-3">
+              <input type="hidden" name="finding_id" value={f.id} />
+              <label className="flex flex-col gap-1">Değerlendirme (örneklem, kayıt, gözlem)<textarea name="note" rows={3} className={INPUT} required /></label>
+              <label className="flex flex-col gap-1">Etkisizse açılacak bulgunun seviyesi
+                <select name="level" className={`${INPUT} max-w-xs`} defaultValue="">
+                  <option value="">Seçin</option>
+                  <option value="seviye_1">{LEVEL_LABEL.seviye_1}</option>
+                  <option value="seviye_2">{LEVEL_LABEL.seviye_2}</option>
+                </select>
+              </label>
+              <div className="flex gap-2">
+                <button type="submit" name="decision" value="effective" className={BTN}>Etkin</button>
+                <button type="submit" name="decision" value="ineffective" className={BTN2}>Etkisiz, yeni bulgu aç</button>
+              </div>
+            </ActionForm>
+          )}
+        </Section>
+      )}
+
       <Section title="Ek süre">
         {(extensions ?? []).length > 0 ? (
           <ul className="mb-3 space-y-2">
@@ -201,7 +246,7 @@ async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
                 <span className="ml-2 rounded bg-slate-100 px-1 text-xs">
                   {e.decision === "bekliyor" ? "Karar bekliyor" : e.decision === "onaylandi" ? "Onaylandı" : "Reddedildi"}
                 </span>
-                {e.decided_by && <span className="text-xs text-slate-500"> · {name(e.decided_by)}, {dateTime(e.decided_at)}{e.decision_note ? `: ${e.decision_note}` : ""}</span>}
+                {e.decided_at && <span className="text-xs text-slate-500"> · {e.decided_by ? name(e.decided_by) : "Sistem"}, {dateTime(e.decided_at)}{e.decision_note ? `: ${e.decision_note}` : ""}</span>}
               </li>
             ))}
           </ul>
@@ -219,16 +264,20 @@ async function FindingContent({ params }: { params: Promise<{ id: string }> }) {
             </div>
           </ActionForm>
         )}
-        {!pending && f.status !== "kapandi" && f.due_date && (isOwner || isCm) && (
+        {!blocker && (isOwner || isCm) && (
           <ActionForm action={requestExtension} className="flex flex-wrap items-end gap-3 border-t pt-3">
             <input type="hidden" name="finding_id" value={f.id} />
-            <label className="flex flex-col gap-1">İstenen vade<input type="date" name="requested_due_date" className="rounded border px-2 py-1" required /></label>
+            <label className="flex flex-col gap-1">İstenen vade
+              <input type="date" name="requested_due_date" className="rounded border px-2 py-1" max={f.extension_limit ?? undefined} required />
+            </label>
             <label className="flex min-w-64 flex-1 flex-col gap-1">Gerekçe<input name="reason" className={INPUT} required /></label>
             <button type="submit" className={BTN2}>Ek süre iste</button>
           </ActionForm>
         )}
         <p className="mt-2 text-xs text-slate-500">
-          Ek süre gerekçeli istenir ve talep edenden farklı bir uyum yöneticisi veya sorumlu müdür onaylar. Yeni vade, karar gününden itibaren seviyenin azami süresini aşamaz (SHT-DENETİM 12(3)).
+          {blocker ?? (f.extension_limit
+            ? `Ek süre bir kez ve en geç ${formatDate(f.extension_limit)} tarihine kadar verilir; onay için CAP'in kabul edilmiş olması gerekir (P-QM-007 5.10).`
+            : "Süreyi denetleyen kuruluş belirler; verilen süreyi gerekçesiyle kaydedin (P-QM-007 5.9(4)).")}
         </p>
       </Section>
     </>
diff --git a/src/app/bulgular/actions.ts b/src/app/bulgular/actions.ts
--- a/src/app/bulgular/actions.ts
+++ b/src/app/bulgular/actions.ts
@@ -191,6 +191,34 @@ export async function verifyFinding(_prev: ActionState, formData: FormData): Pro
   return callRpc("verify_finding", { p_finding: findingId, p_effective: decision === "effective", p_note: note }, findingId);
 }
 
+export async function recordEffectiveness(_prev: ActionState, formData: FormData): Promise<ActionState> {
+  const findingId = field(formData, "finding_id");
+  const decision = field(formData, "decision");
+  const note = field(formData, "note");
+  const level = field(formData, "level");
+  if (!UUID.test(findingId) || !["effective", "ineffective"].includes(decision)) return { error: FAILED };
+  if (!note) return { error: "Değerlendirme açıklamasını yazın." };
+  const effective = decision === "effective";
+  if (!effective && !["seviye_1", "seviye_2"].includes(level)) return { error: "Yeni bulgunun seviyesini seçin." };
+  return callRpc("record_effectiveness",
+    { p_finding: findingId, p_effective: effective, p_note: note, p_level: effective ? null : level }, findingId);
+}
+
+export async function enableEscalation(_prev: ActionState, formData: FormData): Promise<ActionState> {
+  const ids = formData.getAll("reviewed").map(String);
+  if (ids.some((x) => !UUID.test(x))) return { error: FAILED };
+  if (field(formData, "confirm") !== "on") return { error: "Listeyi incelediğinizi işaretleyin." };
+  const supabase = await createClient();
+  const { error } = await supabase.rpc("enable_level_escalation", { p_reviewed: ids });
+  if (error) {
+    console.error("enable_level_escalation başarısız:", error.message);
+    return { error: userMessage(error, FAILED) };
+  }
+  refresh();
+  revalidatePath("/bulgular/yukseltme");
+  return { error: null, ok: true };
+}
+
 export async function requestExtension(_prev: ActionState, formData: FormData): Promise<ActionState> {
   const findingId = field(formData, "finding_id");
   const date = field(formData, "requested_due_date");
diff --git a/src/app/bulgular/page.tsx b/src/app/bulgular/page.tsx
--- a/src/app/bulgular/page.tsx
+++ b/src/app/bulgular/page.tsx
@@ -32,10 +32,12 @@ async function FindingsContent({ searchParams }: { searchParams: Promise<Record<
   const f = parseFindingFilters(await searchParams);
 
   // Pano sayıları, liste ve dışa aktarım aynı sorgudan (vade süzgeci hariç) gelir.
-  const [{ data, error }, { data: areas }, { data: canCreate }] = await Promise.all([
+  const [{ data, error }, { data: areas }, { data: canCreate }, { data: isDirector }, { data: rules }] = await Promise.all([
     findingsQuery(supabase, f),
     supabase.from("audit_areas").select("code, name").order("code"),
     supabase.rpc("is_manager"),
+    supabase.rpc("has_role", { r: "compliance_manager" }),
+    supabase.from("finding_rule_settings").select("escalation_enabled_at").maybeSingle(),
   ]);
   if (error) {
     console.error("findings_status sorgusu başarısız:", error.message);
@@ -47,6 +49,12 @@ async function FindingsContent({ searchParams }: { searchParams: Promise<Record<
 
   return (
     <>
+      {isDirector && rules && !rules.escalation_enabled_at && (
+        <p className="mb-4 rounded bg-amber-50 p-3 text-sm text-amber-950">
+          Süresi geçen Seviye 2 bulguların Seviye 1&apos;e yükseltilmesi henüz kapalı.{" "}
+          <Link href="/bulgular/yukseltme" className="font-medium underline">Etkilenecek bulguları incele ve aç</Link>
+        </p>
+      )}
       {f.mevzuat && (
         <p className="mb-3 text-sm">
           Madde süzgeci: <span className="font-medium">{f.mevzuat}{f.madde ? ` ${f.madde}` : ""}</span>{" "}
@@ -110,7 +118,8 @@ async function FindingsContent({ searchParams }: { searchParams: Promise<Record<
             {rows.map((r) => (
               <tr key={r.id} className="border-b align-top">
                 <td className="whitespace-nowrap py-2"><Link href={`/bulgular/${r.id}`} className="font-medium hover:underline">{r.number}</Link></td>
-                <td><span className={`whitespace-nowrap rounded px-2 py-0.5 text-xs ${LEVEL_CLASS[r.level]}`}>{LEVEL_LABEL[r.level]}</span></td>
+                <td><span className={`whitespace-nowrap rounded px-2 py-0.5 text-xs ${LEVEL_CLASS[r.level]}`}>{LEVEL_LABEL[r.level]}</span>
+                  {r.escalated_at && <span className="block text-xs text-slate-500">Seviye 2&apos;den yükseldi</span>}</td>
                 <td className="py-2">
                   {r.title}
                   {r.repeat_of_number && <span className="ml-2 rounded bg-red-100 px-1 text-xs text-red-800">Tekrar: {r.repeat_of_number}</span>}
diff --git a/src/app/denetim/[id]/page.tsx b/src/app/denetim/[id]/page.tsx
--- a/src/app/denetim/[id]/page.tsx
+++ b/src/app/denetim/[id]/page.tsx
@@ -60,6 +60,12 @@ async function AuditContent({ params }: { params: Promise<{ id: string }> }) {
   }
   if (!a) notFound();
 
+  // Seviye 2 bulguların etkinliği sahanın sonraki planlı denetiminde değerlendirilir (P-QM-003 5.10).
+  const { data: toEvaluate } = a.type === "planli" && a.status !== "iptal"
+    ? await supabase.from("findings_status").select("id, number, title, effectiveness_due_on")
+        .eq("area_code", a.area_code).eq("level", "seviye_2").not("effectiveness_due_on", "is", null).is("effectiveness_result", null).order("number")
+    : { data: [] };
+
   const isLead = a.lead_auditor_id === user.id;
   const canRun = isLead || !!isCm;
   const findingNumber = new Map((findings ?? []).map((f) => [f.id, f.number]));
@@ -143,6 +149,19 @@ async function AuditContent({ params }: { params: Promise<{ id: string }> }) {
         )}
       </section>
 
+      {(toEvaluate ?? []).length > 0 && (
+        <section className="mb-6 rounded border p-4 text-sm">
+          <h2 className="mb-2 font-semibold">Bu denetimde etkinliği değerlendirilecek bulgular</h2>
+          <ul className="space-y-1">
+            {(toEvaluate ?? []).map((t) => (
+              <li key={t.id}>
+                <Link href={`/bulgular/${t.id}`} className="font-medium underline">{t.number}</Link> {t.title} (en geç {formatDate(t.effectiveness_due_on)})
+              </li>
+            ))}
+          </ul>
+        </section>
+      )}
+
       {(items ?? []).length > 0 && (
         <section className="mb-6 text-sm">
           <h2 className="mb-2 text-lg font-semibold">Kontrol formu</h2>
````

- [ ] **Step 2: Yükseltme sayfasını yazın**

`src/app/bulgular/yukseltme/page.tsx` dosyasını oluşturun:

````tsx
import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { ActionForm } from "../action-form";
import { enableEscalation } from "../actions";

type Row = { id: string; number: string; title: string; owner_id: string; due_date: string };

async function EscalationContent() {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: isDirector }, { data: settings, error }, { data: rows, error: rowsError }, { data: people }] = await Promise.all([
    supabase.rpc("has_role", { r: "compliance_manager" }),
    supabase.from("finding_rule_settings").select("escalation_enabled_at, escalation_enabled_by").maybeSingle(),
    supabase.from("findings_to_escalate").select("id, number, title, owner_id, due_date").order("due_date").order("number").returns<Row[]>(),
    supabase.from("profiles").select("id, full_name"),
  ]);
  if (!isDirector) notFound();
  if (error || rowsError || !settings) {
    console.error("yükseltme kuralı sorgusu başarısız:", (error ?? rowsError)?.message);
    return <p className="text-red-700">Sayfa yüklenemedi, lütfen yenileyin.</p>;
  }
  const name = (id: string | null) => (people ?? []).find((p) => p.id === id)?.full_name ?? "-";

  if (settings.escalation_enabled_at) {
    const day = new Intl.DateTimeFormat("tr-TR", { dateStyle: "short", timeZone: "Europe/Istanbul" }).format(new Date(settings.escalation_enabled_at));
    return <p>Yükseltme {day} tarihinde {name(settings.escalation_enabled_by)} tarafından açıldı. Süresi geçen Seviye 2 bulgular ertesi gün Seviye 1&apos;e yükselir.</p>;
  }

  const list = rows ?? [];
  return (
    <>
      <p className="mb-4">
        Kural açıldığında aşağıdaki {list.length} bulgu hemen Seviye 1&apos;e yükselir ve sorumlu müdüre bildirilir. Yeni süre verilmez ve
        işlem geri alınamaz. Sonrasında süresi geçen her Seviye 2 bulgu ertesi gün yükselir. Otorite denetimi bulguları yükselmez.
      </p>
      {list.length === 0 ? (
        <p className="mb-4 text-slate-500">Şu anda süresi geçmiş Seviye 2 bulgu yok.</p>
      ) : (
        <table className="mb-6 w-full text-left text-sm">
          <thead><tr className="border-b"><th className="py-2">No</th><th>Bulgu</th><th>Sorumlu</th><th>Vade</th></tr></thead>
          <tbody>
            {list.map((r) => (
              <tr key={r.id} className="border-b align-top">
                <td className="whitespace-nowrap py-2"><Link href={`/bulgular/${r.id}`} className="font-medium hover:underline">{r.number}</Link></td>
                <td className="py-2">{r.title}</td>
                <td className="py-2">{name(r.owner_id)}</td>
                <td className="whitespace-nowrap py-2">{formatDate(r.due_date)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <ActionForm action={enableEscalation}>
        {list.map((r) => <input key={r.id} type="hidden" name="reviewed" value={r.id} />)}
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" name="confirm" required /> Listeyi inceledim; kural açılsın
        </label>
        <button type="submit" className="rounded bg-slate-900 px-3 py-1 text-white">Yükseltmeyi aç</button>
      </ActionForm>
    </>
  );
}

export default function EscalationPage() {
  return (
    <main className="mx-auto max-w-4xl p-6">
      <AppNav />
      <p className="mb-4 text-sm"><Link href="/bulgular" className="hover:underline">← Bulgular</Link></p>
      <h1 className="mb-6 text-2xl font-semibold">Süresi geçen Seviye 2 bulgular</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <EscalationContent />
      </Suspense>
    </main>
  );
}
````

- [ ] **Step 3: Denetleyin**

```bash
npm run lint
```

```bash
npm run build
```

Beklenen: lint'te hata yok (3 eski uyarı kalır); build biter ve çıktıda `/bulgular/yukseltme` görünür.

- [ ] **Step 4: Ekranda deneyin**

`npm run dev` ile açın ve kullanıcı oturumuyla şunları görün: (1) bulgu listesinde Direktör'e sarı uyarı, (2) `/bulgular/yukseltme` listesi (yerelde **açmayın**; açma denemesi UAT 22'de yapılır), (3) Seviye 1 bulguda ek süre formunun olmadığı ve nedeninin yazdığı, (4) 375 px genişlikte sayfanın yana taşmadığı. Konsolda hata olmamalıdır. Giriş gerekiyorsa kullanıcıdan isteyin.

- [ ] **Step 5: Commit**

```bash
git add src/app/bulgular 'src/app/denetim/[id]/page.tsx'
```

```bash
git commit -m "feat: yükseltme ve etkinlik ekranları" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Task 7: Belgeler ve son kontrol

**Files:**
- Modify: `README.md`, `docs/uat/cm1-bulgu-cap-uat.md`

- [ ] **Step 1: README ve kabul senaryolarını güncelleyin**

Şu farkı uygulayın (`git apply` ile ya da elle):

````diff
diff --git a/README.md b/README.md
--- a/README.md
+++ b/README.md
@@ -93,7 +93,7 @@ Elle uygulama senaryoları: `docs/uat/plan2-gereklilik-kutuphanesi-uat.md`.
 
 ## Compliance Monitoring (bulgular)
 
-`/bulgular`: denetim sahaları, bulgular (Seviye 1 / Seviye 2 / Gözlem), CAP, ek süre ve etkinlik doğrulaması. Seviye bazlı azami süreler `finding_level_rules` tablosundadır (varsayılan SHT-DENETİM 11(1): 10 / 90 gün, gözlem süresiz). Vade sunucuda tebliğ gününden hesaplanır, ek süre gerekçeli ve talep edenden farklı bir uyum yöneticisi veya sorumlu müdür onaylı verilir. Aynı sahada aynı mevzuat maddesine (revizyondan bağımsız) 24 ay içinde açılan bulgu tekrar eden olarak bağlanır. Durum geçişleri yalnız `submit_cap`, `review_cap`, `mark_cap_implemented`, `verify_finding`, `decide_extension` fonksiyonlarıyla yapılır. `/denetim`: uyumluluk izleme programı (en az 12 aylık dönem, sorumlu müdür onayı; onayla her çeyrek için SHGM'ye plan revizyonu bildirimi işi), denetimler (denetçi yetkisi ve bağımsızlığı, ilk plandan en çok 3 ay gerekçeli erteleme, gerekçeli iptal), saha bazında 24 ay sınırı ve `/denetim/formlar` altında madde bağlı kontrol formları. Denetim başlarken form kopyalanır; her uygunsuzluk/gözlem bir bulguya bağlanmadan rapor kapanmaz.
+`/bulgular`: denetim sahaları, bulgular (Seviye 1 / Seviye 2 / Gözlem), CAP, ek süre, yükseltme ve etkinlik değerlendirmesi. Seviye bazlı azami süreler `finding_level_rules` tablosundadır (varsayılan SHT-DENETİM 11(1): 10 / 90 gün, gözlem süresiz). Vade sunucuda tebliğ gününden hesaplanır, ek süre Seviye 1'e verilmez; Seviye 2'ye ve süreli gözleme bir kez, süre dolmadan, CAP kabul edildikten sonra ve ilk sürenin en fazla yarısı kadar, talep edenden farklı bir uyum yöneticisi veya sorumlu müdür onayıyla verilir (otorite bulgularında denetleyen kuruluşun süresi geçerlidir). Süresi geçen Seviye 2, uyum yöneticisi kuralı `/bulgular/yukseltme` ekranından açtıktan sonra ertesi gün Seviye 1'e yükselir (`run_finding_rules`, her gün 05:05 UTC). Kapanan Seviye 1'in etkinliği 3 ay sonra, Seviye 2'ninki sonraki planlı denetimde ve en geç 12 ayda değerlendirilir (`record_effectiveness`). Numaralar `NCR-YYYY-NN` ve `REP-QM-YYYY-NN` biçimindedir; eski BLG/DNT numaraları değişmez. Aynı sahada aynı mevzuat maddesine (revizyondan bağımsız) 24 ay içinde açılan bulgu tekrar eden olarak bağlanır. Durum geçişleri yalnız `submit_cap`, `review_cap`, `mark_cap_implemented`, `verify_finding`, `decide_extension` fonksiyonlarıyla yapılır. `/denetim`: uyumluluk izleme programı (en az 12 aylık dönem, sorumlu müdür onayı; onayla her çeyrek için SHGM'ye plan revizyonu bildirimi işi), denetimler (denetçi yetkisi ve bağımsızlığı, ilk plandan en çok 3 ay gerekçeli erteleme, gerekçeli iptal), saha bazında 24 ay sınırı ve `/denetim/formlar` altında madde bağlı kontrol formları. Denetim başlarken form kopyalanır; her uygunsuzluk/gözlem bir bulguya bağlanmadan rapor kapanmaz.
 
 Uyum matrisinde her maddenin altında son denetim tarihi ve açık bulgu sayısı görünür (`requirement_cm_status`, mevzuat kodu + madde numarasıyla eşlenir), "Denetim / bulgu" süzgeciyle açık bulgusu olan / denetlenmiş / denetlenmemiş maddeler listelenir. Bulgu listesi `/bulgular/disa-aktar` ile CSV (Excel) olarak, denetim raporu `/denetim/[id]/rapor` üzerinden PDF olarak alınır. Süresinde kapanmayan bulgular her pazartesi sorumlu müdüre bildirilir (`escalate_overdue_findings`, 9(16)).
 
diff --git a/docs/uat/cm1-bulgu-cap-uat.md b/docs/uat/cm1-bulgu-cap-uat.md
--- a/docs/uat/cm1-bulgu-cap-uat.md
+++ b/docs/uat/cm1-bulgu-cap-uat.md
@@ -5,7 +5,7 @@
 | # | Adım | Beklenen |
 |---|---|---|
 | 1 | A: Bulgular > Denetim sahaları > "OPS / Uçuş operasyonu", sorumlu B | Saha listede görünür |
-| 2 | A: Yeni bulgu, Seviye 1, vade boş | Vade = bugün + 10 gün; numara BLG-YYYY-001; B'nin Görevlerim'inde CAP işi |
+| 2 | A: Yeni bulgu, Seviye 1, vade boş | Vade = bugün + 10 gün; numara NCR-YYYY-01; B'nin Görevlerim'inde CAP işi |
 | 3 | A: Seviye 1, vade bugün + 11 | "Vade, seviyenin azami süresini (10 gün) aşamaz" |
 | 4 | B: Görevlerim'de bulgu işini tamamlamayı dene (API ile) | Reddedilir; iş yalnız bulgu kapanınca kapanır |
 | 5 | B: CAP alanlarından birini boş bırakıp "Kaydet ve onaya sun" | Taslak kaydedilir, sunulamaz uyarısı |
@@ -13,13 +13,21 @@
 | 7 | B: Geçerli CAP'i sunar | Durum "CAP onay bekliyor"; CAP artık düzenlenemez |
 | 8 | A: Gerekçesiz reddet | "Ret için gerekçe yazın" |
 | 9 | A: Gerekçeyle reddet, B düzeltip yeniden sunar, A onaylar | Durum "CAP uygulanıyor" |
-| 10 | B: "Uygulandı olarak bildir" (açıklamalı) | Durum "Etkinlik doğrulaması bekliyor" |
-| 11 | A: "Etkin, bulguyu kapat" | Durum "Kapandı"; B'nin CAP işi tamamlandı; bulgu artık değiştirilemez |
-| 12 | A: Aynı saha ve aynı mevzuat maddesiyle yeni bulgu | Listede "Tekrar: BLG-…-001" etiketi, ayrıntıda bağlantı |
-| 13 | B: Seviye 2 bulguda ek süre ister, A (talep eden değil) veya C onaylar | Vade ve CAP işi uzar, "(uzatıldı)" ve ilk vade görünür |
+| 10 | B: "Uygulandı olarak bildir" (açıklamalı) | Durum "Uygulama doğrulaması bekliyor" |
+| 11 | A: "Uygulandı, bulguyu kapat" | Durum "Kapandı"; B'nin CAP işi tamamlandı; bulgu artık değiştirilemez; A'nın Görevlerim'inde etkinlik değerlendirmesi işi |
+| 12 | A: Aynı saha ve aynı mevzuat maddesiyle yeni bulgu | Listede "Tekrar: NCR-…-01" etiketi, ayrıntıda bağlantı |
+| 13 | B: CAP'i kabul edilmiş Seviye 2 bulguda ek süre ister, A (talep eden değil) veya C onaylar | Vade ve CAP işi uzar, "(uzatıldı)" ve ilk vade görünür |
 | 14 | A: Kendi açtığı ek süre talebine karar vermeyi dener | Karar düğmeleri görünmez / veritabanı reddeder |
-| 15 | Ek süre, karar gününden itibaren seviye süresini aşıyor | "Yeni vade seviyenin azami süresini aşamaz" |
+| 15 | Ek süre, ilk sürenin yarısını aşıyor | "Ek süre ilk sürenin yarısını aşamaz (en geç …)" |
 | 16 | A: Gözlem (vadesiz) aç, CAP olmadan gerekçeyle kapat | Kapanır; vade işi açılmamıştır |
 | 17 | Pano kartları ile "Gecikmiş" vb. süzgeç | Kart sayısı süzülmüş liste satır sayısına eşit |
+| 18 | B: Seviye 1 bulgunun Ek süre bölümü | Talep formu yok; "Seviye 1 bulguya ek süre verilmez." |
+| 19 | B: CAP kabul edilmeden ek süre ister, A onaylamayı dener | "Ek süre için önce CAP kabul edilmelidir" |
+| 20 | Ek süresi onaylanmış bulguda ikinci talep | Talep formu yok; "Ek süre bir kez verilir" |
+| 21 | A: Bulgular > "Etkilenecek bulguları incele ve aç" | Yalnız süresi geçmiş iç Seviye 2 bulgular listelenir; işaretlemeden açılmaz |
+| 22 | A: Listeyi onaylayıp kuralı açar | Bulgular Seviye 1 olur, vade değişmez; C'ye bildirim oluşur; ek süre istenemez |
+| 23 | A: Kapanmış Seviye 1 bulguda "Etkin" | Görev kapanır, sonuç bulguda görünür |
+| 24 | A: Kapanmış Seviye 2 bulguda "Etkisiz, yeni bulgu aç" | Yeni NCR açılır ve önceki bulguya bağlanır; önceki bulgu kapalı kalır |
+| 25 | A: Aynı sahaya planlı denetim ekler | Seviye 2'nin etkinlik tarihi o denetime çekilir ve bulgu denetim ekranında listelenir |
 
 Sonuç: ______  Uygulayan: ______  Tarih: ______  İmza: ______
````

- [ ] **Step 2: Hepsini birlikte çalıştırın**

```bash
npm test
```

```bash
npm run test:db
```

```bash
npm run lint
```

```bash
npm run build
```

Beklenen: Vitest 193 test, veritabanında 23 dosya geçer; lint'te hata yok; build biter.

- [ ] **Step 3: Commit**

```bash
git add README.md docs/uat/cm1-bulgu-cap-uat.md
```

```bash
git commit -m "docs: bulgu kuralları README ve UAT" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

## Canlıya alma (kullanıcının onayıyla)

1. **Prosedür önce:** P-QM-007 5.10(4)'e yükselen bulguya yeni süre verilmediği yazılır ve revizyon yayımlanır (tasarım, Bölüm 14, K6).
2. Dal gönderilir ve PR açılır; birleştirme kullanıcının kararıdır.
3. Canlıda önce migrasyonlar, hemen ardından uygulama yayımlanır. İkisi aynı gün, 05:00–05:30 UTC dışında yapılır; eski uygulama yeni bildirim nedenlerini tanımaz.
4. Migrasyondan sonra yükseltme **kapalıdır**. Diğer kurallar (ek süre, etkinlik, numara) hemen geçerlidir. Süresi geçmiş Seviye 1 bulgular ertesi sabah sorumlu müdüre bildirilir.
5. Direktör `/bulgular/yukseltme` listesini inceler ve kuralı açar. Açınca listedeki bulgular hemen yükselir; geri alınamaz.

## Bu pakette olmayanlar

Tasarımın 8. bölümündeki sağlayıcıya özel kurallar (teslim teyidi, sağlayıcı bulgusunun sahibi, hizmet kaydına göre tekrar) sağlayıcı tabloları gerektirdiği için Paket 3'tedir.
