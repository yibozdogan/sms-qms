-- Sağlayıcı denetimi için yeni enum değerleri (aynı işlemde kullanılamadıkları için ayrı dosyadadır).
alter type public.checklist_result add value if not exists 'sorulmadi';
alter type public.finding_source add value if not exists 'hizmet_saglayici';
-- Denetim bitti, rapor yazılıyor / rapor Direktör'ün onayında.
alter type public.audit_status add value if not exists 'tamamlandi' after 'yurutuluyor';
alter type public.audit_status add value if not exists 'onay_bekliyor' after 'tamamlandi';
alter type public.provider_document_type add value if not exists 'f_qm_012';
alter type public.provider_document_type add value if not exists 'duzeltici_faaliyet';
