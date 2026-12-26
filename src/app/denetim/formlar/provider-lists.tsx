import type { SupabaseClient } from "@supabase/supabase-js";
import { ActionForm } from "@/app/bulgular/action-form";
import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { bySection } from "@/lib/providers/audits";
import { activateChecklist, loadChecklists } from "./checklist-actions";

const INPUT = "rounded border px-2 py-2";
const BTN = "rounded bg-slate-900 px-3 py-2 text-white";
type Area = { id: string; code: string; name: string };
type List = {
  id: string; area_id: string; title: string; active: boolean; document_code: string | null; document_revision: string | null; effective_on: string | null;
  approval_note: string | null; approved_at: string | null; approver: { full_name: string } | null;
  items: { id: string; sort_order: number; section: string | null; basis: string | null; question: string; active: boolean }[];
};

function Items({ list }: { list: List }) {
  const items = list.items.filter((i) => i.active).sort((a, b) => a.sort_order - b.sort_order);
  return (
    <details>
      <summary className="cursor-pointer py-1">{items.length} maddeyi göster</summary>
      {bySection(items).map((g) => (
        <div key={g.items[0].id} className="mt-2">
          {g.title && <h4 className="font-medium">{g.title} ({g.items.length})</h4>}
          <ol className="mt-1 space-y-1">{g.items.map((i) => <li key={i.id}>{i.sort_order}. {i.question}{i.basis && <span className="block text-xs text-slate-600">Dayanak: {i.basis}</span>}</li>)}</ol>
        </div>
      ))}
    </details>
  );
}

/** Tedarikçi denetiminin listeleri (CL-QM-018–021): yürürlükteki revizyon, onay bekleyen yükleme ve yükleme formu. */
export async function ProviderLists({ supabase, areas, isDirector }: { supabase: SupabaseClient; areas: Area[]; isDirector: boolean }) {
  const { data, error } = await supabase.from("checklist_templates")
    .select("id, area_id, title, active, document_code, document_revision, effective_on, approval_note, approved_at, approver:profiles!checklist_templates_approved_by_fkey(full_name), items:checklist_template_items(id, sort_order, section, basis, question, active)")
    .in("area_id", areas.map((a) => a.id)).or("active.eq.true,and(document_code.not.is.null,approved_at.is.null)").order("document_revision").returns<List[]>();
  if (error) {
    console.error("kontrol listesi sorgusu başarısız:", error.message);
    return <p className="text-red-700">Kontrol listeleri yüklenemedi, sayfayı yenileyin.</p>;
  }
  const today = istanbulToday();
  return (
    <section className="mb-8 text-sm">
      <h2 className="mb-2 text-lg font-semibold">Tedarikçi denetimi kontrol listeleri</h2>
      <p className="mb-3 text-slate-700">CL-QM-018, 019, 020 ve 021. Yüklenen liste, Direktör yürürlük onayını teyit edene kadar denetimlerde kullanılmaz. Sürmekte olan denetim başladığı listeyle biter.</p>
      <ul className="space-y-3">
        {areas.map((a) => {
          const current = data.find((t) => t.area_id === a.id && t.active);
          const drafts = data.filter((t) => t.area_id === a.id && !t.active && t.document_revision! > (current?.document_revision ?? ""));
          return (
            <li key={a.id} className="rounded border p-3">
              <h3 className="font-medium">{a.name}</h3>
              {current ? (
                <>
                  <p>Yürürlükte: <b>{current.title}</b></p>
                  {current.document_code
                    ? <p className="text-slate-700">Yürürlük {formatDate(current.effective_on)}. Teyit eden: {current.approver?.full_name ?? "-"}. Onay kaydı: {current.approval_note}</p>
                    : <p className="text-amber-900">Bu form numaralı bir kontrol listesi değildir.</p>}
                  <Items list={current} />
                </>
              ) : <p>Yürürlükte liste yok, bu hizmetlerde denetim başlatılamaz.</p>}
              {drafts.map((t) => (
                <div key={t.id} className="mt-3 rounded bg-amber-50 p-3">
                  <p><b>{t.title}</b> yüklendi, yürürlük onayı bekliyor.</p>
                  <Items list={t} />
                  {isDirector && (
                    <ActionForm action={activateChecklist} className="mt-2 flex flex-wrap items-end gap-3">
                      <input type="hidden" name="template_id" value={t.id} />
                      <label className="flex flex-col gap-1">Yürürlük tarihi<input type="date" name="effective_on" max={today} defaultValue={t.effective_on ?? ""} className={INPUT} required /></label>
                      <label className="flex min-w-64 flex-1 flex-col gap-1">Onay kaydı (belge no, tarih)<input name="note" maxLength={200} className={INPUT} required /></label>
                      <label className="flex w-full items-center gap-2 py-1"><input type="checkbox" name="confirm" required />Bu revizyon onaylandı ve yürürlüğe girdi. İlgili direktörlüğün görüşü alındı.</label>
                      <button type="submit" className={BTN}>Etkinleştir</button>
                    </ActionForm>
                  )}
                </div>
              ))}
            </li>
          );
        })}
      </ul>
      {isDirector && (
        <ActionForm action={loadChecklists} okText="Listeler yüklendi. Maddeleri kontrol edip etkinleştirin." className="mt-3 flex flex-wrap items-end gap-3 rounded border p-3">
          <label className="flex min-w-64 flex-1 flex-col gap-1">Listenin Türkçe kaynak dosyası (.md, birden çok seçilebilir)<input type="file" name="belgeler" accept=".md,text/markdown" multiple required className={INPUT} /></label>
          <button type="submit" className={BTN}>Yükle</button>
        </ActionForm>
      )}
    </section>
  );
}
