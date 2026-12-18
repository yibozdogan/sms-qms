import type { ReactNode } from "react";
import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { loadBaseline, loadDecisions } from "@/lib/compliance/load";
import { DecisionPanel } from "./decision-panel";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { formatDate } from "@/lib/format";
import { CM_FILTERS, CM_FILTER_LABEL, applyCmFilter, cmKey, indexCmStatus, parseCmFilter, type CmFilter, type CmStatus } from "@/lib/compliance/cm-status";
import { AutoSelect } from "./auto-select";
import {
  CELL_STATES, CELL_STATE_LABEL, COVERAGE_KIND_LABEL, ITEM_STATES, ITEM_STATE_LABEL,
  cellLabel, cellView, roleOf, sortByRole, JURISDICTIONS, DEFAULT_JURISDICTION, ROLE_LABEL, SCOPES, SCOPE_LABEL, type Role, countByState, stateOf, COLUMN_ONLY_STATES, NO_MANUAL_STATES, EXTRA_CELL_LABEL, type TraceItem, documents, filterItems, paginate, parseFilters, placesOf,
  type Baseline, type CellState, type Filters,
} from "@/lib/compliance/traceability";

const PAGE_SIZE = 100;

const CELL_CLASS: Record<CellState, string> = {
  yesil: "bg-green-500/80 text-green-950",
  acik_yesil: "bg-green-100 text-green-900",
  sari: "bg-yellow-100 text-yellow-900",
  kirmizi: "bg-red-400/80 text-red-950",
  omb: "bg-violet-200 text-violet-950",
};
// İkincil / yabancı otorite mevzuatında karşılanan hücreler mavi tonda: birincil uyumla karışmasın.
const SECONDARY_CLASS: Partial<Record<CellState, string>> = {
  yesil: "bg-sky-500/70 text-sky-950",
  acik_yesil: "bg-sky-100 text-sky-900",
};
const ROLE_BADGE: Record<Role, string> = { birincil: "", ikincil: "bg-sky-100 text-sky-800", yabanci: "bg-amber-100 text-amber-800" };
const BASKA_CLASS = "bg-slate-200 text-slate-700";
const HEDEF_BOS_CLASS = "border-2 border-dashed border-red-300 text-red-800";

const PLACE_LABEL = { matris: "uyum matrisi", govde: "metin", icerik: "içerik" } as const;

function query(f: Filters, page: number, cm: CmFilter | null = null): string {
  const p = new URLSearchParams();
  if (cm) p.set("cm", cm);
  if (f.durum) p.set("durum", f.durum);
  if (f.kolon) p.set("kolon", f.kolon);
  if (f.belge) p.set("belge", f.belge);
  if (f.q) p.set("q", f.q);
  if (f.yetki !== DEFAULT_JURISDICTION) p.set("yetki", f.yetki);
  if (f.kapsam !== "atifli") p.set("kapsam", f.kapsam);
  if (page > 1) p.set("sayfa", String(page));
  const s = p.toString();
  return s ? `/uyum?${s}` : "/uyum";
}

function PlaceList({ places }: { places: ReturnType<typeof placesOf> }) {
  return (
    <ul className="space-y-2">
      {places.map((p, i) => (
        <li key={i} className="border-t pt-2 first:border-t-0 first:pt-0">
          <div className="font-medium">
            {p.dokuman} {p.bolum} {p.baslik && p.baslik !== p.bolum ? `— ${p.baslik.replace(/^[0-9.]+ /, "")}` : ""}
          </div>
          <div className="text-slate-500">
            {PLACE_LABEL[p.yer]} · {COVERAGE_KIND_LABEL[p.tur] ?? p.tur}{p.atif ? ` · atıf: ${p.atif}` : ""}
          </div>
          {p.metin && <div className="mt-1 text-slate-600">{p.metin}</div>}
        </li>
      ))}
    </ul>
  );
}

function Popover({ cls, label, title, heading, children }: { cls: string; label: string; title: string; heading: string; children: ReactNode }) {
  return (
    <td className={`border px-1 py-1 align-top text-xs ${cls}`}>
      <details className="relative">
        <summary className="cursor-pointer list-none" title={`${title} — ayrıntı için tıkla`}>{label}</summary>
        <div className="absolute right-0 z-10 mt-1 w-[28rem] rounded border bg-white p-3 text-left text-xs text-slate-800 shadow-lg">
          <p className="mb-2 font-semibold">{heading}</p>
          {children}
        </div>
      </details>
    </td>
  );
}

function MatrixCell({ baseline, column, item, wide, role }: { baseline: Baseline; column: string; item: TraceItem; wide: boolean; role: Role }) {
  const v = cellView(item, column);
  if (!v) return <td className="border" />;
  const plain = (cls: string, text: string, title: string) => (
    <td className={`border px-1 py-1 align-top text-xs ${cls}`} title={title}>{text}</td>
  );
  if (v.kind === "hedef_bos") return plain(HEDEF_BOS_CLASS, "atıf yok", EXTRA_CELL_LABEL.hedef_bos);
  if (v.kind === "kirmizi") return plain(CELL_CLASS.kirmizi, "EKSİK", CELL_STATE_LABEL.kirmizi);
  if (v.kind === "omb") return plain(CELL_CLASS.omb, "OM-B'de olmalı", CELL_STATE_LABEL.omb);
  if (v.kind === "baska") {
    return (
      <Popover cls={BASKA_CLASS} label={`→ ${v.others.join(", ")}`} title={EXTRA_CELL_LABEL.baska}
        heading={`${column} konusu · ${v.others.join(", ")} içinde karşılanıyor`}>
        {v.others.map((c) => (
          <div key={c} className="mb-2">
            <p className="font-medium text-slate-600">{c} · {CELL_STATE_LABEL[item.kapsama[c].durum]}</p>
            <PlaceList places={placesOf(baseline, item.kapsama[c])} />
          </div>
        ))}
      </Popover>
    );
  }
  const places = placesOf(baseline, v.cov);
  return (
    <Popover cls={(role !== "birincil" && SECONDARY_CLASS[v.kind]) || CELL_CLASS[v.kind]} label={cellLabel(column, places, wide ? 120 : 40)}
      title={`${CELL_STATE_LABEL[v.kind]}${role !== "birincil" ? ` (${ROLE_LABEL[role].toLocaleLowerCase("tr")} mevzuat)` : ""}`}
      heading={`${column} · ${CELL_STATE_LABEL[v.kind]}${role !== "birincil" ? ` · ${ROLE_LABEL[role]} mevzuat` : ""}`}>
      <PlaceList places={places} />
    </Popover>
  );
}

function CmBadges({ status, code, ref_ }: { status: CmStatus | undefined; code: string; ref_: string }) {
  if (!status || (status.checked_count === 0 && status.finding_count === 0)) return null;
  const findingsHref = `/bulgular?durum=tumu&mevzuat=${encodeURIComponent(code)}&madde=${encodeURIComponent(ref_)}`;
  return (
    <div className="mt-1 flex flex-wrap gap-1 text-[10px]">
      {status.last_checked_on && (
        <span className="rounded bg-indigo-50 px-1 text-indigo-800" title={`${status.checked_count} kontrol formu satırında denetlendi`}>
          Denetim {formatDate(status.last_checked_on)}
        </span>
      )}
      {status.open_finding_count > 0 ? (
        <Link href={findingsHref} className={`rounded px-1 ${status.overdue_finding_count > 0 ? "bg-red-600 text-white" : "bg-red-100 text-red-800"}`}>
          {status.open_finding_count} açık bulgu{status.overdue_finding_count > 0 ? ` (${status.overdue_finding_count} gecikmiş)` : ""}
        </Link>
      ) : status.finding_count > 0 ? (
        <Link href={findingsHref} className="rounded bg-slate-100 px-1 text-slate-600">{status.finding_count} kapanmış bulgu</Link>
      ) : null}
    </div>
  );
}

async function MatrixContent({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  // Supabase oturum kontrolü Date.now() kullanır; içerik istek anında üretilir.
  await io();
  const params = await searchParams;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  let baseline: Baseline;
  try {
    baseline = await loadBaseline();
  } catch (e) {
    console.error("uyum baseline'ı okunamadı:", e);
    return <p className="text-red-700">Uyum matrisi yüklenemedi.</p>;
  }

  const columns = baseline.meta.kolonlar;
  const docs = documents(baseline.items);
  const filters = parseFilters(params, columns, docs);
  const jurisdiction = JURISDICTIONS[filters.yetki];
  const counts = countByState(filterItems(baseline.items, { ...filters, durum: null }), filters.kolon);
  const shown = filters.kolon ? [filters.kolon] : columns;
  // Compliance Monitoring özeti: madde bazında son denetim ve açık bulgular (veritabanından, çağıranın yetkisiyle).
  const cm = parseCmFilter(params.cm);
  let cmIndex = new Map<string, CmStatus>();
  try {
    cmIndex = indexCmStatus(await fetchAll<CmStatus>((from, to) =>
      supabase.from("requirement_cm_status").select("*").order("regulation_code").order("ref").range(from, to)));
  } catch (e) {
    console.error("requirement_cm_status sorgusu başarısız:", e);
  }
  const filtered = applyCmFilter(sortByRole(filterItems(baseline.items, filters), jurisdiction), cmIndex, cm);
  const sayfa = Number(Array.isArray(params.sayfa) ? params.sayfa[0] : params.sayfa);
  const { rows, page, pages } = paginate(filtered, sayfa, PAGE_SIZE);

  const { data: revs } = await supabase
    .from("regulation_revision_stats")
    .select("revision_id, code, status")
    .neq("status", "superseded")
    .returns<{ revision_id: string; code: string; status: string }[]>();
  const revisionOf = new Map((revs ?? []).map((r) => [r.code, r.revision_id]));
  const editor = await supabase.rpc("is_library_editor");
  const decisions = editor.data === true ? await loadDecisions().catch(() => null) : null;

  return (
    <>
      <p className="mb-4 text-sm text-slate-600">
        Baseline {baseline.meta.baseline} · {baseline.items.length} madde · Kaynak: {baseline.meta.kaynak}. Renkli hücreye tıklayınca el
        kitabındaki bölüm ve paragraflar açılır. Eşleme otomatiktir; kesin hüküm değil, gözden geçirme listesidir.
      </p>

      {decisions && (
        <DecisionPanel
          counts={{
            applicable: decisions.items.filter((d) => d.karar === "applicable").length,
            notApplicable: decisions.items.filter((d) => d.karar === "not_applicable").length,
            conflicts: decisions.items.filter((d) => d.karar === null).length,
          }}
          conflicts={decisions.items
            .filter((d) => d.karar === null)
            .map((d) => ({ belge: d.belge, ref: d.ref, href: revisionOf.has(d.belge) ? `/mevzuat/${revisionOf.get(d.belge)}` : null }))}
        />
      )}

      <div className="mb-4 flex flex-wrap gap-3 text-xs">
        {CELL_STATES.map((s) => (
          <span key={s} className="flex items-center gap-1">
            <span className={`inline-block h-3 w-5 rounded-sm ${CELL_CLASS[s]}`} /> {CELL_STATE_LABEL[s]}
          </span>
        ))}
        <span className="flex items-center gap-1"><span className={`inline-block h-3 w-5 rounded-sm ${SECONDARY_CLASS.yesil}`} /> İkincil / yabancı mevzuat atfıyla karşılanıyor</span>
        <span className="flex items-center gap-1"><span className={`inline-block h-3 w-5 rounded-sm ${BASKA_CLASS}`} /> Bu el kitabının konusu, başka el kitabında karşılanıyor</span>
        <span className="flex items-center gap-1"><span className={`inline-block h-3 w-5 rounded-sm ${HEDEF_BOS_CLASS}`} /> Bu el kitabının konusu, atıf yok</span>
      </div>

      <div className="mb-3 flex flex-wrap gap-2 text-sm">
        <Link href={query({ ...filters, durum: null }, 1, cm)} className={`rounded border px-2 py-1 ${!filters.durum ? "bg-slate-800 text-white" : ""}`}>
          Tümü ({Object.values(counts).reduce((a, b) => a + b, 0)})
        </Link>
        {ITEM_STATES.filter((s) => (filters.kolon || !COLUMN_ONLY_STATES.includes(s)) && !NO_MANUAL_STATES.includes(s)).map((s) => (
          <Link key={s} href={query({ ...filters, durum: s }, 1, cm)} className={`rounded border px-2 py-1 ${filters.durum === s ? "bg-slate-800 text-white" : ""}`}>
            {ITEM_STATE_LABEL[s]} ({counts[s]})
          </Link>
        ))}
        <span className="ml-2 self-center text-xs text-slate-500">El kitabı gerekmez:</span>
        {ITEM_STATES.filter((s) => NO_MANUAL_STATES.includes(s)).map((s) => (
          <Link key={s} href={query({ ...filters, durum: s }, 1, cm)} className={`rounded border border-dashed px-2 py-1 text-slate-600 ${filters.durum === s ? "bg-slate-800 text-white" : ""}`}>
            {ITEM_STATE_LABEL[s]} ({counts[s]})
          </Link>
        ))}
      </div>

      <form method="get" action="/uyum" className="mb-4 flex flex-wrap items-end gap-2 text-sm">
        {filters.durum && <input type="hidden" name="durum" value={filters.durum} />}
        <label className="flex flex-col">Denetim / bulgu
          <AutoSelect name="cm" defaultValue={cm ?? ""}>
            <option value="">Tümü</option>
            {CM_FILTERS.map((k) => <option key={k} value={k}>{CM_FILTER_LABEL[k]}</option>)}
          </AutoSelect>
        </label>
        <label className="flex flex-col">Yetki alanı
          <AutoSelect name="yetki" defaultValue={filters.yetki}>
            {Object.entries(JURISDICTIONS).map(([k, j]) => <option key={k} value={k}>{j.label}</option>)}
          </AutoSelect>
        </label>
        <label className="flex flex-col">Mevzuat kapsamı
          <AutoSelect name="kapsam" defaultValue={filters.kapsam}>
            {SCOPES.map((k) => <option key={k} value={k}>{SCOPE_LABEL[k]}</option>)}
          </AutoSelect>
        </label>
        <label className="flex flex-col">Mevzuat
          <AutoSelect name="belge" defaultValue={filters.belge ?? ""}>
            <option value="">Tümü</option>
            {docs.map((d) => <option key={d} value={d}>{d}</option>)}
          </AutoSelect>
        </label>
        <label className="flex flex-col">El kitabı
          <AutoSelect name="kolon" defaultValue={filters.kolon ?? ""}>
            <option value="">Tümü</option>
            {columns.map((c) => <option key={c} value={c}>{c}</option>)}
          </AutoSelect>
        </label>
        <label className="flex flex-col">Ref / başlık
          <input name="q" defaultValue={filters.q} className="rounded border px-2 py-1" placeholder="ör. ORO.GEN.200" />
        </label>
        <button type="submit" className="rounded bg-slate-800 px-3 py-1 text-white">Süz</button>
      </form>

      <div className="overflow-x-auto pb-96">
        <table className="w-full border-collapse text-left text-sm">
          <thead>
            <tr className="border-b bg-slate-50">
              <th className="px-1 py-2">Mevzuat</th><th className="px-1">Madde</th><th className="px-1">Durum{filters.kolon ? ` (${filters.kolon})` : ""}</th>
              {shown.map((c) => <th key={c} className={`px-1 text-xs ${filters.kolon ? "min-w-64" : "min-w-20"}`}>{c}</th>)}
            </tr>
          </thead>
          <tbody>
            {rows.map((it) => {
              const rev = revisionOf.get(it.belge);
              return (
                <tr key={`${it.slug}|${it.ref}`} className="border-b">
                  <td className="px-1 py-1 align-top text-xs">
                    {rev ? <Link href={`/mevzuat/${rev}`} className="hover:underline">{it.belge}</Link> : it.belge}
                    {roleOf(it, jurisdiction) !== "birincil" && (
                      <span className={`ml-1 mt-0.5 inline-block rounded px-1 text-[10px] ${ROLE_BADGE[roleOf(it, jurisdiction)]}`}>{ROLE_LABEL[roleOf(it, jurisdiction)]}</span>
                    )}
                  </td>
                  <td className="px-1 py-1 align-top">
                    <div className="font-medium">{it.ref}</div>
                    <div className="text-xs text-slate-600">{it.baslik}</div>
                    <CmBadges status={cmIndex.get(cmKey(it.belge, it.ref))} code={it.belge} ref_={it.ref} />
                  </td>
                  <td className="px-1 py-1 align-top text-xs" title={it.not}>{ITEM_STATE_LABEL[stateOf(it, filters.kolon)]}</td>
                  {shown.map((c) =>
                    <MatrixCell key={c} baseline={baseline} column={c} item={it} wide={shown.length === 1} role={roleOf(it, jurisdiction)} />,
                  )}
                </tr>
              );
            })}
          </tbody>
        </table>
        {rows.length === 0 && <p className="mt-4 text-slate-500">Bu süzgeçle madde yok.</p>}
      </div>

      {pages > 1 && (
        <nav className="mt-4 flex items-center gap-3 text-sm">
          {page > 1 && <Link href={query(filters, page - 1, cm)} className="hover:underline">← Önceki</Link>}
          <span>Sayfa {page} / {pages} ({filtered.length} madde)</span>
          {page < pages && <Link href={query(filters, page + 1, cm)} className="hover:underline">Sonraki →</Link>}
        </nav>
      )}
    </>
  );
}

export default function UyumPage({ searchParams }: PageProps<"/uyum">) {
  return (
    <main className="mx-auto max-w-[96rem] p-6">
      <AppNav />
      <h1 className="mb-2 text-2xl font-semibold">Uyum matrisi</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <MatrixContent searchParams={searchParams} />
      </Suspense>
    </main>
  );
}
