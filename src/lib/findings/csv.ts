import { DUE_STATUS_LABEL, EFFECTIVENESS_LABEL, LEVEL_LABEL, SOURCE_LABEL, STATUS_LABEL, type Source } from "./labels";
import type { FindingRow } from "./query";

// Türkçe Excel ';' ayırıcı ve UTF-8 BOM ile açar; tarih ve metinler olduğu gibi yazılır.
const SEP = ";";

function cell(v: string | number | boolean | null | undefined): string {
  if (v === null || v === undefined) return "";
  const s = String(v);
  // Formül enjeksiyonunu engelle (=, +, -, @ ile başlayan hücreler metin olarak kalır).
  const safe = /^[=+\-@\t\r]/.test(s) ? `'${s}` : s;
  return /[";\n\r]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
}

const date = (d: string | null) => (d ? d.slice(0, 10).split("-").reverse().join(".") : "");
/** Zaman damgası İstanbul takvim gününe çevrilir (UTC'de gece yarısına yakın kayıtlar bir gün kaymasın). */
const day = (ts: string | null) =>
  ts ? date(new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul" }).format(new Date(ts))) : "";

const HEADER = ["No", "Seviye", "Durum", "Vade durumu", "Vade", "İlk vade", "Başlık", "Açıklama", "Saha", "Mevzuat", "Madde",
  "Kaynak", "Denetim", "Sorumlu", "Tebliğ", "Kapanış", "Tekrar eden (önceki)",
  "Seviye 1'e yükselme", "Etkinlik değerlendirme tarihi", "Etkinlik sonucu", "Yeni bulgu (etkisiz)"];

export function findingsCsv(rows: FindingRow[]): string {
  const lines = [HEADER.map(cell).join(SEP)];
  for (const r of rows) {
    lines.push([
      r.number, LEVEL_LABEL[r.level], STATUS_LABEL[r.status], DUE_STATUS_LABEL[r.due_status], date(r.due_date), date(r.original_due_date),
      r.title, r.description, r.area_code, r.regulation_code, r.requirement_ref, SOURCE_LABEL[r.source as Source] ?? r.source,
      r.audit_number, r.owner_name, day(r.notified_at), day(r.closed_at), r.repeat_of_number,
      day(r.escalated_at), date(r.effectiveness_due_on), r.effectiveness_result ? EFFECTIVENESS_LABEL[r.effectiveness_result] : "", r.follow_up_number,
    ].map(cell).join(SEP));
  }
  return "\uFEFF" + lines.join("\r\n") + "\r\n";
}
