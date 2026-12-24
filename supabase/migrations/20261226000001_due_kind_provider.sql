-- Onay belgesi takibi ve sorumlu müdürün operasyon kararı için vadeli iş türleri (enum değeri ayrı işlem ister).
alter type public.due_kind add value if not exists 'provider_approval';
alter type public.due_kind add value if not exists 'provider_decision';
