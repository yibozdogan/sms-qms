-- Statü önerileri (tasarım Bölüm 5). Sistem statüyü değiştirmez: nedeni ve maddesiyle önerir, Direktör karar verir veya gerekçeyle reddeder.
-- Neden, kayıtlardan her seferinde yeniden hesaplanır; yanıtlanan nedenin anahtarı saklanır ve aynı neden bir daha sorulmaz.

-- Direktör karar verirken geçerli olan nedenler. Askının kayıtlı bir nedenle alınıp alınmadığı buradan anlaşılır.
alter table public.provider_status_events add column reason_keys text[] not null default '{}';

create table public.provider_reason_answers (
  id uuid not null unique default gen_random_uuid(),
  service_id uuid not null references public.provider_services (id),
  reason_key text not null,
  target text not null,
  reason text not null,
  answer text not null check (answer in ('karar', 'ret')),
  note text,
  event_id uuid references public.provider_status_events (id),
  answered_by uuid references public.profiles (id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (service_id, reason_key),
  check (case answer when 'karar' then event_id is not null else nullif(btrim(note), '') is not null end)
);
alter table public.provider_reason_answers enable row level security;
revoke all on public.provider_reason_answers from anon;
revoke insert, update, delete, truncate on public.provider_reason_answers from authenticated;
create policy provider_reason_answers_aal2 on public.provider_reason_answers as restrictive for all to authenticated using (public.is_aal2()) with check (public.is_aal2());
create policy provider_reason_answers_active on public.provider_reason_answers as restrictive for all to authenticated using (public.is_active_user()) with check (public.is_active_user());
create policy provider_reason_answers_select on public.provider_reason_answers for select to authenticated using (public.is_manager());
select public.enable_server_timestamps('public.provider_reason_answers');
select public.enable_audit('public.provider_reason_answers');

-- Bugün geçerli bütün nedenler; statüye ve verilmiş yanıtlara bakmaz. Anahtar, nedeni doğuran kaydı taşır: yeni kayıt yeni anahtardır.
create or replace function public.provider_reasons(p_service uuid)
returns table (key text, target text, urgent boolean, reason text, article text, audit_id uuid)
language sql stable security definer set search_path = public, pg_temp as $$
  with s as (
    -- Sorumlu Müdür'ün operasyon kararı nedenleri yanıtlamaz; ölçü Direktör'ün son kararıdır.
    select x.*, (select max(k.created_at) from public.provider_status_events k where k.service_id = x.id and k.decided_as = 'direktor') as decided_at, e.follow_up_on,
           (select max((k.created_at at time zone 'Europe/Istanbul')::date) from public.provider_status_events k
             where k.service_id = x.id and k.old_status = 'askida' and k.new_status = 'kosullu') as lifted_on
      from public.provider_services x left join public.provider_status_events e on e.id = x.last_event_id where x.id = p_service),
  f as (select * from public.findings where provider_service_id = p_service and level <> 'gozlem'),
  open_ as (select * from f where status <> 'kapandi'),
  late as (select * from open_ where level = 'seviye_2' and due_date < public.istanbul_today()),
  blocks as (select b from unnest(public.provider_service_blocks(p_service)) b where b <> 'sozlesme_onayi'),
  approvals as (
    select a.*, c.id as check_id, c.valid from public.provider_approvals a
      left join lateral (select k.id, k.valid from public.provider_approval_checks k join public.provider_documents d on d.id = k.document_id
                          where k.approval_id = a.id and d.state <> 'hatali' order by k.seq desc limit 1) c on true
     where a.service_id = p_service and a.required and not exists (select 1 from public.provider_approvals n where n.replaces_id = a.id)),
  suspending as (
    select 'seviye_1:' || o.id as key, o.number || ' Seviye 1 bulgu açık' as reason, 'P-QM-013 5.9(5)' as article from open_ o where o.level = 'seviye_1'
    union all
    select 'gecikme:' || l.id || ':' || l.due_date, l.number || ' süresinde kapanmadı, son günü ' || to_char(l.due_date, 'DD.MM.YYYY'), 'P-QM-013 5.10' from late l
    union all
    select 'kayit:' || i.id, case i.kind when 'onay_askida' then 'Onay askıya alındı' when 'onay_iptal' then 'Onay iptal edildi' when 'kapsam_disi' then 'Hizmet onay kapsamı dışına çıktı'
             when 'erisim_reddi' then 'Denetime veya SHGM erişimine izin verilmedi' else 'Ciddi emniyet olayı' end || ', ' || to_char(i.occurred_on, 'DD.MM.YYYY'), 'P-QM-013 5.10'
      from public.provider_incidents i where i.service_id = p_service and i.resolved_at is null
    union all
    select 'onay_gecersiz:' || a.id || ':' || a.check_id, a.name || ' (' || a.authority || ') teyitte geçersiz çıktı', 'P-QM-013 5.10' from approvals a where a.valid = false
    union all
    -- Teyit yapılmış olsa da güncel belge 10 iş gününde gelmelidir (K2 ek kararı).
    select 'onay_belge:' || a.id, a.name || ' (' || a.authority || ') ' || to_char(a.valid_until, 'DD.MM.YYYY') || ' tarihinde doldu, 10 iş gününde güncel belge gelmedi', 'P-QM-013 5.10'
      from approvals a where a.valid is distinct from false and public.business_day_after(a.valid_until, 10) < public.istanbul_today()),
  first_ as (
    select a.* from public.audits a where a.provider_service_id = p_service and a.purpose = 'ilk' and a.status = 'raporlandi' order by a.reported_at desc limit 1),
  onsite as (
    select a.* from public.audits a, s where a.provider_service_id = p_service and a.status = 'raporlandi' and a.method in ('yerinde', 'uzaktan')
       and (s.lifted_on is null or a.performed_on >= s.lifted_on) order by a.performed_on desc, a.reported_at desc limit 1),
  closed as (select * from f where status = 'kapandi' order by closed_at desc limit 1),
  cleared as (
    select greatest((select closed_at from closed), (select max(resolved_at) from public.provider_incidents where service_id = p_service),
                    (select max(created_at) from public.provider_approvals where service_id = p_service),
                    (select max(k.created_at) from public.provider_approval_checks k join public.provider_approvals a on a.id = k.approval_id where a.service_id = p_service)) as at)
  select u.key, 'askida', true, u.reason, u.article, null::uuid from suspending u
  union all
  select 'seviye_2:' || o.id, 'kosullu', false, o.number || ' Seviye 2 bulgu açık', 'P-QM-013 5.10', null from open_ o where o.level = 'seviye_2'
  union all
  select 'f_fo_024:' || b.id, 'kosullu', false, 'Olumsuz F-FO-024 bildirimi, ' || to_char(b.occurred_on, 'DD.MM.YYYY'), 'P-QM-013 5.4(4)', null
    from public.provider_feedback b where b.service_id = p_service
  union all
  -- İlk değerlendirme: sonuç değişirse (bulgu kapanır, onay gelir) anahtar da değişir ve soru yeniden sorulur.
  select 'ilk:' || a.id || ':' || case when x.problem is null then 'olumlu' else 'eksik' end,
         case when x.problem is not null then 'aday' when s.approval_state = 'onaysiz' then 'onayli' else 'kosullu' end, false,
         'İlk değerlendirme raporu onaylandı: ' || a.number || coalesce('. ' || x.problem, ''), 'P-QM-013 5.3(4)', a.id
    from s cross join first_ a
    cross join lateral (select case
        when exists (select 1 from open_ o where o.level = 'seviye_1') then 'Seviye 1 bulgu açık'
        when s.approval_state = 'onaysiz' and exists (select 1 from open_) then 'Seviye 2 bulgu açık'
        when s.approval_state = 'onaysiz' and a.method = 'yazili' then 'Yerinde veya canlı görüntülü denetim gerekir'
        when exists (select 1 from blocks) then 'Geçerli onay belgesi yok veya hizmeti durduran bir neden var' end as problem) x
   where s.status is null
  union all
  -- Koşullu kayıtta son karardan sonra yeni bir rapor gelmiş veya bulgu kapanmışsa.
  select 'olumlu:' || a.id || ':' || coalesce((select c.id::text from closed c where c.closed_at > s.decided_at), '-'), 'onayli', false,
         a.number || ' denetimi tamam, açık Seviye 1 veya Seviye 2 bulgu yok', 'P-QM-013 5.3(4)', a.id
    from s cross join onsite a
   where s.status = 'kosullu' and not exists (select 1 from open_) and not exists (select 1 from blocks) and not exists (select 1 from suspending)
     and (a.reported_at > s.decided_at or exists (select 1 from closed c where c.closed_at > s.decided_at))
  union all
  select 'takip:' || s.last_event_id, case when exists (select 1 from late) then 'askida' else 'kosullu' end, true,
         'Koşullu devamın takip günü geldi, ' || to_char(s.follow_up_on, 'DD.MM.YYYY')
           || coalesce('. Kapanmayan bulgu: ' || (select string_agg(l.number, ', ' order by l.number) from late l), ''), 'P-QM-013 5.10', null
    from s where s.status = 'kosullu' and s.follow_up_on <= public.istanbul_today()
  union all
  -- Yalnız kayıtlı bir nedenle alınmış askı: Direktör'ün kendi gerekçesiyle aldığı askının ne zaman kalkacağını sistem bilemez.
  select 'aski_kalkti:' || extract(epoch from c.at)::bigint, 'kosullu', false, 'Bütün askı nedenleri kalktı', 'P-QM-013 5.10', null
    from s cross join cleared c
   where s.status = 'askida' and c.at > s.decided_at and not exists (select 1 from suspending) and not exists (select 1 from blocks)
     and exists (select 1 from public.provider_status_events e, unnest(e.reason_keys) k
                  where e.service_id = s.id and e.decided_as = 'direktor' and e.new_status = 'askida' and (e.created_at at time zone 'Europe/Istanbul')::date >= s.status_on
                    and k ~ '^(seviye_1|gecikme|kayit|onay_gecersiz|onay_belge):')
  union all
  select 'aski_90:' || s.status_on, 'cikarildi', false, '90 gündür askıda, askı tarihi ' || to_char(s.status_on, 'DD.MM.YYYY'), 'P-QM-013 5.10', null
    from s where s.status = 'askida' and s.status_on <= public.istanbul_today() - 90
  union all
  select 'tekrar_s1:' || o.id, 'cikarildi', false, o.number || ' tekrarlayan Seviye 1 bulgu, öncekisi ' || r.number, 'P-QM-013 5.10', null
    from f o join public.findings r on r.id = o.repeat_of_id where o.level = 'seviye_1' and r.level = 'seviye_1'
  union all
  select 'sozlesme:' || s.contract_ends_on, 'cikarildi', false, 'Sözleşme ' || to_char(s.contract_ends_on, 'DD.MM.YYYY') || ' tarihinde bitti', 'P-QM-013 5.10', null
    from s where s.status is not null and s.contract_ends_on < public.istanbul_today();
$$;

create or replace function public.provider_status_rank(p_status text)
returns integer language sql immutable set search_path = public, pg_temp as $$
  select case p_status when 'kosullu' then 1 when 'askida' then 2 when 'kullanilmaz' then 2 when 'cikarildi' then 3 else 0 end;
$$;

-- Yanıt bekleyen nedenler ve en ağır statü. Bir hizmetin tek önerisi olur, bütün nedenleri birlikte görünür.
create or replace function public.provider_suggestion_rows(p_service uuid)
returns table (service_id uuid, question text, target text, urgent boolean, rejectable boolean, audit_id uuid, reasons jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  with pending as (
    select s.id as service_id, s.status, r.key, r.urgent, r.reason, r.article, r.audit_id,
           case when s.tier = 3 and (r.target = 'askida' or r.key like 'f\_fo\_024:%') then 'kullanilmaz' else r.target end as target
      from public.provider_services s cross join lateral public.provider_reasons(s.id) r
     where (p_service is null or s.id = p_service) and s.status is distinct from 'cikarildi'
       and not exists (select 1 from public.provider_reason_answers k where k.service_id = s.id and k.reason_key = r.key)),
  shown as (
    -- Takip günü gelmiş ama Onaylı'ya hazır kayıtta öneri Onaylı'dır.
    select p.*, case when p.key like 'takip:%' and p.target = 'kosullu' then -1 else public.provider_status_rank(p.target) end as weight from pending p
     where case when p.status is null then p.key like 'ilk:%' or p.target = 'kullanilmaz'
                when p.key ~ '^(olumlu|aski_kalkti|takip):' then true
                else public.provider_status_rank(p.target) > public.provider_status_rank(p.status::text) end
       -- Askıdan çıkabilecek kayıt için listeden çıkarma önerilmez.
       and not (p.key like 'aski\_90:%' and exists (select 1 from pending q where q.service_id = p.service_id and q.key like 'aski\_kalkti:%'))),
  top as (
    select distinct on (x.service_id) x.service_id, x.status, x.target from shown x
     order by x.service_id, x.weight desc, x.urgent desc, x.key)
  select t.service_id,
         case when t.target in ('onayli', 'kosullu', 'aday') and t.status is null then 'Onaylı listeye alınsın mı?'
              when t.target = 'onayli' then 'Onaylı olsun mu?'
              when t.target = 'kosullu' and t.status = 'askida' then 'Askıdan çıksın mı?'
              when t.target = 'kosullu' then 'Koşullu devam etsin mi?'
              when t.target = 'askida' then 'Askıya alınsın mı?'
              when t.target = 'cikarildi' then 'Listeden çıkarılsın mı?'
              else 'Kullanılmaz olarak kaydedilsin mi?' end,
         t.target, bool_or(x.urgent),
         -- Süresi geçen bulgu, takip günü ve ilk değerlendirme karar ister; "öneriyi reddet" ile geçilmez.
         not bool_or(x.key ~ '^(ilk|gecikme|takip):'),
         (array_agg(x.audit_id order by x.key) filter (where x.audit_id is not null))[1],
         jsonb_agg(jsonb_build_object('key', x.key, 'target', x.target, 'reason', x.reason, 'article', x.article)
                   order by x.weight desc, x.urgent desc, x.key)
    from top t join shown x on x.service_id = t.service_id group by t.service_id, t.status, t.target;
$$;

-- Ekranların okuduğu hâli: öneriyi yalnız yöneticiler görür.
create or replace function public.provider_suggestions(p_service uuid default null)
returns table (service_id uuid, question text, target text, urgent boolean, rejectable boolean, audit_id uuid, reasons jsonb)
language sql stable security definer set search_path = public, pg_temp as $$
  select r.* from public.provider_suggestion_rows(p_service) r where public.is_manager();
$$;

-- Yanıtlanmamış bütün nedenler: bugünkü statüden ağır olmadığı için öneri doğurmayanlar da karardan önce ekranda görünür.
create or replace function public.provider_open_reasons(p_service uuid)
returns table (key text, target text, reason text, article text)
language sql stable security definer set search_path = public, pg_temp as $$
  select r.key, r.target, r.reason, r.article from public.provider_reasons(p_service) r
   where public.is_manager() and not exists (select 1 from public.provider_reason_answers k where k.service_id = p_service and k.reason_key = r.key);
$$;

-- Aynı anda çalışan iki işlem ikinci bir açık iş açamaz.
create unique index due_items_one_open_provider_item on public.due_items (source_table, source_id)
  where state = 'open' and source_table in ('provider_suggestions', 'provider_audit_due');

-- Önerileri Görevlerim'e taşır: hizmet başına tek açık iş. Aynı gün yeniden çalışması ikinci iş veya bildirim üretmez.
create or replace function public.sync_provider_suggestions(p_service uuid default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  director uuid := public.first_active_with_role('compliance_manager');
  today date := public.istanbul_today();
  r record;
  item public.due_items;
begin
  update public.due_items d set state = 'done'
   where d.source_table = 'provider_suggestions' and d.state = 'open' and (p_service is null or d.source_id = p_service)
     and not exists (select 1 from public.provider_suggestion_rows(d.source_id));
  if director is null then return; end if;
  for r in
    select x.service_id, x.urgent, x.question || ' ' || p.name || ' (' || s.scope || '): ' || (x.reasons->0->>'reason') as title,
           exists (select 1 from jsonb_array_elements(x.reasons) j where j->>'key' like 'takip:%') as follow_up, s.last_event_id
      from public.provider_suggestion_rows(p_service) x join public.provider_services s on s.id = x.service_id join public.service_providers p on p.id = s.provider_id
  loop
    if r.follow_up then
      -- Takip günü geldi: hatırlatma işinin yerini öneri alır.
      update public.due_items set state = 'done' where source_table = 'provider_status_events' and source_id = r.last_event_id and state = 'open'
         and title like 'Koşullu devam kararını gözden geçirin:%';
    end if;
    select * into item from public.due_items d where d.source_table = 'provider_suggestions' and d.source_id = r.service_id and d.state = 'open';
    if item.id is null then
      insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
      values ('provider_decision', r.title, 'provider_suggestions', r.service_id, director, case when r.urgent then today else today + 7 end)
      on conflict (source_table, source_id) where state = 'open' and source_table in ('provider_suggestions', 'provider_audit_due') do nothing
      returning * into item;
      if item.id is null then continue; end if;
    elsif item.title <> r.title or item.owner_id <> director or (r.urgent and item.due_date > today) then
      -- Direktör değiştiyse iş yenisine geçer.
      update public.due_items set title = r.title, owner_id = director, due_date = case when r.urgent then least(due_date, today) else due_date end
       where id = item.id returning * into item;
    else
      continue;
    end if;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date) values (item.id, item.owner_id, 'provider_decision', today) on conflict do nothing;
  end loop;
end $$;

-- Kayıt değişince öneri aynı anda yenilenir; süreye bağlı nedenleri günlük tarama bulur.
create or replace function public.provider_suggestion_changed()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v jsonb := to_jsonb(new);
  sid uuid;
begin
  sid := case tg_table_name
    when 'provider_services' then v->>'id'
    when 'findings' then v->>'provider_service_id'
    when 'audits' then v->>'provider_service_id'
    when 'provider_approval_checks' then (select a.service_id::text from public.provider_approvals a where a.id = (v->>'approval_id')::uuid)
    else v->>'service_id' end;
  perform public.sync_provider_suggestions(sid);
  return null;
end $$;
create trigger suggestion_sync after update of status, last_event_id, contract_ends_on on public.provider_services
  for each row execute function public.provider_suggestion_changed();
create trigger suggestion_sync_insert after insert on public.findings
  for each row when (new.provider_service_id is not null) execute function public.provider_suggestion_changed();
create trigger suggestion_sync_update after update of status, level, due_date on public.findings
  for each row when (new.provider_service_id is not null) execute function public.provider_suggestion_changed();
create trigger suggestion_sync after update of status on public.audits
  for each row when (new.provider_service_id is not null and new.status = 'raporlandi') execute function public.provider_suggestion_changed();
create trigger suggestion_sync after insert on public.provider_approvals for each row execute function public.provider_suggestion_changed();
create trigger suggestion_sync after insert on public.provider_approval_checks for each row execute function public.provider_suggestion_changed();
create trigger suggestion_sync after update of state on public.provider_documents for each row execute function public.provider_suggestion_changed();
create trigger suggestion_sync after insert on public.provider_feedback for each row execute function public.provider_suggestion_changed();
create trigger suggestion_sync after insert or update on public.provider_incidents for each row execute function public.provider_suggestion_changed();
create trigger suggestion_sync after insert on public.provider_reason_answers
  for each row when (new.answer = 'ret') execute function public.provider_suggestion_changed();

create or replace function public.provider_event_reasons()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.reason_keys := array(select r.key from public.provider_reasons(new.service_id) r order by r.key);
  return new;
end $$;
create trigger provider_event_reasons before insert on public.provider_status_events
  for each row when (new.decided_as = 'direktor') execute function public.provider_event_reasons();

-- Direktör'ün kararı o anda geçerli bütün nedenleri yanıtlar. Karar kaydı statü değişmeden önce yazılır; nedenler eski statüye göredir.
create or replace function public.provider_decision_closes_items()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.provider_reason_answers (service_id, reason_key, target, reason, answer, event_id, answered_by)
  select new.service_id, r.key, r.target, r.reason, 'karar', new.id, new.decided_by from public.provider_reasons(new.service_id) r
  on conflict (service_id, reason_key) do nothing;
  return null;
end $$;

-- Ekranın gördüğü nedenlerle karar: kişi görmediği bir nedeni yanıtlamış olmaz.
create or replace function public.assert_reasons_seen(p_service uuid, p_seen text[])
returns void language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from public.provider_open_reasons(p_service) r where r.key <> all (coalesce(p_seen, '{}'))) then
    raise exception 'Siz bakarken yeni bir neden eklendi; sayfayı yenileyin' using errcode = '23514';
  end if;
end $$;

create or replace function public.decide_provider_suggestion(p_service uuid, p jsonb, p_doc jsonb, p_seen text[])
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.provider_service_for_edit(p_service, true);
  perform public.assert_reasons_seen(p_service, p_seen);
  perform public.decide_provider_status(p_service, p, p_doc);
end $$;

create or replace function public.reject_provider_suggestion(p_service uuid, p_seen text[], p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  r record;
begin
  perform public.provider_service_for_edit(p_service, true);
  if exists (select 1 from public.provider_suggestion_rows(p_service) x, jsonb_array_elements(x.reasons) j where (j->>'key') <> all (coalesce(p_seen, '{}'))) then
    raise exception 'Siz bakarken yeni bir neden eklendi; sayfayı yenileyin' using errcode = '23514';
  end if;
  select * into r from public.provider_suggestion_rows(p_service);
  if r.service_id is null then
    raise exception 'Bekleyen öneri yok; sayfayı yenileyin' using errcode = '23514';
  end if;
  if not r.rejectable then
    raise exception 'Bu öneri karar gerektirir; statü kararını kaydedin' using errcode = '23514';
  end if;
  if nullif(btrim(p_note), '') is null then
    raise exception 'Öneriyi neden kabul etmediğinizi yazın' using errcode = '23514';
  end if;
  insert into public.provider_reason_answers (service_id, reason_key, target, reason, answer, note, answered_by)
  select p_service, j->>'key', j->>'target', j->>'reason', 'ret', btrim(p_note), auth.uid() from jsonb_array_elements(r.reasons) j;
end $$;

-- Süresi geçmiş Seviye 2 varken hizmete açan her karar takip tarihi ister; yoksa bulgu bir daha sorulmadan kalırdı (P-QM-013 5.10).
do $do$
declare
  src text := pg_get_functiondef('public.decide_provider_status(uuid, jsonb, jsonb)'::regprocedure);
  old_ text := $$if target = 'kosullu' and s.status in ('onayli', 'kosullu') then$$;
begin
  if (length(src) - length(replace(src, old_, ''))) / length(old_) <> 1 then raise exception 'decide_provider_status beklenen metni içermiyor'; end if;
  execute replace(src, old_, $$if target = 'kosullu' and (s.status in ('onayli', 'kosullu') or exists (select 1 from public.findings f
      where f.provider_service_id = s.id and f.level = 'seviye_2' and f.status <> 'kapandi' and f.due_date < public.istanbul_today())) then$$);
end $do$;

-- Seviye 1 ve süresi geçen bulgu artık ayrı karar işi açmaz; ikisi de öneridir. Teslim teyidi işi aynen kalır.
create or replace function public.findings_provider_items()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  director uuid := coalesce(public.first_active_with_role('compliance_manager'), new.owner_id);
  firm text;
begin
  if new.status = 'kapandi' or new.level = 'gozlem' then
    update public.due_items set state = 'done' where source_table = 'provider_findings' and source_id = new.id and state = 'open';
    return null;
  end if;
  select p.name into firm from public.provider_services s join public.service_providers p on p.id = s.provider_id where s.id = new.provider_service_id;
  if new.delivered_on is null and not exists (select 1 from public.due_items d where d.source_table = 'provider_findings' and d.source_id = new.id and d.kind = 'action' and d.state = 'open') then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('action', format('%s: firmanın teslim aldığını teyit edin (%s)', new.number, firm), 'provider_findings', new.id, director, public.business_day_after(public.istanbul_today(), 3));
  end if;
  return null;
end $$;

create or replace function public.sync_provider_overdue_items()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
  director uuid := public.first_active_with_role('compliance_manager');
begin
  update public.due_items d set state = 'done' where d.source_table = 'provider_overdue' and d.state = 'open'
    and not exists (select 1 from public.audits a where a.id = d.source_id and a.status = 'planlandi' and a.planned_date < today);
  if director is null then return; end if;
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  select 'action', format('%s planlandığı gün yapılmadı: tarihi değiştirin (%s)', a.number, a.title), 'provider_overdue', a.id, director, today
    from public.audits a where a.provider_service_id is not null and a.status = 'planlandi' and a.planned_date < today
     and not exists (select 1 from public.due_items d where d.source_table = 'provider_overdue' and d.source_id = a.id and d.due_date > a.planned_date);
end $$;

-- Sistemin kendi güncellemesi (ör. saha direktörünün eklediği olayın öneriyi değiştirmesi) kişinin yetkisine takılmaz;
-- istemciden gelen doğrudan değişiklik eskisi gibi yalnız yöneticiye açıktır.
create or replace function public.due_items_owner_guard()
returns trigger language plpgsql security invoker set search_path = public, pg_temp as $$
begin
  if current_user not in ('authenticated', 'anon') or auth.uid() is null or public.is_manager() then
    return new;
  end if;
  if (new.kind, new.title, new.source_table, new.source_id, new.owner_id, new.due_date) is distinct from (old.kind, old.title, old.source_table, old.source_id, old.owner_id, old.due_date)
     or (new.state is distinct from old.state and not (old.state = 'open' and new.state = 'done')) then
    raise exception 'Yalnızca yönetici vade, sorumlu veya içerik değiştirebilir' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public.due_items_finding_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon') and (new.state, new.due_date, new.owner_id) is distinct from (old.state, old.due_date, old.owner_id) then
    if old.source_table in ('findings', 'audits', 'finding_effectiveness_checks') then
      raise exception 'Bulgu ve denetim işleri kendi ekranlarından yönetilir' using errcode = '42501';
    elsif old.source_table in ('provider_approvals', 'provider_status_events', 'provider_findings', 'provider_audits', 'provider_overdue', 'provider_suggestions', 'provider_audit_due') then
      raise exception 'Sağlayıcı işleri firma sayfasından yönetilir' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

create or replace function public.run_provider_rules()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
  n integer;
begin
  perform public.sync_provider_approval_items();
  perform public.sync_provider_overdue_items();
  perform public.sync_provider_suggestions();
  perform public.notify_provider_interval_limit();
  insert into public.notifications (due_item_id, recipient_id, reason, for_date)
  select d.id, d.owner_id, x.reason, today
    from public.due_items d
    join public.provider_approvals a on a.id = d.source_id
    join public.profiles o on o.id = d.owner_id and o.active
    cross join lateral (select case when a.valid_until < today then 'approval_expired' when a.valid_until <= today + 30 then 'approval_30'
                                    when a.valid_until <= today + 60 then 'approval_60' when a.valid_until <= today + 90 then 'approval_90' end as reason) x
   where d.source_table = 'provider_approvals' and d.state = 'open' and x.reason is not null
     and not exists (select 1 from public.notifications k where k.due_item_id = d.id and k.recipient_id = d.owner_id and k.reason = x.reason)
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

do $$
declare
  fn text;
begin
  foreach fn in array array['provider_suggestions(uuid)', 'provider_open_reasons(uuid)', 'decide_provider_suggestion(uuid, jsonb, jsonb, text[])', 'reject_provider_suggestion(uuid, text[], text)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
  foreach fn in array array['provider_reasons(uuid)', 'provider_status_rank(text)', 'provider_suggestion_rows(uuid)', 'sync_provider_suggestions(uuid)',
                            'provider_suggestion_changed()', 'assert_reasons_seen(uuid, text[])', 'provider_event_reasons()',
                            -- Karar yalnız görülen nedenleri denetleyen decide_provider_suggestion üzerinden verilir.
                            'decide_provider_status(uuid, jsonb, jsonb)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated, service_role', fn);
  end loop;
end $$;

-- Eski karar işleri kapanır, önerileri aynı anda açılır.
update public.due_items set state = 'done' where state = 'open' and kind = 'provider_decision' and source_table in ('provider_findings', 'provider_overdue');
select public.sync_provider_overdue_items();
select public.sync_provider_suggestions();
