import { formatDate } from "@/lib/format";
import { APPROVAL_STATE_LABEL, CHECK_METHOD_LABEL, INCIDENT_LABEL, TIER_LABEL, blockText, type RegisterRow } from "@/lib/providers/labels";
import { addApproval, addFeedback, addIncident, addReport, checkApproval, objectReport, resolveIncident, saveContract } from "../../actions";
import { Field, FileField, Grid, Panel, Select, Text } from "../../fields";
import { ProviderForm } from "../../provider-form";

export type Check = { id: string; approval_id: string; method: string; valid: boolean; checked_on: string; note: string | null; document_id: string };
export type Report = { id: string; organisation: string; title: string; report_date: string; authority_notified_on: string | null; authority_objected_on: string | null; document_id: string };
export type Feedback = { id: string; occurred_on: string; station: string | null; description: string; assessment: string; document_id: string };
export type Incident = { id: string; kind: string; occurred_on: string; description: string; document_id: string | null; resolved_at: string | null; resolution_note: string | null; resolution_document_id: string | null };

const Doc = ({ id }: { id: string }) => <a href={`/saglayicilar/belge/${id}`} className="underline">Belge</a>;

export function GeneralTab({ row, checks, reports, feedback, incidents, isDirector, canEdit }: {
  row: RegisterRow; checks: Check[]; reports: Report[]; feedback: Feedback[]; incidents: Incident[]; isDirector: boolean; canEdit: boolean;
}) {
  const hidden = <input type="hidden" name="service_id" value={row.id} />;
  const info: [string, string][] = [
    ["Kapsam", row.scope], ["İstasyon", row.station ?? "-"], ["Onay durumu", APPROVAL_STATE_LABEL[row.approval_state]], ["Kademe", TIER_LABEL[row.tier]],
    ["Saha direktörü", row.manager_name], ["Sözleşme no", row.contract_no ?? "-"], ["Sözleşme tarihi", formatDate(row.contract_date)],
    ["Sözleşme bitişi", formatDate(row.contract_ends_on)], ["İç onay no", row.internal_approval_no ?? "-"],
    ...(row.contract_needs_authority ? [["Sözleşmenin SHGM onayı", row.contract_authority_approved_on ? formatDate(row.contract_authority_approved_on) : "Bekleniyor"] as [string, string]] : []),
    ["Hizmet başlangıcı", formatDate(row.service_started_on)], ["Son değerlendirme", formatDate(row.last_evaluated_on)],
    ["Sonraki denetim", row.next_evaluation_on ? formatDate(row.next_evaluation_on) : row.status ? "Hizmet başlangıcını girin" : "-"], ["Açıklama", row.note ?? "-"],
  ];
  return (
    <div className="space-y-6 text-sm">
      <dl className="grid gap-x-6 gap-y-2 sm:grid-cols-[12rem_1fr]">
        {info.map(([k, v]) => <div key={k} className="contents"><dt className="text-slate-600">{k}</dt><dd>{v}</dd></div>)}
      </dl>

      <section className="space-y-3">
        <h3 className="font-semibold">Onaylar ve ruhsatlar</h3>
        {row.approvals.length === 0 && <p className="text-slate-600">Kayıtlı onay yok.</p>}
        {row.approvals.map((a) => {
          const problem = row.blocks.find((b) => b.endsWith(a.id));
          return (
            <div key={a.id} className="space-y-2 rounded border p-3">
              <p><b>{a.name}</b>, {a.authority}, No {a.number}, geçerlilik: {a.valid_until ? formatDate(a.valid_until) : "süresiz"}{!a.required && " (hizmet için zorunlu değil)"}</p>
              {problem && <p className="text-red-800">{blockText(problem, row.approvals)}</p>}
              {checks.filter((c) => c.approval_id === a.id).map((c) => (
                <p key={c.id} className="text-slate-600">{formatDate(c.checked_on)} teyit ({CHECK_METHOD_LABEL[c.method]}): {c.valid ? "geçerli" : `geçersiz, ${c.note}`} <Doc id={c.document_id} /></p>
              ))}
              {canEdit && (isDirector || !row.status) && (
                <Panel title="Yeni belgesini ekle">
                  <ProviderForm action={addApproval} providerId={row.provider_id} submitLabel="Yenile" okText="Onay yenilendi.">
                    {hidden}
                    <input type="hidden" name="replaces_id" value={a.id} />
                    <ApprovalFields name={a.name} authority={a.authority} number={a.number} scope={a.scope} />
                  </ProviderForm>
                </Panel>
              )}
              {canEdit && isDirector && (
                <Panel title="Onay hâlâ geçerli mi?">
                  <ProviderForm action={checkApproval} providerId={row.provider_id} submitLabel="Teyidi kaydet" okText="Teyit kaydedildi.">
                    <input type="hidden" name="approval_id" value={a.id} />
                    <Grid>
                      <Select label="Sonuç" name="valid" options={[["evet", "Geçerli"], ["hayir", "Geçersiz"]]} empty="Seçin" required />
                      <Select label="Yöntem" name="method" options={Object.entries(CHECK_METHOD_LABEL)} empty="Seçin" required />
                    </Grid>
                    <Text label="Açıklama (geçersizse zorunlu)" name="note" />
                    <FileField label="Kanıt" name="belge" required />
                    <p className="text-xs text-slate-600">Teyit, belge için tanınan 10 iş gününü kaldırmaz (P-QM-013 5.10).</p>
                  </ProviderForm>
                </Panel>
              )}
            </div>
          );
        })}
        {canEdit && (isDirector || !row.status) && (
          <Panel title="Yeni onay ekle">
            <ProviderForm action={addApproval} providerId={row.provider_id} submitLabel="Onayı kaydet" okText="Onay kaydedildi.">
              {hidden}
              <ApprovalFields />
              <label className="flex items-center gap-2"><input type="checkbox" name="optional" />Hizmet için zorunlu değil (örneğin gönüllü üyelik veya kayıt)</label>
            </ProviderForm>
          </Panel>
        )}
      </section>

      {canEdit && (
        <Panel title="Sözleşmeyi güncelle">
          <ProviderForm action={saveContract} providerId={row.provider_id} submitLabel="Sözleşmeyi kaydet" okText="Sözleşme kaydedildi.">
            {hidden}
            <Grid>
              <Field label="Sözleşme no" name="no" defaultValue={row.contract_no ?? ""} />
              <Field label="Sözleşme tarihi" name="date" type="date" defaultValue={row.contract_date ?? ""} />
              <Field label="Sözleşme bitişi" name="ends_on" type="date" defaultValue={row.contract_ends_on ?? ""} />
              <Field label="İç onay no" name="internal_no" defaultValue={row.internal_approval_no ?? ""} />
              <Field label="Hizmet başlangıcı" name="started_on" type="date" defaultValue={row.service_started_on ?? ""} />
              <FileField label="Sözleşme belgesi (yeni sürümse)" name="sozlesme" />
              {row.service_type === "bakim" && (
                <>
                  {isDirector && <Select label="SHGM onayı gerekir mi?" name="needs_authority" options={[["evet", "Evet"], ["hayir", "Hayır"]]} defaultValue={row.contract_needs_authority ? "evet" : "hayir"} />}
                  <Field label="SHGM onay tarihi" name="authority_approved_on" type="date" defaultValue={row.contract_authority_approved_on ?? ""} />
                  <FileField label="SHGM onayının belgesi" name="shgm" />
                </>
              )}
            </Grid>
          </ProviderForm>
        </Panel>
      )}

      <section className="space-y-3">
        <h3 className="font-semibold">Esas alınan raporlar</h3>
        {reports.length === 0 && <p className="text-slate-600">Kayıtlı rapor yok.</p>}
        {reports.map((r) => (
          <div key={r.id} className="space-y-2 rounded border p-3">
            <p>{r.title}, {r.organisation}, {formatDate(r.report_date)} <Doc id={r.document_id} /></p>
            <p className="text-slate-600">SHGM&apos;ye bildirim: {formatDate(r.authority_notified_on)}{r.authority_objected_on && `; SHGM itirazı: ${formatDate(r.authority_objected_on)}, rapor esas alınmaz`}</p>
            {isDirector && !r.authority_objected_on && (
              <Panel title="SHGM itiraz etti">
                <ProviderForm action={objectReport} submitLabel="İtirazı kaydet"><input type="hidden" name="report_id" value={r.id} /><Field label="İtiraz tarihi" name="on" type="date" required /></ProviderForm>
              </Panel>
            )}
          </div>
        ))}
        {canEdit && isDirector && (
          <Panel title="Rapor ekle">
            <ProviderForm action={addReport} providerId={row.provider_id} submitLabel="Raporu kaydet" okText="Rapor kaydedildi.">
              {hidden}
              <Grid>
                <Field label="Raporu düzenleyen kuruluş" name="organisation" required />
                <Field label="Rapor adı veya no" name="title" required />
                <Field label="Rapor tarihi" name="report_date" type="date" required />
                <Field label="SHGM'ye bildirim tarihi" name="authority_notified_on" type="date" />
                <FileField label="Rapor" name="belge" required />
              </Grid>
              <label className="flex items-center gap-2"><input type="checkbox" name="findings_access" required />Bulgulara ve düzeltici faaliyetlere erişimimiz var</label>
            </ProviderForm>
          </Panel>
        )}
      </section>

      <section className="space-y-3">
        <h3 className="font-semibold">Hizmeti durduran olaylar</h3>
        {incidents.length === 0 && <p className="text-slate-600">Kayıtlı olay yok.</p>}
        {incidents.map((i) => (
          <div key={i.id} className="space-y-2 rounded border p-3">
            <p><b>{INCIDENT_LABEL[i.kind]}</b>, {formatDate(i.occurred_on)}: {i.description} {i.document_id && <Doc id={i.document_id} />}</p>
            {i.resolved_at && <p className="text-slate-600">Neden kalktı: {i.resolution_note} {i.resolution_document_id && <Doc id={i.resolution_document_id} />}</p>}
            {canEdit && isDirector && !i.resolved_at && (
              <Panel title="Bu neden ortadan kalktı">
                <ProviderForm action={resolveIncident} providerId={row.provider_id} submitLabel="Kaydet" okText="Kaydedildi.">
                  <input type="hidden" name="incident_id" value={i.id} />
                  <Text label="Nasıl kalktı?" name="note" required />
                  <FileField label="Kanıt" name="belge" required />
                </ProviderForm>
              </Panel>
            )}
          </div>
        ))}
        {canEdit && (
          <Panel title="Olay ekle">
            <ProviderForm action={addIncident} providerId={row.provider_id} submitLabel="Kaydet ve hizmeti durdur" okText="Olay kaydedildi, hizmet listeden düştü.">
              {hidden}
              <Grid>
                <Select label="Olay" name="kind" options={Object.entries(INCIDENT_LABEL)} empty="Seçin" required />
                <Field label="Olay tarihi" name="occurred_on" type="date" required />
              </Grid>
              <Text label="Açıklama" name="description" required />
              <FileField label="Belge (varsa)" name="belge" />
              <p className="text-xs text-slate-600">Kaydedince hizmet onaylı listeden hemen düşer ve Direktör&apos;e askı kararı sorulur (P-QM-013 5.10).</p>
            </ProviderForm>
          </Panel>
        )}
      </section>

      <section className="space-y-3">
        <h3 className="font-semibold">Olumsuz F-FO-024 bildirimleri</h3>
        {feedback.length === 0 && <p className="text-slate-600">Kayıtlı bildirim yok.</p>}
        {feedback.map((f) => (
          <p key={f.id} className="rounded border p-3">{formatDate(f.occurred_on)}{f.station && `, ${f.station}`}: {f.description}<span className="block text-slate-600">Değerlendirme: {f.assessment} <Doc id={f.document_id} /></span></p>
        ))}
        {canEdit && isDirector && (
          <Panel title="Bildirim ekle">
            <ProviderForm action={addFeedback} providerId={row.provider_id} submitLabel="Bildirimi kaydet" okText="Bildirim kaydedildi.">
              {hidden}
              <Grid>
                <Field label="Olay tarihi" name="occurred_on" type="date" required />
                <Field label="İstasyon (ICAO)" name="station" pattern="[A-Za-z]{4}" maxLength={4} title="Dört harfli ICAO kodu" defaultValue={row.station ?? ""} />
              </Grid>
              <Text label="Açıklama" name="description" required />
              <Text label="Değerlendirme" name="assessment" required />
              <FileField label="F-FO-024" name="belge" required />
            </ProviderForm>
          </Panel>
        )}
      </section>
    </div>
  );
}

function ApprovalFields({ name, authority, number, scope }: { name?: string; authority?: string; number?: string; scope?: string | null }) {
  return (
    <>
      <Grid>
        <Field label="Onay veya ruhsat" name="name" defaultValue={name} required />
        <Field label="Veren otorite" name="authority" defaultValue={authority} readOnly={authority !== undefined} required />
        <Field label="No" name="number" defaultValue={number} required />
        <Field label="Kapsam" name="scope" defaultValue={scope ?? ""} />
        <Field label="Geçerlilik tarihi" name="valid_until" type="date" />
        <FileField label="Belge" name="belge" required />
      </Grid>
      <label className="flex items-center gap-2"><input type="checkbox" name="indefinite" />Süresiz</label>
    </>
  );
}
