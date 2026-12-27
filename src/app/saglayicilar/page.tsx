import Link from "next/link";
import { redirect } from "next/navigation";
import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { AUDIT_ROW_COLUMNS, auditPhase, type AuditRow } from "@/lib/providers/audits";
import { listState, type RegisterRow, type Suggestion } from "@/lib/providers/labels";
import { pendingDecisions, upcoming, type OpenFinding, type OpenItem } from "@/lib/providers/overview";
import { providerSession } from "./session";
import { ProviderShell } from "./shell";

async function OverviewContent() {
  const { supabase, userId, full, isDirector, isAccountable } = await providerSession();
  if (!full) redirect("/saglayicilar/onayli");
  const [register, audits, findings, items, suggestions] = await Promise.all([
    supabase.from("provider_register").select("*").returns<RegisterRow[]>(),
    supabase.from("audits_status").select(AUDIT_ROW_COLUMNS).not("provider_service_id", "is", null).not("status", "in", "(raporlandi,iptal)").returns<AuditRow[]>(),
    supabase.from("findings_status").select("id, number, provider_service_id, provider_name, due_date").not("provider_service_id", "is", null).neq("status", "kapandi").neq("level", "gozlem").returns<OpenFinding[]>(),
    // Görevlerim ile aynı kaynak: kişinin kendi açık işleri.
    supabase.from("due_items").select("source_table, source_id, due_date").eq("owner_id", userId).eq("state", "open").like("source_table", "provider_%").returns<OpenItem[]>(),
    supabase.rpc("provider_suggestions").returns<Suggestion[]>(),
  ]);
  const failed = register.error ?? audits.error ?? findings.error ?? items.error ?? suggestions.error;
  if (failed) {
    console.error("genel bakış sorgusu başarısız:", failed.message);
    return <p className="text-red-700">Genel bakış yüklenemedi, sayfayı yenileyin.</p>;
  }
  const today = istanbulToday();
  const rows = register.data ?? [];
  const open = audits.data ?? [];
  const openFindings = findings.data ?? [];
  const decisions = pendingDecisions(items.data ?? [], rows, Array.isArray(suggestions.data) ? suggestions.data : [], open.filter((a) => a.status === "onay_bekliyor" && isDirector));
  const groups = upcoming(rows, open, openFindings, today);
  const lateFindings = openFindings.filter((f) => f.due_date !== null && f.due_date < today).length;
  const lateAudits = open.filter((a) => auditPhase(a, today) === "gecikti").length;
  const counts = [
    { label: "Onaylı listede", value: rows.filter((r) => r.listed).length, late: 0, href: "/saglayicilar/onayli" },
    { label: "Hizmet alınmayan", value: rows.filter((r) => r.status !== "cikarildi" && listState(r).label === "Hizmet alınmaz").length, late: 0, href: "/saglayicilar/firmalar" },
    { label: "Açık bulgu", value: openFindings.length, late: lateFindings, href: "/saglayicilar/bulgular" },
    { label: "Planlı denetim", value: open.filter((a) => a.status === "planlandi").length, late: lateAudits, href: "/saglayicilar/takvim" },
  ];

  return (
    <div className="space-y-8 text-sm">
      {(isDirector || isAccountable) && (
        <section>
          <h2 className="mb-3 text-lg font-semibold">Kararınızı bekleyenler</h2>
          {decisions.length === 0 && <p className="text-slate-600">Bekleyen karar yok.</p>}
          <ul className="space-y-3">
            {decisions.map((d) => (
              <li key={d.key} className="flex flex-wrap items-center justify-between gap-3 rounded border-2 border-slate-900 p-4">
                <div className="min-w-0 flex-1 basis-64">
                  <p className="font-semibold">{d.question}</p>
                  <p>{d.firm}</p>
                  {d.reasons.map((r) => <p key={r} className="text-slate-700">{r}</p>)}
                  <p className={d.due < today ? "font-medium text-red-800" : "text-slate-600"}>Son gün: {formatDate(d.due)}{d.due < today && " (geçti)"}</p>
                </div>
                <Link href={d.href} aria-label={`${d.question} ${d.firm}`} className="rounded bg-slate-900 px-4 py-2 text-white">Karar ver</Link>
              </li>
            ))}
          </ul>
        </section>
      )}

      <section>
        <h2 className="sr-only">Sayılar</h2>
        <ul className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          {counts.map((c) => (
            <li key={c.label}>
              <Link href={c.href} className="block h-full rounded border p-4 hover:bg-slate-50">
                <span className="block text-2xl font-semibold">{c.value}</span>
                <span className="block">{c.label}</span>
                {c.late > 0 && <span className="block font-medium text-red-800">{c.late} gecikmiş</span>}
              </Link>
            </li>
          ))}
        </ul>
      </section>

      <section>
        <h2 className="mb-3 text-lg font-semibold">Önümüzdeki 90 gün</h2>
        {groups.length === 0 && <p className="text-slate-600">Önümüzdeki 90 günde tarih yok.</p>}
        <div className="space-y-5">
          {groups.map((g) => (
            <div key={g.title}>
              <h3 className={`mb-2 font-semibold ${g.late ? "text-red-800" : ""}`}>{g.title}</h3>
              <ul className="divide-y rounded border">
                {g.items.map((i) => (
                  <li key={i.key}>
                    <Link href={i.href} className="grid gap-x-4 px-3 py-2 hover:bg-slate-50 sm:grid-cols-[6rem_1fr_1fr]">
                      <span className={g.late ? "font-medium text-red-800" : ""}>{formatDate(i.day)}</span><span>{i.firm}</span><span className="text-slate-700">{i.what}</span>
                    </Link>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </section>
      {(isDirector || isAccountable) && <p><Link href="/saglayicilar/rapor" className="underline">Üç aylık rapor</Link></p>}
    </div>
  );
}

export default function OverviewPage() {
  return <ProviderShell title="Genel bakış"><OverviewContent /></ProviderShell>;
}
