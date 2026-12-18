-- Denetim planındaki her denetim için baş denetçiye vadeli iş (Compliance Monitoring PR 2).
alter type public.due_kind add value if not exists 'audit';
