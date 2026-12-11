// Veritabanı tetikleyicilerimizin mesajları Türkçedir ve kullanıcıya gösterilebilir.
// Postgres'in kendi İngilizce mesajları (RLS, yetki, kısıt) teknik ayrıntı içerdiği için gizlenir.
const BUSINESS_CODES = new Set(["23514", "42501", "P0001"]);
const SYSTEM_MESSAGE = /^(new row|permission denied|null value|duplicate key|update or delete|insert or update)/i;

export function userMessage(error: { code?: string; message: string } | null, fallback: string): string {
  if (!error || !error.code || !BUSINESS_CODES.has(error.code)) return fallback;
  if (SYSTEM_MESSAGE.test(error.message)) return fallback;
  return error.message;
}
