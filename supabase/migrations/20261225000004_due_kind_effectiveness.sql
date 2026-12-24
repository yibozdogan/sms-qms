-- Kapanan bulgunun etkinlik değerlendirmesi için vadeli iş türü. Yeni enum değeri eklendiği işlemde
-- kullanılamadığından ayrı migrasyondadır.
alter type public.due_kind add value if not exists 'effectiveness';
