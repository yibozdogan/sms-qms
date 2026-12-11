# Faz 1a / Plan 2: Gereklilik Kütüphanesi Uygulama Planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Otorite → Mevzuat → Revizyon → Madde yapısında, otoriteden bağımsız bir gereklilik kütüphanesi kurmak; Claude'un ayrıştırdığı maddeleri içe aktarmak; her maddenin bir insan tarafından doğrulanmasını, uygulanabilirlik (düzenleyici profil) kararını ve revizyon değişikliğinde gözden geçirme işini sağlamak; 5 çekirdek SHGM mevzuatını sisteme yüklemek.

**Architecture:** İş kuralları Plan 1'deki gibi veritabanındadır: doğrulama alanlarını tetikleyici doldurur, yürürlükteki revizyonun metni kilitlenir, revizyon yalnızca tüm maddeleri karara bağlanınca yürürlüğe alınır ve önceki revizyon otomatik olarak "eski" olur. Yeni revizyon yürürlüğe girdiğinde Plan 1'in vade motoruna `regulation_review` işi düşer. Ayrıştırılmış mevzuat, sürümlenen JSON dosyalarıdır (`regulations/data/`); saf TypeScript doğrulayıcı ve fark hesabı Vitest ile test edilir, içe aktarma betiği servis rolüyle çalışır. Ekrandaki tüm sayılar tek bir görünümden (`regulation_revision_stats`) gelir.

**Tech Stack:** Plan 1 ile aynı (Next.js 16.5 App Router, React 19, Supabase CLI v3 + Postgres + pgTAP, Vitest 5, Tailwind 4). Yeni geliştirme bağımlılığı: `tsx` (betikleri çalıştırmak için).

**Spec:** `docs/superpowers/specs/2026-12-10-sms-qms-kapsam-ve-yol-haritasi-design.md` (Bölüm 1 sabit kural 2, Bölüm 3.2, 4.1, 5, 7).

**Bu plan Faz 1a'nın 4 planından ikincisidir.** Plan 3 (Documentation) bu planın `requirements`, `regulation_revisions`, `requirements.change` / `predecessor_id` alanlarını ve `regulation_review` işini kullanarak madde ↔ el kitabı bölümü eşlemesini kuracak.

## Global Constraints

- Arayüz dili Türkçe; kod, tablo ve kolon adları İngilizce.
- Veritabanı saat dilimi: `Europe/Istanbul`. "Bugün" her yerde `(now() at time zone 'Europe/Istanbul')::date`.
- Tüm sistem zaman damgaları sunucudan gelir; istemcinin gönderdiği `created_at` / `updated_at` / `verified_at` / `activated_at` yok sayılır.
- Her yeni iş tablosu `enable_audit()` ve (zaman damgası taşıyorsa) `enable_server_timestamps()` ile bağlanır.
- Her yeni tabloya iki RESTRICTIVE politika eklenir: `is_aal2()` ve `is_active_user()` (`as restrictive for all to authenticated using (...) with check (...)`).
- `anon` hiçbir yeni tabloya, görünüme veya fonksiyona erişemez. `authenticated` için DELETE ve TRUNCATE kaldırılır; kütüphanede kayıt silinmez (tek istisna: servis rolü taslak revizyonun maddelerini yeniden içe aktarma için silebilir).
- SECURITY DEFINER fonksiyonlar `set search_path = public, pg_temp` kullanır. Yeni fonksiyonların EXECUTE hakkı `public, anon, authenticated, service_role`'dan açıkça alınır, yalnızca gereken role verilir. `supabase/tests/05_privilege_baseline.test.sql` izin listesi güncellenir.
- Kütüphane düzenleyicileri: `admin`, `accountable_manager`, `compliance_manager` (`is_library_editor()`). Diğer aktif kullanıcılar yalnızca okur.
- Bir madde yalnızca oturum açmış bir insan (`auth.uid()` dolu) tarafından doğrulanabilir veya reddedilebilir. Servis rolü, SQL Editor ve içe aktarma betiği doğrulama yapamaz. İçe aktarılan her madde `unverified` başlar.
- Ret ve "uygulanmaz" kararı gerekçe (not) olmadan kaydedilemez.
- Revizyon durumları: `draft → current → superseded`. Yürürlüğe alma yalnızca hiç `unverified` madde kalmadığında ve en az bir `verified` madde varken yapılır. Yürürlükteki/eski revizyonun bilgileri ve madde metinleri değiştirilemez; uygulanabilirlik kararı yürürlükteki revizyonda değiştirilebilir.
- Kaynak dosya yolu `/A000_Aeroglobe/10_Mevzuat/` ile başlar (Dropbox resmi kaynak).
- Next.js 16: veri okuyan Server Component içerikleri `<Suspense>` içinde durur ve Supabase çağrısından önce `await io()` (`import { io } from "next/cache"`) çağırır; `params` / `searchParams` da Suspense içindeki bileşende `await` edilir. `export const dynamic` kullanılmaz. `tsc` öncesi `npx next typegen` çalıştırılır.
- Ekrandaki her sayaç `regulation_revision_stats` görünümünden gelir; istemci tarafında sayım yapılmaz.

## Dosya Yapısı

```
sms-qms/
├── package.json                                          + tsx, import:regulation, validate:regulations
├── regulations/
│   ├── fixtures/ornek-talimat-rev0.json, ornek-talimat-rev1.json   betik denemesi için
│   └── data/shgm/<kod>/<revizyon>.json                   ayrıştırılmış çekirdek mevzuat (Task 6)
├── scripts/
│   ├── import-regulation.ts                              JSON → veritabanı (servis rolü)
│   └── validate-regulations.ts                           klasördeki tüm JSON'ları doğrular
├── supabase/
│   ├── migrations/
│   │   ├── 20261218000001_due_kind_regulation_review.sql
│   │   ├── 20261218000002_requirements_library.sql       tablolar, kurallar, RLS, görünüm
│   │   └── 20261218000003_revision_activation.sql        yürürlüğe alma + gözden geçirme işi
│   └── tests/
│       ├── 05_privilege_baseline.test.sql                (izin listesi güncellenir)
│       ├── 09_requirements_library.test.sql
│       └── 10_revision_activation.test.sql
└── src/
    ├── lib/
    │   ├── format.ts (+ format.test.ts)                  tarih biçimi (tasks sayfasından taşınır)
    │   ├── db-error.ts (+ db-error.test.ts)              kullanıcıya gösterilecek hata metni
    │   └── regulations/
    │       ├── file.ts (+ file.test.ts)                  JSON doğrulayıcı, fark hesabı
    │       ├── tree.ts (+ tree.test.ts)                  madde girinti derinliği
    │       └── labels.ts                                 Türkçe etiketler
    ├── components/app-nav.tsx                            üst menü + çıkış
    └── app/
        ├── auth-actions.ts                               signOut
        ├── layout.tsx                                    lang="tr", başlık
        ├── tasks/page.tsx                                AppNav + format.ts
        └── mevzuat/
            ├── page.tsx                                  mevzuat listesi
            ├── actions.ts                                doğrulama, uygulanabilirlik, yürürlüğe alma, inceleme
            ├── requirement-item.tsx                      madde satırı (istemci)
            ├── revision-actions.tsx                      yürürlüğe al / incelemeyi tamamla (istemci)
            └── [revisionId]/page.tsx                     revizyon ve maddeleri
```

---

### Task 1: Kütüphane şeması, doğrulama kuralları ve yetkiler

**Files:**
- Create: `supabase/migrations/20261218000001_due_kind_regulation_review.sql`
- Create: `supabase/migrations/20261218000002_requirements_library.sql`
- Create: `supabase/tests/09_requirements_library.test.sql`
- Modify: `supabase/tests/05_privilege_baseline.test.sql` (iki izin listesi)

**Interfaces:**
- Consumes (Plan 1): `has_role(app_role)`, `is_aal2()`, `is_active_user()`, `enable_audit(regclass)`, `enable_server_timestamps(regclass)`, `profiles`, `due_kind` enum.
- Produces:
  - Enumlar: `regulation_kind ('yonetmelik','talimat','genelge','diger')`, `regulation_phase ('faz_1a','faz_1b','faz_2','kapsam_disi')`, `revision_status ('draft','current','superseded')`, `verification_status ('unverified','verified','rejected')`, `applicability ('undetermined','applicable','not_applicable')`, `requirement_change ('new','modified','unchanged')`; `due_kind` + `'regulation_review'`.
  - Tablolar: `authorities(id, code, name)`, `regulations(id, authority_id, code, title, kind, phase, applicability, applicability_note)`, `regulation_revisions(id, regulation_id, label, published_on, effective_on, source_path, status, activated_at, activated_by)`, `requirements(id, revision_id, parent_id, ref, sort_order, heading, body, predecessor_id, change, verification, verification_note, verified_by, verified_at, applicability, applicability_note)`; hepsinde `created_at`, `updated_at`.
  - `is_library_editor() → boolean` (authenticated çalıştırabilir).
  - Görünüm `regulation_revision_stats` (security_invoker): `revision_id, regulation_id, authority_code, code, title, kind, phase, regulation_applicability, label, status, published_on, effective_on, source_path, total, verified, unverified, rejected, applicable, applicability_open, added, modified`.

- [ ] **Step 1: Enum değerini ayrı migration'da ekle**

`ALTER TYPE ... ADD VALUE` aynı işlemde kullanılamadığı için ayrı dosyadadır.

`supabase/migrations/20261218000001_due_kind_regulation_review.sql`:

```sql
-- Mevzuatın yeni revizyonu yürürlüğe girince açılan gözden geçirme işi (Plan 2).
alter type public.due_kind add value if not exists 'regulation_review';
```

- [ ] **Step 2: Başarısız pgTAP testini yaz**

`supabase/tests/09_requirements_library.test.sql`:

```sql
begin;
select plan(22);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a1000000-0000-0000-0000-000000000001', 'cm@lib.test'),
  ('a1000000-0000-0000-0000-000000000002', 'pilot@lib.test'),
  ('a1000000-0000-0000-0000-000000000003', 'pasif@lib.test');
update public.profiles set active = true
 where id in ('a1000000-0000-0000-0000-000000000001', 'a1000000-0000-0000-0000-000000000002');
insert into public.user_roles (user_id, role) values
  ('a1000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a1000000-0000-0000-0000-000000000002', 'flight_crew'),
  ('a1000000-0000-0000-0000-000000000003', 'compliance_manager');

insert into public.authorities (id, code, name) values
  ('b1000000-0000-0000-0000-000000000001', 'SHGM', 'Sivil Havacılık Genel Müdürlüğü');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c1000000-0000-0000-0000-000000000001', 'b1000000-0000-0000-0000-000000000001', 'SHT-TEST', 'Test Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d1000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/test.pdf'),
  ('d1000000-0000-0000-0000-000000000002', 'c1000000-0000-0000-0000-000000000001', 'Rev.1', '2026-06-01', '/A000_Aeroglobe/10_Mevzuat/test-rev1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body, verification) values
  ('e1000000-0000-0000-0000-000000000001', 'd1000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'Birinci madde metni', 'verified'),
  ('e1000000-0000-0000-0000-000000000002', 'd1000000-0000-0000-0000-000000000001', 'Madde 2', 2, 'İkinci madde metni', 'unverified');

-- Postgres (auth.uid() boş): içe aktarma ve SQL Editor bu yoldan çalışır.
select is((select verification::text from public.requirements where id = 'e1000000-0000-0000-0000-000000000001'),
  'unverified', 'eklenen madde doğrulanmış gönderilse bile doğrulanmamış başlar');
select throws_ok($$ update public.requirements set verification = 'verified' where id = 'e1000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'oturum açmış kişi olmadan madde doğrulanamaz');
select throws_ok($$ insert into public.regulation_revisions (regulation_id, label, effective_on, source_path)
  values ('c1000000-0000-0000-0000-000000000001', 'Rev.X', '2026-01-01', '/tmp/x.pdf') $$,
  '23514', null, 'kaynak dosya 10_Mevzuat klasöründe olmalı');
select throws_ok($$ insert into public.requirements (revision_id, parent_id, ref, sort_order, body)
  values ('d1000000-0000-0000-0000-000000000002', 'e1000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'x') $$,
  '23514', null, 'üst madde aynı revizyonda olmalı');
select throws_ok($$ update public.requirements set applicability = 'not_applicable' where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '23514', null, 'uygulanmaz kararı gerekçe ister');
select throws_ok($$ insert into public.regulation_revisions (regulation_id, label, effective_on, source_path, status)
  values ('c1000000-0000-0000-0000-000000000001', 'Rev.Y', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/y.pdf', 'current') $$,
  '42501', null, 'revizyon doğrudan yürürlükte eklenemez');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
select lives_ok($$ update public.requirements set verification = 'verified' where id = 'e1000000-0000-0000-0000-000000000001' $$,
  'uyum yöneticisi maddeyi doğrular');
select ok((select verified_by = 'a1000000-0000-0000-0000-000000000001' and verified_at is not null
  from public.requirements where id = 'e1000000-0000-0000-0000-000000000001'), 'doğrulayan ve sunucu zamanı kaydedilir');
select throws_ok($$ update public.requirements set verification = 'rejected' where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '23514', null, 'ret gerekçe ister');
select lives_ok($$ update public.requirements set verification = 'rejected', verification_note = 'Ayrıştırma hatası: iki madde birleşmiş'
  where id = 'e1000000-0000-0000-0000-000000000002' $$, 'gerekçeli ret kaydedilir');
select lives_ok($$ update public.requirements set body = 'Düzeltilmiş birinci madde metni' where id = 'e1000000-0000-0000-0000-000000000001' $$,
  'taslakta madde metni düzeltilebilir');
select ok((select verification = 'unverified' and verified_by is null and verified_at is null
  from public.requirements where id = 'e1000000-0000-0000-0000-000000000001'), 'metin değişince doğrulama sıfırlanır');
select results_eq($$ select total::int, verified::int, unverified::int, rejected::int
  from public.regulation_revision_stats where revision_id = 'd1000000-0000-0000-0000-000000000001' $$,
  $$ values (2, 0, 1, 1) $$, 'sayaçlar madde durumlarıyla birebir aynı');
select throws_ok($$ delete from public.requirements where id = 'e1000000-0000-0000-0000-000000000002' $$,
  '42501', null, 'kullanıcı madde silemez');
select lives_ok($$ insert into public.regulations (authority_id, code, title, kind, phase)
  values ('b1000000-0000-0000-0000-000000000001', 'SHT-CM', 'CM Talimatı', 'talimat', 'faz_1b') $$,
  'uyum yöneticisi mevzuat ekleyebilir');

select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.requirements where revision_id = 'd1000000-0000-0000-0000-000000000001'),
  2, 'uçuş ekibi kütüphaneyi okuyabilir');
update public.requirements set applicability = 'applicable' where id = 'e1000000-0000-0000-0000-000000000002';
select is((select applicability::text from public.requirements where id = 'e1000000-0000-0000-0000-000000000002'),
  'undetermined', 'uçuş ekibi maddeyi değiştiremez');
select throws_ok($$ insert into public.regulations (authority_id, code, title, kind, phase)
  values ('b1000000-0000-0000-0000-000000000001', 'SHT-P', 'P', 'talimat', 'faz_1b') $$,
  '42501', null, 'uçuş ekibi mevzuat ekleyemez');

select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.requirements), 0, 'pasif kullanıcı kütüphaneyi göremez');

select set_config('request.jwt.claims', '{"sub":"a1000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}', true);
select is((select count(*)::int from public.authorities), 0, 'aal1 oturumu kütüphaneyi göremez');
reset role;

set local role anon;
select throws_ok($$ select 1 from public.requirements $$, '42501', null, 'anon kütüphaneye erişemez');
reset role;

set local role service_role;
select lives_ok($$ delete from public.requirements where id = 'e1000000-0000-0000-0000-000000000002' $$,
  'servis rolü taslak revizyonun maddesini silebilir (yeniden içe aktarma)');
reset role;

select * from finish();
rollback;
```

- [ ] **Step 3: Testin başarısız olduğunu doğrula**

Run: `npx supabase db reset && npm run test:db`
Expected: `09_requirements_library.test.sql` FAIL (`relation "public.authorities" does not exist`).

- [ ] **Step 4: Şema migration'ını yaz**

`supabase/migrations/20261218000002_requirements_library.sql`:

```sql
-- Plan 2: Gereklilik kütüphanesi. Otorite -> Mevzuat -> Revizyon -> Madde.
-- Otoriteden bağımsızdır: Faz 2'de EASA/San Marino/OTAR eklemek yalnızca veri girişidir.

create type public.regulation_kind as enum ('yonetmelik', 'talimat', 'genelge', 'diger');
create type public.regulation_phase as enum ('faz_1a', 'faz_1b', 'faz_2', 'kapsam_disi');
create type public.revision_status as enum ('draft', 'current', 'superseded');
create type public.verification_status as enum ('unverified', 'verified', 'rejected');
create type public.applicability as enum ('undetermined', 'applicable', 'not_applicable');
create type public.requirement_change as enum ('new', 'modified', 'unchanged');

create table public.authorities (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9-]+$'),
  name text not null check (btrim(name) <> ''),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.regulations (
  id uuid primary key default gen_random_uuid(),
  authority_id uuid not null references public.authorities(id),
  code text not null check (btrim(code) <> ''),
  title text not null check (btrim(title) <> ''),
  kind public.regulation_kind not null,
  phase public.regulation_phase not null,
  applicability public.applicability not null default 'undetermined',
  applicability_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (authority_id, code),
  check (applicability <> 'not_applicable' or nullif(btrim(applicability_note), '') is not null)
);

create table public.regulation_revisions (
  id uuid primary key default gen_random_uuid(),
  regulation_id uuid not null references public.regulations(id),
  label text not null check (btrim(label) <> ''),
  published_on date,
  effective_on date not null,
  source_path text not null check (source_path like '/A000_Aeroglobe/10_Mevzuat/%'),
  status public.revision_status not null default 'draft',
  activated_at timestamptz,
  activated_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (regulation_id, label)
);
create unique index regulation_revisions_one_current
  on public.regulation_revisions (regulation_id) where status = 'current';

create table public.requirements (
  id uuid primary key default gen_random_uuid(),
  revision_id uuid not null references public.regulation_revisions(id),
  parent_id uuid references public.requirements(id),
  ref text not null check (btrim(ref) <> ''),
  sort_order integer not null check (sort_order > 0),
  heading text,
  body text not null check (btrim(body) <> ''),
  predecessor_id uuid references public.requirements(id),
  change public.requirement_change not null default 'new',
  verification public.verification_status not null default 'unverified',
  verification_note text,
  verified_by uuid references public.profiles(id),
  verified_at timestamptz,
  applicability public.applicability not null default 'undetermined',
  applicability_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (revision_id, ref),
  unique (revision_id, sort_order),
  check ((predecessor_id is null) = (change = 'new')),
  check (verification <> 'rejected' or nullif(btrim(verification_note), '') is not null),
  check (applicability <> 'not_applicable' or nullif(btrim(applicability_note), '') is not null)
);
create index requirements_revision_order on public.requirements (revision_id, sort_order);

-- Kütüphane düzenleyicisi: aktif + aal2 admin, sorumlu müdür veya uyum yöneticisi.
create or replace function public.is_library_editor()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.has_role('admin') or public.has_role('accountable_manager') or public.has_role('compliance_manager');
$$;
revoke execute on function public.is_library_editor() from public, anon, authenticated, service_role;
grant execute on function public.is_library_editor() to authenticated;

-- Madde kuralları: taslak dışına ekleme yok, yürürlükteki metin kilitli, doğrulamayı yalnız insan yapar,
-- metin değişirse doğrulama sıfırlanır, üst madde aynı revizyonda, önceki madde aynı mevzuatın başka revizyonunda.
create or replace function public.requirements_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  rev_status public.revision_status;
begin
  select status into rev_status from public.regulation_revisions where id = new.revision_id;

  if tg_op = 'INSERT' then
    if rev_status is distinct from 'draft' then
      raise exception 'Yalnızca taslak revizyona madde eklenebilir' using errcode = '42501';
    end if;
    new.verification := 'unverified';
    new.verification_note := null;
    new.verified_by := null;
    new.verified_at := null;
  else
    if new.revision_id is distinct from old.revision_id then
      raise exception 'Madde başka revizyona taşınamaz' using errcode = '42501';
    end if;
    if rev_status <> 'draft' then
      if (new.ref, new.body, new.heading, new.parent_id, new.sort_order, new.predecessor_id, new.change)
         is distinct from (old.ref, old.body, old.heading, old.parent_id, old.sort_order, old.predecessor_id, old.change) then
        raise exception 'Yürürlükteki veya eski revizyonun madde metni değiştirilemez' using errcode = '42501';
      end if;
      if (new.verification, new.verification_note) is distinct from (old.verification, old.verification_note) then
        raise exception 'Yürürlüğe alınmış revizyonda doğrulama değiştirilemez' using errcode = '42501';
      end if;
    end if;

    if (new.ref, new.body, new.heading) is distinct from (old.ref, old.body, old.heading) then
      new.verification := 'unverified';
      new.verification_note := null;
      new.verified_by := null;
      new.verified_at := null;
    elsif new.verification is distinct from old.verification then
      if new.verification = 'unverified' then
        new.verified_by := null;
        new.verified_at := null;
      else
        if auth.uid() is null then
          raise exception 'Madde yalnızca oturum açmış bir kişi tarafından doğrulanabilir' using errcode = '42501';
        end if;
        new.verified_by := auth.uid();
        new.verified_at := now();
      end if;
    else
      new.verified_by := old.verified_by;
      new.verified_at := old.verified_at;
    end if;
  end if;

  if new.parent_id is not null and not exists (
    select 1 from public.requirements p where p.id = new.parent_id and p.revision_id = new.revision_id
  ) then
    raise exception 'Üst madde aynı revizyonda olmalı' using errcode = '23514';
  end if;

  if new.predecessor_id is not null and not exists (
    select 1
    from public.requirements p
    join public.regulation_revisions pr on pr.id = p.revision_id
    join public.regulation_revisions nr on nr.id = new.revision_id
    where p.id = new.predecessor_id and pr.regulation_id = nr.regulation_id and pr.id <> nr.id
  ) then
    raise exception 'Önceki madde aynı mevzuatın başka bir revizyonunda olmalı' using errcode = '23514';
  end if;

  return new;
end $$;

create trigger requirements_guard before insert or update on public.requirements
  for each row execute function public.requirements_guard();

-- Silme yalnız taslakta (servis rolüyle yeniden içe aktarma); authenticated zaten DELETE yetkisi taşımaz.
create or replace function public.requirements_delete_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if (select status from public.regulation_revisions where id = old.revision_id) <> 'draft' then
    raise exception 'Yürürlüğe alınmış revizyonun maddesi silinemez' using errcode = '42501';
  end if;
  return old;
end $$;

create trigger requirements_delete_guard before delete on public.requirements
  for each row execute function public.requirements_delete_guard();

-- Revizyon kuralları (yürürlüğe alma geçişi 20261218000003'te tamamlanır).
create or replace function public.regulation_revisions_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    if new.status <> 'draft' then
      raise exception 'Revizyon taslak olarak eklenir' using errcode = '42501';
    end if;
    new.activated_at := null;
    new.activated_by := null;
    return new;
  end if;

  if new.regulation_id is distinct from old.regulation_id then
    raise exception 'Revizyon başka mevzuata taşınamaz' using errcode = '42501';
  end if;
  if old.status <> 'draft'
     and (new.label, new.published_on, new.effective_on, new.source_path)
         is distinct from (old.label, old.published_on, old.effective_on, old.source_path) then
    raise exception 'Yürürlüğe alınmış revizyonun bilgileri değiştirilemez' using errcode = '42501';
  end if;
  if new.status is distinct from old.status then
    raise exception 'Geçersiz revizyon durum geçişi: % -> %', old.status, new.status using errcode = '42501';
  end if;
  new.activated_at := old.activated_at;
  new.activated_by := old.activated_by;
  return new;
end $$;

create trigger regulation_revisions_guard before insert or update on public.regulation_revisions
  for each row execute function public.regulation_revisions_guard();

revoke execute on function public.requirements_guard() from public, anon, authenticated, service_role;
revoke execute on function public.requirements_delete_guard() from public, anon, authenticated, service_role;
revoke execute on function public.regulation_revisions_guard() from public, anon, authenticated, service_role;

-- Yetkiler, RLS, zaman damgası ve audit: dört tablo için aynı kurallar.
do $$
declare
  t text;
begin
  foreach t in array array['authorities', 'regulations', 'regulation_revisions', 'requirements'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke delete, truncate on public.%I from authenticated', t);
    execute format('create policy %I on public.%I for select to authenticated using (true)', t || '_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (public.is_library_editor())', t || '_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (public.is_library_editor()) with check (public.is_library_editor())', t || '_update', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2())', t || '_aal2', t);
    execute format('create policy %I on public.%I as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user())', t || '_active', t);
    perform public.enable_server_timestamps(format('public.%I', t)::regclass);
    perform public.enable_audit(format('public.%I', t)::regclass);
  end loop;
end $$;

-- Ekrandaki tüm sayaçlar buradan gelir (spec sabit kural 4).
create view public.regulation_revision_stats with (security_invoker = true) as
select
  rv.id as revision_id,
  rv.regulation_id,
  a.code as authority_code,
  r.code,
  r.title,
  r.kind,
  r.phase,
  r.applicability as regulation_applicability,
  rv.label,
  rv.status,
  rv.published_on,
  rv.effective_on,
  rv.source_path,
  count(q.id) as total,
  count(q.id) filter (where q.verification = 'verified') as verified,
  count(q.id) filter (where q.verification = 'unverified') as unverified,
  count(q.id) filter (where q.verification = 'rejected') as rejected,
  count(q.id) filter (where q.verification = 'verified' and q.applicability = 'applicable') as applicable,
  count(q.id) filter (where q.verification = 'verified' and q.applicability = 'undetermined') as applicability_open,
  count(q.id) filter (where q.change = 'new') as added,
  count(q.id) filter (where q.change = 'modified') as modified
from public.regulation_revisions rv
join public.regulations r on r.id = rv.regulation_id
join public.authorities a on a.id = r.authority_id
left join public.requirements q on q.revision_id = rv.id
group by rv.id, r.id, a.id;

revoke all on public.regulation_revision_stats from anon;
```

- [ ] **Step 5: Ayrıcalık tabanı testini güncelle**

`supabase/tests/05_privilege_baseline.test.sql` içinde:

1. "authenticated yalnızca izinli yardımcı fonksiyonları çalıştırabilir" testindeki diziyi şu şekilde değiştir:

```sql
  array['has_role', 'is_aal2', 'is_active_user', 'is_library_editor', 'is_manager', 'my_due_counts'],
```

2. "service_role şema/tetikleyici fonksiyonlarını çalıştıramaz" testindeki `proname in (...)` listesine şu adları ekle:

```sql
                      'requirements_guard', 'requirements_delete_guard', 'regulation_revisions_guard',
```

`plan(...)` sayısı değişmez.

- [ ] **Step 6: Testleri çalıştır**

Run: `npx supabase db reset && npm run test:db`
Expected: PASS, 9 dosya. (Plan 1'in 135 testi + 22 yeni test.)

- [ ] **Step 7: Commit**

```bash
git add supabase/migrations/20261218000001_due_kind_regulation_review.sql supabase/migrations/20261218000002_requirements_library.sql supabase/tests/09_requirements_library.test.sql supabase/tests/05_privilege_baseline.test.sql
git commit -m "feat(mevzuat): gereklilik kütüphanesi şeması, doğrulama kuralları ve yetkiler"
```

---

### Task 2: Revizyonu yürürlüğe alma ve gözden geçirme işi

**Files:**
- Create: `supabase/migrations/20261218000003_revision_activation.sql`
- Create: `supabase/tests/10_revision_activation.test.sql`
- Modify: `supabase/tests/05_privilege_baseline.test.sql` (service_role listesi)

**Interfaces:**
- Consumes: Task 1 tabloları ve `regulation_revisions_guard`; Plan 1 `due_items`.
- Produces:
  - `regulation_revisions` üzerinde `status: draft → current` güncellemesi yürürlüğe almadır. Önceki `current` revizyon aynı işlemde `superseded` olur; `activated_at`, `activated_by` sunucu tarafından yazılır.
  - Aynı mevzuatın önceden yürürlükte revizyonu varsa: `due_items` satırı (`kind = 'regulation_review'`, `source_table = 'regulation_revisions'`, `source_id = <yeni revizyon id>`, `due_date = greatest(effective_on, bugün + 14)`), sahibi her aktif `compliance_manager`; yoksa her aktif `accountable_manager`; ikisi de yoksa yürürlüğe alma `P0001` ile reddedilir.
  - Bu iş, revizyon ekranındaki "İncelemeyi tamamla" düğmesiyle kapanır (Task 5).

- [ ] **Step 1: Başarısız pgTAP testini yaz**

`supabase/tests/10_revision_activation.test.sql`:

```sql
begin;
select plan(17);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a2000000-0000-0000-0000-000000000001', 'cm@akt.test'),
  ('a2000000-0000-0000-0000-000000000002', 'am@akt.test'),
  ('a2000000-0000-0000-0000-000000000003', 'admin@akt.test');
update public.profiles set active = true where id in (
  'a2000000-0000-0000-0000-000000000001', 'a2000000-0000-0000-0000-000000000002', 'a2000000-0000-0000-0000-000000000003');
insert into public.user_roles (user_id, role) values
  ('a2000000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a2000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('a2000000-0000-0000-0000-000000000003', 'admin');

insert into public.authorities (id, code, name) values ('b2000000-0000-0000-0000-000000000001', 'SHGM-T', 'Test Otoritesi');
insert into public.regulations (id, authority_id, code, title, kind, phase) values
  ('c2000000-0000-0000-0000-000000000001', 'b2000000-0000-0000-0000-000000000001', 'SHT-AKT', 'Aktivasyon Talimatı', 'talimat', 'faz_1a'),
  ('c2000000-0000-0000-0000-000000000002', 'b2000000-0000-0000-0000-000000000001', 'SHT-YDK', 'Yedek Talimatı', 'talimat', 'faz_1a');
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path) values
  ('d2000000-0000-0000-0000-000000000001', 'c2000000-0000-0000-0000-000000000001', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/akt0.pdf'),
  ('d2000000-0000-0000-0000-000000000003', 'c2000000-0000-0000-0000-000000000002', 'Rev.0', '2026-01-01', '/A000_Aeroglobe/10_Mevzuat/ydk0.pdf'),
  ('d2000000-0000-0000-0000-000000000004', 'c2000000-0000-0000-0000-000000000002', 'Rev.1', '2026-02-01', '/A000_Aeroglobe/10_Mevzuat/ydk1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body) values
  ('e2000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-000000000001', 'Madde 1', 1, 'Bir'),
  ('e2000000-0000-0000-0000-000000000002', 'd2000000-0000-0000-0000-000000000001', 'Madde 2', 2, 'İki'),
  ('e2000000-0000-0000-0000-000000000005', 'd2000000-0000-0000-0000-000000000003', 'Madde 1', 1, 'Yedek bir'),
  ('e2000000-0000-0000-0000-000000000006', 'd2000000-0000-0000-0000-000000000004', 'Madde 1', 1, 'Yedek bir (değişti)');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);

select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '23514', null, 'doğrulanmamış madde varken revizyon yürürlüğe alınamaz');
update public.requirements set verification = 'verified' where revision_id = 'd2000000-0000-0000-0000-000000000001';
select lives_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  'tüm maddeler doğrulanınca revizyon yürürlüğe alınır');
select ok((select activated_by = 'a2000000-0000-0000-0000-000000000001' and activated_at is not null
  from public.regulation_revisions where id = 'd2000000-0000-0000-0000-000000000001'), 'yürürlüğe alan kişi ve zaman kaydedilir');
select is((select count(*)::int from public.due_items where source_id = 'd2000000-0000-0000-0000-000000000001'),
  0, 'ilk revizyonda gözden geçirme işi açılmaz');
select throws_ok($$ update public.requirements set body = 'değişmiş' where id = 'e2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlükteki revizyonun metni değiştirilemez');
select throws_ok($$ update public.requirements set verification = 'unverified' where id = 'e2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlükteki revizyonda doğrulama geri alınamaz');
select lives_ok($$ update public.requirements set applicability = 'applicable' where id = 'e2000000-0000-0000-0000-000000000001' $$,
  'yürürlükteki maddenin uygulanabilirliği belirlenebilir');
select throws_ok($$ update public.regulation_revisions set effective_on = '2030-01-01' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'yürürlükteki revizyonun bilgileri değiştirilemez');
select throws_ok($$ update public.regulation_revisions set status = 'superseded' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'revizyon elle eski duruma alınamaz');
select throws_ok($$ insert into public.requirements (revision_id, ref, sort_order, body)
  values ('d2000000-0000-0000-0000-000000000001', 'Madde 3', 3, 'Üç') $$,
  '42501', null, 'yürürlükteki revizyona madde eklenemez');

insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path)
  values ('d2000000-0000-0000-0000-000000000002', 'c2000000-0000-0000-0000-000000000001', 'Rev.1', current_date + 30, '/A000_Aeroglobe/10_Mevzuat/akt1.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body, predecessor_id, change) values
  ('e2000000-0000-0000-0000-000000000003', 'd2000000-0000-0000-0000-000000000002', 'Madde 1', 1, 'Bir', 'e2000000-0000-0000-0000-000000000001', 'unchanged'),
  ('e2000000-0000-0000-0000-000000000004', 'd2000000-0000-0000-0000-000000000002', 'Madde 2', 2, 'İki (değişti)', 'e2000000-0000-0000-0000-000000000002', 'modified');
select throws_ok($$ insert into public.requirements (revision_id, ref, sort_order, body, predecessor_id, change)
  values ('d2000000-0000-0000-0000-000000000002', 'Madde 9', 9, 'x', 'e2000000-0000-0000-0000-000000000005', 'modified') $$,
  '23514', null, 'önceki madde aynı mevzuatın başka revizyonunda olmalı');
update public.requirements set verification = 'verified' where revision_id = 'd2000000-0000-0000-0000-000000000002';
select lives_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000002' $$,
  'yeni revizyon yürürlüğe alınır');
select results_eq($$ select label, status::text from public.regulation_revisions
  where regulation_id = 'c2000000-0000-0000-0000-000000000001' order by label $$,
  $$ values ('Rev.0', 'superseded'), ('Rev.1', 'current') $$, 'önceki revizyon otomatik olarak eski olur');
select results_eq($$ select owner_id, kind::text, due_date from public.due_items where source_id = 'd2000000-0000-0000-0000-000000000002' $$,
  $$ values ('a2000000-0000-0000-0000-000000000001'::uuid, 'regulation_review', current_date + 30) $$,
  'uyum yöneticisine yürürlük tarihinde vadeli gözden geçirme işi açılır');
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000001' $$,
  '42501', null, 'eski revizyon yeniden yürürlüğe alınamaz');

-- Uyum yöneticisi yoksa sorumlu müdür; yürürlük tarihi geçmişse vade bugün + 14.
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
update public.requirements set verification = 'verified'
 where revision_id in ('d2000000-0000-0000-0000-000000000003', 'd2000000-0000-0000-0000-000000000004');
update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000003';
reset role;
delete from public.user_roles where user_id = 'a2000000-0000-0000-0000-000000000001';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000004';
select results_eq($$ select owner_id, due_date from public.due_items where source_id = 'd2000000-0000-0000-0000-000000000004' $$,
  $$ values ('a2000000-0000-0000-0000-000000000002'::uuid, current_date + 14) $$,
  'uyum yöneticisi yoksa sorumlu müdüre atanır; geçmiş yürürlükte vade 14 gün sonradır');

-- Gözden geçirecek kimse yoksa yürürlüğe alma reddedilir.
insert into public.regulation_revisions (id, regulation_id, label, effective_on, source_path)
  values ('d2000000-0000-0000-0000-000000000005', 'c2000000-0000-0000-0000-000000000002', 'Rev.2', '2026-03-01', '/A000_Aeroglobe/10_Mevzuat/ydk2.pdf');
insert into public.requirements (id, revision_id, ref, sort_order, body, predecessor_id, change)
  values ('e2000000-0000-0000-0000-000000000007', 'd2000000-0000-0000-0000-000000000005', 'Madde 1', 1, 'Yedek bir (yine)', 'e2000000-0000-0000-0000-000000000006', 'modified');
reset role;
delete from public.user_roles where user_id = 'a2000000-0000-0000-0000-000000000002';
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a2000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
update public.requirements set verification = 'verified' where id = 'e2000000-0000-0000-0000-000000000007';
select throws_ok($$ update public.regulation_revisions set status = 'current' where id = 'd2000000-0000-0000-0000-000000000005' $$,
  'P0001', null, 'gözden geçirecek aktif yönetici yoksa revizyon yürürlüğe alınamaz');
reset role;

select * from finish();
rollback;
```

- [ ] **Step 2: Testin başarısız olduğunu doğrula**

Run: `npx supabase db reset && npm run test:db`
Expected: `10_revision_activation.test.sql` FAIL (Task 1 guard'ı tüm durum geçişlerini reddettiği için ilk `lives_ok` başarısız).

- [ ] **Step 3: Yürürlüğe alma migration'ını yaz**

`supabase/migrations/20261218000003_revision_activation.sql`:

```sql
-- Yürürlüğe alma: draft -> current. Önceki current aynı işlemde superseded olur (iç güncelleme,
-- pg_trigger_depth() > 1). Kullanıcı superseded'e doğrudan geçiremez.
create or replace function public.regulation_revisions_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
declare
  open_count integer;
  verified_count integer;
begin
  if tg_op = 'INSERT' then
    if new.status <> 'draft' then
      raise exception 'Revizyon taslak olarak eklenir' using errcode = '42501';
    end if;
    new.activated_at := null;
    new.activated_by := null;
    return new;
  end if;

  if new.regulation_id is distinct from old.regulation_id then
    raise exception 'Revizyon başka mevzuata taşınamaz' using errcode = '42501';
  end if;
  if old.status <> 'draft'
     and (new.label, new.published_on, new.effective_on, new.source_path)
         is distinct from (old.label, old.published_on, old.effective_on, old.source_path) then
    raise exception 'Yürürlüğe alınmış revizyonun bilgileri değiştirilemez' using errcode = '42501';
  end if;

  if new.status is distinct from old.status then
    if old.status = 'draft' and new.status = 'current' then
      if auth.uid() is null then
        raise exception 'Revizyonu yalnızca oturum açmış bir kişi yürürlüğe alabilir' using errcode = '42501';
      end if;
      select count(*) filter (where verification = 'unverified'),
             count(*) filter (where verification = 'verified')
        into open_count, verified_count
        from public.requirements where revision_id = new.id;
      if open_count > 0 then
        raise exception 'Doğrulanmamış % madde var; revizyon yürürlüğe alınamaz', open_count using errcode = '23514';
      end if;
      if verified_count = 0 then
        raise exception 'Doğrulanmış madde olmadan revizyon yürürlüğe alınamaz' using errcode = '23514';
      end if;
      update public.regulation_revisions set status = 'superseded'
       where regulation_id = new.regulation_id and status = 'current' and id <> new.id;
      new.activated_at := now();
      new.activated_by := auth.uid();
    elsif old.status = 'current' and new.status = 'superseded' and pg_trigger_depth() > 1 then
      new.activated_at := old.activated_at;
      new.activated_by := old.activated_by;
    else
      raise exception 'Geçersiz revizyon durum geçişi: % -> %', old.status, new.status using errcode = '42501';
    end if;
  else
    new.activated_at := old.activated_at;
    new.activated_by := old.activated_by;
  end if;
  return new;
end $$;

-- Mevzuatın önceki revizyonu varsa, değişen maddeler ve el kitabı eşlemeleri için gözden geçirme işi açılır.
create or replace function public.regulation_revision_activated()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  reg_code text;
  today date := (now() at time zone 'Europe/Istanbul')::date;
  opened integer;
begin
  if not (old.status = 'draft' and new.status = 'current') then
    return null;
  end if;
  if not exists (
    select 1 from public.regulation_revisions
     where regulation_id = new.regulation_id and status = 'superseded'
  ) then
    return null;
  end if;

  select code into reg_code from public.regulations where id = new.regulation_id;

  with holders as (
    select ur.user_id, ur.role
    from public.user_roles ur
    join public.profiles p on p.id = ur.user_id
    where p.active and ur.role in ('compliance_manager', 'accountable_manager')
  )
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  select 'regulation_review',
         format('%s %s yürürlüğe alındı: değişen maddeleri ve el kitabı eşlemelerini gözden geçirin', reg_code, new.label),
         'regulation_revisions', new.id, h.user_id, greatest(new.effective_on, today + 14)
  from holders h
  where h.role = case
    when exists (select 1 from holders where role = 'compliance_manager') then 'compliance_manager'::public.app_role
    else 'accountable_manager'::public.app_role
  end;
  get diagnostics opened = row_count;

  if opened = 0 then
    raise exception 'Gözden geçirme işini üstlenecek aktif uyum yöneticisi veya sorumlu müdür yok';
  end if;
  return null;
end $$;

create trigger regulation_revision_activated after update on public.regulation_revisions
  for each row execute function public.regulation_revision_activated();

revoke execute on function public.regulation_revisions_guard() from public, anon, authenticated, service_role;
revoke execute on function public.regulation_revision_activated() from public, anon, authenticated, service_role;
```

- [ ] **Step 4: Ayrıcalık tabanı listesine yeni tetikleyiciyi ekle**

`supabase/tests/05_privilege_baseline.test.sql` service_role listesine `'regulation_revision_activated'` ekle (Task 1'de eklenen üç adın yanına).

- [ ] **Step 5: Testleri çalıştır**

Run: `npx supabase db reset && npm run test:db`
Expected: PASS, 10 dosya.

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/20261218000003_revision_activation.sql supabase/tests/10_revision_activation.test.sql supabase/tests/05_privilege_baseline.test.sql
git commit -m "feat(mevzuat): revizyonu yürürlüğe alma ve gözden geçirme işi"
```

---

### Task 3: Ayrıştırma dosya biçimi, doğrulayıcı ve fark hesabı

**Files:**
- Create: `src/lib/regulations/file.ts`, `src/lib/regulations/file.test.ts`
- Create: `regulations/fixtures/ornek-talimat-rev0.json`, `regulations/fixtures/ornek-talimat-rev1.json`

**Interfaces:**
- Produces (Task 4 ve Task 6 kullanır):
  - `REGULATION_KINDS`, `REGULATION_PHASES`, `SOURCE_PREFIX = "/A000_Aeroglobe/10_Mevzuat/"`
  - `type RequirementInput = { ref: string; heading?: string; body: string; parent_ref?: string }`
  - `type RegulationFile = { authority: { code: string; name: string }; regulation: { code: string; title: string; kind: RegulationKind; phase: RegulationPhase }; revision: { label: string; published_on?: string; effective_on: string; source_path: string }; requirements: RequirementInput[] }`
  - `validateRegulationFile(raw: unknown): { ok: true; value: RegulationFile } | { ok: false; errors: string[] }`
  - `type PreviousRequirement = { id: string; ref: string; body: string }`
  - `type PlannedRequirement = RequirementInput & { predecessor_id: string | null; change: "new" | "modified" | "unchanged" }`
  - `normalizeBody(s: string): string`, `planRequirements(previous, next): PlannedRequirement[]`, `removedRefs(previous, next): string[]`

- [ ] **Step 1: Başarısız testi yaz**

`src/lib/regulations/file.test.ts`:

```ts
import { describe, expect, it } from "vitest";
import { normalizeBody, planRequirements, removedRefs, validateRegulationFile } from "./file";

const valid = {
  authority: { code: "SHGM", name: "Sivil Havacılık Genel Müdürlüğü" },
  regulation: { code: "SHT-SMS", title: "Emniyet Yönetim Sistemi Talimatı", kind: "talimat", phase: "faz_1a" },
  revision: {
    label: "Rev.0",
    published_on: "2016-11-16",
    effective_on: "2016-11-16",
    source_path: "/A000_Aeroglobe/10_Mevzuat/10.2_Talimatlar/SHT-SMS.pdf",
  },
  requirements: [
    { ref: "Madde 1", heading: "Amaç", body: "Bu talimatın amacı..." },
    { ref: "Madde 5", heading: "Emniyet politikası", body: "İşletme bir emniyet politikası oluşturur." },
    { ref: "Madde 5(1)", body: "Politika sorumlu müdür tarafından imzalanır.", parent_ref: "Madde 5" },
  ],
};

function clone() {
  return JSON.parse(JSON.stringify(valid));
}

describe("validateRegulationFile", () => {
  it("geçerli dosyayı kabul eder", () => {
    const r = validateRegulationFile(valid);
    expect(r.ok).toBe(true);
  });

  it("nesne olmayan girdiyi reddeder", () => {
    expect(validateRegulationFile([])).toEqual({ ok: false, errors: ["Dosya bir JSON nesnesi olmalı"] });
  });

  it("geçersiz tarih ve tür değerlerini bildirir", () => {
    const f = clone();
    f.revision.effective_on = "2026-02-30";
    f.regulation.kind = "kanun";
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.errors).toContain("revision.effective_on YYYY-AA-GG biçiminde geçerli bir tarih olmalı");
      expect(r.errors.some((e) => e.startsWith("regulation.kind"))).toBe(true);
    }
  });

  it("kaynak yolu 10_Mevzuat dışında olamaz", () => {
    const f = clone();
    f.revision.source_path = "/Downloads/SHT-SMS.pdf";
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toContain("revision.source_path /A000_Aeroglobe/10_Mevzuat/ ile başlamalı");
  });

  it("tekrar eden referansı ve ileriye dönük üst maddeyi bildirir", () => {
    const f = clone();
    f.requirements.push({ ref: "Madde 1", body: "tekrar" });
    f.requirements.unshift({ ref: "Madde 0(1)", body: "x", parent_ref: "Madde 0" });
    const r = validateRegulationFile(f);
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.errors).toContain("requirements[4]: 'Madde 1' tekrar ediyor");
      expect(r.errors).toContain("requirements[0]: parent_ref 'Madde 0' daha önce tanımlanmış bir madde olmalı");
    }
  });

  it("boş madde listesini ve boş metni reddeder", () => {
    const f = clone();
    f.requirements = [];
    expect(validateRegulationFile(f).ok).toBe(false);
    const g = clone();
    g.requirements[0].body = "   ";
    const r = validateRegulationFile(g);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors).toContain("requirements[0]: ref ve body zorunlu");
  });
});

describe("planRequirements", () => {
  const previous = [
    { id: "p1", ref: "Madde 1", body: "Bu talimatın  amacı...\n" },
    { id: "p2", ref: "Madde 5", body: "Eski politika metni." },
    { id: "p3", ref: "Madde 9", body: "Kaldırılan madde." },
  ];

  it("ilk revizyonda her madde yenidir", () => {
    expect(planRequirements([], valid.requirements).map((r) => r.change)).toEqual(["new", "new", "new"]);
  });

  it("aynı, değişmiş ve yeni maddeleri ayırır; boşluk farkı değişiklik sayılmaz", () => {
    const plan = planRequirements(previous, valid.requirements);
    expect(plan.map((r) => [r.ref, r.change, r.predecessor_id])).toEqual([
      ["Madde 1", "unchanged", "p1"],
      ["Madde 5", "modified", "p2"],
      ["Madde 5(1)", "new", null],
    ]);
  });

  it("kaldırılan maddeleri listeler", () => {
    expect(removedRefs(previous, valid.requirements)).toEqual(["Madde 9"]);
  });

  it("metni normalize eder", () => {
    expect(normalizeBody("  a\n\tb   c ")).toBe("a b c");
  });
});
```

- [ ] **Step 2: Testin başarısız olduğunu doğrula**

Run: `npx vitest run src/lib/regulations/file.test.ts`
Expected: FAIL (`Cannot find module './file'`).

- [ ] **Step 3: Uygulamayı yaz**

`src/lib/regulations/file.ts`:

```ts
// Claude'un ayrıştırdığı mevzuat dosyasının biçimi ve kontrolü. Veritabanına dokunmaz; betikler ve testler kullanır.

export const REGULATION_KINDS = ["yonetmelik", "talimat", "genelge", "diger"] as const;
export const REGULATION_PHASES = ["faz_1a", "faz_1b", "faz_2", "kapsam_disi"] as const;
export const SOURCE_PREFIX = "/A000_Aeroglobe/10_Mevzuat/";

export type RegulationKind = (typeof REGULATION_KINDS)[number];
export type RegulationPhase = (typeof REGULATION_PHASES)[number];

export type RequirementInput = { ref: string; heading?: string; body: string; parent_ref?: string };

export type RegulationFile = {
  authority: { code: string; name: string };
  regulation: { code: string; title: string; kind: RegulationKind; phase: RegulationPhase };
  revision: { label: string; published_on?: string; effective_on: string; source_path: string };
  requirements: RequirementInput[];
};

export type ValidationResult = { ok: true; value: RegulationFile } | { ok: false; errors: string[] };

export type PreviousRequirement = { id: string; ref: string; body: string };
export type PlannedRequirement = RequirementInput & {
  predecessor_id: string | null;
  change: "new" | "modified" | "unchanged";
};

const DATE = /^\d{4}-\d{2}-\d{2}$/;

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function isText(v: unknown): v is string {
  return typeof v === "string" && v.trim() !== "";
}

function isDate(v: unknown): v is string {
  if (typeof v !== "string" || !DATE.test(v)) return false;
  const d = new Date(`${v}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v;
}

export function validateRegulationFile(raw: unknown): ValidationResult {
  if (!isObject(raw)) return { ok: false, errors: ["Dosya bir JSON nesnesi olmalı"] };
  const errors: string[] = [];
  const { authority, regulation, revision, requirements } = raw;

  if (!isObject(authority) || !isText(authority.code) || !/^[A-Z0-9-]+$/.test(authority.code) || !isText(authority.name)) {
    errors.push("authority: code (büyük harf, rakam, tire) ve name zorunlu");
  }

  if (!isObject(regulation) || !isText(regulation.code) || !isText(regulation.title)) {
    errors.push("regulation: code ve title zorunlu");
  } else {
    if (!REGULATION_KINDS.includes(regulation.kind as RegulationKind)) {
      errors.push(`regulation.kind şunlardan biri olmalı: ${REGULATION_KINDS.join(", ")}`);
    }
    if (!REGULATION_PHASES.includes(regulation.phase as RegulationPhase)) {
      errors.push(`regulation.phase şunlardan biri olmalı: ${REGULATION_PHASES.join(", ")}`);
    }
  }

  if (!isObject(revision) || !isText(revision.label)) {
    errors.push("revision.label zorunlu");
  } else {
    if (!isDate(revision.effective_on)) errors.push("revision.effective_on YYYY-AA-GG biçiminde geçerli bir tarih olmalı");
    if (revision.published_on !== undefined && !isDate(revision.published_on)) {
      errors.push("revision.published_on YYYY-AA-GG biçiminde geçerli bir tarih olmalı");
    }
    if (!isText(revision.source_path) || !revision.source_path.startsWith(SOURCE_PREFIX)) {
      errors.push(`revision.source_path ${SOURCE_PREFIX} ile başlamalı`);
    }
  }

  if (!Array.isArray(requirements) || requirements.length === 0) {
    errors.push("requirements en az bir madde içermeli");
  } else {
    const seen = new Set<string>();
    requirements.forEach((r: unknown, i) => {
      const at = `requirements[${i}]`;
      if (!isObject(r) || !isText(r.ref) || !isText(r.body)) {
        errors.push(`${at}: ref ve body zorunlu`);
        return;
      }
      if (r.heading !== undefined && typeof r.heading !== "string") errors.push(`${at}: heading metin olmalı`);
      if (seen.has(r.ref)) errors.push(`${at}: '${r.ref}' tekrar ediyor`);
      if (r.parent_ref !== undefined && (!isText(r.parent_ref) || !seen.has(r.parent_ref))) {
        errors.push(`${at}: parent_ref '${String(r.parent_ref)}' daha önce tanımlanmış bir madde olmalı`);
      }
      seen.add(r.ref);
    });
  }

  if (errors.length > 0) return { ok: false, errors };
  return { ok: true, value: raw as unknown as RegulationFile };
}

export function normalizeBody(s: string): string {
  return s.replace(/\s+/g, " ").trim();
}

// Önceki yürürlükteki revizyonla aynı referansa sahip madde öncül sayılır; metin (boşluklar hariç) aynıysa "unchanged".
export function planRequirements(previous: PreviousRequirement[], next: RequirementInput[]): PlannedRequirement[] {
  const byRef = new Map(previous.map((p) => [p.ref, p]));
  return next.map((r) => {
    const prev = byRef.get(r.ref);
    if (!prev) return { ...r, predecessor_id: null, change: "new" as const };
    const change = normalizeBody(prev.body) === normalizeBody(r.body) ? ("unchanged" as const) : ("modified" as const);
    return { ...r, predecessor_id: prev.id, change };
  });
}

export function removedRefs(previous: PreviousRequirement[], next: RequirementInput[]): string[] {
  const refs = new Set(next.map((r) => r.ref));
  return previous.filter((p) => !refs.has(p.ref)).map((p) => p.ref);
}
```

- [ ] **Step 4: Örnek dosyaları yaz (Task 4'ün elle denemesi için)**

`regulations/fixtures/ornek-talimat-rev0.json`:

```json
{
  "authority": { "code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü" },
  "regulation": { "code": "SHT-ORNEK", "title": "Örnek Talimat (deneme)", "kind": "talimat", "phase": "kapsam_disi" },
  "revision": {
    "label": "Rev.0",
    "published_on": "2026-01-01",
    "effective_on": "2026-01-01",
    "source_path": "/A000_Aeroglobe/10_Mevzuat/ornek/ornek-rev0.pdf"
  },
  "requirements": [
    { "ref": "Madde 1", "heading": "Amaç", "body": "Bu talimatın amacı deneme verisi sağlamaktır." },
    { "ref": "Madde 2", "heading": "Sorumluluk", "body": "İşletme bir sorumlu yönetici atar." },
    { "ref": "Madde 2(1)", "body": "Atama yazılı yapılır.", "parent_ref": "Madde 2" },
    { "ref": "Madde 3", "heading": "Kayıtlar", "body": "Kayıtlar beş yıl saklanır." }
  ]
}
```

`regulations/fixtures/ornek-talimat-rev1.json`:

```json
{
  "authority": { "code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü" },
  "regulation": { "code": "SHT-ORNEK", "title": "Örnek Talimat (deneme)", "kind": "talimat", "phase": "kapsam_disi" },
  "revision": {
    "label": "Rev.1",
    "published_on": "2026-06-01",
    "effective_on": "2026-07-01",
    "source_path": "/A000_Aeroglobe/10_Mevzuat/ornek/ornek-rev1.pdf"
  },
  "requirements": [
    { "ref": "Madde 1", "heading": "Amaç", "body": "Bu talimatın amacı deneme verisi sağlamaktır." },
    { "ref": "Madde 2", "heading": "Sorumluluk", "body": "İşletme bir sorumlu yönetici ve bir yedek atar." },
    { "ref": "Madde 2(1)", "body": "Atama yazılı yapılır.", "parent_ref": "Madde 2" },
    { "ref": "Madde 4", "heading": "Raporlama", "body": "İşletme yılda bir kez rapor verir." }
  ]
}
```

- [ ] **Step 5: Testleri çalıştır**

Run: `npx vitest run src/lib/regulations/file.test.ts`
Expected: PASS (10 test).

- [ ] **Step 6: Commit**

```bash
git add src/lib/regulations/file.ts src/lib/regulations/file.test.ts regulations/fixtures
git commit -m "feat(mevzuat): ayrıştırma dosya biçimi, doğrulayıcı ve revizyon farkı"
```

---

### Task 4: İçe aktarma ve doğrulama betikleri

**Files:**
- Modify: `package.json` (devDependency `tsx`, iki script)
- Create: `scripts/import-regulation.ts`
- Create: `scripts/validate-regulations.ts`

**Interfaces:**
- Consumes: Task 3 `validateRegulationFile`, `planRequirements`, `removedRefs`; Plan 1 `createServiceClient()` (`src/lib/supabase/service.ts`); Task 1 tabloları.
- Produces:
  - `npm run validate:regulations -- <klasör veya dosya>`: her JSON'u doğrular; hata varsa çıkış kodu 1.
  - `npm run import:regulation -- <dosya.json> [--replace]`: otoriteyi ve mevzuatı yoksa oluşturur, revizyonu **taslak** olarak ekler, maddeleri sırayla (önce üst madde) ekler; önceki yürürlükteki revizyona göre `predecessor_id` ve `change` alanlarını doldurur. Aynı etiketli revizyon taslaksa yalnızca `--replace` ile maddeleri silip yeniden yükler; yürürlükteyse reddeder.

- [ ] **Step 1: tsx bağımlılığını ve scriptleri ekle**

Run: `npm install --save-dev tsx`

`package.json` `scripts` bölümüne ekle:

```json
    "validate:regulations": "tsx scripts/validate-regulations.ts",
    "import:regulation": "tsx --env-file=.env.local scripts/import-regulation.ts"
```

- [ ] **Step 2: Doğrulama betiğini yaz**

`scripts/validate-regulations.ts`:

```ts
import { readdir, readFile, stat } from "node:fs/promises";
import path from "node:path";
import { validateRegulationFile } from "@/lib/regulations/file";

async function collect(target: string): Promise<string[]> {
  const info = await stat(target);
  if (info.isFile()) return target.endsWith(".json") ? [target] : [];
  const entries = await readdir(target, { withFileTypes: true });
  const nested = await Promise.all(entries.map((e) => collect(path.join(target, e.name))));
  return nested.flat();
}

async function main() {
  const targets = process.argv.slice(2);
  if (targets.length === 0) {
    console.error("Kullanım: npm run validate:regulations -- <klasör veya dosya> [...]");
    process.exit(2);
  }
  const files = (await Promise.all(targets.map(collect))).flat().sort();
  let failed = 0;
  for (const file of files) {
    let raw: unknown;
    try {
      raw = JSON.parse(await readFile(file, "utf8"));
    } catch (e) {
      failed++;
      console.error(`✗ ${file}: JSON okunamadı (${(e as Error).message})`);
      continue;
    }
    const result = validateRegulationFile(raw);
    if (result.ok) {
      console.log(`✓ ${file}: ${result.value.regulation.code} ${result.value.revision.label}, ${result.value.requirements.length} madde`);
    } else {
      failed++;
      console.error(`✗ ${file}`);
      for (const err of result.errors) console.error(`    - ${err}`);
    }
  }
  console.log(`${files.length} dosya, ${failed} hatalı`);
  process.exit(failed > 0 ? 1 : 0);
}

main();
```

- [ ] **Step 3: Doğrulama betiğini dene**

Run: `npm run validate:regulations -- regulations/fixtures`
Expected:
```
✓ regulations/fixtures/ornek-talimat-rev0.json: SHT-ORNEK Rev.0, 4 madde
✓ regulations/fixtures/ornek-talimat-rev1.json: SHT-ORNEK Rev.1, 4 madde
2 dosya, 0 hatalı
```

- [ ] **Step 4: İçe aktarma betiğini yaz**

`scripts/import-regulation.ts`:

```ts
import { randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import { createServiceClient } from "@/lib/supabase/service";
import { planRequirements, removedRefs, validateRegulationFile, type PreviousRequirement } from "@/lib/regulations/file";

const BATCH = 100;

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

async function main() {
  const args = process.argv.slice(2);
  const replace = args.includes("--replace");
  const file = args.find((a) => !a.startsWith("--"));
  if (!file) fail("Kullanım: npm run import:regulation -- <dosya.json> [--replace]");

  const parsed = validateRegulationFile(JSON.parse(await readFile(file, "utf8")));
  if (!parsed.ok) fail(`Dosya geçersiz:\n  - ${parsed.errors.join("\n  - ")}`);
  const data = parsed.value;
  const db = createServiceClient();

  // Otorite
  let { data: authority, error } = await db.from("authorities").select("id").eq("code", data.authority.code).maybeSingle();
  if (error) fail(error.message);
  if (!authority) {
    ({ data: authority, error } = await db.from("authorities").insert(data.authority).select("id").single());
    if (error || !authority) fail(error?.message ?? "otorite eklenemedi");
    console.log(`+ otorite ${data.authority.code}`);
  }

  // Mevzuat
  let { data: regulation, error: regError } = await db
    .from("regulations")
    .select("id, title")
    .eq("authority_id", authority.id)
    .eq("code", data.regulation.code)
    .maybeSingle();
  if (regError) fail(regError.message);
  if (!regulation) {
    ({ data: regulation, error: regError } = await db
      .from("regulations")
      .insert({ authority_id: authority.id, ...data.regulation })
      .select("id, title")
      .single());
    if (regError || !regulation) fail(regError?.message ?? "mevzuat eklenemedi");
    console.log(`+ mevzuat ${data.regulation.code}`);
  } else if (regulation.title !== data.regulation.title) {
    console.warn(`! mevzuat başlığı farklı (veritabanı: "${regulation.title}"); değiştirilmedi`);
  }

  // Revizyon
  const { data: existing, error: exError } = await db
    .from("regulation_revisions")
    .select("id, status")
    .eq("regulation_id", regulation.id)
    .eq("label", data.revision.label)
    .maybeSingle();
  if (exError) fail(exError.message);

  let revisionId: string;
  if (existing) {
    if (existing.status !== "draft") fail(`${data.regulation.code} ${data.revision.label} zaten ${existing.status}; değiştirilemez`);
    if (!replace) fail(`${data.regulation.code} ${data.revision.label} taslağı var. Yeniden yüklemek için --replace ekleyin.`);
    const { error: delError } = await db.from("requirements").delete().eq("revision_id", existing.id);
    if (delError) fail(delError.message);
    const { error: updError } = await db
      .from("regulation_revisions")
      .update({
        published_on: data.revision.published_on ?? null,
        effective_on: data.revision.effective_on,
        source_path: data.revision.source_path,
      })
      .eq("id", existing.id);
    if (updError) fail(updError.message);
    revisionId = existing.id;
    console.log(`~ taslak ${data.revision.label} yeniden yükleniyor`);
  } else {
    const { data: created, error: revError } = await db
      .from("regulation_revisions")
      .insert({ regulation_id: regulation.id, ...data.revision })
      .select("id")
      .single();
    if (revError || !created) fail(revError?.message ?? "revizyon eklenemedi");
    revisionId = created.id;
    console.log(`+ revizyon ${data.revision.label} (taslak)`);
  }

  // Önceki yürürlükteki revizyonun maddeleri
  let previous: PreviousRequirement[] = [];
  const { data: current, error: curError } = await db
    .from("regulation_revisions")
    .select("id, label")
    .eq("regulation_id", regulation.id)
    .eq("status", "current")
    .maybeSingle();
  if (curError) fail(curError.message);
  if (current) {
    const { data: prevRows, error: prevError } = await db
      .from("requirements")
      .select("id, ref, body")
      .eq("revision_id", current.id);
    if (prevError) fail(prevError.message);
    previous = prevRows ?? [];
    console.log(`  karşılaştırma: yürürlükteki ${current.label} (${previous.length} madde)`);
  }

  const planned = planRequirements(previous, data.requirements);
  const ids = new Map(planned.map((r) => [r.ref, randomUUID()]));
  const rows = planned.map((r, i) => ({
    id: ids.get(r.ref),
    revision_id: revisionId,
    parent_id: r.parent_ref ? ids.get(r.parent_ref) : null,
    ref: r.ref,
    sort_order: i + 1,
    heading: r.heading ?? null,
    body: r.body,
    predecessor_id: r.predecessor_id,
    change: r.change,
  }));

  // Üst madde her zaman önce gelir (doğrulayıcı garanti eder); partiler sırayla eklenir.
  for (let i = 0; i < rows.length; i += BATCH) {
    const { error: insError } = await db.from("requirements").insert(rows.slice(i, i + BATCH));
    if (insError) fail(`madde eklenemedi (${i + 1}. satırdan itibaren): ${insError.message}`);
  }

  const count = (c: string) => planned.filter((r) => r.change === c).length;
  console.log(`✓ ${rows.length} madde yüklendi: ${count("new")} yeni, ${count("modified")} değişmiş, ${count("unchanged")} aynı`);
  const removed = removedRefs(previous, data.requirements);
  if (removed.length > 0) console.log(`  yeni revizyonda bulunmayan maddeler: ${removed.join(", ")}`);
  console.log("  Maddeler doğrulanmamış durumda. Uygulamada Mevzuat ekranından doğrulayın.");
}

main();
```

- [ ] **Step 5: Betiği yerel veritabanında dene**

Run:
```bash
npx supabase db reset
npm run import:regulation -- regulations/fixtures/ornek-talimat-rev0.json
npm run import:regulation -- regulations/fixtures/ornek-talimat-rev0.json
npm run import:regulation -- regulations/fixtures/ornek-talimat-rev0.json --replace
```
Expected:
1. `+ otorite SHGM`, `+ mevzuat SHT-ORNEK`, `+ revizyon Rev.0 (taslak)`, `✓ 4 madde yüklendi: 4 yeni, 0 değişmiş, 0 aynı`
2. `✗ SHT-ORNEK Rev.0 taslağı var. Yeniden yüklemek için --replace ekleyin.` (çıkış kodu 1)
3. `~ taslak Rev.0 yeniden yükleniyor`, `✓ 4 madde yüklendi: 4 yeni, 0 değişmiş, 0 aynı`

Sonra doğrula: `docker exec -i supabase_db_sms-qms psql -U postgres -tAc "select count(*), count(*) filter (where verification = 'unverified') from public.requirements"`
Expected: `4|4`.

(Rev.1 farkı Task 5'teki elle kontrol ve UAT'de, Rev.0 arayüzden yürürlüğe alındıktan sonra denenir.)

- [ ] **Step 6: Tip kontrolü**

Run: `npx next typegen && npx tsc --noEmit`
Expected: hata yok.

- [ ] **Step 7: Commit**

```bash
git add package.json package-lock.json scripts/import-regulation.ts scripts/validate-regulations.ts
git commit -m "feat(mevzuat): içe aktarma ve doğrulama betikleri"
```

---

### Task 5: Mevzuat ekranları, üst menü ve çıkış

**Files:**
- Create: `src/lib/format.ts`, `src/lib/format.test.ts`
- Create: `src/lib/db-error.ts`, `src/lib/db-error.test.ts`
- Create: `src/lib/regulations/tree.ts`, `src/lib/regulations/tree.test.ts`
- Create: `src/lib/regulations/labels.ts`
- Create: `src/app/auth-actions.ts`, `src/components/app-nav.tsx`
- Create: `src/app/mevzuat/page.tsx`, `src/app/mevzuat/actions.ts`, `src/app/mevzuat/requirement-item.tsx`, `src/app/mevzuat/revision-actions.tsx`, `src/app/mevzuat/[revisionId]/page.tsx`
- Modify: `src/app/tasks/page.tsx` (AppNav, `formatDate` import), `src/app/layout.tsx` (`lang="tr"`, başlık)

**Interfaces:**
- Consumes: Task 1 tabloları, `regulation_revision_stats`, `is_library_editor()` (RPC); Task 2 yürürlüğe alma ve `regulation_review` işleri; Plan 1 `createClient()` (`src/lib/supabase/server.ts`).
- Produces:
  - `formatDate(d: string | null): string` → `"GG.AA.YYYY"` veya `"-"`.
  - `userMessage(error: { code?: string; message: string } | null, fallback: string): string`
  - `withDepth<T extends { id: string; parent_id: string | null }>(items: T[]): (T & { depth: number })[]`
  - Server actions (`src/app/mevzuat/actions.ts`): `setVerification`, `setApplicability`, `activateRevision`, `completeReview`; hepsi `(prev: ActionState, formData: FormData) => Promise<ActionState>`, `type ActionState = { error: string | null }`.
  - `signOut()` server action; `<AppNav />`.

- [ ] **Step 1: Yardımcıların başarısız testlerini yaz**

`src/lib/format.test.ts`:

```ts
import { describe, expect, it } from "vitest";
import { formatDate } from "./format";

describe("formatDate", () => {
  it("düz tarihi gün.ay.yıl yazar, saat dilimine göre kaymaz", () => {
    expect(formatDate("2026-01-05")).toBe("05.01.2026");
  });
  it("boş değerde tire döner", () => {
    expect(formatDate(null)).toBe("-");
  });
});
```

`src/lib/db-error.test.ts`:

```ts
import { describe, expect, it } from "vitest";
import { userMessage } from "./db-error";

const FALLBACK = "İşlem kaydedilemedi.";

describe("userMessage", () => {
  it("veritabanı iş kuralı mesajını gösterir", () => {
    expect(userMessage({ code: "23514", message: "Doğrulanmamış 3 madde var; revizyon yürürlüğe alınamaz" }, FALLBACK))
      .toBe("Doğrulanmamış 3 madde var; revizyon yürürlüğe alınamaz");
    expect(userMessage({ code: "P0001", message: "Gözden geçirme işini üstlenecek aktif uyum yöneticisi veya sorumlu müdür yok" }, FALLBACK))
      .toBe("Gözden geçirme işini üstlenecek aktif uyum yöneticisi veya sorumlu müdür yok");
  });
  it("Postgres'in İngilizce sistem mesajlarını gizler", () => {
    expect(userMessage({ code: "42501", message: "new row violates row-level security policy for table \"requirements\"" }, FALLBACK)).toBe(FALLBACK);
    expect(userMessage({ code: "42501", message: "permission denied for table requirements" }, FALLBACK)).toBe(FALLBACK);
    expect(userMessage({ code: "23514", message: "new row for relation \"requirements\" violates check constraint" }, FALLBACK)).toBe(FALLBACK);
  });
  it("bilinmeyen kod ve boş hata için yedek metni döner", () => {
    expect(userMessage({ code: "08006", message: "connection failure" }, FALLBACK)).toBe(FALLBACK);
    expect(userMessage(null, FALLBACK)).toBe(FALLBACK);
  });
});
```

`src/lib/regulations/tree.test.ts`:

```ts
import { describe, expect, it } from "vitest";
import { withDepth } from "./tree";

describe("withDepth", () => {
  it("üst madde zincirine göre girinti derinliği hesaplar", () => {
    const items = [
      { id: "a", parent_id: null },
      { id: "b", parent_id: "a" },
      { id: "c", parent_id: "b" },
      { id: "d", parent_id: null },
    ];
    expect(withDepth(items).map((i) => [i.id, i.depth])).toEqual([["a", 0], ["b", 1], ["c", 2], ["d", 0]]);
  });
  it("listede olmayan üst maddeyi (filtrelenmiş görünüm) kök sayar", () => {
    expect(withDepth([{ id: "b", parent_id: "a" }]).map((i) => i.depth)).toEqual([0]);
  });
});
```

- [ ] **Step 2: Testlerin başarısız olduğunu doğrula**

Run: `npx vitest run src/lib/format.test.ts src/lib/db-error.test.ts src/lib/regulations/tree.test.ts`
Expected: FAIL (modüller yok).

- [ ] **Step 3: Yardımcıları yaz**

`src/lib/format.ts`:

```ts
// Düz tarih ('YYYY-MM-DD'); Date ile ayrıştırmak saat dilimine göre bir gün kaydırabilir.
export function formatDate(d: string | null): string {
  if (!d) return "-";
  const [y, m, day] = d.split("-");
  return `${day}.${m}.${y}`;
}
```

`src/lib/db-error.ts`:

```ts
// Veritabanı tetikleyicilerimizin mesajları Türkçedir ve kullanıcıya gösterilebilir.
// Postgres'in kendi İngilizce mesajları (RLS, yetki, kısıt) teknik ayrıntı içerdiği için gizlenir.
const BUSINESS_CODES = new Set(["23514", "42501", "P0001"]);
const SYSTEM_MESSAGE = /^(new row|permission denied|null value|duplicate key|update or delete|insert or update)/i;

export function userMessage(error: { code?: string; message: string } | null, fallback: string): string {
  if (!error || !error.code || !BUSINESS_CODES.has(error.code)) return fallback;
  if (SYSTEM_MESSAGE.test(error.message)) return fallback;
  return error.message;
}
```

`src/lib/regulations/tree.ts`:

```ts
export function withDepth<T extends { id: string; parent_id: string | null }>(items: T[]): (T & { depth: number })[] {
  const parents = new Map(items.map((i) => [i.id, i.parent_id]));
  return items.map((item) => {
    let depth = 0;
    let parent = item.parent_id;
    const seen = new Set<string>();
    while (parent && parents.has(parent) && !seen.has(parent)) {
      seen.add(parent);
      depth++;
      parent = parents.get(parent) ?? null;
    }
    return { ...item, depth };
  });
}
```

`src/lib/regulations/labels.ts`:

```ts
export const VERIFICATION_LABEL = { unverified: "Doğrulanmadı", verified: "Doğrulandı", rejected: "Reddedildi" } as const;
export const VERIFICATION_CLASS = {
  unverified: "bg-yellow-100 text-yellow-800",
  verified: "bg-green-100 text-green-800",
  rejected: "bg-red-100 text-red-800",
} as const;
export const APPLICABILITY_LABEL = { undetermined: "Karar bekliyor", applicable: "Uygulanır", not_applicable: "Uygulanmaz" } as const;
export const STATUS_LABEL = { draft: "Taslak", current: "Yürürlükte", superseded: "Eski" } as const;
export const CHANGE_LABEL = { new: "Yeni", modified: "Değişti", unchanged: "Aynı" } as const;
export const PHASE_LABEL = { faz_1a: "Faz 1a", faz_1b: "Faz 1b", faz_2: "Faz 2", kapsam_disi: "Kapsam dışı" } as const;

export type Verification = keyof typeof VERIFICATION_LABEL;
export type Applicability = keyof typeof APPLICABILITY_LABEL;
export type RevisionStatus = keyof typeof STATUS_LABEL;
export type Change = keyof typeof CHANGE_LABEL;
export type Phase = keyof typeof PHASE_LABEL;
```

- [ ] **Step 4: Testleri çalıştır**

Run: `npx vitest run src/lib/format.test.ts src/lib/db-error.test.ts src/lib/regulations/tree.test.ts`
Expected: PASS (7 test).

- [ ] **Step 5: Çıkış eylemi, üst menü, layout ve Görevlerim sayfası**

`src/app/auth-actions.ts`:

```ts
"use server";

import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/login");
}
```

`src/components/app-nav.tsx`:

```tsx
import Link from "next/link";
import { signOut } from "@/app/auth-actions";

export function AppNav() {
  return (
    <nav className="mb-6 flex items-center gap-4 border-b pb-3 text-sm">
      <Link href="/tasks" className="hover:underline">Görevlerim</Link>
      <Link href="/mevzuat" className="hover:underline">Mevzuat</Link>
      <form action={signOut} className="ml-auto">
        <button type="submit" className="text-slate-600 hover:underline">Çıkış</button>
      </form>
    </nav>
  );
}
```

`src/app/layout.tsx` içinde `metadata` ve `<html lang>` değiştir:

```tsx
export const metadata: Metadata = {
  title: "SMS-QMS",
  description: "Emniyet ve uyumluluk yönetim sistemi",
};
```

```tsx
    <html
      lang="tr"
```

`src/app/tasks/page.tsx` içinde:
1. Dosyadaki yerel `formatDate` fonksiyonunu ve üstündeki yorumu sil; yerine import ekle: `import { formatDate } from "@/lib/format";`
2. `import { AppNav } from "@/components/app-nav";` ekle.
3. `TasksPage` içinde `<main ...>` açılışından hemen sonra `<AppNav />` ekle.

- [ ] **Step 6: Server action'ları yaz**

`src/app/mevzuat/actions.ts`:

```ts
"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { userMessage } from "@/lib/db-error";

export type ActionState = { error: string | null };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FAILED = "İşlem kaydedilemedi. Sayfayı yenileyip tekrar deneyin.";
const VERIFICATIONS = ["verified", "rejected", "unverified"];
const APPLICABILITIES = ["undetermined", "applicable", "not_applicable"];

function field(formData: FormData, key: string): string {
  const v = formData.get(key);
  return typeof v === "string" ? v.trim() : "";
}

function refresh(revisionId: string) {
  revalidatePath("/mevzuat");
  revalidatePath(`/mevzuat/${revisionId}`);
}

// Tüm işlemler kullanıcının kendi oturumuyla çalışır; yetki, aal2 ve iş kuralları veritabanında uygulanır.
export async function setVerification(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "id");
  const revisionId = field(formData, "revisionId");
  const verification = field(formData, "verification");
  const note = field(formData, "note");
  if (!UUID.test(id) || !UUID.test(revisionId) || !VERIFICATIONS.includes(verification)) return { error: FAILED };
  if (verification === "rejected" && !note) return { error: "Ret için gerekçe yazın." };

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("requirements")
    .update({ verification, verification_note: note || null })
    .eq("id", id)
    .eq("revision_id", revisionId)
    .select("id");
  if (error || !data || data.length !== 1) {
    if (error) console.error("madde doğrulama başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  return { error: null };
}

export async function setApplicability(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const id = field(formData, "id");
  const revisionId = field(formData, "revisionId");
  const applicability = field(formData, "applicability");
  const note = field(formData, "note");
  if (!UUID.test(id) || !UUID.test(revisionId) || !APPLICABILITIES.includes(applicability)) return { error: FAILED };
  if (applicability === "not_applicable" && !note) return { error: "Uygulanmaz kararı için gerekçe yazın." };

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("requirements")
    .update({ applicability, applicability_note: note || null })
    .eq("id", id)
    .eq("revision_id", revisionId)
    .select("id");
  if (error || !data || data.length !== 1) {
    if (error) console.error("uygulanabilirlik kaydı başarısız:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  return { error: null };
}

export async function activateRevision(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const revisionId = field(formData, "revisionId");
  if (!UUID.test(revisionId)) return { error: FAILED };

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("regulation_revisions")
    .update({ status: "current" })
    .eq("id", revisionId)
    .eq("status", "draft")
    .select("id");
  if (error || !data || data.length !== 1) {
    if (error) console.error("revizyon yürürlüğe alınamadı:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  return { error: null };
}

export async function completeReview(_prev: ActionState, formData: FormData): Promise<ActionState> {
  const revisionId = field(formData, "revisionId");
  if (!UUID.test(revisionId)) return { error: FAILED };

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) return { error: FAILED };
  const { data, error } = await supabase
    .from("due_items")
    .update({ state: "done" })
    .eq("source_table", "regulation_revisions")
    .eq("source_id", revisionId)
    .eq("owner_id", user.id)
    .eq("state", "open")
    .select("id");
  if (error || !data || data.length === 0) {
    if (error) console.error("gözden geçirme kapatılamadı:", error.message);
    return { error: userMessage(error, FAILED) };
  }
  refresh(revisionId);
  revalidatePath("/tasks");
  return { error: null };
}
```

- [ ] **Step 7: İstemci bileşenlerini yaz**

`src/app/mevzuat/requirement-item.tsx`:

```tsx
"use client";

import { useActionState } from "react";
import { setApplicability, setVerification, type ActionState } from "./actions";
import {
  APPLICABILITY_LABEL,
  CHANGE_LABEL,
  VERIFICATION_CLASS,
  VERIFICATION_LABEL,
  type Applicability,
  type Change,
  type Verification,
} from "@/lib/regulations/labels";

export type RequirementView = {
  id: string;
  ref: string;
  heading: string | null;
  body: string;
  verification: Verification;
  verification_note: string | null;
  applicability: Applicability;
  applicability_note: string | null;
  change: Change;
  depth: number;
};

const initial: ActionState = { error: null };

export function RequirementItem({
  item,
  revisionId,
  canVerify,
  canDecide,
  showChange,
}: {
  item: RequirementView;
  revisionId: string;
  canVerify: boolean;
  canDecide: boolean;
  showChange: boolean;
}) {
  const [verifyState, verifyAction, verifyPending] = useActionState(setVerification, initial);
  const [decideState, decideAction, decidePending] = useActionState(setApplicability, initial);

  return (
    <li className="border-b py-4" style={{ marginLeft: `${item.depth * 1.5}rem` }}>
      <div className="flex flex-wrap items-center gap-2">
        <span className="font-semibold">{item.ref}</span>
        {item.heading && <span className="text-slate-700">{item.heading}</span>}
        <span className={`rounded px-2 py-0.5 text-xs ${VERIFICATION_CLASS[item.verification]}`}>
          {VERIFICATION_LABEL[item.verification]}
        </span>
        {showChange && <span className="rounded bg-slate-100 px-2 py-0.5 text-xs">{CHANGE_LABEL[item.change]}</span>}
        <span className="rounded bg-blue-50 px-2 py-0.5 text-xs text-blue-800">{APPLICABILITY_LABEL[item.applicability]}</span>
      </div>
      <p className="mt-2 whitespace-pre-wrap text-sm">{item.body}</p>
      {item.verification_note && <p className="mt-1 text-xs text-slate-600">Doğrulama notu: {item.verification_note}</p>}
      {item.applicability_note && <p className="mt-1 text-xs text-slate-600">Uygulanabilirlik gerekçesi: {item.applicability_note}</p>}

      {canVerify && (
        <form action={verifyAction} className="mt-2 flex flex-wrap items-center gap-2">
          <input type="hidden" name="id" value={item.id} />
          <input type="hidden" name="revisionId" value={revisionId} />
          <input name="note" placeholder="Not (ret için zorunlu)" className="w-64 rounded border px-2 py-1 text-xs" />
          <button name="verification" value="verified" disabled={verifyPending} className="rounded bg-green-700 px-2 py-1 text-xs text-white disabled:opacity-50">
            Doğrula
          </button>
          <button name="verification" value="rejected" disabled={verifyPending} className="rounded bg-red-700 px-2 py-1 text-xs text-white disabled:opacity-50">
            Reddet
          </button>
          {item.verification !== "unverified" && (
            <button name="verification" value="unverified" disabled={verifyPending} className="rounded border px-2 py-1 text-xs disabled:opacity-50">
              Geri al
            </button>
          )}
          {verifyState.error && <span role="alert" className="text-xs text-red-700">{verifyState.error}</span>}
        </form>
      )}

      {canDecide && (
        <form action={decideAction} className="mt-2 flex flex-wrap items-center gap-2">
          <input type="hidden" name="id" value={item.id} />
          <input type="hidden" name="revisionId" value={revisionId} />
          <select name="applicability" defaultValue={item.applicability} className="rounded border px-2 py-1 text-xs">
            {Object.entries(APPLICABILITY_LABEL).map(([value, label]) => (
              <option key={value} value={value}>{label}</option>
            ))}
          </select>
          <input
            name="note"
            defaultValue={item.applicability_note ?? ""}
            placeholder="Gerekçe (uygulanmaz için zorunlu)"
            className="w-64 rounded border px-2 py-1 text-xs"
          />
          <button type="submit" disabled={decidePending} className="rounded bg-slate-900 px-2 py-1 text-xs text-white disabled:opacity-50">
            Kaydet
          </button>
          {decideState.error && <span role="alert" className="text-xs text-red-700">{decideState.error}</span>}
        </form>
      )}
    </li>
  );
}
```

`src/app/mevzuat/revision-actions.tsx`:

```tsx
"use client";

import { useActionState } from "react";
import { activateRevision, completeReview, type ActionState } from "./actions";

const initial: ActionState = { error: null };

export function ActivateRevision({ revisionId, unverified }: { revisionId: string; unverified: number }) {
  const [state, action, pending] = useActionState(activateRevision, initial);
  return (
    <form action={action} className="flex flex-col items-start gap-1">
      <input type="hidden" name="revisionId" value={revisionId} />
      <button type="submit" disabled={pending || unverified > 0} className="rounded bg-slate-900 px-3 py-1 text-white disabled:opacity-50">
        {pending ? "Kaydediliyor…" : "Yürürlüğe al"}
      </button>
      {unverified > 0 && <p className="text-xs text-slate-600">Önce {unverified} madde doğrulanmalı veya reddedilmeli.</p>}
      {state.error && <p role="alert" className="text-xs text-red-700">{state.error}</p>}
    </form>
  );
}

export function CompleteReview({ revisionId }: { revisionId: string }) {
  const [state, action, pending] = useActionState(completeReview, initial);
  return (
    <form action={action} className="flex flex-col items-start gap-1">
      <input type="hidden" name="revisionId" value={revisionId} />
      <button type="submit" disabled={pending} className="rounded bg-orange-700 px-3 py-1 text-white disabled:opacity-50">
        {pending ? "Kaydediliyor…" : "İncelemeyi tamamla"}
      </button>
      {state.error && <p role="alert" className="text-xs text-red-700">{state.error}</p>}
    </form>
  );
}
```

- [ ] **Step 8: Mevzuat listesi sayfası**

`src/app/mevzuat/page.tsx`:

```tsx
import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { PHASE_LABEL, STATUS_LABEL, type Phase, type RevisionStatus } from "@/lib/regulations/labels";

type Row = {
  revision_id: string;
  authority_code: string;
  code: string;
  title: string;
  phase: Phase;
  label: string;
  status: RevisionStatus;
  effective_on: string;
  total: number;
  verified: number;
  unverified: number;
  applicable: number;
  applicability_open: number;
};

async function LibraryContent() {
  // Supabase oturum kontrolü Date.now() kullanır; içerik istek anında üretilir.
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const { data, error } = await supabase
    .from("regulation_revision_stats")
    .select("revision_id, authority_code, code, title, phase, label, status, effective_on, total, verified, unverified, applicable, applicability_open")
    .neq("status", "superseded")
    .order("code")
    .order("label")
    .returns<Row[]>();

  if (error) {
    console.error("regulation_revision_stats sorgusu başarısız:", error.message);
    return <p className="text-red-700">Mevzuat listesi yüklenemedi, lütfen sayfayı yenileyin.</p>;
  }
  if (!data || data.length === 0) return <p className="text-slate-500">Henüz mevzuat yüklenmedi.</p>;

  return (
    <table className="w-full text-left text-sm">
      <thead>
        <tr className="border-b">
          <th className="py-2">Mevzuat</th><th>Faz</th><th>Revizyon</th><th>Yürürlük</th>
          <th className="text-right">Madde</th><th className="text-right">Doğrulandı</th>
          <th className="text-right">Bekliyor</th><th className="text-right">Uygulanır</th><th className="text-right">Karar bekliyor</th>
        </tr>
      </thead>
      <tbody>
        {data.map((r) => (
          <tr key={r.revision_id} className="border-b">
            <td className="py-2">
              <Link href={`/mevzuat/${r.revision_id}`} className="font-medium hover:underline">{r.code}</Link>
              <div className="text-xs text-slate-600">{r.authority_code} · {r.title}</div>
            </td>
            <td>{PHASE_LABEL[r.phase]}</td>
            <td>{r.label} <span className="text-xs text-slate-600">({STATUS_LABEL[r.status]})</span></td>
            <td>{formatDate(r.effective_on)}</td>
            <td className="text-right">{r.total}</td>
            <td className="text-right">{r.verified}</td>
            <td className="text-right">{r.unverified}</td>
            <td className="text-right">{r.applicable}</td>
            <td className="text-right">{r.applicability_open}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}

export default function MevzuatPage() {
  return (
    <main className="mx-auto max-w-5xl p-6">
      <AppNav />
      <h1 className="mb-6 text-2xl font-semibold">Mevzuat</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <LibraryContent />
      </Suspense>
    </main>
  );
}
```

- [ ] **Step 9: Revizyon ayrıntı sayfası**

`src/app/mevzuat/[revisionId]/page.tsx`:

```tsx
import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { withDepth } from "@/lib/regulations/tree";
import { STATUS_LABEL, VERIFICATION_LABEL, type RevisionStatus, type Verification } from "@/lib/regulations/labels";
import { RequirementItem, type RequirementView } from "../requirement-item";
import { ActivateRevision, CompleteReview } from "../revision-actions";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FILTERS: Verification[] = ["unverified", "verified", "rejected"];

type Stats = {
  revision_id: string;
  authority_code: string;
  code: string;
  title: string;
  label: string;
  status: RevisionStatus;
  published_on: string | null;
  effective_on: string;
  source_path: string;
  total: number;
  verified: number;
  unverified: number;
  rejected: number;
  applicable: number;
  applicability_open: number;
  added: number;
  modified: number;
};

type Row = Omit<RequirementView, "depth"> & { parent_id: string | null };

async function RevisionContent({
  params,
  searchParams,
}: {
  params: Promise<{ revisionId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  // Supabase oturum kontrolü Date.now() kullanır; içerik istek anında üretilir.
  await io();
  const { revisionId } = await params;
  const { durum } = await searchParams;
  if (!UUID.test(revisionId)) notFound();
  const filter = FILTERS.find((f) => f === durum) ?? null;

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  let query = supabase
    .from("requirements")
    .select("id, parent_id, ref, heading, body, verification, verification_note, applicability, applicability_note, change")
    .eq("revision_id", revisionId)
    .order("sort_order");
  if (filter) query = query.eq("verification", filter);

  const [stats, items, editor, review] = await Promise.all([
    supabase.from("regulation_revision_stats").select("*").eq("revision_id", revisionId).maybeSingle<Stats>(),
    query.returns<Row[]>(),
    supabase.rpc("is_library_editor"),
    supabase
      .from("due_items")
      .select("id")
      .eq("source_table", "regulation_revisions")
      .eq("source_id", revisionId)
      .eq("owner_id", user.id)
      .eq("state", "open"),
  ]);

  if (stats.error || items.error || editor.error || review.error) {
    for (const r of [stats, items, editor, review]) if (r.error) console.error("revizyon sayfası sorgusu başarısız:", r.error.message);
    return <p className="text-red-700">Mevzuat yüklenemedi, lütfen sayfayı yenileyin.</p>;
  }
  const s = stats.data;
  if (!s) notFound();

  const isEditor = editor.data === true;
  const canVerify = isEditor && s.status === "draft";
  const canDecide = isEditor && s.status !== "superseded";
  // Önceki revizyonla karşılaştırılmış (en az bir madde "Yeni" değil) ise değişiklik rozetleri gösterilir.
  const showChange = s.added < s.total;
  const rows = withDepth(items.data ?? []);

  const cards: [string, number][] = [
    ["Toplam", s.total],
    ["Doğrulandı", s.verified],
    ["Bekliyor", s.unverified],
    ["Reddedildi", s.rejected],
    ["Uygulanır", s.applicable],
    ["Karar bekliyor", s.applicability_open],
  ];

  return (
    <>
      <div className="mb-4">
        <h1 className="text-2xl font-semibold">{s.code} · {s.label}</h1>
        <p className="text-slate-700">{s.title}</p>
        <p className="mt-1 text-sm text-slate-600">
          {s.authority_code} · {STATUS_LABEL[s.status]} · Yürürlük {formatDate(s.effective_on)}
          {s.published_on && <> · Yayım {formatDate(s.published_on)}</>}
        </p>
        <p className="mt-1 break-all text-xs text-slate-500">Kaynak: Dropbox {s.source_path}</p>
      </div>

      <div className="mb-6 grid grid-cols-3 gap-3 md:grid-cols-6">
        {cards.map(([label, n]) => (
          <div key={label} className="rounded bg-slate-100 p-3">
            <div className="text-xs">{label}</div>
            <div className="text-2xl font-bold">{n}</div>
          </div>
        ))}
      </div>

      <div className="mb-6 flex flex-wrap gap-4">
        {isEditor && s.status === "draft" && <ActivateRevision revisionId={s.revision_id} unverified={s.unverified} />}
        {(review.data ?? []).length > 0 && <CompleteReview revisionId={s.revision_id} />}
      </div>

      <div className="mb-2 flex gap-3 text-sm">
        <Link href={`/mevzuat/${s.revision_id}`} className={filter ? "hover:underline" : "font-semibold"}>Tümü</Link>
        {FILTERS.map((f) => (
          <Link key={f} href={`/mevzuat/${s.revision_id}?durum=${f}`} className={filter === f ? "font-semibold" : "hover:underline"}>
            {VERIFICATION_LABEL[f]}
          </Link>
        ))}
      </div>

      {rows.length === 0 ? (
        <p className="text-slate-500">Bu filtrede madde yok.</p>
      ) : (
        <ul>
          {rows.map((r) => (
            <RequirementItem
              key={r.id}
              item={r}
              revisionId={s.revision_id}
              canVerify={canVerify}
              canDecide={canDecide}
              showChange={showChange}
            />
          ))}
        </ul>
      )}
    </>
  );
}

export default function RevisionPage({ params, searchParams }: PageProps<"/mevzuat/[revisionId]">) {
  return (
    <main className="mx-auto max-w-5xl p-6">
      <AppNav />
      <Link href="/mevzuat" className="mb-4 inline-block text-sm hover:underline">← Mevzuat listesi</Link>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <RevisionContent params={params} searchParams={searchParams} />
      </Suspense>
    </main>
  );
}
```

- [ ] **Step 10: Tüm birim testleri, tip kontrolü ve derleme**

Run: `npm test && npx next typegen && npx tsc --noEmit && npm run build`
Expected: tüm Vitest testleri PASS (Plan 1'in 27 + Task 3'ün 10 + bu görevin 7 = 44); tsc hatasız; build başarılı, `/mevzuat` ve `/mevzuat/[revisionId]` rotaları listelenir.

- [ ] **Step 11: Elle kontrol (geliştirme sunucusu)**

Yerelde MFA'lı bir `compliance_manager` kullanıcısıyla (Plan 1 UAT'deki yönetici hesabına `compliance_manager` rolü ekleyerek) ve Task 4'te içe aktarılan `SHT-ORNEK Rev.0` ile:

1. `npm run dev`, `/mevzuat` → SHT-ORNEK Rev.0 satırı, Madde 4, Bekliyor 4.
2. Satıra tıkla → 4 madde, `Madde 2(1)` girintili; "Yürürlüğe al" pasif, "Önce 4 madde doğrulanmalı…" yazısı.
3. Bir maddeyi gerekçesiz reddet → "Ret için gerekçe yazın."
4. Dört maddeyi doğrula → sayaçlar Doğrulandı 4 / Bekliyor 0; "Yürürlüğe al" → durum Yürürlükte, doğrulama düğmeleri kaybolur.
5. Terminalde `npm run import:regulation -- regulations/fixtures/ornek-talimat-rev1.json` → `✓ 4 madde yüklendi: 1 yeni, 1 değişmiş, 2 aynı`, `yeni revizyonda bulunmayan maddeler: Madde 3`.
6. Rev.1'i doğrulayıp yürürlüğe al → Rev.0 listeden kalkar; Görevlerim'de "SHT-ORNEK Rev.1 yürürlüğe alındı…" işi görünür; Rev.1 sayfasında "İncelemeyi tamamla" → iş kapanır.
7. Geliştirme sunucusu terminalinde `Error:` satırı olmadığını kontrol et (Next.js prerender uyarıları dahil).

- [ ] **Step 12: Commit**

```bash
git add src/lib/format.ts src/lib/format.test.ts src/lib/db-error.ts src/lib/db-error.test.ts src/lib/regulations/tree.ts src/lib/regulations/tree.test.ts src/lib/regulations/labels.ts src/app/auth-actions.ts src/components/app-nav.tsx src/app/mevzuat src/app/tasks/page.tsx src/app/layout.tsx
git commit -m "feat(mevzuat): mevzuat listesi, madde doğrulama ve yürürlüğe alma ekranları; üst menü ve çıkış"
```

---

### Task 6: 5 çekirdek mevzuatın ayrıştırılması (kontrolcü görevi)

Bu görev **Dropbox erişimi gerektirir** ve kodlama alt ajanına değil, oturumu yöneten Claude'a (kontrolcü) aittir. Çıktısı veri dosyalarıdır; doğruluğunu Yusuf/Compliance Manager uygulamada madde madde onaylar (spec Bölüm 7: "her madde insan onayından geçmeden doğrulandı sayılmaz").

**Files:**
- Create: `regulations/data/shgm/shy-sms/<etiket>.json`
- Create: `regulations/data/shgm/sht-sms/<etiket>.json`
- Create: `regulations/data/shgm/sht-uyumluluk-izleme/<etiket>.json`
- Create: `regulations/data/shgm/shy-6a/<etiket>.json`
- Create: `regulations/data/shgm/sht-ops/<etiket>.json`
- Create: `regulations/data/README.md`

**Kaynaklar (Dropbox, `/A000_Aeroglobe/10_Mevzuat/`):**

| Kod | Tür | Dosya |
|---|---|---|
| SHY-SMS | yonetmelik | `10.1_Yönetmelikler/10.1.5_Emniyet (SMS)/SHY-SMS Emniyet Yönetim Sistemi/SHY-SMS_Resmi_Gazete_16.112016.pdf` |
| SHT-SMS | talimat | `10.2_Talimatlar/10.2.6_Emniyet (SMS)/SHT-SMS Emniyet Yönetim Sistemi/SHT-SMS.pdf` |
| SHT-UYUMLULUK İZLEME | talimat | `10.2_Talimatlar/10.2.7_Uyumluluk ve Denetim/SHT-UYUMLULUK İZLEME/SHT-UYUMLULUK İZLEME.pdf` |
| SHY-6A | yonetmelik | `10.1_Yönetmelikler/10.1.1_Lisanslandırma/SHY-6A Ticari Hava Taşıma İşletmeleri/SHY-6A_Konsolide (son değ. RG 26.07.2024).docx` |
| SHT-OPS | talimat | `10.2_Talimatlar/10.2.2_Operasyon/SHT-OPS Uçuş Operasyonları/SHT-OPS.pdf` + aynı klasördeki 22.09.2026 değişikliği |

Hepsi `"phase": "faz_1a"`, `"authority": { "code": "SHGM", "name": "Sivil Havacılık Genel Müdürlüğü" }`.

**Ayrıştırma kuralları:**
1. Her madde (yönetmelik/talimat "Madde N") bir gerekliliktir: `ref` = `"Madde N"`, `heading` = madde başlığı, `body` = maddenin tam metni (fıkralar dahil, satır sonları korunur). Bölüm/kısım başlıkları ayrı gereklilik değildir; maddenin `heading` alanına "Bölüm adı / Madde başlığı" olarak yazılmaz, yalnız madde başlığı yazılır.
2. Metni 1.500 karakteri aşan ve numaralı fıkraları olan maddelerde fıkralar alt gerekliliktir: üst madde `body` = ilk cümle veya madde başlığı, alt maddeler `ref` = `"Madde N(f)"`, `parent_ref` = `"Madde N"`.
3. SHT-OPS kendi numaralandırmasını kullanıyorsa (ör. "OPS 1.035", "Ek-1 OPS 1.005") `ref` o numaradır; alt bölümler (a), (b) aynı kurala göre alt gerekliliktir.
4. Ekler (Ek-1, Ek-2 …) içerik gerekliliği taşıyorsa `ref` = `"Ek-N"` ile eklenir; yalnız form şablonuysa eklenmez ve `regulations/data/README.md`'de not edilir.
5. Metin kaynağa sadık kalır: özetlenmez, düzeltilmez. Okunamayan veya belirsiz yerler `body` içinde `[OKUNAMADI]` ile işaretlenir ve README'de listelenir.
6. `effective_on` ve `published_on` belgenin kendisinden (RG tarihi / yürürlük maddesi) alınır; SHY-6A için konsolide metnin son değişiklik tarihi (2024-07-26) `published_on`, `label` = `"Konsolide 26.07.2024"`. SHT-OPS için `label` = `"Değ. 22.09.2026"`, metin değişiklik işlenmiş hâlidir.

- [ ] **Step 1:** Her kaynağı Dropbox'tan oku (`mcp__Dropbox__fetch`), yukarıdaki kurallarla JSON'a dönüştür, dosyalara yaz.
- [ ] **Step 2:** `npm run validate:regulations -- regulations/data` → `5 dosya, 0 hatalı`.
- [ ] **Step 3:** Örnekleme kontrolü: her dosyadan rastgele 5 maddeyi kaynak metinle karşılaştır; madde sayısını kaynağın son madde numarasıyla karşılaştır (eksik madde olmamalı). Sonuçları README'ye "Ayrıştırma kontrolü" başlığıyla yaz.
- [ ] **Step 4:** Yerel veritabanına yükle: her dosya için `npm run import:regulation -- <dosya>`; `/mevzuat` ekranında 5 satır, hepsi Taslak.
- [ ] **Step 5:** Commit

```bash
git add regulations/data
git commit -m "data(mevzuat): 5 çekirdek SHGM mevzuatının ayrıştırılmış metni"
```

---

### Task 7: UAT dokümanı ve README

**Files:**
- Create: `docs/uat/plan2-gereklilik-kutuphanesi-uat.md`
- Modify: `README.md` (Mevzuat bölümü)

- [ ] **Step 1: UAT dokümanını yaz**

`docs/uat/plan2-gereklilik-kutuphanesi-uat.md`:

````markdown
# UAT: Plan 2 Gereklilik Kütüphanesi

**Uygulayan:** ______  **Tarih:** ______  **Sürüm (git commit):** ______  **Ortam (yerel / staging):** ______

İş eylemleri uygulamada, ilgili kullanıcının kendi oturumuyla yapılır. SQL Editor yalnızca hazırlık ve
doğrulama içindir; `postgres` rolüyle çalıştığı için RLS'i atlar ve madde doğrulayamaz.

## Hazırlık

1. Plan 1 UAT hesapları hazır olmalı (`yonetici@ornek.local`, `pilot@ornek.local`).
2. Yöneticiye uyum yöneticisi rolü ekleyin (SQL Editor):

```sql
insert into public.user_roles (user_id, role)
select id, 'compliance_manager'::app_role from public.profiles where email = 'yonetici@ornek.local'
on conflict do nothing;
```

3. Terminalde örnek ve çekirdek mevzuatı yükleyin:

```
npm run import:regulation -- regulations/fixtures/ornek-talimat-rev0.json
for f in regulations/data/shgm/*/*.json; do npm run import:regulation -- "$f"; done
```

## Senaryolar

| # | Senaryo | Beklenen | Sonuç (Geçti/Kaldı) | Not | Kanıt |
|---|---|---|---|---|---|
| 1 | Yönetici olarak üst menüden **Mevzuat** | 6 satır (SHT-ORNEK + 5 çekirdek), hepsi Taslak; Bekliyor = Madde sayısı | | | |
| 2 | SHT-ORNEK satırına tıkla | 4 madde; `Madde 2(1)` girintili; "Yürürlüğe al" pasif | | | |
| 3 | Bir maddeyi gerekçesiz **Reddet** | "Ret için gerekçe yazın." | | | |
| 4 | Madde 3'ü gerekçeyle reddet, diğer üçünü **Doğrula** | Sayaçlar: Doğrulandı 3, Bekliyor 0, Reddedildi 1 | | | |
| 5 | SQL Editor: `select ref, verification, verified_by = (select id from profiles where email='yonetici@ornek.local') as ben, verified_at is not null from requirements r join regulation_revisions v on v.id = r.revision_id join regulations g on g.id = v.regulation_id where g.code = 'SHT-ORNEK' order by sort_order;` | Doğrulanan/reddedilen satırlarda `ben = true`, zaman dolu | | | |
| 6 | SQL Editor: `update requirements set verification = 'verified' where verification = 'unverified';` | "Madde yalnızca oturum açmış bir kişi tarafından doğrulanabilir" hatası | | | |
| 7 | Madde 1 için uygulanabilirlik "Uygulanmaz", gerekçesiz Kaydet | "Uygulanmaz kararı için gerekçe yazın." | | | |
| 8 | Gerekçe yazıp kaydet; Madde 2'yi "Uygulanır" yap | Rozetler değişir; listede Uygulanır 1 | | | |
| 9 | **Yürürlüğe al** | Durum "Yürürlükte"; doğrulama düğmeleri kaybolur; uygulanabilirlik formu kalır | | | |
| 10 | SQL Editor: `update requirements set body = 'x' where ref = 'Madde 1' and revision_id = (select id from regulation_revisions where label = 'Rev.0' and regulation_id = (select id from regulations where code = 'SHT-ORNEK'));` | "Yürürlükteki veya eski revizyonun madde metni değiştirilemez" | | | |
| 11 | Terminal: `npm run import:regulation -- regulations/fixtures/ornek-talimat-rev1.json` | "4 madde yüklendi: 1 yeni, 1 değişmiş, 2 aynı"; "bulunmayan maddeler: Madde 3" | | | |
| 12 | Rev.1 sayfası | Rozetler: Madde 1 Aynı, Madde 2 Değişti, Madde 2(1) Aynı, Madde 4 Yeni | | | |
| 13 | Rev.1'in tüm maddelerini doğrula, **Yürürlüğe al** | Mevzuat listesinde SHT-ORNEK Rev.1 (Yürürlükte); Rev.0 listede yok | | | |
| 14 | **Görevlerim** | "SHT-ORNEK Rev.1 yürürlüğe alındı: …" işi, vade = Rev.1 yürürlük tarihi veya bugün + 14 (hangisi geç ise) | | | |
| 15 | Rev.1 sayfasında **İncelemeyi tamamla** | Düğme kaybolur; Görevlerim'den iş düşer | | | |
| 16 | Pilot olarak (gizli pencere) **Mevzuat** | Liste ve maddeler görünür; hiçbir düzenleme düğmesi/formu yok | | | |
| 17 | Pilot olarak **Çıkış** | /login sayfasına döner; /mevzuat adresi tekrar /login'e yönlendirir | | | |
| 18 | 5 çekirdek mevzuatın her birinde 5 rastgele maddeyi Dropbox'taki kaynakla karşılaştır | Metin birebir; eksik/fazla madde yok (`regulations/data/README.md` kontrol notuyla tutarlı) | | | |

**Temizlik (yerel):** `npx supabase db reset`.

**Onay:** Tüm senaryolar geçti / Açık kalan maddeler: ______
**İmza:** ______
````

- [ ] **Step 2: README'ye Mevzuat bölümü ekle**

`README.md` içinde "Testler" bölümünden sonra ekle:

````markdown
## Mevzuat (gereklilik kütüphanesi)

Ayrıştırılmış mevzuat `regulations/data/<otorite>/<kod>/<revizyon>.json` dosyalarındadır. Biçim ve kurallar: `src/lib/regulations/file.ts`, ayrıştırma notları: `regulations/data/README.md`.

```bash
npm run validate:regulations -- regulations/data          # tüm dosyaları doğrula
npm run import:regulation -- <dosya.json>                 # taslak revizyon olarak yükle
npm run import:regulation -- <dosya.json> --replace       # taslağı yeniden yükle
```

İş akışı: içe aktarılan her madde **doğrulanmamış** başlar. Uyum yöneticisi (veya admin / sorumlu müdür)
Mevzuat ekranında maddeleri doğrular veya gerekçeyle reddeder, uygulanabilirliği belirler ve revizyonu yürürlüğe alır.
Yeni revizyon yürürlüğe girince önceki revizyon "eski" olur ve uyum yöneticisine gözden geçirme işi açılır.
Yürürlüğe alınmış revizyonun metni değiştirilemez.
````

- [ ] **Step 3: Tam doğrulama**

Run: `npx supabase db reset && npm run test:db && npm test && npx next typegen && npx tsc --noEmit && npm run build`
Expected: 10 pgTAP dosyası PASS; Vitest 44 test PASS; tsc ve build hatasız.

- [ ] **Step 4: Commit**

```bash
git add docs/uat/plan2-gereklilik-kutuphanesi-uat.md README.md
git commit -m "docs: Plan 2 UAT ve README mevzuat bölümü"
```
