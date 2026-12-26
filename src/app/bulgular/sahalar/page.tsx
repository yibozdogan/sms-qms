import { Suspense } from "react";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { ActionForm } from "../action-form";
import { createArea, setAreaManager } from "../actions";

const INPUT = "rounded border px-2 py-1";

async function AreasContent() {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: areas, error }, { data: people }, { data: canEdit }] = await Promise.all([
    supabase.from("audit_areas").select("id, code, name, max_interval_months, active, manager_id, manager:profiles!audit_areas_manager_id_fkey(full_name)").eq("kind", "ic").order("code"),
    supabase.from("profiles").select("id, full_name").eq("active", true).order("full_name"),
    supabase.rpc("is_cm_editor"),
  ]);
  if (error) {
    console.error("audit_areas sorgusu başarısız:", error.message);
    return <p className="text-red-700">Sahalar yüklenemedi.</p>;
  }

  return (
    <>
      {areas && areas.length > 0 ? (
        <table className="mb-8 w-full text-left text-sm">
          <thead><tr className="border-b"><th className="py-2">Kod</th><th>Saha</th><th>İdari sorumlu</th><th>Azami denetim aralığı</th></tr></thead>
          <tbody>
            {areas.map((a) => (
              <tr key={a.id} className="border-b">
                <td className="py-2 font-medium">{a.code}</td>
                <td>{a.name}{!a.active && <span className="ml-2 text-xs text-slate-500">(pasif)</span>}</td>
                <td>
                  {canEdit ? (
                    <ActionForm action={setAreaManager} keepValues okText="Kaydedildi." className="flex items-center gap-2">
                      <input type="hidden" name="area_id" value={a.id} />
                      <select name="manager_id" defaultValue={a.manager_id} className={INPUT} aria-label={`${a.code} idari sorumlusu`}>
                        {(people ?? []).map((p) => <option key={p.id} value={p.id}>{p.full_name}</option>)}
                      </select>
                      <button type="submit" className="rounded border px-2 py-1 text-xs">Değiştir</button>
                    </ActionForm>
                  ) : (
                    (a.manager as unknown as { full_name: string } | null)?.full_name ?? "-"
                  )}
                </td>
                <td>{a.max_interval_months} ay</td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : (
        <p className="mb-8 text-slate-500">Henüz denetim sahası yok.</p>
      )}
      {canEdit && (
        <section className="rounded border p-4 text-sm">
          <h2 className="mb-3 font-semibold">Saha ekle</h2>
          <ActionForm action={createArea} okText="Saha eklendi." className="flex flex-wrap items-end gap-3">
            <label className="flex flex-col gap-1">Kod<input name="code" className={INPUT} placeholder="OPS" required /></label>
            <label className="flex flex-col gap-1">Ad<input name="name" className={INPUT} placeholder="Uçuş operasyonu" required /></label>
            <label className="flex flex-col gap-1">İdari sorumlu
              <select name="manager_id" className={INPUT} required>
                {(people ?? []).map((p) => <option key={p.id} value={p.id}>{p.full_name}</option>)}
              </select>
            </label>
            <label className="flex flex-col gap-1">Aralık (ay, en çok 24)
              <input type="number" name="max_interval_months" min={1} max={24} defaultValue={24} className={`${INPUT} w-24`} />
            </label>
            <button type="submit" className="rounded bg-slate-900 px-3 py-1 text-white">Ekle</button>
          </ActionForm>
          <p className="mt-2 text-xs text-slate-500">SHT-UYUMLULUK İZLEME 9(5): her saha en geç 24 ayda bir denetlenir. Denetçi kendi idari sorumluluğundaki sahayı denetleyemez (9(7)).</p>
        </section>
      )}
    </>
  );
}

export default function AreasPage() {
  return (
    <main className="mx-auto max-w-4xl p-6">
      <AppNav />
      <h1 className="mb-6 text-2xl font-semibold">Denetim sahaları</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <AreasContent />
      </Suspense>
    </main>
  );
}
