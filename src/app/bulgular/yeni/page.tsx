import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { LEVELS, LEVEL_LABEL, SOURCES, SOURCE_LABEL } from "@/lib/findings/labels";
import { auditRowUrl } from "@/lib/audits/labels";
import { ActionForm } from "../action-form";
import { createFinding } from "../actions";

const INPUT = "w-full rounded border px-2 py-1";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Search = Promise<Record<string, string | string[] | undefined>>;
type AuditContext = {
  audit: { id: string; number: string; area_id: string; status: string; lead_auditor_id: string };
  item: { id: string; question: string; evidence_note: string | null; result: string | null; requirement_id: string | null;
    requirement: { ref: string; revision: { regulation: { code: string } } } | null } | null;
};

async function NewFindingContent({ searchParams }: { searchParams: Search }) {
  await io();
  const sp = await searchParams;
  const auditParam = typeof sp.denetim === "string" && UUID.test(sp.denetim) ? sp.denetim : null;
  const itemParam = typeof sp.soru === "string" && UUID.test(sp.soru) ? sp.soru : null;
  const relatedParam = typeof sp.ilgili === "string" && UUID.test(sp.ilgili) ? sp.ilgili : null;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: isManager }, { data: areas }, { data: people }, { data: revisions }, { data: rules }] = await Promise.all([
    supabase.rpc("is_manager"),
    supabase.from("audit_areas").select("id, code, name, manager_id").eq("active", true).eq("kind", "ic").order("code"),
    supabase.from("profiles").select("id, full_name").eq("active", true).order("full_name"),
    supabase.from("regulation_revision_stats").select("revision_id, code, label").eq("status", "current").order("code"),
    supabase.from("finding_level_rules").select("level, max_days"),
  ]);
  // Denetimden açılıyorsa: denetim ve form satırı bulgunun sahasını, maddesini ve kanıtını belirler.
  let ctx: AuditContext | null = null;
  if (auditParam) {
    const { data: audit } = await supabase.from("audits").select("id, number, area_id, status, lead_auditor_id").eq("id", auditParam).maybeSingle();
    if (audit) {
      const { data: item } = itemParam
        ? await supabase.from("audit_checklist_items")
            .select("id, question, evidence_note, result, requirement_id, requirement:requirements(ref, revision:regulation_revisions(regulation:regulations(code)))")
            .eq("id", itemParam).eq("audit_id", audit.id).maybeSingle<NonNullable<AuditContext["item"]>>()
        : { data: null };
      ctx = { audit, item: item ?? null };
    }
  }
  if (auditParam && (!ctx || ctx.audit.status !== "yurutuluyor")) {
    return <p className="text-slate-600">Bulgu yalnız yürütülen denetimde açılır.</p>;
  }
  if (!isManager && !(ctx && ctx.audit.lead_auditor_id === user.id)) return <p className="text-slate-600">Bulgu açma yetkiniz yok.</p>;
  const { data: related } = relatedParam && !auditParam
    ? await supabase.from("findings_status").select("id, number, title, provider_name").eq("id", relatedParam).not("provider_service_id", "is", null)
        .maybeSingle<{ id: string; number: string; title: string; provider_name: string | null }>()
    : { data: null };
  if (relatedParam && !auditParam && !related) return <p className="text-slate-600">Bağlanacak sağlayıcı bulgusu bulunamadı.</p>;
  if (!areas || areas.length === 0) {
    return <p>Önce bir <Link href="/bulgular/sahalar" className="underline">denetim sahası</Link> tanımlayın.</p>;
  }
  const ruleText = (rules ?? [])
    .map((r) => `${LEVEL_LABEL[r.level as keyof typeof LEVEL_LABEL]}: ${r.max_days ? `en çok ${r.max_days} gün` : "süre verilmez"}`)
    .join(" · ");

  const area = ctx ? areas.find((a) => a.id === ctx.audit.area_id) : areas[0];
  const req = ctx?.item?.requirement;
  return (
    <ActionForm action={createFinding} className="max-w-2xl space-y-4 text-sm">
      {related && (
        <p className="rounded bg-slate-50 p-3">
          <input type="hidden" name="related_finding_id" value={related.id} />
          Bu iç bulgu, {related.provider_name} firmasının {related.number} numaralı bulgusuna bağlanır: {related.title}. MMA&apos;nın kendi sürecindeki eksikliği yazın.
        </p>
      )}
      {ctx && (
        <div className="rounded bg-slate-50 p-3">
          <input type="hidden" name="audit_id" value={ctx.audit.id} />
          {ctx.item && <input type="hidden" name="item_id" value={ctx.item.id} />}
          {ctx.item?.requirement_id && <input type="hidden" name="requirement_id" value={ctx.item.requirement_id} />}
          <p>Denetim <span className="font-medium">{ctx.audit.number}</span>{ctx.item && <> · soru: {ctx.item.question}</>}</p>
          {req && <p className="text-xs text-slate-600">Madde: {req.revision.regulation.code} {req.ref}</p>}
          {ctx.item && (
            <p className="mt-1 text-xs">
              <Link href={auditRowUrl(ctx.audit.id, ctx.item.id)} className="underline">Bulgu açmadan denetime dön</Link>
              <span className="text-slate-500"> (satır, bulguya bağlanana kadar raporu engeller)</span>
            </p>
          )}
        </div>
      )}
      <div className="grid grid-cols-2 gap-4">
        {ctx ? (
          <input type="hidden" name="source" value="denetim" />
        ) : (
          <label className="flex flex-col gap-1">Kaynak
            <select name="source" className={INPUT} defaultValue="uygunsuzluk_raporu">
              {SOURCES.map((s) => <option key={s} value={s}>{SOURCE_LABEL[s]}</option>)}
            </select>
          </label>
        )}
        <label className="flex flex-col gap-1">Seviye
          <select name="level" className={INPUT} defaultValue={ctx?.item?.result === "gozlem" ? "gozlem" : "seviye_2"}>
            {LEVELS.map((l) => <option key={l} value={l}>{LEVEL_LABEL[l]}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1">Denetim sahası
          {ctx && area ? (
            <>
              <input type="hidden" name="area_id" value={area.id} />
              <span className="py-1">{area.code} — {area.name}</span>
            </>
          ) : (
            <select name="area_id" className={INPUT} required>
              {areas.map((a) => <option key={a.id} value={a.id}>{a.code} — {a.name}</option>)}
            </select>
          )}
        </label>
        <label className="flex flex-col gap-1">Sorumlu (CAP sahibi)
          <select name="owner_id" className={INPUT} required defaultValue={area?.manager_id ?? areas[0].manager_id}>
            {(people ?? []).map((p) => <option key={p.id} value={p.id}>{p.full_name}</option>)}
          </select>
        </label>
      </div>
      <label className="flex flex-col gap-1">Başlık
        <input name="title" className={INPUT} required maxLength={200} defaultValue={ctx?.item?.question.slice(0, 200) ?? ""} />
      </label>
      <label className="flex flex-col gap-1">Açıklama (uygunsuzluk)
        <textarea name="description" className={INPUT} rows={4} required />
      </label>
      <label className="flex flex-col gap-1">Kanıt / gözlenen kayıtlar
        <textarea name="evidence" className={INPUT} rows={2} defaultValue={ctx?.item?.evidence_note ?? ""} />
      </label>
      {!ctx?.item?.requirement_id && <div className="grid grid-cols-2 gap-4">
        <label className="flex flex-col gap-1">Mevzuat (isteğe bağlı)
          <select name="revision_id" className={INPUT} defaultValue="">
            <option value="">—</option>
            {(revisions ?? []).map((r) => <option key={r.revision_id} value={r.revision_id}>{r.code} {r.label}</option>)}
          </select>
        </label>
        <label className="flex flex-col gap-1">Madde
          <input name="ref" className={INPUT} placeholder="ör. Madde 9(4)" />
        </label>
      </div>}
      <label className="flex flex-col gap-1">Vade (boş bırakılırsa seviyenin azami süresi)
        <input type="date" name="due_date" className={INPUT} />
        <span className="text-xs text-slate-500">{ruleText}. Tebliğ zamanı sunucu saatidir.</span>
      </label>
      <button type="submit" className="rounded bg-slate-900 px-4 py-2 text-white">Bulguyu aç</button>
    </ActionForm>
  );
}

export default function NewFindingPage({ searchParams }: { searchParams: Search }) {
  return (
    <main className="mx-auto max-w-4xl p-6">
      <AppNav />
      <h1 className="mb-6 text-2xl font-semibold">Yeni bulgu</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <NewFindingContent searchParams={searchParams} />
      </Suspense>
    </main>
  );
}
