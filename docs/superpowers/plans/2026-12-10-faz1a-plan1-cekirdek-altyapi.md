# Faz 1a / Plan 1: Çekirdek Altyapı Uygulama Planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tüm modüllerin üzerine oturacağı çekirdeği kurmak: proje iskeleti, kullanıcı ve roller, sunucu zaman damgaları, değişmez audit log, vade motoru (durum görünümü, günlük tarama, e-posta bildirimi, eskalasyon), zorunlu iki adımlı giriş ve "Görevlerim" ekranı.

**Architecture:** Next.js (App Router, TypeScript) web uygulaması; Supabase (PostgreSQL + Auth + RLS) arka uç. İş kuralları mümkün olduğunca veritabanında (tetikleyiciler, görünümler, RLS) yazılır, böylece uygulama katmanı atlayamaz. Vade durumu tek bir SQL görünümünden hesaplanır; ekrandaki her sayı bu görünümden gelir. E-posta gönderimi, test edilebilir saf bir TypeScript modülüdür.

**Tech Stack:** Node.js 20+, Next.js (create-next-app@latest), TypeScript, Tailwind, @supabase/supabase-js, @supabase/ssr, Supabase CLI (yerel geliştirme için Docker Desktop), pgTAP (`supabase test db`), Vitest, Resend (e-posta), Vercel (barındırma + cron).

**Spec:** `docs/superpowers/specs/2026-12-10-sms-qms-kapsam-ve-yol-haritasi-design.md`

**Bu plan Faz 1a'nın 4 planından ilkidir.** Sonrakiler: Plan 2 Gereklilik kütüphanesi, Plan 3 Documentation, Plan 4 SMS temeli. Her biri bu planın ürettiği `audit_log`, `enable_audit()`, `enable_server_timestamps()`, `due_items`, `is_manager()` yapılarını kullanır.

## Global Constraints

- Arayüz dili Türkçe; kod, tablo ve kolon adları İngilizce.
- Veritabanı saat dilimi: `Europe/Istanbul`.
- Tüm sistem zaman damgaları sunucudan gelir; istemcinin gönderdiği `created_at` / `updated_at` yok sayılır.
- `audit_log` yalnızca eklemeye açıktır; UPDATE, DELETE ve TRUNCATE her rol için hata verir.
- Kayıt silinmez; vadeli işler `cancelled` durumuna alınır (`due_items` için DELETE politikası yoktur).
- İki adımlı giriş (TOTP) tüm kullanıcılar için zorunludur; `aal2` olmayan oturum yalnızca `/login` ve `/mfa` sayfalarını görebilir.
- Bildirim eşikleri: vadeye 7 gün kala, vade günü, gecikmede her gün; gecikmede kişinin yöneticisine eskalasyon.
- Supabase üretim projesi AB bölgesinde (Frankfurt) açılır. KVKK kararı (spec Bölüm 7) Task 1 tamamlanmadan verilmiş olmalıdır.
- Her yeni iş tablosu `enable_audit()` ile audit'e bağlanır; `created_at` / `updated_at` taşıyan tablolar ayrıca `enable_server_timestamps()` ile bağlanır.
- Her yeni tabloya `to authenticated` RESTRICTIVE `is_aal2()` politikası eklenir: `create policy <tablo>_aal2 on public.<tablo> as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2());`. MFA yalnızca proxy'de değil veritabanında da zorunludur.
- SECURITY DEFINER fonksiyonlar `set search_path = public, pg_temp` kullanır ve şema adlarını açıkça yazar. Yeni fonksiyonların EXECUTE hakkı `public, anon, authenticated, service_role`'dan açıkça alınır (Supabase bu rollere açık GRANT verir, `from public` yetmez) ve yalnızca gereken role verilir. `anon` hiçbir public tabloya/fonksiyona erişemez; `anon`/`authenticated` TRIGGER/TRUNCATE/REFERENCES yetkisi taşımaz (`supabase/tests/05_privilege_baseline.test.sql` bu tabanı doğrular).
- Kapatma kaynağı olan iş türleri (revision_approval, read_ack, training, cap) sonraki planlarda kaynak iş akışından kapatılır; 'Tamamlandı' düğmesi yalnız 'action' için gösterilir.
- Kayıt (signup) kapalıdır; `auth.users` eklemesi `handle_new_user()` ile **pasif** profil açar, admin aktifleştirir.

## Plan 1 son inceleme sonrası arayüzler (sonraki planlar bunları kullanır)

- `is_aal2() → boolean`: istek JWT'si `aal = aal2` ise true. `has_role()` ve `is_manager()` aal2 değilse false döner.
- `is_active_user() → boolean`: çağıranın aktif profili var mı. Kullanıcı/rol listeleri yalnızca aktif kullanıcılara açıktır.
- `audit_log` ek kolonları: `db_role` (etkin DB rolü; SQL Editor = `postgres`, servis = `service_role`), `jwt_role`, `aal`.
- `notifications` ek kolonları: `attempts`, `last_error`, `failed_at`; `mark_notification_failed(id bigint, err text)` (yalnız service_role).
- Eskalasyon alıcısı: sahibin aktif yöneticisi; yoksa aktif `safety_manager`'lar, onlar da yoksa aktif `accountable_manager`'lar.
- "Bugün" her yerde `(now() at time zone 'Europe/Istanbul')::date`.
- Operasyon: `docs/operasyon/geri-yukleme-ve-tehdit-modeli.md` (geri yükleme ve audit tehdit modeli).

## Dosya Yapısı

```
sms-qms/
├── package.json, tsconfig.json, next.config.ts, vitest.config.ts, vercel.json, .env.example
├── supabase/
│   ├── config.toml                       (supabase init üretir)
│   ├── migrations/
│   │   ├── 20261211000001_core_identity.sql    profiles, user_roles, has_role, is_manager, zaman damgaları
│   │   ├── 20261211000002_audit_log.sql         audit_log, audit_trigger, enable_audit
│   │   ├── 20261211000003_due_items.sql         due_items, due_items_status, my_due_counts
│   │   └── 20261211000004_notifications.sql     notifications, scan_due_items, mark_notifications_sent, pg_cron
│   └── tests/
│       ├── 01_core_identity.test.sql
│       ├── 02_audit_log.test.sql
│       ├── 03_due_items.test.sql
│       └── 04_notifications.test.sql
└── src/
    ├── lib/
    │   ├── env.ts (+ env.test.ts)                         ortam değişkeni okuma
    │   ├── supabase/browser.ts, server.ts, service.ts     Supabase istemcileri
    │   ├── auth/mfa-gate.ts (+ mfa-gate.test.ts)          erişim kararı (saf fonksiyon)
    │   └── notifications/
    │       ├── dispatch.ts (+ dispatch.test.ts)           bildirim gönderim mantığı (saf)
    │       ├── supabase-repo.ts                           veritabanı adaptörü
    │       └── resend-sender.ts                           e-posta adaptörü
    ├── middleware.ts                                      oturum + MFA zorlaması
    └── app/
        ├── login/page.tsx
        ├── mfa/page.tsx
        ├── tasks/page.tsx                                 "Görevlerim"
        ├── page.tsx                                       /tasks'a yönlendirir
        └── api/cron/send-notifications/route.ts
```

---

### Task 1: Proje iskeleti, test altyapısı ve Supabase yerel ortamı

**Files:**
- Create: Next.js iskeleti (create-next-app), `vitest.config.ts`, `src/lib/env.ts`, `src/lib/env.test.ts`, `.env.example`, `supabase/config.toml` (CLI)
- Modify: `package.json` (scripts), `.gitignore`

**Interfaces:**
- Produces: `requireEnv(name: string): string` (`@/lib/env`); `npm test` (Vitest), `npm run test:db` (pgTAP); yerel Supabase.

Önkoşul: Mac'te Node.js 20+ ve Docker Desktop kurulu ve çalışır olmalı (`node -v`, `docker info`).

- [ ] **Step 1: Next.js iskeletini geçici klasörde oluştur ve depoya taşı** (klasörde `docs/` olduğu için create-next-app doğrudan çalışmaz)

```bash
cd /Users/bozjet
npx create-next-app@latest sms-qms-tmp --ts --app --eslint --tailwind --src-dir --import-alias "@/*" --use-npm --no-turbopack
rsync -a sms-qms-tmp/ sms-qms/
rm -rf sms-qms-tmp
cd sms-qms
```

- [ ] **Step 2: Bağımlılıkları kur**

```bash
npm install @supabase/supabase-js @supabase/ssr
npm install -D vitest supabase
```

- [ ] **Step 3: `vitest.config.ts` oluştur**

```ts
import { defineConfig } from "vitest/config";
import path from "node:path";

export default defineConfig({
  test: { environment: "node", include: ["src/**/*.test.ts"] },
  resolve: { alias: { "@": path.resolve(__dirname, "src") } },
});
```

- [ ] **Step 4: `package.json` scripts bölümüne ekle**

```json
"test": "vitest run",
"test:watch": "vitest",
"test:db": "supabase test db"
```

- [ ] **Step 5: Başarısız testi yaz** — `src/lib/env.test.ts`

```ts
import { describe, it, expect, afterEach } from "vitest";
import { requireEnv } from "@/lib/env";

describe("requireEnv", () => {
  afterEach(() => { delete process.env.TEST_VAR; });

  it("değişken tanımlıysa değerini döner", () => {
    process.env.TEST_VAR = "abc";
    expect(requireEnv("TEST_VAR")).toBe("abc");
  });

  it("değişken yoksa adını içeren hata fırlatır", () => {
    expect(() => requireEnv("TEST_VAR")).toThrow("TEST_VAR");
  });
});
```

- [ ] **Step 6: Testi çalıştır, başarısız olduğunu gör**

Run: `npm test`
Expected: FAIL, `Cannot find module '@/lib/env'` benzeri hata.

- [ ] **Step 7: `src/lib/env.ts` yaz**

```ts
export function requireEnv(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Eksik ortam değişkeni: ${name}`);
  return value;
}
```

- [ ] **Step 8: Testi çalıştır**

Run: `npm test`
Expected: PASS (2 test).

- [ ] **Step 9: Supabase'i başlat ve `.env.example` yaz**

```bash
npx supabase init
npx supabase start
```

`supabase start` çıktısındaki `API URL`, `anon key`, `service_role key` değerlerini `.env.local` dosyasına yaz (bu dosya commit edilmez). `.env.example`:

```
NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54321
NEXT_PUBLIC_SUPABASE_ANON_KEY=
SUPABASE_SERVICE_ROLE_KEY=
RESEND_API_KEY=
MAIL_FROM=SMS-QMS <bildirim@ornek-alanadi.com>
CRON_SECRET=
APP_URL=http://localhost:3000
```

`.gitignore` içinde `.env*` satırı olduğunu ve `!.env.example` istisnasının eklendiğini kontrol et:

```
.env*
!.env.example
```

- [ ] **Step 10: Git deposunu başlat ve commit et**

```bash
git init
git add -A
git commit -m "chore: Next.js + Vitest + Supabase iskeleti"
```

---

### Task 2: Kimlik, roller ve sunucu zaman damgaları

**Files:**
- Create: `supabase/migrations/20261211000001_core_identity.sql`
- Test: `supabase/tests/01_core_identity.test.sql`

**Interfaces:**
- Consumes: Task 1 yerel Supabase.
- Produces: tip `app_role`; tablolar `profiles(id, full_name, email, manager_id, active, created_at, updated_at)`, `user_roles(user_id, role)`; fonksiyonlar `has_role(app_role) → boolean`, `is_manager() → boolean`, `set_server_timestamps()` (trigger), `enable_server_timestamps(regclass) → void`.

- [ ] **Step 1: Başarısız testi yaz** — `supabase/tests/01_core_identity.test.sql`

```sql
begin;
select plan(5);

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');

insert into public.profiles (id, full_name, email, created_at) values
  ('11111111-1111-1111-1111-111111111111', 'Admin', 'admin@test.local', '2030-01-01'),
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local', default);
insert into public.user_roles (user_id, role) values
  ('11111111-1111-1111-1111-111111111111', 'admin'),
  ('22222222-2222-2222-2222-222222222222', 'flight_crew');

select ok(
  (select created_at <= now() from public.profiles where id = '11111111-1111-1111-1111-111111111111'),
  'istemcinin gönderdiği gelecek tarihli created_at yok sayılır'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);

select is((select count(*)::int from public.profiles), 2, 'giriş yapmış kullanıcı profilleri görebilir');
select is(public.is_manager(), false, 'flight_crew yönetici değildir');
select throws_ok(
  $$ insert into public.user_roles (user_id, role) values ('22222222-2222-2222-2222-222222222222', 'admin') $$,
  '42501', null, 'admin olmayan kullanıcı rol atayamaz'
);

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', true);
select is(public.has_role('admin'), true, 'admin rolü tanınır');

select * from finish();
rollback;
```

- [ ] **Step 2: Testi çalıştır, başarısız olduğunu gör**

Run: `npm run test:db`
Expected: FAIL, `relation "public.profiles" does not exist`.

- [ ] **Step 3: Migration'ı yaz** — `supabase/migrations/20261211000001_core_identity.sql`

```sql
alter database postgres set timezone to 'Europe/Istanbul';

create type public.app_role as enum (
  'admin', 'accountable_manager', 'safety_manager', 'compliance_manager',
  'post_holder', 'flight_crew', 'staff'
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete restrict,
  full_name text not null,
  email text not null unique,
  manager_id uuid references public.profiles(id),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.user_roles (
  user_id uuid not null references public.profiles(id),
  role public.app_role not null,
  primary key (user_id, role)
);

create or replace function public.has_role(r public.app_role)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from user_roles where user_id = auth.uid() and role = r);
$$;

create or replace function public.is_manager()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from user_roles
    where user_id = auth.uid()
      and role in ('admin', 'accountable_manager', 'safety_manager', 'compliance_manager')
  );
$$;

create or replace function public.set_server_timestamps()
returns trigger language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.updated_at := now();
  else
    new.created_at := old.created_at;
    new.updated_at := now();
  end if;
  return new;
end $$;

create or replace function public.enable_server_timestamps(t regclass)
returns void language plpgsql as $$
begin
  execute format(
    'create trigger ts_%s before insert or update on %s for each row execute function public.set_server_timestamps()',
    replace(t::text, '.', '_'), t
  );
end $$;

select public.enable_server_timestamps('public.profiles');

alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;

create policy profiles_select on public.profiles for select to authenticated using (true);
create policy profiles_admin_write on public.profiles for all to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));
create policy roles_select on public.user_roles for select to authenticated using (true);
create policy roles_admin_write on public.user_roles for all to authenticated
  using (public.has_role('admin')) with check (public.has_role('admin'));
```

- [ ] **Step 4: Migration'ı uygula ve testi çalıştır**

Run: `npx supabase db reset && npm run test:db`
Expected: PASS, `01_core_identity.test.sql .. ok`.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261211000001_core_identity.sql supabase/tests/01_core_identity.test.sql
git commit -m "feat(db): profiller, roller, RLS ve sunucu zaman damgaları"
```

---

### Task 3: Değişmez audit log

**Files:**
- Create: `supabase/migrations/20261211000002_audit_log.sql`
- Test: `supabase/tests/02_audit_log.test.sql`

**Interfaces:**
- Consumes: `profiles`, `user_roles`, `has_role()` (Task 2).
- Produces: tablo `audit_log(id, occurred_at, actor_id, table_name, record_id, action, old_data, new_data)`; `enable_audit(regclass) → void`. Sonraki planlardaki her iş tablosu `select public.enable_audit('public.<tablo>');` çağırır.

- [ ] **Step 1: Başarısız testi yaz** — `supabase/tests/02_audit_log.test.sql`

```sql
begin;
select plan(6);

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');
insert into public.profiles (id, full_name, email) values
  ('11111111-1111-1111-1111-111111111111', 'Admin', 'admin@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local');
insert into public.user_roles (user_id, role) values
  ('11111111-1111-1111-1111-111111111111', 'admin'),
  ('22222222-2222-2222-2222-222222222222', 'flight_crew');

select is(
  (select count(*)::int from public.audit_log
    where table_name = 'profiles' and action = 'INSERT'
      and record_id = '22222222-2222-2222-2222-222222222222'),
  1, 'profil eklemesi audit log''a yazılır'
);

update public.profiles set full_name = 'Pilot Bir' where id = '22222222-2222-2222-2222-222222222222';

select is(
  (select old_data->>'full_name' || '>' || (new_data->>'full_name') from public.audit_log
    where table_name = 'profiles' and action = 'UPDATE' order by id desc limit 1),
  'Pilot>Pilot Bir', 'güncelleme önceki ve sonraki değeri saklar'
);

select throws_ok($$ update public.audit_log set action = 'DELETE' $$, 'P0001', 'audit_log is append-only', 'audit log güncellenemez');
select throws_ok($$ delete from public.audit_log $$, 'P0001', 'audit_log is append-only', 'audit log silinemez');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);
select is((select count(*)::int from public.audit_log), 0, 'yetkisiz kullanıcı audit log göremez');

select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111"}', true);
select ok((select count(*) from public.audit_log) > 0, 'admin audit log görebilir');

select * from finish();
rollback;
```

- [ ] **Step 2: Testi çalıştır, başarısız olduğunu gör**

Run: `npm run test:db`
Expected: FAIL, `relation "public.audit_log" does not exist`.

- [ ] **Step 3: Migration'ı yaz** — `supabase/migrations/20261211000002_audit_log.sql`

```sql
create table public.audit_log (
  id bigint generated always as identity primary key,
  occurred_at timestamptz not null default clock_timestamp(),
  actor_id uuid,
  table_name text not null,
  record_id text not null,
  action text not null check (action in ('INSERT', 'UPDATE', 'DELETE')),
  old_data jsonb,
  new_data jsonb
);

create or replace function public.audit_trigger()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  row_data jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
begin
  insert into audit_log (occurred_at, actor_id, table_name, record_id, action, old_data, new_data)
  values (
    clock_timestamp(),
    auth.uid(),
    tg_table_name,
    coalesce(row_data->>'id', row_data->>'user_id', '?'),
    tg_op,
    case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
    case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end
  );
  return coalesce(new, old);
end $$;

create or replace function public.audit_log_immutable()
returns trigger language plpgsql as $$
begin
  raise exception 'audit_log is append-only';
end $$;

create trigger audit_log_no_update_delete before update or delete on public.audit_log
  for each row execute function public.audit_log_immutable();
create trigger audit_log_no_truncate before truncate on public.audit_log
  for each statement execute function public.audit_log_immutable();

revoke insert, update, delete, truncate on public.audit_log from anon, authenticated;

alter table public.audit_log enable row level security;
create policy audit_select on public.audit_log for select to authenticated
  using (public.has_role('admin') or public.has_role('compliance_manager') or public.has_role('accountable_manager'));

create or replace function public.enable_audit(t regclass)
returns void language plpgsql as $$
begin
  execute format(
    'create trigger audit_%s after insert or update or delete on %s for each row execute function public.audit_trigger()',
    replace(t::text, '.', '_'), t
  );
end $$;

select public.enable_audit('public.profiles');
select public.enable_audit('public.user_roles');
```

- [ ] **Step 4: Uygula ve testleri çalıştır**

Run: `npx supabase db reset && npm run test:db`
Expected: PASS, 01 ve 02 test dosyaları `ok`.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261211000002_audit_log.sql supabase/tests/02_audit_log.test.sql
git commit -m "feat(db): değişmez audit log ve enable_audit"
```

---

### Task 4: Vadeli işler ve tek kaynaklı durum görünümü

**Files:**
- Create: `supabase/migrations/20261211000003_due_items.sql`
- Test: `supabase/tests/03_due_items.test.sql`

**Interfaces:**
- Consumes: `profiles`, `is_manager()`, `enable_audit()`, `enable_server_timestamps()`.
- Produces: tipler `due_kind` (`action`, `cap`, `revision_approval`, `read_ack`, `authority_report`, `training`), `due_state` (`open`, `done`, `cancelled`); tablo `due_items(id, kind, title, source_table, source_id, owner_id, due_date, state, completed_at, created_at, updated_at)`; görünüm `due_items_status` (`due_items` kolonları + `status` ∈ `closed`, `overdue`, `due_today`, `due_soon`, `on_track`); fonksiyon `my_due_counts() → table(status text, n bigint)`.

- [ ] **Step 1: Başarısız testi yaz** — `supabase/tests/03_due_items.test.sql`

```sql
begin;
select plan(7);

insert into auth.users (id, email) values
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'staff@test.local');
insert into public.profiles (id, full_name, email) values
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local'),
  ('33333333-3333-3333-3333-333333333333', 'Staff', 'staff@test.local');

insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date, state) values
  ('action', 'gecikmiş',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 1, 'open'),
  ('action', 'bugün',      'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date,     'open'),
  ('action', 'yakında',    'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 7, 'open'),
  ('action', 'zamanında',  'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 8, 'open'),
  ('action', 'kapalı',     'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 9, 'done');

select results_eq(
  $$ select title || ':' || status from public.due_items_status order by due_date, title $$,
  $$ values ('kapalı:closed'), ('gecikmiş:overdue'), ('bugün:due_today'), ('yakında:due_soon'), ('zamanında:on_track') $$,
  'durumlar vade tarihine göre doğru hesaplanır'
);

update public.due_items set state = 'done' where title = 'bugün';
select ok((select completed_at is not null from public.due_items where title = 'bugün'), 'done olunca completed_at sunucuda dolar');
update public.due_items set state = 'done' where title = 'bugün';
update public.due_items set state = 'open' where title = 'bugün';

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);

select is(
  (select sum(n)::int from public.my_due_counts()),
  (select count(*)::int from public.due_items_status where state = 'open'),
  'sayaç toplamı açık kayıt sayısıyla birebir aynıdır'
);
select is((select n::int from public.my_due_counts() where status = 'overdue'), 1, 'gecikmiş sayısı 1');
select throws_ok($$ delete from public.due_items $$, '42501', null, 'vadeli iş silinemez');

select set_config('request.jwt.claims', '{"sub":"33333333-3333-3333-3333-333333333333"}', true);
select is((select count(*)::int from public.due_items), 0, 'başkasının vadeli işini göremez');
select throws_ok(
  $$ insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
     values ('action', 'x', 'x', gen_random_uuid(), '33333333-3333-3333-3333-333333333333', current_date) $$,
  '42501', null, 'yönetici olmayan vadeli iş oluşturamaz'
);

select * from finish();
rollback;
```

Not: `delete` RLS politikası olmadığında PostgreSQL hata vermez, 0 satır siler. Bu yüzden migration'da DELETE yetkisi `revoke` edilir; bu durumda hata kodu `42501` olur.

- [ ] **Step 2: Testi çalıştır, başarısız olduğunu gör**

Run: `npm run test:db`
Expected: FAIL, `relation "public.due_items" does not exist`.

- [ ] **Step 3: Migration'ı yaz** — `supabase/migrations/20261211000003_due_items.sql`

```sql
create type public.due_kind as enum ('action', 'cap', 'revision_approval', 'read_ack', 'authority_report', 'training');
create type public.due_state as enum ('open', 'done', 'cancelled');

create table public.due_items (
  id uuid primary key default gen_random_uuid(),
  kind public.due_kind not null,
  title text not null,
  source_table text not null,
  source_id uuid not null,
  owner_id uuid not null references public.profiles(id),
  due_date date not null,
  state public.due_state not null default 'open',
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index due_items_owner_open on public.due_items (owner_id) where state = 'open';

create or replace function public.due_items_completion()
returns trigger language plpgsql as $$
begin
  if new.state = 'done' and old.state <> 'done' then
    new.completed_at := now();
  elsif new.state <> 'done' then
    new.completed_at := null;
  else
    new.completed_at := old.completed_at;
  end if;
  return new;
end $$;

create or replace function public.due_items_insert_guard()
returns trigger language plpgsql as $$
begin
  new.completed_at := case when new.state = 'done' then now() else null end;
  return new;
end $$;

create trigger due_items_completion before update on public.due_items
  for each row execute function public.due_items_completion();
create trigger due_items_insert_guard before insert on public.due_items
  for each row execute function public.due_items_insert_guard();

select public.enable_server_timestamps('public.due_items');
select public.enable_audit('public.due_items');

create view public.due_items_status with (security_invoker = true) as
select d.*,
  case
    when d.state <> 'open' then 'closed'
    when d.due_date < current_date then 'overdue'
    when d.due_date = current_date then 'due_today'
    when d.due_date <= current_date + 7 then 'due_soon'
    else 'on_track'
  end as status
from public.due_items d;

create or replace function public.my_due_counts()
returns table (status text, n bigint) language sql stable security invoker set search_path = public as $$
  select status, count(*) from due_items_status
  where owner_id = auth.uid() and state = 'open'
  group by status;
$$;

alter table public.due_items enable row level security;
revoke delete, truncate on public.due_items from anon, authenticated;

create policy due_select on public.due_items for select to authenticated
  using (owner_id = auth.uid() or public.is_manager());
create policy due_insert on public.due_items for insert to authenticated
  with check (public.is_manager());
create policy due_update on public.due_items for update to authenticated
  using (owner_id = auth.uid() or public.is_manager())
  with check (owner_id = auth.uid() or public.is_manager());
```

- [ ] **Step 4: Uygula ve testleri çalıştır**

Run: `npx supabase db reset && npm run test:db`
Expected: PASS, 01-03 test dosyaları `ok`.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261211000003_due_items.sql supabase/tests/03_due_items.test.sql
git commit -m "feat(db): vadeli işler, tek kaynaklı durum görünümü ve sayaçlar"
```

---

### Task 5: Günlük vade taraması ve eskalasyon

**Files:**
- Create: `supabase/migrations/20261211000004_notifications.sql`
- Test: `supabase/tests/04_notifications.test.sql`

**Interfaces:**
- Consumes: `due_items`, `profiles.manager_id`.
- Produces: tablo `notifications(id, due_item_id, recipient_id, reason, for_date, created_at, sent_at)`, `reason` ∈ `due_in_7`, `due_today`, `overdue`, `escalation`; `scan_due_items() → integer` (eklenen bildirim sayısı, aynı gün tekrar çalışınca 0); `mark_notifications_sent(bigint[]) → void` (yalnız service_role); pg_cron işi `scan-due-items` (her gün 05:00 UTC = 08:00 İstanbul).

- [ ] **Step 1: Başarısız testi yaz** — `supabase/tests/04_notifications.test.sql`

```sql
begin;
select plan(6);

insert into auth.users (id, email) values
  ('44444444-4444-4444-4444-444444444444', 'sm@test.local'),
  ('22222222-2222-2222-2222-222222222222', 'pilot@test.local');
insert into public.profiles (id, full_name, email) values
  ('44444444-4444-4444-4444-444444444444', 'Safety Manager', 'sm@test.local');
insert into public.profiles (id, full_name, email, manager_id) values
  ('22222222-2222-2222-2222-222222222222', 'Pilot', 'pilot@test.local', '44444444-4444-4444-4444-444444444444');

insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date) values
  ('action', '7 gün',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 7),
  ('action', 'bugün',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date),
  ('action', 'gecikmiş','x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date - 2),
  ('action', '3 gün',   'x', gen_random_uuid(), '22222222-2222-2222-2222-222222222222', current_date + 3);

select is(public.scan_due_items(), 4, 'ilk tarama 4 bildirim üretir (7 gün, bugün, gecikmiş, eskalasyon)');
select is(public.scan_due_items(), 0, 'aynı gün ikinci tarama tekrar bildirim üretmez');
select is(
  (select recipient_id::text from public.notifications where reason = 'escalation'),
  '44444444-4444-4444-4444-444444444444', 'eskalasyon yöneticiye gider'
);
select is((select count(*)::int from public.notifications where reason = 'due_in_7'), 1, '3 gün kalan iş için ara bildirim yok, 7 gün için var');
select is((select count(*)::int from cron.job where jobname = 'scan-due-items'), 1, 'günlük cron işi tanımlı');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222"}', true);
select throws_ok($$ select public.mark_notifications_sent(array[1::bigint]) $$, '42501', null, 'kullanıcı bildirimi gönderildi işaretleyemez');

select * from finish();
rollback;
```

- [ ] **Step 2: Testi çalıştır, başarısız olduğunu gör**

Run: `npm run test:db`
Expected: FAIL, `function public.scan_due_items() does not exist`.

- [ ] **Step 3: Migration'ı yaz** — `supabase/migrations/20261211000004_notifications.sql`

```sql
create extension if not exists pg_cron;

create table public.notifications (
  id bigint generated always as identity primary key,
  due_item_id uuid not null references public.due_items(id),
  recipient_id uuid not null references public.profiles(id),
  reason text not null check (reason in ('due_in_7', 'due_today', 'overdue', 'escalation')),
  for_date date not null,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  unique (due_item_id, recipient_id, reason, for_date)
);

alter table public.notifications enable row level security;
revoke insert, update, delete, truncate on public.notifications from anon, authenticated;
create policy notifications_own on public.notifications for select to authenticated
  using (recipient_id = auth.uid());

create or replace function public.scan_due_items()
returns integer language plpgsql security definer set search_path = public as $$
declare
  inserted integer;
begin
  with candidates as (
    select d.id, d.owner_id,
      case
        when d.due_date = current_date + 7 then 'due_in_7'
        when d.due_date = current_date then 'due_today'
        when d.due_date < current_date then 'overdue'
      end as reason
    from due_items d
    where d.state = 'open'
  ),
  targets as (
    select id, owner_id as recipient_id, reason from candidates where reason is not null
    union all
    select c.id, p.manager_id, 'escalation'
    from candidates c join profiles p on p.id = c.owner_id
    where c.reason = 'overdue' and p.manager_id is not null
  )
  insert into notifications (due_item_id, recipient_id, reason, for_date)
  select id, recipient_id, reason, current_date from targets
  on conflict do nothing;
  get diagnostics inserted = row_count;
  return inserted;
end $$;

create or replace function public.mark_notifications_sent(ids bigint[])
returns void language sql security definer set search_path = public as $$
  update notifications set sent_at = now() where id = any(ids) and sent_at is null;
$$;

revoke execute on function public.scan_due_items() from public, anon, authenticated;
revoke execute on function public.mark_notifications_sent(bigint[]) from public, anon, authenticated;
grant execute on function public.scan_due_items() to service_role;
grant execute on function public.mark_notifications_sent(bigint[]) to service_role;

select cron.schedule('scan-due-items', '0 5 * * *', $$select public.scan_due_items()$$);
```

- [ ] **Step 4: Uygula ve testleri çalıştır**

Run: `npx supabase db reset && npm run test:db`
Expected: PASS, 01-04 test dosyaları `ok`.

- [ ] **Step 5: Commit**

```bash
git add supabase/migrations/20261211000004_notifications.sql supabase/tests/04_notifications.test.sql
git commit -m "feat(db): günlük vade taraması, eskalasyon ve cron"
```

---

### Task 6: E-posta bildirim gönderimi

**Files:**
- Create: `src/lib/notifications/dispatch.ts`, `src/lib/notifications/dispatch.test.ts`, `src/lib/notifications/supabase-repo.ts`, `src/lib/notifications/resend-sender.ts`, `src/lib/supabase/service.ts`, `src/app/api/cron/send-notifications/route.ts`, `vercel.json`

**Interfaces:**
- Consumes: `notifications`, `mark_notifications_sent()` (Task 5); `requireEnv` (Task 1).
- Produces: `dispatchNotifications(repo: NotificationRepo, sender: EmailSender, limit?: number): Promise<{ sent: number; failed: number }>`; `renderEmail(n: PendingNotification): { to: string; subject: string; text: string }`; `createServiceClient(): SupabaseClient`; `GET /api/cron/send-notifications` (Bearer `CRON_SECRET`).

- [ ] **Step 1: Başarısız testi yaz** — `src/lib/notifications/dispatch.test.ts`

```ts
import { describe, it, expect } from "vitest";
import { dispatchNotifications, renderEmail, type PendingNotification, type NotificationRepo, type EmailSender } from "@/lib/notifications/dispatch";

const base: PendingNotification = {
  id: 1, reason: "overdue", recipientEmail: "pilot@test.local", recipientName: "Pilot",
  title: "CAP-001 kök neden analizi", dueDate: "2026-12-20",
};

function fakeRepo(items: PendingNotification[]) {
  const marked: number[] = [];
  const repo: NotificationRepo = {
    fetchPending: async () => items,
    markSent: async (ids) => { marked.push(...ids); },
  };
  return { repo, marked };
}

describe("renderEmail", () => {
  it("nedene göre Türkçe konu üretir", () => {
    expect(renderEmail({ ...base, reason: "due_in_7" }).subject).toBe("Vadesine 7 gün kaldı: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "due_today" }).subject).toBe("Bugün vadesi doluyor: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "overdue" }).subject).toBe("Vadesi geçti: CAP-001 kök neden analizi");
    expect(renderEmail({ ...base, reason: "escalation" }).subject).toBe("Eskalasyon, ekibinizde vadesi geçen iş: CAP-001 kök neden analizi");
  });

  it("alıcıyı ve vade tarihini içerir", () => {
    const mail = renderEmail(base);
    expect(mail.to).toBe("pilot@test.local");
    expect(mail.text).toContain("20.12.2026");
  });
});

describe("dispatchNotifications", () => {
  it("gönderilenleri işaretler", async () => {
    const { repo, marked } = fakeRepo([base, { ...base, id: 2 }]);
    const sent: string[] = [];
    const sender: EmailSender = { send: async (m) => { sent.push(m.to); } };
    expect(await dispatchNotifications(repo, sender)).toEqual({ sent: 2, failed: 0 });
    expect(marked).toEqual([1, 2]);
  });

  it("gönderilemeyeni işaretlemez, sonraki çalışmada tekrar denenir", async () => {
    const { repo, marked } = fakeRepo([base, { ...base, id: 2, recipientEmail: "ok@test.local" }]);
    const sender: EmailSender = {
      send: async (m) => { if (m.to === "pilot@test.local") throw new Error("smtp"); },
    };
    expect(await dispatchNotifications(repo, sender)).toEqual({ sent: 1, failed: 1 });
    expect(marked).toEqual([2]);
  });

  it("bekleyen yoksa işaretleme çağrısı yapmaz", async () => {
    let called = false;
    const repo: NotificationRepo = { fetchPending: async () => [], markSent: async () => { called = true; } };
    await dispatchNotifications(repo, { send: async () => {} });
    expect(called).toBe(false);
  });
});
```

- [ ] **Step 2: Testi çalıştır, başarısız olduğunu gör**

Run: `npm test`
Expected: FAIL, `Cannot find module '@/lib/notifications/dispatch'`.

- [ ] **Step 3: `src/lib/notifications/dispatch.ts` yaz**

```ts
export type NotificationReason = "due_in_7" | "due_today" | "overdue" | "escalation";

export type PendingNotification = {
  id: number;
  reason: NotificationReason;
  recipientEmail: string;
  recipientName: string;
  title: string;
  dueDate: string; // YYYY-MM-DD
};

export interface NotificationRepo {
  fetchPending(limit: number): Promise<PendingNotification[]>;
  markSent(ids: number[]): Promise<void>;
}

export interface EmailSender {
  send(message: { to: string; subject: string; text: string }): Promise<void>;
}

const SUBJECT_PREFIX: Record<NotificationReason, string> = {
  due_in_7: "Vadesine 7 gün kaldı",
  due_today: "Bugün vadesi doluyor",
  overdue: "Vadesi geçti",
  escalation: "Eskalasyon, ekibinizde vadesi geçen iş",
};

function formatDate(iso: string): string {
  const [y, m, d] = iso.split("-");
  return `${d}.${m}.${y}`;
}

export function renderEmail(n: PendingNotification) {
  const appUrl = process.env.APP_URL ?? "";
  return {
    to: n.recipientEmail,
    subject: `${SUBJECT_PREFIX[n.reason]}: ${n.title}`,
    text: [
      `Sayın ${n.recipientName},`,
      "",
      `"${n.title}" işinin vade tarihi: ${formatDate(n.dueDate)}.`,
      `Görevlerinizi görmek için: ${appUrl}/tasks`,
    ].join("\n"),
  };
}

export async function dispatchNotifications(
  repo: NotificationRepo,
  sender: EmailSender,
  limit = 100,
): Promise<{ sent: number; failed: number }> {
  const pending = await repo.fetchPending(limit);
  const sentIds: number[] = [];
  let failed = 0;
  for (const n of pending) {
    try {
      await sender.send(renderEmail(n));
      sentIds.push(n.id);
    } catch {
      failed++;
    }
  }
  if (sentIds.length > 0) await repo.markSent(sentIds);
  return { sent: sentIds.length, failed };
}
```

- [ ] **Step 4: Testleri çalıştır**

Run: `npm test`
Expected: PASS (env 2 + dispatch 5 test).

- [ ] **Step 5: Adaptörleri yaz**

`src/lib/supabase/service.ts`:

```ts
import { createClient } from "@supabase/supabase-js";
import { requireEnv } from "@/lib/env";

export function createServiceClient() {
  return createClient(requireEnv("NEXT_PUBLIC_SUPABASE_URL"), requireEnv("SUPABASE_SERVICE_ROLE_KEY"), {
    auth: { persistSession: false },
  });
}
```

`src/lib/notifications/supabase-repo.ts`:

```ts
import type { SupabaseClient } from "@supabase/supabase-js";
import type { NotificationRepo, PendingNotification, NotificationReason } from "./dispatch";

type Row = {
  id: number;
  reason: NotificationReason;
  due_items: { title: string; due_date: string } | null;
  profiles: { full_name: string; email: string } | null;
};

export class SupabaseNotificationRepo implements NotificationRepo {
  constructor(private readonly db: SupabaseClient) {}

  async fetchPending(limit: number): Promise<PendingNotification[]> {
    const { data, error } = await this.db
      .from("notifications")
      .select("id, reason, due_items(title, due_date), profiles!notifications_recipient_id_fkey(full_name, email)")
      .is("sent_at", null)
      .order("id")
      .limit(limit)
      .returns<Row[]>();
    if (error) throw error;
    return (data ?? [])
      .filter((r) => r.due_items && r.profiles)
      .map((r) => ({
        id: r.id,
        reason: r.reason,
        title: r.due_items!.title,
        dueDate: r.due_items!.due_date,
        recipientEmail: r.profiles!.email,
        recipientName: r.profiles!.full_name,
      }));
  }

  async markSent(ids: number[]): Promise<void> {
    const { error } = await this.db.rpc("mark_notifications_sent", { ids });
    if (error) throw error;
  }
}
```

`src/lib/notifications/resend-sender.ts`:

```ts
import type { EmailSender } from "./dispatch";

export class ResendSender implements EmailSender {
  constructor(private readonly apiKey: string, private readonly from: string) {}

  async send(message: { to: string; subject: string; text: string }): Promise<void> {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${this.apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from: this.from, to: [message.to], subject: message.subject, text: message.text }),
    });
    if (!res.ok) throw new Error(`Resend ${res.status}: ${await res.text()}`);
  }
}
```

`src/app/api/cron/send-notifications/route.ts`:

```ts
import { dispatchNotifications } from "@/lib/notifications/dispatch";
import { SupabaseNotificationRepo } from "@/lib/notifications/supabase-repo";
import { ResendSender } from "@/lib/notifications/resend-sender";
import { createServiceClient } from "@/lib/supabase/service";
import { requireEnv } from "@/lib/env";

export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  if (request.headers.get("authorization") !== `Bearer ${requireEnv("CRON_SECRET")}`) {
    return new Response("unauthorized", { status: 401 });
  }
  const result = await dispatchNotifications(
    new SupabaseNotificationRepo(createServiceClient()),
    new ResendSender(requireEnv("RESEND_API_KEY"), requireEnv("MAIL_FROM")),
  );
  return Response.json(result);
}
```

`vercel.json` (tarama 05:00 UTC'de, gönderim 05:15 UTC'de):

```json
{ "crons": [{ "path": "/api/cron/send-notifications", "schedule": "15 5 * * *" }] }
```

- [ ] **Step 6: Tip kontrolü ve testler**

Run: `npx tsc --noEmit && npm test`
Expected: hata yok, tüm testler PASS.

- [ ] **Step 7: Commit**

```bash
git add src/lib/notifications src/lib/supabase/service.ts src/app/api/cron vercel.json
git commit -m "feat: e-posta bildirim gönderimi ve cron uç noktası"
```

---

### Task 7: Giriş ve zorunlu iki adımlı doğrulama

**Files:**
- Create: `src/lib/auth/mfa-gate.ts`, `src/lib/auth/mfa-gate.test.ts`, `src/lib/supabase/browser.ts`, `src/lib/supabase/server.ts`, `src/middleware.ts`, `src/app/login/page.tsx`, `src/app/mfa/page.tsx`
- Modify: `src/app/page.tsx`

**Interfaces:**
- Consumes: `requireEnv`.
- Produces: `mfaGate(input: { path: string; hasUser: boolean; currentLevel: string | null }): "allow" | "login" | "mfa"`; `createClient()` (browser, `@/lib/supabase/browser`); `createClient(): Promise<SupabaseClient>` (server, `@/lib/supabase/server`).

- [ ] **Step 1: Başarısız testi yaz** — `src/lib/auth/mfa-gate.test.ts`

```ts
import { describe, it, expect } from "vitest";
import { mfaGate } from "@/lib/auth/mfa-gate";

describe("mfaGate", () => {
  it("giriş sayfası herkese açık", () => {
    expect(mfaGate({ path: "/login", hasUser: false, currentLevel: null })).toBe("allow");
  });
  it("oturum yoksa girişe yönlendirir", () => {
    expect(mfaGate({ path: "/tasks", hasUser: false, currentLevel: null })).toBe("login");
  });
  it("aal1 oturum MFA sayfasına yönlendirilir", () => {
    expect(mfaGate({ path: "/tasks", hasUser: true, currentLevel: "aal1" })).toBe("mfa");
  });
  it("aal1 oturum MFA sayfasının kendisini görebilir", () => {
    expect(mfaGate({ path: "/mfa", hasUser: true, currentLevel: "aal1" })).toBe("allow");
  });
  it("aal2 oturum her sayfayı görebilir", () => {
    expect(mfaGate({ path: "/tasks", hasUser: true, currentLevel: "aal2" })).toBe("allow");
  });
});
```

- [ ] **Step 2: Testi çalıştır, başarısız olduğunu gör**

Run: `npm test`
Expected: FAIL, `Cannot find module '@/lib/auth/mfa-gate'`.

- [ ] **Step 3: `src/lib/auth/mfa-gate.ts` yaz**

```ts
export type GateDecision = "allow" | "login" | "mfa";

const PUBLIC_PATHS = ["/login"];

export function mfaGate(input: { path: string; hasUser: boolean; currentLevel: string | null }): GateDecision {
  if (PUBLIC_PATHS.includes(input.path)) return "allow";
  if (!input.hasUser) return "login";
  if (input.path === "/mfa") return "allow";
  if (input.currentLevel !== "aal2") return "mfa";
  return "allow";
}
```

- [ ] **Step 4: Testi çalıştır**

Run: `npm test`
Expected: PASS.

- [ ] **Step 5: Supabase istemcilerini yaz**

`src/lib/supabase/browser.ts`:

```ts
import { createBrowserClient } from "@supabase/ssr";

export function createClient() {
  return createBrowserClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!);
}
```

`src/lib/supabase/server.ts`:

```ts
import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";

export async function createClient() {
  const store = await cookies();
  return createServerClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
    cookies: {
      getAll: () => store.getAll(),
      setAll: (list) => {
        try {
          list.forEach(({ name, value, options }) => store.set(name, value, options));
        } catch {
          // Server Component içinden çağrıldığında yazılamaz; oturum yenilemeyi middleware yapar.
        }
      },
    },
  });
}
```

- [ ] **Step 6: `src/middleware.ts` yaz**

```ts
import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { mfaGate } from "@/lib/auth/mfa-gate";

export async function middleware(request: NextRequest) {
  let response = NextResponse.next({ request });
  const supabase = createServerClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll: (list) => {
        list.forEach(({ name, value }) => request.cookies.set(name, value));
        response = NextResponse.next({ request });
        list.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
      },
    },
  });

  const { data: { user } } = await supabase.auth.getUser();
  const { data: aal } = user
    ? await supabase.auth.mfa.getAuthenticatorAssuranceLevel()
    : { data: null };

  const decision = mfaGate({ path: request.nextUrl.pathname, hasUser: !!user, currentLevel: aal?.currentLevel ?? null });
  if (decision === "allow") return response;

  const url = request.nextUrl.clone();
  url.pathname = decision === "login" ? "/login" : "/mfa";
  return NextResponse.redirect(url);
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|api/cron).*)"],
};
```

- [ ] **Step 7: Giriş sayfası** — `src/app/login/page.tsx`

```tsx
"use client";
import { useState } from "react";
import { createClient } from "@/lib/supabase/browser";

export default function LoginPage() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    const { error } = await createClient().auth.signInWithPassword({ email, password });
    if (error) setError("E-posta veya şifre hatalı.");
    else window.location.href = "/mfa";
  }

  return (
    <main className="mx-auto mt-24 max-w-sm p-6">
      <h1 className="mb-6 text-2xl font-semibold">Giriş</h1>
      <form onSubmit={onSubmit} className="space-y-4">
        <input className="w-full rounded border p-2" type="email" placeholder="E-posta" value={email} onChange={(e) => setEmail(e.target.value)} required />
        <input className="w-full rounded border p-2" type="password" placeholder="Şifre" value={password} onChange={(e) => setPassword(e.target.value)} required />
        {error && <p className="text-sm text-red-600">{error}</p>}
        <button className="w-full rounded bg-slate-900 p-2 text-white" type="submit">Giriş yap</button>
      </form>
    </main>
  );
}
```

- [ ] **Step 8: MFA sayfası** — `src/app/mfa/page.tsx`

```tsx
"use client";
import { useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/browser";

export default function MfaPage() {
  const [factorId, setFactorId] = useState<string | null>(null);
  const [qr, setQr] = useState<string | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const supabase = createClient();
    (async () => {
      const { data } = await supabase.auth.mfa.listFactors();
      const verified = data?.totp.find((f) => f.status === "verified");
      if (verified) {
        setFactorId(verified.id);
        return;
      }
      const { data: enrolled, error } = await supabase.auth.mfa.enroll({ factorType: "totp" });
      if (error) {
        setError(error.message);
        return;
      }
      setFactorId(enrolled.id);
      setQr(enrolled.totp.qr_code);
    })();
  }, []);

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    if (!factorId) return;
    const { error } = await createClient().auth.mfa.challengeAndVerify({ factorId, code });
    if (error) setError("Kod hatalı veya süresi doldu.");
    else window.location.href = "/tasks";
  }

  return (
    <main className="mx-auto mt-24 max-w-sm p-6">
      <h1 className="mb-4 text-2xl font-semibold">İki adımlı doğrulama</h1>
      {qr && (
        <div className="mb-4">
          <p className="mb-2 text-sm">Doğrulayıcı uygulamanızla (Google Authenticator, Microsoft Authenticator vb.) bu kodu okutun:</p>
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src={qr} alt="MFA QR kodu" className="h-48 w-48" />
        </div>
      )}
      <form onSubmit={onSubmit} className="space-y-4">
        <input className="w-full rounded border p-2 tracking-widest" inputMode="numeric" maxLength={6} placeholder="6 haneli kod" value={code} onChange={(e) => setCode(e.target.value)} required />
        {error && <p className="text-sm text-red-600">{error}</p>}
        <button className="w-full rounded bg-slate-900 p-2 text-white" type="submit">Doğrula</button>
      </form>
    </main>
  );
}
```

- [ ] **Step 9: Ana sayfayı yönlendir** — `src/app/page.tsx` içeriğini tamamen değiştir

```tsx
import { redirect } from "next/navigation";

export default function Home() {
  redirect("/tasks");
}
```

- [ ] **Step 10: Yerel MFA'yı aç ve elle doğrula**

`supabase/config.toml` içinde `[auth.mfa.totp]` bölümünü şöyle ayarla:

```toml
[auth.mfa.totp]
enroll_enabled = true
verify_enabled = true
```

Sonra:

```bash
npx supabase stop && npx supabase start
npm run dev
```

Supabase Studio'da (http://127.0.0.1:54323 → Authentication → Add user) bir test kullanıcısı oluştur, SQL Editor'da `insert into public.profiles (id, full_name, email) select id, 'Test', email from auth.users;` çalıştır. http://localhost:3000 adresini aç.
Expected: `/login`'e yönlendirilir; giriş sonrası `/mfa`'da QR görünür; doğrulayıcı kodu girilince `/tasks`'a gider (Task 8'e kadar 404 olabilir). Çıkış yapıp tekrar girişte QR yerine yalnız kod sorulur.

- [ ] **Step 11: Testler ve commit**

Run: `npx tsc --noEmit && npm test`
Expected: PASS.

```bash
git add src/lib/auth src/lib/supabase src/middleware.ts src/app/login src/app/mfa src/app/page.tsx supabase/config.toml
git commit -m "feat(auth): giriş ve zorunlu TOTP iki adımlı doğrulama"
```

---

### Task 8: "Görevlerim" ekranı ve Plan 1 kabul testi

**Files:**
- Create: `src/app/tasks/page.tsx`, `docs/uat/plan1-cekirdek-uat.md`

**Interfaces:**
- Consumes: `due_items_status`, `my_due_counts()` (Task 4), server `createClient()` (Task 7).
- Produces: `/tasks` sayfası; Plan 1 UAT kaydı.

- [ ] **Step 1: `src/app/tasks/page.tsx` yaz**

```tsx
import { createClient } from "@/lib/supabase/server";

const STATUS_LABEL: Record<string, string> = {
  overdue: "Gecikmiş",
  due_today: "Bugün",
  due_soon: "7 gün içinde",
  on_track: "Zamanında",
};
const STATUS_CLASS: Record<string, string> = {
  overdue: "bg-red-100 text-red-800",
  due_today: "bg-orange-100 text-orange-800",
  due_soon: "bg-yellow-100 text-yellow-800",
  on_track: "bg-green-100 text-green-800",
};
const ORDER = ["overdue", "due_today", "due_soon", "on_track"];

type Item = { id: string; title: string; kind: string; due_date: string; status: string };

export default async function TasksPage() {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();

  const [{ data: items }, { data: counts }] = await Promise.all([
    supabase
      .from("due_items_status")
      .select("id, title, kind, due_date, status")
      .eq("owner_id", user!.id)
      .eq("state", "open")
      .order("due_date")
      .returns<Item[]>(),
    supabase.rpc("my_due_counts").returns<{ status: string; n: number }[]>(),
  ]);

  const countOf = (s: string) => counts?.find((c) => c.status === s)?.n ?? 0;

  return (
    <main className="mx-auto max-w-4xl p-6">
      <h1 className="mb-6 text-2xl font-semibold">Görevlerim</h1>
      <div className="mb-8 grid grid-cols-4 gap-4">
        {ORDER.map((s) => (
          <div key={s} className={`rounded p-4 ${STATUS_CLASS[s]}`}>
            <div className="text-sm">{STATUS_LABEL[s]}</div>
            <div className="text-3xl font-bold">{countOf(s)}</div>
          </div>
        ))}
      </div>
      {items && items.length > 0 ? (
        <table className="w-full text-left text-sm">
          <thead>
            <tr className="border-b"><th className="py-2">İş</th><th>Vade</th><th>Durum</th></tr>
          </thead>
          <tbody>
            {items.map((i) => (
              <tr key={i.id} className="border-b">
                <td className="py-2">{i.title}</td>
                <td>{new Date(i.due_date).toLocaleDateString("tr-TR")}</td>
                <td><span className={`rounded px-2 py-1 ${STATUS_CLASS[i.status]}`}>{STATUS_LABEL[i.status]}</span></td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : (
        <p className="text-slate-500">Açık göreviniz yok.</p>
      )}
    </main>
  );
}
```

- [ ] **Step 2: Derleme kontrolü**

Run: `npx tsc --noEmit && npm test && npm run test:db && npm run build`
Expected: hepsi başarılı.

- [ ] **Step 3: UAT senaryosunu yaz** — `docs/uat/plan1-cekirdek-uat.md`

```markdown
# UAT: Plan 1 Çekirdek Altyapı

**Uygulayan:** ______  **Tarih:** ______  **Sürüm (git commit):** ______

| # | Senaryo | Beklenen | Sonuç (Geçti/Kaldı) | Not |
|---|---|---|---|---|
| 1 | Oturum açmadan /tasks adresine git | /login'e yönlendirilir | | |
| 2 | Doğru şifreyle giriş yap | /mfa açılır, ilk girişte QR görünür | | |
| 3 | Yanlış MFA kodu gir | "Kod hatalı" mesajı, /tasks açılmaz | | |
| 4 | Doğru MFA kodu gir | /tasks açılır | | |
| 5 | SQL Editor'da kendinize vadesi dün, bugün, 7 gün sonra ve 30 gün sonra olan 4 iş ekle | Kartlar 1/1/1/1, tabloda 4 satır ve doğru etiketler | | |
| 6 | Bir işi `done` yap | Listeden düşer, sayaç azalır; `completed_at` dolu | | |
| 7 | SQL Editor'da `update audit_log set action='X'` çalıştır | "audit_log is append-only" hatası | | |
| 8 | `select scan_due_items()` iki kez çalıştır | İlki >0, ikincisi 0 döner | | |
| 9 | Kendinize yönetici atayıp gecikmiş iş bırak, taramayı çalıştır | Yönetici için `escalation` bildirimi oluşur | | |
| 10 | /api/cron/send-notifications uç noktasını doğru CRON_SECRET ile çağır | Bildirim e-postası gelir, `sent_at` dolar | | |

**Onay:** Tüm senaryolar geçti / Açık kalan maddeler: ______
**İmza:** ______
```

- [ ] **Step 4: Commit**

```bash
git add src/app/tasks docs/uat/plan1-cekirdek-uat.md
git commit -m "feat: Görevlerim ekranı ve Plan 1 UAT senaryosu"
```

- [ ] **Step 5: UAT'yi Yusuf yürütür**; doldurulmuş form `docs/uat/` altında imzalı olarak saklanır ve commit edilir.

---

## Spec kapsamı (Plan 1)

| Spec maddesi | Task |
|---|---|
| 3.1 Kullanıcı ve roller | 2 |
| 3.1 / 4.2 Değişmez audit log | 3 |
| 4.2 Sunucu zaman damgaları | 2, 4 |
| 3.1 / 4.2 Vade motoru, bildirim ve eskalasyon | 4, 5, 6 |
| 3.1 Görevlerim kutusu; "pano sayıları veriyle birebir" | 4, 8 |
| 4.2 Zorunlu iki adımlı giriş | 7 |
| 5 Otomatik testler ve UAT kaydı | Tüm task'lar, 8 |
| 4.2 Günlük yedek, aylık geri yükleme testi | Plan 1 dışı: Supabase Pro günlük yedek + operasyonel prosedür (yayına alma öncesi kontrol listesinde) |
| 3.1 PDF/Excel çıktılar, Hazard Raporla kısayolu | Plan 3 ve Plan 4 |
