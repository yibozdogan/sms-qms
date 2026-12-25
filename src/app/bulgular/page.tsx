import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import {
  ALL_SOURCES, DUE_STATUS_LABEL, LEVELS, SOURCE_LABEL, LEVEL_LABEL, STATUSES, STATUS_LABEL, countOpenByDue, parseFindingFilters,
  type FindingFilters,
} from "@/lib/findings/labels";
import { DUE_CLASS, LEVEL_CLASS } from "./styles";
import { findingsQuery } from "@/lib/findings/query";

const CARD_ORDER = ["overdue", "due_today", "due_soon", "on_track", "no_due"] as const;


function href(f: FindingFilters, patch: Partial<Record<keyof FindingFilters, string | null>>): string {
  const p = new URLSearchParams();
  const merged = { ...f, ...patch } as Record<string, string | null>;
  if (merged.durum !== "acik_tumu") p.set("durum", merged.durum ?? "tumu");
  for (const k of ["seviye", "vade", "saha", "kaynak", "mevzuat", "madde"]) if (merged[k]) p.set(k, merged[k]!);
  const s = p.toString();
  return s ? `/bulgular?${s}` : "/bulgular";
}

async function FindingsContent({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  await io();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const f = parseFindingFilters(await searchParams);

  // Pano sayıları, liste ve dışa aktarım aynı sorgudan (vade süzgeci hariç) gelir.
  const [{ data, error }, { data: areas }, { data: canCreate }, { data: isDirector }, { data: rules }] = await Promise.all([
    findingsQuery(supabase, f),
    supabase.from("audit_areas").select("code, name").order("code"),
    supabase.rpc("is_manager"),
    supabase.rpc("has_role", { r: "compliance_manager" }),
    supabase.from("finding_rule_settings").select("escalation_enabled_at").maybeSingle(),
  ]);
  if (error) {
    console.error("findings_status sorgusu başarısız:", error.message);
    return <p className="text-red-700">Bulgular yüklenemedi, lütfen sayfayı yenileyin.</p>;
  }
  const all = data ?? [];
  const counts = countOpenByDue(all);
  const rows = f.vade ? all.filter((r) => r.due_status === f.vade) : all;

  return (
    <>
      {isDirector && rules && !rules.escalation_enabled_at && (
        <p className="mb-4 rounded bg-amber-50 p-3 text-sm text-amber-950">
          Süresi geçen Seviye 2 bulguların Seviye 1&apos;e yükseltilmesi henüz kapalı.{" "}
          <Link href="/bulgular/yukseltme" className="font-medium underline">Etkilenecek bulguları incele ve aç</Link>
        </p>
      )}
      {f.mevzuat && (
        <p className="mb-3 text-sm">
          Madde süzgeci: <span className="font-medium">{f.mevzuat}{f.madde ? ` ${f.madde}` : ""}</span>{" "}
          <Link href={href(f, { mevzuat: null, madde: null })} className="text-slate-500 underline">kaldır</Link>
        </p>
      )}
      <div className="mb-6 grid grid-cols-2 gap-3 md:grid-cols-5">
        {CARD_ORDER.map((s) => (
          <Link key={s} href={href(f, { vade: f.vade === s ? null : s })}
            className={`rounded p-3 ${DUE_CLASS[s]} ${f.vade === s ? "ring-2 ring-slate-900" : ""}`}>
            <div className="text-sm">{DUE_STATUS_LABEL[s]}</div>
            <div className="text-3xl font-bold">{counts[s]}</div>
          </Link>
        ))}
      </div>

      <form method="get" action="/bulgular" className="mb-4 flex flex-wrap items-end gap-3 text-sm">
        <label className="flex flex-col">Durum
          <select name="durum" defaultValue={f.durum ?? "tumu"} className="rounded border px-2 py-1">
            <option value="acik_tumu">Kapanmamış tümü</option>
            {STATUSES.map((s) => <option key={s} value={s}>{STATUS_LABEL[s]}</option>)}
            <option value="tumu">Tümü (kapananlar dahil)</option>
          </select>
        </label>
        <label className="flex flex-col">Seviye
          <select name="seviye" defaultValue={f.seviye ?? ""} className="rounded border px-2 py-1">
            <option value="">Tümü</option>
            {LEVELS.map((l) => <option key={l} value={l}>{LEVEL_LABEL[l]}</option>)}
          </select>
        </label>
        <label className="flex flex-col">Saha
          <select name="saha" defaultValue={f.saha ?? ""} className="rounded border px-2 py-1">
            <option value="">Tümü</option>
            {(areas ?? []).map((a) => <option key={a.code} value={a.code}>{a.code} — {a.name}</option>)}
          </select>
        </label>
        <label className="flex flex-col">Kaynak
          <select name="kaynak" defaultValue={f.kaynak ?? ""} className="rounded border px-2 py-1">
            <option value="">Tümü</option>
            {ALL_SOURCES.map((s) => <option key={s} value={s}>{SOURCE_LABEL[s]}</option>)}
          </select>
        </label>
        {f.vade && <input type="hidden" name="vade" value={f.vade} />}
        {f.mevzuat && <input type="hidden" name="mevzuat" value={f.mevzuat} />}
        {f.madde && <input type="hidden" name="madde" value={f.madde} />}
        <button type="submit" className="rounded border px-3 py-1">Süz</button>
        <div className="ml-auto flex gap-3">
          <a href={href(f, {}).replace("/bulgular", "/bulgular/disa-aktar")} className="rounded border px-3 py-1">Excel&apos;e aktar (CSV)</a>
          <Link href="/bulgular/sahalar" className="rounded border px-3 py-1">Denetim sahaları</Link>
          {canCreate && <Link href="/bulgular/yeni" className="rounded bg-slate-900 px-3 py-1 text-white">Yeni bulgu</Link>}
        </div>
      </form>

      {all.some((r) => r.due_status === "overdue" && r.source !== "hizmet_saglayici") && (
        <p className="mb-3 text-xs text-red-800">
          Ek süreler dahil süresinde kapanmayan {all.filter((r) => r.due_status === "overdue" && r.source !== "hizmet_saglayici").length} bulgu her pazartesi sorumlu müdüre bildirilir ve yönetim değerlendirmesinde görüşülür (SHT-UYUMLULUK İZLEME 9(16)).
        </p>
      )}
      {rows.length === 0 ? (
        <p className="text-slate-500">Bu süzgeçle bulgu yok.</p>
      ) : (
        <table className="w-full text-left text-sm">
          <thead>
            <tr className="border-b"><th className="py-2">No</th><th>Seviye</th><th>Bulgu</th><th>Saha</th><th>Madde</th><th>Sorumlu</th><th>Durum</th><th>Vade</th></tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id} className="border-b align-top">
                <td className="whitespace-nowrap py-2"><Link href={`/bulgular/${r.id}`} className="font-medium hover:underline">{r.number}</Link></td>
                <td><span className={`whitespace-nowrap rounded px-2 py-0.5 text-xs ${LEVEL_CLASS[r.level]}`}>{LEVEL_LABEL[r.level]}</span>
                  {r.escalated_at && <span className="block text-xs text-slate-500">Seviye 2&apos;den yükseldi</span>}</td>
                <td className="py-2">
                  {r.provider_name && <span className="block text-xs text-slate-600">{r.provider_name}</span>}
                  {r.title}
                  {r.repeat_of_number && <span className="ml-2 rounded bg-red-100 px-1 text-xs text-red-800">Tekrar: {r.repeat_of_number}</span>}
                </td>
                <td>{r.area_code}</td>
                <td className="text-xs">{r.regulation_code ? `${r.regulation_code} ${r.requirement_ref}` : "-"}</td>
                <td>{r.owner_name}</td>
                <td className="text-xs">{STATUS_LABEL[r.status]}</td>
                <td className="whitespace-nowrap">
                  <span className={`rounded px-2 py-0.5 text-xs ${DUE_CLASS[r.due_status]}`}>
                    {r.awaiting_delivery ? "Teslim teyidi bekleniyor" : r.due_date ? formatDate(r.due_date) : DUE_STATUS_LABEL[r.due_status]}
                  </span>
                  {r.extended && <span className="ml-1 text-xs text-slate-500">(uzatıldı)</span>}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </>
  );
}

export default function FindingsPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  return (
    <main className="mx-auto max-w-6xl p-6">
      <AppNav />
      <h1 className="mb-6 text-2xl font-semibold">Bulgular</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <FindingsContent searchParams={searchParams} />
      </Suspense>
    </main>
  );
}
