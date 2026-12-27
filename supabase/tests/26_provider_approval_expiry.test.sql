begin;
select plan(18);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c5000000-0000-0000-0000-000000000001', 'dir@sag.test'), ('c5000000-0000-0000-0000-000000000002', 'sm@sag.test'), ('c5000000-0000-0000-0000-000000000003', 'cam@sag.test');
delete from public.user_roles;
update public.profiles set active = true where id::text like 'c5000000-%';
insert into public.user_roles (user_id, role) values ('c5000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c5000000-0000-0000-0000-000000000002', 'accountable_manager');
select set_config('request.jwt.claims', '{"sub":"c5000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
create function pg_temp.svc() returns uuid language sql security definer as $$ select id from public.provider_services where scope = 'Süre testi' $$;
create function pg_temp.dosya() returns jsonb language plpgsql security definer as $$
declare path text := (select provider_id from public.provider_services where id = pg_temp.svc()) || '/' || gen_random_uuid() || '.pdf';
begin
  insert into storage.objects (bucket_id, name, metadata) values ('provider-documents', path, '{"size": 10, "mimetype": "application/pdf"}');
  return jsonb_build_object('path', path, 'name', 'belge.pdf');
end $$;
create function pg_temp.onay() returns uuid language sql security definer as $$
  select a.id from public.provider_approvals a where a.service_id = pg_temp.svc() and a.required and not exists (select 1 from public.provider_approvals n where n.replaces_id = a.id) $$;
create function pg_temp.nedenler(p_reason text) returns bigint language sql security definer as $$
  select count(*) from public.notifications n join public.due_items d on d.id = n.due_item_id where d.source_id = pg_temp.onay() and n.reason = p_reason $$;

do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;

-- Ekran kararı decide_provider_suggestion ile verir; bu dosya altındaki kuralı doğrudan dener.
grant execute on function public.decide_provider_status(uuid, jsonb, jsonb) to authenticated;
set local role authenticated;
select public.setup_provider_areas('{"HS-MRO":"c5000000-0000-0000-0000-000000000003","HS-EGT":"c5000000-0000-0000-0000-000000000003","HS-YER":"c5000000-0000-0000-0000-000000000003","HS-DSP":"c5000000-0000-0000-0000-000000000003"}');
select public.add_provider_service('{"name":"Süre","country":"TR","city":"İstanbul","service_type":"simulator","scope":"Süre testi","approval_state":"otorite_onayli"}');
select public.add_provider_approval(pg_temp.svc(), jsonb_build_object('name', 'FSTD', 'authority', 'EASA', 'number', '1', 'valid_until', public.istanbul_today() + 90), pg_temp.dosya());
select public.add_provider_approval(pg_temp.svc(), jsonb_build_object('name', 'Üyelik', 'authority', 'Birlik', 'number', '9', 'required', false, 'valid_until', public.istanbul_today()), pg_temp.dosya());
select public.decide_provider_status(pg_temp.svc(), jsonb_build_object('status', 'kosullu', 'note', 'x', 'method', 'yazili', 'evaluated_on', public.istanbul_today()), pg_temp.dosya());
select throws_ok($$ select public.run_provider_rules() $$, '42501', null, 'kullanıcı günlük kuralı çalıştıramaz');
reset role;
select results_eq($$ select owner_id, due_date from public.due_items where source_id = pg_temp.onay() and state = 'open' order by 1 $$,
  $$ values ('c5000000-0000-0000-0000-000000000001'::uuid, public.istanbul_today() + 90), ('c5000000-0000-0000-0000-000000000003'::uuid, public.istanbul_today() + 90) $$, 'Direktör ve saha direktörüne iş açılır');
select public.run_provider_rules();
select is(pg_temp.nedenler('approval_90'), 2::bigint, '90 gün kala hatırlatılır');
select is(public.run_provider_rules(), 0, 'ikinci çalışma yeni bildirim üretmez');
update public.provider_approvals set valid_until = public.istanbul_today() + 55 where id = pg_temp.onay();
select public.run_provider_rules();
select is(pg_temp.nedenler('approval_60'), 2::bigint, 'kaçan gün sonraki çalışmada tamamlanır');
update public.provider_approvals set valid_until = public.istanbul_today() where id = pg_temp.onay();
select is(public.provider_service_listed(pg_temp.svc()), true, 'son gün hizmet sürer');

update public.provider_approvals set valid_until = public.istanbul_today() - 1 where id = pg_temp.onay();
select public.run_provider_rules();
select is(public.provider_service_listed(pg_temp.svc()), false, 'süre dolunca listeden düşer');
select is((select status::text from public.provider_services where id = pg_temp.svc()), 'kosullu', 'statü değişmez');
select is((select min(due_date) from public.due_items where source_id = pg_temp.onay() and state = 'open'), public.business_day_after(public.istanbul_today() - 1, 10), 'belge için 10 iş günü tanınır');
select is(pg_temp.nedenler('approval_expired'), 2::bigint, 'sürenin dolduğu bildirilir');

set local role authenticated;
select throws_ok($$ select public.check_provider_approval(pg_temp.onay(), 'yazisma', false, null, pg_temp.dosya()) $$, '23514', null, 'geçersiz sonucu gerekçe ister');
select public.check_provider_approval(pg_temp.onay(), 'otorite_sitesi', true, null, pg_temp.dosya());
select is(public.provider_service_listed(pg_temp.svc()), true, 'geçerlilik teyit edilince listeye döner');
reset role;
select public.run_provider_rules();
select is((select count(*)::int from public.due_items where source_id = pg_temp.onay() and state = 'open'), 2, 'teyit belge bekleme süresini kapatmaz');
update public.due_items set due_date = public.istanbul_today() - 1 where source_id = pg_temp.onay();
select public.scan_due_items();
select is(pg_temp.nedenler('escalation'), 0::bigint, 'geciken belge sorumlu müdüre taşınmaz (K10)');
select is(pg_temp.nedenler('overdue'), 2::bigint, 'gecikme iş sahiplerine bildirilir');
set local role authenticated;
select public.check_provider_approval(pg_temp.onay(), 'yazisma', false, 'İptal edilmiş', pg_temp.dosya());
select is(public.provider_service_listed(pg_temp.svc()), false, 'geçersiz çıkan onay listeden düşürür');
create temporary table eski as select pg_temp.onay() as id;
select public.add_provider_approval(pg_temp.svc(), jsonb_build_object('name', 'FSTD', 'authority', 'EASA', 'number', '1', 'valid_until', public.istanbul_today() + 365, 'replaces_id', pg_temp.onay()), pg_temp.dosya());
select is(public.provider_service_listed(pg_temp.svc()), true, 'yeni belgeyle listeye döner');
reset role;
select is((select count(*)::int from public.due_items d join eski e on e.id = d.source_id where d.state = 'open'), 0, 'önceki belge işi kapanır');
select * from finish();
rollback;
