-- Sağlayıcı bulgusu (P-QM-013 5.9): kaynağı "hizmet sağlayıcı", süresi teslim teyidinin ertesi günü başlar, yükseltilmez,
-- gecikmesi Sorumlu Müdür'e değil Direktör'ün statü kararına gider (K6, K10).

alter table public.findings
  add column provider_service_id uuid references public.provider_services(id),
  add column delivered_on date,
  -- İç NCR'ın kaynaklandığı sağlayıcı bulgusu (P-QM-013 5.9(4)).
  add column related_finding_id uuid references public.findings(id),
  add constraint findings_provider_source check ((source = 'hizmet_saglayici') = (provider_service_id is not null)),
  add constraint findings_delivered check (delivered_on is null or provider_service_id is not null);
create index findings_provider on public.findings (provider_service_id) where provider_service_id is not null;
do $$
declare
  c text;
begin
  select conname into strict c from pg_constraint where conrelid = 'public.findings'::regclass and contype = 'c'
     and pg_get_constraintdef(oid) like '%due_date IS NOT NULL%' and pg_get_constraintdef(oid) like '%gozlem%';
  execute format('alter table public.findings drop constraint %I', c);
end $$;
alter table public.findings add constraint findings_due_required
  check (level = 'gozlem' or due_date is not null or (provider_service_id is not null and delivered_on is null));

alter table public.provider_documents
  add column audit_id uuid references public.audits(id),
  add column finding_id uuid references public.findings(id);

-- Ortak ekleme kuralından (findings_before_insert) sonra, takip bağlantısından (findings_follow_up_link) önce çalışır.
create or replace function public.findings_before_insert_provider()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.delivered_on := null;
  if new.provider_service_id is null then return new; end if;
  select a.id, a.manager_id into new.area_id, new.owner_id
    from public.provider_services s join public.audit_areas a on a.id = s.area_id where s.id = new.provider_service_id;
  -- Süre teslim teyidiyle başlar (5.9(2)).
  new.due_date := null; new.original_due_date := null;
  -- Tekrar, saha yerine hizmet kaydı ve maddeye göre aranır; iki ayrı firmanın bulgusu birbirinin tekrarı değildir.
  new.repeat_of_id := null;
  if new.requirement_id is not null then
    select f.id into new.repeat_of_id
      from public.findings f
      join public.requirements q on q.id = f.requirement_id join public.regulation_revisions rv on rv.id = q.revision_id
      join public.requirements q2 on q2.id = new.requirement_id join public.regulation_revisions rv2 on rv2.id = q2.revision_id
     where f.provider_service_id = new.provider_service_id and rv.regulation_id = rv2.regulation_id and q.ref = q2.ref
       and f.created_at >= now() - interval '24 months'
     order by f.created_at desc limit 1;
  end if;
  return new;
end $$;
create trigger findings_before_insert_provider before insert on public.findings
  for each row execute function public.findings_before_insert_provider();

-- Sağlayıcı bulgusu tabloya doğrudan yazılmaz; denetimden veya add_provider_finding ile açılır.
create or replace function public.findings_audit_guard()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if current_user in ('authenticated', 'anon')
     and (new.source = 'hizmet_saglayici' or exists (select 1 from public.audit_areas a where a.id = new.area_id and a.kind = 'saglayici')) then
    raise exception 'Sağlayıcı bulgusu denetimden veya firma sayfasından açılır' using errcode = '23514';
  end if;
  if new.related_finding_id is not null and (new.provider_service_id is not null
      or not exists (select 1 from public.findings f where f.id = new.related_finding_id and f.provider_service_id is not null)) then
    raise exception 'Yalnız iç bulgu bir sağlayıcı bulgusuna bağlanır' using errcode = '23514';
  end if;
  if new.audit_id is not null then
    if new.source <> (case when new.provider_service_id is null then 'denetim' else 'hizmet_saglayici' end)::public.finding_source then
      raise exception 'Denetime bağlı bulgunun kaynağı iç denetim olmalı' using errcode = '23514';
    end if;
    if not exists (select 1 from public.audits a where a.id = new.audit_id and a.status = 'yurutuluyor' and a.area_id = new.area_id
                    and a.provider_service_id is not distinct from new.provider_service_id) then
      raise exception 'Bulgu yalnız yürütülen denetimde ve denetimin sahasında açılır' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;

create or replace function public.findings_before_update()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  delivered_now boolean := old.delivered_on is null and new.delivered_on is not null;
begin
  if new.number is distinct from old.number or new.raised_by is distinct from old.raised_by or new.source is distinct from old.source
     or new.repeat_of_id is distinct from old.repeat_of_id or new.provider_service_id is distinct from old.provider_service_id
     or new.related_finding_id is distinct from old.related_finding_id
     or (old.delivered_on is not null and new.delivered_on is distinct from old.delivered_on)
     or (not delivered_now and (new.notified_at, new.original_due_date) is distinct from (old.notified_at, old.original_due_date)) then
    raise exception 'Bulgunun numarası, kaynağı, tebliğ zamanı ve tekrar bağlantısı değiştirilemez' using errcode = '42501';
  end if;
  if old.status = 'kapandi' then
    raise exception 'Kapanmış bulgu değiştirilemez' using errcode = '42501';
  end if;
  if new.provider_service_id is not null and (new.area_id, new.owner_id) is distinct from (old.area_id, old.owner_id) and current_user in ('authenticated', 'anon') then
    raise exception 'Sağlayıcı bulgusunun sahibi sahanın direktörüdür' using errcode = '23514';
  end if;
  if new.provider_service_id is not null and new.delivered_on is null and new.level <> 'gozlem' and new.status <> old.status then
    raise exception 'Önce firmanın bulguyu teslim aldığını teyit edin (P-QM-013 5.9(2))' using errcode = '23514';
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
    if new.provider_service_id is null or new.delivered_on is not null then
      -- Yeni seviyenin süresi tebliğ gününden yeniden hesaplanır.
      new.due_date := public.finding_max_due(new.level, (new.notified_at at time zone 'Europe/Istanbul')::date);
      new.original_due_date := new.due_date;
    end if;
  end if;
  if new.level <> 'gozlem' and new.due_date is null and (new.provider_service_id is null or new.delivered_on is not null) then
    raise exception 'Seviye 1 ve 2 bulgunun vadesi olmalı' using errcode = '23514';
  end if;
  return new;
end $$;

----------------------------------------------------------------------------
-- Bulgu açma, teslim teyidi, belge
----------------------------------------------------------------------------

-- Tek giriş noktası; saha ve sorumlu hizmet kaydından gelir.
create or replace function public.insert_provider_finding(p_service uuid, p_audit uuid, p_requirement uuid, p_level public.finding_level, p_title text, p_description text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  fid uuid;
begin
  if p_level is null or nullif(btrim(p_title), '') is null or nullif(btrim(p_description), '') is null then
    raise exception 'Bulgunun seviyesini, başlığını ve açıklamasını girin' using errcode = '23514';
  end if;
  insert into public.findings (source, area_id, provider_service_id, audit_id, requirement_id, level, title, description, owner_id)
  select 'hizmet_saglayici', a.id, s.id, p_audit, p_requirement, p_level, left(btrim(p_title), 200), btrim(p_description), a.manager_id
    from public.provider_services s join public.audit_areas a on a.id = s.area_id where s.id = p_service
  returning id into fid;
  return fid;
end $$;

-- Direktör'ün işleri: 3 iş günü içinde teslim teyidi; Seviye 1'de aynı gün askı kararı (5.9(2), 5.9(5)).
create or replace function public.findings_provider_items()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  director uuid := coalesce(public.first_active_with_role('compliance_manager'), new.owner_id);
  firm text;
  item uuid;
begin
  if new.status = 'kapandi' or new.level = 'gozlem' then
    update public.due_items set state = 'done' where source_table in ('provider_findings', 'provider_overdue') and source_id = new.id and state = 'open';
    return null;
  end if;
  select p.name into firm from public.provider_services s join public.service_providers p on p.id = s.provider_id where s.id = new.provider_service_id;
  if new.delivered_on is null and not exists (select 1 from public.due_items d where d.source_table = 'provider_findings' and d.source_id = new.id and d.kind = 'action' and d.state = 'open') then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('action', format('%s: firmanın teslim aldığını teyit edin (%s)', new.number, firm), 'provider_findings', new.id, director, public.business_day_after(public.istanbul_today(), 3));
  end if;
  if new.level = 'seviye_1' and (tg_op = 'INSERT' or old.level <> 'seviye_1') then
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('provider_decision', format('%s Seviye 1: hizmet alınmıyor, askı kararı verin (%s)', new.number, firm), 'provider_findings', new.id, director, public.istanbul_today())
    returning id into item;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date) values (item, director, 'provider_decision', public.istanbul_today());
  end if;
  return null;
end $$;
create trigger findings_provider_items_insert after insert on public.findings
  for each row when (new.provider_service_id is not null) execute function public.findings_provider_items();
create trigger findings_provider_items_update after update of level, status on public.findings
  for each row when (new.provider_service_id is not null) execute function public.findings_provider_items();

-- Denetim dışı bulgu (ör. F-FO-024 değerlendirmesi): yalnız Direktör.
create or replace function public.add_provider_finding(p_service uuid, p jsonb)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public.provider_service_for_edit(p_service, true);
  return public.insert_provider_finding(p_service, null, null, nullif(p->>'level', '')::public.finding_level, p->>'title', p->>'description');
end $$;

create or replace function public.confirm_finding_delivery(p_finding uuid, p_on date)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
begin
  if not public.has_role('compliance_manager') then
    raise exception 'Teslimi yalnız Emniyet ve Uyumluluk İzleme Direktörü teyit eder' using errcode = '42501';
  end if;
  select * into f from public.findings where id = p_finding and provider_service_id is not null for update;
  if f.id is null or f.level = 'gozlem' or f.status = 'kapandi' or f.delivered_on is not null then
    raise exception 'Teslim teyidi bekleyen sağlayıcı bulgusu yok' using errcode = '23514';
  end if;
  if p_on is null or p_on > public.istanbul_today() or p_on < (f.created_at at time zone 'Europe/Istanbul')::date then
    raise exception 'Teslim tarihi bulgunun açıldığı gün ile bugün arasında olmalı' using errcode = '23514';
  end if;
  update public.findings
     set delivered_on = p_on, notified_at = (p_on + time '12:00') at time zone 'Europe/Istanbul',
         due_date = public.finding_max_due(f.level, p_on), original_due_date = public.finding_max_due(f.level, p_on)
   where id = f.id;
  update public.due_items set state = 'done' where source_table = 'provider_findings' and source_id = f.id and kind = 'action' and state = 'open';
end $$;

-- Sağlayıcının kök neden / düzeltici faaliyet belgesi: sahanın direktörü veya Direktör ekler.
create or replace function public.add_provider_finding_document(p_finding uuid, p_doc jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  f public.findings;
  did uuid;
begin
  select * into f from public.findings where id = p_finding and provider_service_id is not null;
  if f.id is null or f.status = 'kapandi' then
    raise exception 'Belge yalnız açık sağlayıcı bulgusuna eklenir' using errcode = '23514';
  end if;
  perform public.provider_service_for_edit(f.provider_service_id, false);
  -- Önce değişkene alınır: where içinde çağrılsaydı her satır için yeniden çalışırdı.
  did := public.insert_provider_document(f.provider_service_id, 'duzeltici_faaliyet', p_doc);
  update public.provider_documents set finding_id = f.id where id = did;
end $$;

----------------------------------------------------------------------------
-- Etkinlik: Seviye 2'de sahanın değil, aynı hizmetin sonraki planlı denetimi
----------------------------------------------------------------------------

create or replace function public.provider_effectiveness_due(p_level public.finding_level, p_service uuid, p_closed date)
returns date language sql stable security definer set search_path = public, pg_temp as $$
  select case when p_level = 'seviye_1' then (p_closed + interval '3 months')::date
    else least((p_closed + interval '12 months')::date, (select min(a.planned_date) from public.audits a
      where a.provider_service_id = p_service and a.type = 'planli' and a.status <> 'iptal' and a.planned_date > p_closed)) end;
$$;
create or replace function public.effectiveness_provider_due()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.due_date := coalesce((select public.provider_effectiveness_due(f.level, f.provider_service_id, (f.closed_at at time zone 'Europe/Istanbul')::date)
    from public.findings f where f.id = new.finding_id and f.provider_service_id is not null), new.due_date);
  return new;
end $$;
create trigger effectiveness_provider_due before insert on public.finding_effectiveness_checks
  for each row execute function public.effectiveness_provider_due();

create or replace function public.audits_sync_effectiveness()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.finding_effectiveness_checks c set due_date = x.due
    from (select f.id, case when f.provider_service_id is null then public.effectiveness_due(f.level, f.area_id, (f.closed_at at time zone 'Europe/Istanbul')::date)
                       else public.provider_effectiveness_due(f.level, f.provider_service_id, (f.closed_at at time zone 'Europe/Istanbul')::date) end as due
            from public.findings f
           where f.level = 'seviye_2' and f.closed_at is not null and f.area_id = new.area_id and f.provider_service_id is not distinct from new.provider_service_id) x
   where x.id = c.finding_id and c.result is null and c.due_date is distinct from x.due;
  return null;
end $$;

----------------------------------------------------------------------------
-- Yükseltme ve sorumlu müdür bildirimi sağlayıcı bulgusunda çalışmaz (K6, K10)
----------------------------------------------------------------------------

create or replace view public.findings_to_escalate with (security_invoker = true) as
select f.id, f.number, f.title, f.owner_id, f.due_date
  from public.findings f
 where f.level = 'seviye_2' and f.status <> 'kapandi' and f.source <> 'otorite_denetimi' and f.provider_service_id is null
   and f.escalated_at is null and f.due_date < public.istanbul_today()
   and not exists (select 1 from public.audits a where a.id = f.audit_id and a.type = 'tedarikci');

create or replace function public.is_provider_due_item(p_item uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.due_items d where d.id = p_item and (
    d.source_table like 'provider\_%'
    or (d.source_table = 'findings' and exists (select 1 from public.findings f where f.id = d.source_id and f.provider_service_id is not null))
    or (d.source_table = 'audits' and exists (select 1 from public.audits a where a.id = d.source_id and a.provider_service_id is not null))
    or (d.source_table = 'finding_effectiveness_checks' and exists (select 1 from public.finding_effectiveness_checks c join public.findings f on f.id = c.finding_id
          where c.id = d.source_id and f.provider_service_id is not null))));
$$;

-- Uzun fonksiyonların tek satırı değişir; beklenen metin yoksa migrasyon durur.
create or replace function pg_temp.patch(p_fn regprocedure, p_old text, p_new text) returns void language plpgsql as $$
declare
  src text := pg_get_functiondef(p_fn);
begin
  if (length(src) - length(replace(src, p_old, ''))) / length(p_old) <> 1 then
    raise exception '% beklenen metni tam bir kez içermiyor: %', p_fn, p_old;
  end if;
  execute replace(src, p_old, p_new);
end $$;
do $do$
begin
  perform pg_temp.patch('public.escalate_overdue_findings()', $$where f.status <> 'kapandi' and$$, $$where f.provider_service_id is null and f.status <> 'kapandi' and$$);
  perform pg_temp.patch('public.run_finding_rules()', $$where f.level = 'seviye_1' and$$, $$where f.provider_service_id is null and f.level = 'seviye_1' and$$);
  perform pg_temp.patch('public.scan_due_items()', $$c.source_table not like 'provider\_%'$$, $$not public.is_provider_due_item(c.id)$$);
  -- Etkisiz bulunan sağlayıcı bulgusunun yeni NCR'ı da sağlayıcı bulgusudur.
  perform pg_temp.patch('public.record_effectiveness(uuid, boolean, text, public.finding_level)', $$insert into public.findings (source, area_id,$$, $$insert into public.findings (provider_service_id, source, area_id,$$);
  perform pg_temp.patch('public.record_effectiveness(uuid, boolean, text, public.finding_level)', $$values ('uygunsuzluk_raporu', f.area_id,$$,
    $$values (f.provider_service_id, (case when f.provider_service_id is null then 'uygunsuzluk_raporu' else 'hizmet_saglayici' end)::public.finding_source, f.area_id,$$);
  -- Açık Seviye 1 bulgu, düzeltme yapılana kadar hizmeti durdurur (5.9(5)).
  perform pg_temp.patch('public.provider_service_blocks(uuid)', $$select 'sozlesme_onayi' as b from s$$,
    $$select 'seviye_1:' || f.id as b from public.findings f where f.provider_service_id = p_service and f.level = 'seviye_1' and f.status <> 'kapandi'
    union all
    select 'sozlesme_onayi' from s$$);
  perform pg_temp.patch('public.due_items_finding_guard()', $$in ('provider_approvals', 'provider_status_events')$$,
    $$in ('provider_approvals', 'provider_status_events', 'provider_findings', 'provider_audits', 'provider_overdue')$$);
end $do$;

-- Direktör'ün statü kararı, o hizmetin bekleyen Seviye 1 ve gecikme işlerini kapatır.
create or replace function public.provider_decision_closes_items()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.due_items d set state = 'done' from public.findings f
   where f.id = d.source_id and f.provider_service_id = new.service_id and d.state = 'open' and d.kind = 'provider_decision'
     and d.source_table in ('provider_findings', 'provider_overdue');
  return null;
end $$;
create trigger provider_decision_closes_items after insert on public.provider_status_events
  for each row when (new.decided_as = 'direktor') execute function public.provider_decision_closes_items();

-- Süresi geçen bulgu ve günü geçen denetim Direktör'e bir kez iş olur; süre veya tarih değişirse yeniden değerlendirilir.
create or replace function public.sync_provider_overdue_items()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  today date := public.istanbul_today();
  director uuid := public.first_active_with_role('compliance_manager');
begin
  update public.due_items d set state = 'done' where d.source_table = 'provider_overdue' and d.state = 'open'
    and not exists (select 1 from public.findings f where f.id = d.source_id and f.status <> 'kapandi' and f.due_date < today)
    and not exists (select 1 from public.audits a where a.id = d.source_id and a.status = 'planlandi' and a.planned_date < today);
  if director is null then return; end if;
  insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
  select 'provider_decision', x.title, 'provider_overdue', x.id, director, today from (
    select f.id, f.due_date as ref, format('%s süresi geçti: koşullu devam veya askı kararı verin (%s)', f.number, p.name) as title
      from public.findings f join public.provider_services s on s.id = f.provider_service_id join public.service_providers p on p.id = s.provider_id
     where f.status <> 'kapandi' and f.level <> 'gozlem' and f.due_date < today
    union all
    select a.id, a.planned_date, format('%s planlandığı gün yapılmadı: tarihi değiştirin (%s)', a.number, a.title)
      from public.audits a where a.provider_service_id is not null and a.status = 'planlandi' and a.planned_date < today) x
   where not exists (select 1 from public.due_items d where d.source_table = 'provider_overdue' and d.source_id = x.id and d.due_date > x.ref);
end $$;

-- 24 ay mevzuat sınırıdır: aşılınca sorumlu müdüre bir kez bildirilir, statü değişmez (tasarım Bölüm 7, K4).
-- Son tarih uzatılmamışsa 12. aydır; sınır ondan 12 ay sonradır.
create or replace function public.notify_provider_interval_limit()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  manager uuid := public.first_active_with_role('accountable_manager');
  r record;
  item uuid;
begin
  if manager is null then return; end if;
  for r in
    select x.* from (
      select s.id, p.name, s.scope, (public.provider_audit_due(s.id) + case when s.interval_audit_id is null then interval '12 months' else interval '0' end)::date as limit_on
        from public.provider_services s join public.service_providers p on p.id = s.provider_id) x
     where x.limit_on < public.istanbul_today()
       and not exists (select 1 from public.due_items d where d.source_table = 'provider_services' and d.source_id = x.id
                         and d.title like 'Mevzuat sınırı aşıldı:%' and d.due_date > x.limit_on)
  loop
    insert into public.due_items (kind, title, source_table, source_id, owner_id, due_date)
    values ('action', format('Mevzuat sınırı aşıldı: %s (%s) %s tarihine kadar denetlenmeliydi', r.name, r.scope, to_char(r.limit_on, 'DD.MM.YYYY')),
            'provider_services', r.id, manager, public.istanbul_today() + 7) returning id into item;
    insert into public.notifications (due_item_id, recipient_id, reason, for_date) values (item, manager, 'provider_decision', public.istanbul_today());
  end loop;
end $$;
do $do$
begin
  perform pg_temp.patch('public.run_provider_rules()', $$perform public.sync_provider_approval_items();$$,
    $$perform public.sync_provider_approval_items();
  perform public.sync_provider_overdue_items();
  perform public.notify_provider_interval_limit();$$);
end $do$;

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
  fu.number as follow_up_number,
  f.provider_service_id, f.delivered_on,
  (f.provider_service_id is not null and f.delivered_on is null and f.level <> 'gozlem' and f.status <> 'kapandi') as awaiting_delivery,
  sv.provider_id, sp.name as provider_name, f.related_finding_id, rl.number as related_number
from public.findings f
join public.audit_areas a on a.id = f.area_id
join public.profiles o on o.id = f.owner_id
left join public.requirements q on q.id = f.requirement_id
left join public.regulation_revisions rv on rv.id = q.revision_id
left join public.regulations rf on rf.id = rv.regulation_id
left join public.findings rp on rp.id = f.repeat_of_id
left join public.audits au on au.id = f.audit_id
left join public.finding_effectiveness_checks ec on ec.finding_id = f.id
left join public.findings fu on fu.id = ec.follow_up_id
left join public.provider_services sv on sv.id = f.provider_service_id
left join public.service_providers sp on sp.id = sv.provider_id
left join public.findings rl on rl.id = f.related_finding_id;

do $$
declare
  fn text;
begin
  foreach fn in array array['add_provider_finding(uuid, jsonb)', 'confirm_finding_delivery(uuid, date)', 'add_provider_finding_document(uuid, jsonb)'] loop
    execute format('revoke execute on function public.%s from public, anon, service_role', fn);
    execute format('grant execute on function public.%s to authenticated', fn);
  end loop;
  foreach fn in array array['findings_before_insert_provider()', 'insert_provider_finding(uuid, uuid, uuid, public.finding_level, text, text)', 'findings_provider_items()',
      'provider_effectiveness_due(public.finding_level, uuid, date)', 'effectiveness_provider_due()', 'is_provider_due_item(uuid)', 'provider_decision_closes_items()',
      'sync_provider_overdue_items()', 'notify_provider_interval_limit()'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated, service_role', fn);
  end loop;
end $$;
