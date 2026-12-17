import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { LEVELS, LEVEL_LABEL, SOURCES, SOURCE_LABEL } from "@/lib/findings/labels";
import { ActionForm } from "../action-form";
import { createFinding } from "../actions";

const INPUT = "w-full rounded border px-2 py-1";

async function NewFindingContent() {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: isManager }, { data: areas }, { data: people }, { data: revisions }, { data: rules }] = await Promise.all([
    supabase.rpc("is_manager"),
    supabase.from("audit_areas").select("id, code, name, manager_id").eq("active", true).order("code"),
    supabase.from("profiles").select("id, full_name").eq("active", true).order("full_name"),
    supabase.from("regulation_revision_stats").select("revision_id, code, label").eq("status", "current").order("code"),
    supabase.from("finding_level_rules").select("level, max_days"),
  ]);
  if (!isManager) return <p className="text-slate-600">Bulgu açma yetkiniz yok.</p>;
  if (!areas || areas.length === 0) {
    return <p>Önce bir <Link href="/bulgular/sahalar" className="underline">denetim sahası</Link> tanımlayın.</p>;
  }
  const ruleText = (rules ?? [])
    .map((r) => `${LEVEL_LABEL[r.level as keyof typeof LEVEL_LABEL]}: ${r.max_days ? `en çok ${r.max_days} gün` : "süre verilmez"}`)
    .join(" · ");

  return (
    <ActionForm action={createFinding} className="max-w-2xl space-y-4 text-sm">
      <div className="grid grid-cols-2 gap-4">
        <label className="flex flex-col gap-1">Kaynak
          <select name="source" className={INPUT} defaultValue="denetim">
            {SOURCES.map((s) => <option key={s} value={s}>{SOURCE_LABEL[s]}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1">Seviye
          <select name="level" className={INPUT} defaultValue="seviye_2">
            {LEVELS.map((l) => <option key={l} value={l}>{LEVEL_LABEL[l]}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1">Denetim sahası
          <select name="area_id" className={INPUT} required>
            {areas.map((a) => <option key={a.id} value={a.id}>{a.code} — {a.name}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1">Sorumlu (CAP sahibi)
          <select name="owner_id" className={INPUT} required defaultValue={areas[0].manager_id}>
            {(people ?? []).map((p) => <option key={p.id} value={p.id}>{p.full_name}</option>)}
          </select>
        </label>
      </div>
      <label className="flex flex-col gap-1">Başlık
        <input name="title" className={INPUT} required maxLength={200} />
      </label>
      <label className="flex flex-col gap-1">Açıklama (uygunsuzluk)
        <textarea name="description" className={INPUT} rows={4} required />
      </label>
      <label className="flex flex-col gap-1">Kanıt / gözlenen kayıtlar
        <textarea name="evidence" className={INPUT} rows={2} />
      </label>
      <div className="grid grid-cols-2 gap-4">
        <label className="flex flex-col gap-1">Mevzuat (isteğe bağlı)
          <select name="revision_id" className={INPUT} defaultValue="">
            <option value="">—</option>
            {(revisions ?? []).map((r) => <option key={r.revision_id} value={r.revision_id}>{r.code} {r.label}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1">Madde
          <input name="ref" className={INPUT} placeholder="ör. Madde 9(4)" />
        </label>
      </div>
      <label className="flex flex-col gap-1">Vade (boş bırakılırsa seviyenin azami süresi)
        <input type="date" name="due_date" className={INPUT} />
        <span className="text-xs text-slate-500">{ruleText}. Tebliğ zamanı sunucu saatidir.</span>
      </label>
      <button type="submit" className="rounded bg-slate-900 px-4 py-2 text-white">Bulguyu aç</button>
    </ActionForm>
  );
}

export default function NewFindingPage() {
  return (
    <main className="mx-auto max-w-4xl p-6">
      <AppNav />
      <h1 className="mb-6 text-2xl font-semibold">Yeni bulgu</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <NewFindingContent />
      </Suspense>
    </main>
  );
}
