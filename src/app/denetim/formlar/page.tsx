import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { ActionForm } from "@/app/bulgular/action-form";
import { addQuestion, authorizeAuditor, createTemplate, revokeAuditor, toggleQuestion } from "../actions";

const INPUT = "rounded border px-2 py-1";
const BTN = "rounded bg-slate-900 px-3 py-1 text-white";
const BTN2 = "rounded border px-2 py-0.5 text-xs";

type TemplateItem = {
  id: string; sort_order: number; question: string; active: boolean;
  requirement: { ref: string; revision: { regulation: { code: string } } } | null;
};
type Template = { id: string; area_id: string; title: string; active: boolean; items: TemplateItem[] };

async function FormsContent() {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [areas, templates, auths, people, revisions, isCm] = await Promise.all([
    supabase.from("audit_areas").select("id, code, name, manager_id").eq("active", true).order("code"),
    supabase.from("checklist_templates")
      .select("id, area_id, title, active, items:checklist_template_items(id, sort_order, question, active, requirement:requirements(ref, revision:regulation_revisions(regulation:regulations(code))))")
      .eq("active", true).returns<Template[]>(),
    supabase.from("auditor_authorizations").select("id, auditor_id, area_id, note").eq("active", true),
    supabase.from("profiles").select("id, full_name").eq("active", true).order("full_name"),
    supabase.from("regulation_revision_stats").select("revision_id, code, label").eq("status", "current").order("code"),
    supabase.rpc("is_cm_editor"),
  ]);
  if (areas.error || templates.error) {
    console.error("form sorguları başarısız:", areas.error?.message, templates.error?.message);
    return <p className="text-red-700">Formlar yüklenemedi.</p>;
  }
  const personName = (id: string) => (people.data ?? []).find((p) => p.id === id)?.full_name ?? "-";
  const cm = !!isCm.data;

  return (
    <>
      <section className="mb-8 text-sm">
        <h2 className="mb-2 text-lg font-semibold">Denetçi yetkileri</h2>
        <p className="mb-2 text-xs text-slate-500">Denetçi yalnız yetkili olduğu sahada atanır (9(8)) ve kendi idari sorumluluğundaki sahayı denetleyemez (9(7)).</p>
        <table className="mb-3 w-full text-left">
          <thead><tr className="border-b"><th className="py-2">Saha</th><th>Yetkili denetçiler</th></tr></thead>
          <tbody>
            {(areas.data ?? []).map((a) => (
              <tr key={a.id} className="border-b align-top">
                <td className="py-2">{a.code} — {a.name}<div className="text-xs text-slate-500">İdari sorumlu: {personName(a.manager_id)}</div></td>
                <td className="py-2">
                  <ul className="space-y-1">
                    {(auths.data ?? []).filter((z) => z.area_id === a.id).map((z) => (
                      <li key={z.id} className="flex items-center gap-2">
                        {personName(z.auditor_id)}{z.note ? <span className="text-xs text-slate-500">({z.note})</span> : null}
                        {cm && (
                          <ActionForm action={revokeAuditor} className="inline">
                            <input type="hidden" name="authorization_id" value={z.id} />
                            <button type="submit" className={BTN2}>Kaldır</button>
                          </ActionForm>
                        )}
                      </li>
                    ))}
                  </ul>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {cm && (
          <ActionForm action={authorizeAuditor} okText="Yetki verildi." className="flex flex-wrap items-end gap-3">
            <label className="flex flex-col gap-1">Denetçi
              <select name="auditor_id" className={INPUT} required>
                {(people.data ?? []).map((p) => <option key={p.id} value={p.id}>{p.full_name}</option>)}
              </select>
            </label>
            <label className="flex flex-col gap-1">Saha
              <select name="area_id" className={INPUT} required>
                {(areas.data ?? []).map((a) => <option key={a.id} value={a.id}>{a.code}</option>)}
              </select>
            </label>
            <label className="flex flex-col gap-1">Not (eğitim / nitelik)<input name="note" className={INPUT} /></label>
            <button type="submit" className={BTN}>Yetki ver</button>
          </ActionForm>
        )}
      </section>

      <section className="text-sm">
        <h2 className="mb-2 text-lg font-semibold">Kontrol formları</h2>
        <p className="mb-3 text-xs text-slate-500">Her sahanın bir etkin formu olur. Sorular mevzuat maddesine bağlanabilir; denetim başlarken form denetime kopyalanır, sonraki değişiklikler yapılmış denetimleri etkilemez.</p>
        {(areas.data ?? []).map((a) => {
          const t = (templates.data ?? []).find((x) => x.area_id === a.id);
          return (
            <div key={a.id} className="mb-4 rounded border p-3">
              <h3 className="mb-2 font-medium">{a.code} — {a.name}{t ? `: ${t.title}` : ""}</h3>
              {t ? (
                <>
                  <ol className="mb-3 space-y-1">
                    {[...t.items].sort((x, y) => x.sort_order - y.sort_order).map((i) => (
                      <li key={i.id} className={`flex flex-wrap items-center gap-2 ${i.active ? "" : "text-slate-400 line-through"}`}>
                        <span>{i.sort_order}. {i.question}</span>
                        {i.requirement && <span className="rounded bg-slate-100 px-1 text-xs">{i.requirement.revision.regulation.code} {i.requirement.ref}</span>}
                        {cm && (
                          <ActionForm action={toggleQuestion} className="inline">
                            <input type="hidden" name="item_id" value={i.id} />
                            <input type="hidden" name="active" value={i.active ? "false" : "true"} />
                            <button type="submit" className={BTN2}>{i.active ? "Pasifleştir" : "Etkinleştir"}</button>
                          </ActionForm>
                        )}
                      </li>
                    ))}
                  </ol>
                  {cm && (
                    <ActionForm action={addQuestion} okText="Soru eklendi." className="flex flex-wrap items-end gap-3">
                      <input type="hidden" name="template_id" value={t.id} />
                      <label className="flex min-w-72 flex-1 flex-col gap-1">Soru<input name="question" className={INPUT} required /></label>
                      <label className="flex flex-col gap-1">Mevzuat
                        <select name="revision_id" className={INPUT} defaultValue="">
                          <option value="">—</option>
                          {(revisions.data ?? []).map((r) => <option key={r.revision_id} value={r.revision_id}>{r.code} {r.label}</option>)}
                        </select>
                      </label>
                      <label className="flex flex-col gap-1">Madde<input name="ref" className={`${INPUT} w-32`} placeholder="Madde 9(4)" /></label>
                      <button type="submit" className={BTN}>Ekle</button>
                    </ActionForm>
                  )}
                </>
              ) : cm ? (
                <ActionForm action={createTemplate} className="flex flex-wrap items-end gap-3">
                  <input type="hidden" name="area_id" value={a.id} />
                  <label className="flex flex-col gap-1">Form adı<input name="title" className={INPUT} defaultValue={`${a.code} kontrol formu`} required /></label>
                  <button type="submit" className={BTN}>Form oluştur</button>
                </ActionForm>
              ) : (
                <p className="text-slate-500">Form yok.</p>
              )}
            </div>
          );
        })}
        {(areas.data ?? []).length === 0 && <p className="text-slate-500">Saha yok. <Link href="/bulgular/sahalar" className="underline">Saha ekleyin</Link>.</p>}
      </section>
    </>
  );
}

export default function FormsPage() {
  return (
    <main className="mx-auto w-full max-w-5xl p-6">
      <AppNav />
      <p className="mb-4 text-sm"><Link href="/denetim" className="hover:underline">← Denetim programı</Link></p>
      <h1 className="mb-6 text-2xl font-semibold">Kontrol formları ve denetçiler</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <FormsContent />
      </Suspense>
    </main>
  );
}
