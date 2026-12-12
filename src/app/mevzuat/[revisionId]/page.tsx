import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { AppNav } from "@/components/app-nav";
import { formatDate } from "@/lib/format";
import { withDepth } from "@/lib/regulations/tree";
import { pendingSections } from "@/lib/regulations/sections";
import { STATUS_LABEL, type RevisionStatus } from "@/lib/regulations/labels";
import { RequirementItem, type RequirementView } from "../requirement-item";
import { SuggestionPanel } from "../suggestion-panel";
import { ActivateRevision, CompleteReview } from "../revision-actions";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const FILTERS = [
  { key: "inceleme", label: "İnceleme bekliyor" },
  { key: "uyumsuz", label: "Ajan: uyumsuz" },
  { key: "reddedilen", label: "Reddedildi" },
  { key: "oneri", label: "Öneri bekliyor" },
  { key: "uygulanmaz-onerilen", label: "Uygulanmaz önerilen" },
] as const;

type Stats = {
  revision_id: string;
  authority_code: string;
  code: string;
  title: string;
  label: string;
  status: RevisionStatus;
  published_on: string | null;
  effective_on: string;
  source_path: string;
  total: number;
  verified: number;
  unverified: number;
  rejected: number;
  ai_pending: number;
  ai_mismatch: number;
  review_open: number;
  second_checked: number;
  accepted: number;
  applicable: number;
  applicability_open: number;
  added: number;
  modified: number;
  applicability_suggested: number;
  suggested_not_applicable: number;
};

type CorrectionRow = { requirement_id: string; reason: string; corrected_at: string };
type PendingRow = { id: string; ref: string; applicability: string; applicability_suggestion: string | null };
type Row = Omit<RequirementView, "depth" | "correction"> & { parent_id: string | null };

const correctionDate = new Intl.DateTimeFormat("tr-TR", { timeZone: "Europe/Istanbul", day: "2-digit", month: "2-digit", year: "numeric" });

async function RevisionContent({
  params,
  searchParams,
}: {
  params: Promise<{ revisionId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  // Supabase oturum kontrolü Date.now() kullanır; içerik istek anında üretilir.
  await io();
  const { revisionId } = await params;
  const { durum } = await searchParams;
  if (!UUID.test(revisionId)) notFound();
  const filter = FILTERS.find((f) => f.key === durum)?.key ?? null;

  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const loadItems = async () => {
    try {
      const data = await fetchAll<Row>((from, to) => {
        let query = supabase
          .from("requirements")
          .select("id, parent_id, ref, heading, body, verification, verification_note, ai_check, ai_check_note, second_check, second_check_note, needs_human_review, applicability, applicability_note, applicability_suggestion, applicability_suggestion_note, change")
          .eq("revision_id", revisionId)
          .order("sort_order")
          .order("id");
        if (filter === "inceleme") query = query
            .eq("needs_human_review", true)
            .eq("verification", "unverified")
            // Kapalı inceleme: ilk ve ikinci ajan ikisi de uyumlu. Geri kalan her şey açıktır (second_check boş dahil).
            .or("ai_check.neq.match,second_check.is.null,second_check.neq.match");
        if (filter === "uyumsuz") query = query.eq("ai_check", "mismatch");
        if (filter === "reddedilen") query = query.eq("verification", "rejected");
        if (filter === "oneri") query = query.eq("applicability", "undetermined").neq("verification", "rejected").not("applicability_suggestion", "is", null);
        if (filter === "uygulanmaz-onerilen") query = query.eq("applicability", "undetermined").neq("verification", "rejected").eq("applicability_suggestion", "not_applicable");
        return query.range(from, to).returns<Row[]>();
      });
      return { data, error: null };
    } catch (e) {
      return { data: null, error: { message: e instanceof Error ? e.message : String(e) } };
    }
  };

  // Bölüm paneli süzgeçten bağımsızdır: revizyonun onay bekleyen tüm önerileri.
  const loadPending = async () => {
    try {
      const data = await fetchAll<PendingRow>((from, to) =>
        supabase
          .from("requirements")
          .select("id, ref, applicability, applicability_suggestion")
          .eq("revision_id", revisionId)
          .eq("applicability", "undetermined")
          .neq("verification", "rejected")
          .not("applicability_suggestion", "is", null)
          .order("sort_order")
          .order("id")
          .range(from, to)
          .returns<PendingRow[]>(),
      );
      return { data, error: null };
    } catch (e) {
      return { data: null, error: { message: e instanceof Error ? e.message : String(e) } };
    }
  };

  const [stats, items, pending, editor, review, corrections] = await Promise.all([
    supabase.from("regulation_revision_stats").select("*").eq("revision_id", revisionId).maybeSingle<Stats>(),
    loadItems(),
    loadPending(),
    supabase.rpc("is_library_editor"),
    supabase
      .from("due_items")
      .select("id")
      .eq("source_table", "regulation_revisions")
      .eq("source_id", revisionId)
      .eq("owner_id", user.id)
      .eq("state", "open"),
    // Yürürlükteki metinde yapılmış denetim izli düzeltmeler (az sayıda; en yenisi gösterilir).
    supabase
      .from("requirement_text_corrections")
      .select("requirement_id, reason, corrected_at")
      .eq("revision_id", revisionId)
      .order("corrected_at")
      .returns<CorrectionRow[]>(),
  ]);

  if (stats.error || items.error || pending.error || editor.error || review.error || corrections.error) {
    for (const r of [stats, items, pending, editor, review, corrections]) if (r.error) console.error("revizyon sayfası sorgusu başarısız:", r.error.message);
    return <p className="text-red-700">Mevzuat yüklenemedi, lütfen sayfayı yenileyin.</p>;
  }
  const s = stats.data;
  if (!s) notFound();

  const isEditor = editor.data === true;
  const canVerify = isEditor && s.status === "draft";
  const canDecide = isEditor && s.status !== "superseded";
  // Önceki revizyonla karşılaştırılmış (en az bir madde "Yeni" değil) ise değişiklik rozetleri gösterilir.
  const showChange = s.added < s.total;
  const correctionById = new Map(
    (corrections.data ?? []).map((c) => [c.requirement_id, { date: correctionDate.format(new Date(c.corrected_at)), reason: c.reason }]),
  );
  const rows = withDepth(items.data ?? []).map((r) => ({ ...r, correction: correctionById.get(r.id) ?? null }));
  const sections = pendingSections(pending.data ?? []);

  const cards: [string, number][] = [
    ["Toplam", s.total],
    ["Ajan bekliyor", s.ai_pending],
    ["Ajan: uyumsuz", s.ai_mismatch],
    ["2. ajan kontrolü", s.second_checked],
    ["İnceleme bekliyor", s.review_open],
    ["Kabul edildi", s.accepted],
    ["Reddedildi", s.rejected],
    ["Uygulanır", s.applicable],
    ["Karar bekliyor", s.applicability_open],
    ["Öneri bekliyor", s.applicability_suggested],
  ];

  return (
    <>
      <div className="mb-4">
        <h1 className="text-2xl font-semibold">{s.code} · {s.label}</h1>
        <p className="text-slate-700">{s.title}</p>
        <p className="mt-1 text-sm text-slate-600">
          {s.authority_code} · {STATUS_LABEL[s.status]} · Yürürlük {formatDate(s.effective_on)}
          {s.published_on && <> · Yayım {formatDate(s.published_on)}</>}
        </p>
        <p className="mt-1 break-all text-xs text-slate-500">Kaynak: Dropbox {s.source_path}</p>
      </div>

      <div className="mb-6 grid grid-cols-2 gap-3 md:grid-cols-4">
        {cards.map(([label, n]) => (
          <div key={label} className="rounded bg-slate-100 p-3">
            <div className="text-xs">{label}</div>
            <div className="text-2xl font-bold">{n}</div>
          </div>
        ))}
      </div>

      <div className="mb-6 flex flex-wrap gap-4">
        {isEditor && s.status === "draft" && (
          <ActivateRevision revisionId={s.revision_id} aiPending={s.ai_pending} reviewOpen={s.review_open} accepted={s.accepted} />
        )}
        {(review.data ?? []).length > 0 && <CompleteReview revisionId={s.revision_id} />}
      </div>

      {(sections.length > 0 || canDecide) && (
        <SuggestionPanel revisionId={s.revision_id} sections={sections} canDecide={canDecide} />
      )}

      <div className="mb-2 flex flex-wrap gap-3 text-sm">
        <Link
          href={`/mevzuat/${s.revision_id}`}
          aria-current={filter ? undefined : "page"}
          className={filter ? "hover:underline" : "font-semibold"}
        >
          Tümü
        </Link>
        {FILTERS.map((f) => (
          <Link
            key={f.key}
            href={`/mevzuat/${s.revision_id}?durum=${f.key}`}
            aria-current={filter === f.key ? "page" : undefined}
            className={filter === f.key ? "font-semibold" : "hover:underline"}
          >
            {f.label}
          </Link>
        ))}
      </div>

      {rows.length === 0 ? (
        <p className="text-slate-500">Bu filtrede madde yok.</p>
      ) : (
        <ul>
          {rows.map((r) => (
            <RequirementItem
              key={r.id}
              item={r}
              revisionId={s.revision_id}
              canVerify={canVerify}
              canDecide={canDecide}
              showChange={showChange}
            />
          ))}
        </ul>
      )}
    </>
  );
}

export default function RevisionPage({ params, searchParams }: PageProps<"/mevzuat/[revisionId]">) {
  return (
    <main className="mx-auto max-w-5xl p-6">
      <AppNav />
      <Link href="/mevzuat" className="mb-4 inline-block text-sm hover:underline">← Mevzuat listesi</Link>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <RevisionContent params={params} searchParams={searchParams} />
      </Suspense>
    </main>
  );
}
