begin;
select plan(24);
set local timezone = 'Europe/Istanbul';
insert into auth.users (id, email) values
  ('c5000000-0000-0000-0000-000000000001', 'dir@sag.test'), ('c5000000-0000-0000-0000-000000000002', 'sm@sag.test'),
  ('c5000000-0000-0000-0000-000000000003', 'cam@sag.test'), ('c5000000-0000-0000-0000-000000000004', 'yer@sag.test'), ('c5000000-0000-0000-0000-000000000005', 'personel@sag.test');
update public.profiles set active = true where id::text like 'c5000000-%';
insert into public.user_roles (user_id, role) values
  ('c5000000-0000-0000-0000-000000000001', 'compliance_manager'), ('c5000000-0000-0000-0000-000000000002', 'accountable_manager'),
  ('c5000000-0000-0000-0000-000000000003', 'post_holder'), ('c5000000-0000-0000-0000-000000000004', 'post_holder'), ('c5000000-0000-0000-0000-000000000005', 'staff');
create function pg_temp.kim(n integer) returns void language sql as $$
  select set_config('request.jwt.claims', format('{"sub":"c5000000-0000-0000-0000-00000000000%s","role":"authenticated","aal":"aal2"}', n), true) $$;
create function pg_temp.svc(p_name text) returns uuid language sql security definer as $$
  select s.id from public.provider_services s join public.service_providers p on p.id = s.provider_id where p.name = p_name order by s.created_at desc limit 1 $$;
-- Yüklenmiş dosya taklidi: depo satırı ve fonksiyonlara verilen belge bilgisi.
create function pg_temp.dosya(p_name text, p_file text) returns jsonb language plpgsql security definer as $$
declare path text := (select s.provider_id from public.provider_services s where s.id = pg_temp.svc(p_name)) || '/' || p_file;
begin
  insert into storage.objects (bucket_id, name, metadata) values ('provider-documents', path, '{"size": 10, "mimetype": "application/pdf"}');
  return jsonb_build_object('path', path, 'name', p_file);
end $$;

do $$ declare f regprocedure; begin for f in select oid::regprocedure from pg_proc where pronamespace = pg_my_temp_schema() loop execute format('grant execute on function %s to authenticated', f); end loop; end $$;

set local role authenticated;
select pg_temp.kim(4);
select throws_ok($$ select public.setup_provider_areas('{}') $$, '42501', null, 'sahaları yalnız Direktör tanımlar');
select pg_temp.kim(1);
select throws_ok($$ select public.setup_provider_areas('{"HS-MRO":"c5000000-0000-0000-0000-000000000003"}') $$, '23514', null, 'dört sahanın da sorumlusu gerekir');
select lives_ok($$ select public.setup_provider_areas('{"HS-MRO":"c5000000-0000-0000-0000-000000000003","HS-EGT":"c5000000-0000-0000-0000-000000000003","HS-YER":"c5000000-0000-0000-0000-000000000004","HS-DSP":"c5000000-0000-0000-0000-000000000004"}') $$, 'sahalar tanımlanır');
select is((select count(*)::int from public.audit_area_status where code like 'HS-%'), 0, 'sağlayıcı sahası iç denetim aralığı tablosunda görünmez');

select pg_temp.kim(3);
select lives_ok($$ select public.add_provider_service('{"name":"Test Bakım","country":"Türkiye","city":"İstanbul","service_type":"bakim","scope":"Hat bakımı","approval_state":"otorite_onayli"}') $$, 'saha direktörü kendi sahasına aday bildirir');
select throws_ok($$ select public.add_provider_service('{"name":"Test Yer","country":"Türkiye","city":"İzmir","service_type":"fbo","station":"LTBJ","tier":2,"scope":"FBO","approval_state":"otorite_onayli"}') $$, '42501', null, 'başka sahaya kayıt açamaz');
select throws_ok($$ select public.add_provider_service('{"name":"test bakım","country":"türkiye","city":"Ankara","service_type":"bakim","scope":"x","approval_state":"otorite_onayli"}') $$, '23514', 'Bu firma zaten kayıtlı; hizmeti mevcut kayda ekleyin', 'aynı firma ikinci kez açılmaz');
select pg_temp.kim(1);
select throws_ok($$ select public.add_provider_service('{"name":"Test Yer","country":"Türkiye","city":"İzmir","service_type":"fbo","tier":2,"scope":"FBO","approval_state":"otorite_onayli"}') $$, '23514', null, 'FBO için istasyon zorunlu');
select lives_ok($$ select public.add_provider_service('{"name":"Test Yer","country":"Türkiye","city":"İzmir","service_type":"fbo","station":"LTBJ","tier":2,"scope":"FBO","approval_state":"otorite_onayli"}') $$, 'Direktör her sahaya kayıt açar');

select throws_ok($$ select public.add_provider_approval(pg_temp.svc('Test Bakım'), '{"name":"Part-145","authority":"EASA","number":"1","indefinite":true}', '{"path":"yok","name":"a.pdf"}') $$, '23514', null, 'yüklenmemiş dosyayla onay kaydedilmez');
select throws_ok($$ select public.add_provider_approval(pg_temp.svc('Test Bakım'), '{"name":"Part-145","authority":"EASA","number":"1","indefinite":true}', pg_temp.dosya('Test Yer', 'x.pdf')) $$, '23514', null, 'başka firmanın dosyası kullanılamaz');
select throws_ok($$ select public.add_provider_approval(pg_temp.svc('Test Bakım'), '{"name":"Part-145","authority":"EASA","number":"1"}', pg_temp.dosya('Test Bakım', 'x.pdf')) $$, '23514', null, 'tarih veya süresiz seçimi zorunlu');
select lives_ok($$ select public.add_provider_approval(pg_temp.svc('Test Bakım'), jsonb_build_object('name', 'Part-145', 'authority', 'EASA', 'number', '1', 'valid_until', public.istanbul_today() + 40), pg_temp.dosya('Test Bakım', 'onay1.pdf')) $$, 'onay belgesiyle kaydedilir');
select throws_ok($$ select public.add_provider_approval(pg_temp.svc('Test Bakım'), jsonb_build_object('name', 'SHT-145', 'authority', 'SHGM', 'number', '2', 'indefinite', true, 'replaces_id', (select id from public.provider_approvals)), pg_temp.dosya('Test Bakım', 'onay2.pdf')) $$, '23514', null, 'farklı otoritenin onayı yerine geçmez');
select throws_ok($$ select public.void_provider_document((select document_id from public.provider_approvals), 'Yanlış') $$, '23514', null, 'güncel onayın belgesi hatalı işaretlenemez');
select lives_ok($$ select public.add_provider_approval(pg_temp.svc('Test Bakım'), jsonb_build_object('name', 'Part-145', 'authority', 'EASA', 'number', '1', 'valid_until', public.istanbul_today() + 400, 'replaces_id', (select id from public.provider_approvals)), pg_temp.dosya('Test Bakım', 'onay3.pdf')) $$, 'onay yenilenir');
select results_eq($$ select file_name, state::text from public.provider_documents order by file_name $$, $$ values ('onay1.pdf', 'eski'), ('onay3.pdf', 'guncel') $$, 'önceki belge eski sürüm olur, başarısız denemeler kayıt bırakmaz');
select throws_ok($$ insert into public.provider_services (provider_id) values (null) $$, '42501', null, 'tabloya doğrudan yazılamaz');

select pg_temp.kim(4);
select results_eq($$ select name from public.service_providers $$, $$ values ('Test Yer') $$, 'saha direktörü yalnız kendi sahasının firmasını görür');
select is((select count(*)::int from public.provider_documents), 0, 'başka sahanın belgesi görünmez');
select pg_temp.kim(5);
select is((select count(*)::int from public.provider_services), 0, 'diğer personel kayıtları göremez');
select throws_ok($$ insert into public.public_holidays (day, name) values ('2027-03-10', 'x') $$, '42501', null, 'tatili yalnız Direktör ekler');

reset role;
select is(public.business_day_after('2027-04-22', 1), '2027-04-26'::date, 'resmî tatil ve hafta sonu atlanır');
select is(public.business_day_after('2027-02-26', 10), '2027-03-12'::date, 'onuncu iş günü');
select * from finish();
rollback;
