// Kanıt dosyası yolu ve sınırları (Storage kovası: audit-evidence).
export const EVIDENCE_BUCKET = "audit-evidence";
export const EVIDENCE_MAX_BYTES = 20 * 1024 * 1024;
export const EVIDENCE_ACCEPT = "image/jpeg,image/png,image/heic,image/webp,application/pdf,.doc,.docx,.xls,.xlsx,.txt";

/** Storage anahtarı için güvenli dosya adı: Türkçe harfler sadeleşir, boşluk ve özel karakterler tireye döner. */
export function safeFileName(name: string): string {
  const map: Record<string, string> = { ç: "c", ğ: "g", ı: "i", ö: "o", ş: "s", ü: "u", Ç: "C", Ğ: "G", İ: "I", Ö: "O", Ş: "S", Ü: "U" };
  const base = name.replace(/[çğıöşüÇĞİÖŞÜ]/g, (c) => map[c] ?? c).normalize("NFKD").replace(/[^\w.-]+/g, "-").replace(/-+/g, "-").replace(/^[-.]+|-+$/g, "");
  return (base || "dosya").slice(-100);
}

export function evidencePath(auditId: string, itemId: string, fileName: string, random: string): string {
  return `${auditId}/${itemId}/${random}-${safeFileName(fileName)}`;
}

export function formatBytes(n: number | null): string {
  if (n == null) return "";
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${Math.round(n / 1024)} KB`;
  return `${(n / 1024 / 1024).toFixed(1)} MB`;
}
