import { formatDate } from "@/lib/format";
import { toCsv } from "@/lib/csv";
import { APPROVAL_STATE_LABEL, METHOD_LABEL, SERVICE_TYPE_LABEL, TIER_LABEL, blockText, statusLabel, type RegisterRow } from "./labels";

/** F-QM-010 sütunları, formdaki sırayla. */
export const F_QM_010_COLUMNS = [
  "Sıra No", "Hizmet Sağlayıcı", "Ülke / Şehir", "İstasyon (ICAO)", "Hizmet Türü", "Hizmet Kapsamı", "Sözleşmeyi Yürüten Direktörlük",
  "Onay Durumu", "Onay / Ruhsat ve Veren Otorite", "Onay / Ruhsat No", "Onay Geçerlilik Tarihi", "Kademe", "Statü", "Statü Tarihi",
  "Statü Gerekçesi", "Sözleşme / İç Onay", "Sözleşme Bitiş Tarihi", "Hizmet Başlangıç Tarihi", "Rapora Dayanılıyor (Md. 9(5))",
  "Esas Alınan Rapor", "Son Değerlendirme Tarihi", "Son Değerlendirme Yöntemi", "Son Rapor No", "Açık Bulgular (NCR No)",
  "Sonraki Değerlendirme Tarihi", "Açıklama",
] as const;

const DIRECTORATE: Record<string, string> = {
  "HS-MRO": "Sürekli Uçuşa Elverişlilik", "HS-EGT": "Eğitim", "HS-YER": "Yer İşletme ve Güvenlik", "HS-DSP": "Uçuş İşletme",
};
const date = (d: string | null) => (d ? formatDate(d) : "");

/**
 * Formun satırları: listeye en az bir kez girmiş veya Kullanılmaz kaydedilmiş hizmetler; adaylar formda yer almaz.
 * openFindings: açık NCR numaraları; Paket 3 bulguları sağlayıcıya bağlayana kadar boştur.
 */
export function fqm010Rows(rows: RegisterRow[], openFindings: Record<string, string[]> = {}): string[][] {
  return rows.filter((r) => r.status !== null).map((r, i) => {
    const many = r.approvals.length > 1;
    const notes = [
      ...r.approvals.filter((a) => !a.valid_until).map((a) => (many ? `${a.name}: süresiz` : "süresiz")),
      ...r.blocks.map((b) => blockText(b, r.approvals)),
      r.temporary_measure ? "Geçici önlemle" : "",
      r.note ?? "",
    ].filter(Boolean);
    return [
      String(i + 1), r.name, `${r.country} / ${r.city}`, r.station ?? "", SERVICE_TYPE_LABEL[r.service_type], r.scope,
      DIRECTORATE[r.area_code] ?? r.area_code, APPROVAL_STATE_LABEL[r.approval_state],
      r.approvals.map((a) => `${a.name}, ${a.authority}`).join("\n"), r.approvals.map((a) => a.number).join("\n"),
      r.approvals.map((a) => (a.valid_until ? date(a.valid_until) : many ? "-" : "")).join("\n"),
      TIER_LABEL[r.tier], statusLabel(r.status), date(r.status_on), r.status === "onayli" ? "" : (r.status_note ?? ""),
      [r.contract_no, r.internal_approval_no].filter(Boolean).join(" / "), date(r.contract_ends_on), date(r.service_started_on),
      r.report_relied_on ? "Evet" : "Hayır", r.report_relied_on ?? "", date(r.last_evaluated_on),
      r.last_evaluation_method ? METHOD_LABEL[r.last_evaluation_method] : "", r.last_report_no ?? "", (openFindings[r.id] ?? []).join(", "),
      date(r.next_evaluation_on), notes.join("; "),
    ];
  });
}

export const fqm010Csv = (rows: RegisterRow[]) => toCsv([[...F_QM_010_COLUMNS], ...fqm010Rows(rows)]);
