import { safeFileName } from "@/lib/audits/evidence";

export const PROVIDER_BUCKET = "provider-documents";

/** Belge yolu: <sağlayıcı id>/<rastgele>-<dosya adı>; ilk bölüm veritabanında yetki için okunur. */
export function providerDocumentPath(providerId: string, fileName: string, random: string): string {
  return `${providerId}/${random}-${safeFileName(fileName)}`;
}

export type DocumentInput = { path: string; name: string; revision: string; document_date: string; valid_until: string };

/** ProviderForm'un yüklediği dosyanın bilgisini formdan okur; dosya seçilmemişse null. */
export function documentFrom(form: FormData, key: string): DocumentInput | null {
  const text = (k: string) => { const v = form.get(k); return typeof v === "string" ? v.trim() : ""; };
  const path = text(`${key}_path`);
  if (!path) return null;
  return { path, name: text(`${key}_name`), revision: text(`${key}_revision`), document_date: text(`${key}_date`), valid_until: text(`${key}_valid_until`) };
}
