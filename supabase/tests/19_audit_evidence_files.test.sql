begin;
select plan(13);
set local timezone = 'Europe/Istanbul';

insert into auth.users (id, email) values
  ('a1900000-0000-0000-0000-000000000001', 'cm@kanit.test'),
  ('a1900000-0000-0000-0000-000000000002', 'denetci@kanit.test'),
  ('a1900000-0000-0000-0000-000000000003', 'sorumlu@kanit.test'),
  ('a1900000-0000-0000-0000-000000000004', 'diger@kanit.test');
update public.profiles set active = true where id::text like 'a1900000-%';
insert into public.user_roles (user_id, role) values
  ('a1900000-0000-0000-0000-000000000001', 'compliance_manager'),
  ('a1900000-0000-0000-0000-000000000002', 'staff'),
  ('a1900000-0000-0000-0000-000000000003', 'post_holder'),
  ('a1900000-0000-0000-0000-000000000004', 'staff');

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"a1900000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
insert into public.audit_areas (id, code, name, manager_id) values
  ('f1900000-0000-0000-0000-000000000001', 'KNT', 'Kanıt sahası', 'a1900000-0000-0000-0000-000000000003');
insert into public.auditor_authorizations (auditor_id, area_id) values
  ('a1900000-0000-0000-0000-000000000002', 'f1900000-0000-0000-0000-000000000001');
insert into public.checklist_templates (id, area_id, title) values
  ('f1910000-0000-0000-0000-000000000001', 'f1900000-0000-0000-0000-000000000001', 'Form');
insert into public.checklist_template_items (template_id, sort_order, question) values
  ('f1910000-0000-0000-0000-000000000001', 1, 'Politika imzalı mı?');
insert into public.audits (id, area_id, type, title, planned_date, lead_auditor_id) values
  ('f1920000-0000-0000-0000-000000000001', 'f1900000-0000-0000-0000-000000000001', 'plansiz', 'Kanıt', public.istanbul_today() + 3, 'a1900000-0000-0000-0000-000000000002');

reset role;
create temp table t_item as select id from public.audit_checklist_items where false;
grant all on t_item to authenticated;
set local role authenticated;

select set_config('request.jwt.claims', '{"sub":"a1900000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
select public.start_audit('f1920000-0000-0000-0000-000000000001');
insert into t_item select id from public.audit_checklist_items where audit_id = 'f1920000-0000-0000-0000-000000000001';

select ok(public.can_add_evidence((select id from t_item)), 'baş denetçi yürütülen denetime kanıt ekleyebilir');
select is(public.evidence_path_item('f1920000-0000-0000-0000-000000000001/' || (select id from t_item) || '/abc-foto.jpg'),
  (select id from t_item), 'yol satıra çözülür');
select is(public.evidence_path_item('bozuk/yol.jpg'), null, 'bozuk yol NULL döner, hata vermez');
select is(public.evidence_path_item('f1920000-0000-0000-0000-000000000009/' || (select id from t_item) || '/x.jpg'), null,
  'başka denetimin yolu satıra çözülmez');

select lives_ok($$ insert into storage.objects (bucket_id, name)
  select 'audit-evidence', 'f1920000-0000-0000-0000-000000000001/' || id || '/abc-foto.jpg' from t_item $$,
  'baş denetçi kanıt dosyasını yükler');
select throws_ok($$ insert into storage.objects (bucket_id, name)
  select 'audit-evidence', 'f1920000-0000-0000-0000-000000000009/' || id || '/x.jpg' from t_item $$,
  '42501', null, 'satıra ait olmayan yola yüklenemez');
select throws_ok($$ insert into public.audit_evidence_files (item_id, storage_path, file_name)
  select id, 'f1920000-0000-0000-0000-000000000001/' || id || '/yok.jpg', 'yok.jpg' from t_item $$,
  '23514', 'Kanıt dosyası yüklenmemiş', 'yüklenmemiş dosya kaydedilemez');
select lives_ok($$ insert into public.audit_evidence_files (item_id, storage_path, file_name, size_bytes, content_type, uploaded_by)
  select id, 'f1920000-0000-0000-0000-000000000001/' || id || '/abc-foto.jpg', 'foto.jpg', 1024, 'image/jpeg', 'a1900000-0000-0000-0000-000000000004' from t_item $$,
  'yüklenen dosya satıra kaydedilir');
select is((select uploaded_by from public.audit_evidence_files), 'a1900000-0000-0000-0000-000000000002'::uuid, 'yükleyen sunucuda atanır');
select throws_ok($$ delete from public.audit_evidence_files $$, '42501', null, 'kanıt kaydı silinemez');

select set_config('request.jwt.claims', '{"sub":"a1900000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from storage.objects where bucket_id = 'audit-evidence'), 1, 'saha sorumlusu kanıt dosyasını görür');
select set_config('request.jwt.claims', '{"sub":"a1900000-0000-0000-0000-000000000004","role":"authenticated","aal":"aal2"}', true);
select is((select count(*)::int from public.audit_evidence_files), 0, 'ilgisiz personel kanıt kaydını görmez');
select is((select count(*)::int from storage.objects where bucket_id = 'audit-evidence'), 0, 'ilgisiz personel kanıt dosyasını görmez');

select * from finish();
rollback;
