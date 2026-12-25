import { istanbulToday } from "@/lib/notifications/dispatch";
import { INPUT } from "../fields";
import { FindingCards, PROVIDER_FINDING_COLUMNS, type ProviderFinding } from "../finding-cards";
import { requireFull } from "../session";
import { ProviderShell } from "../shell";

const VIEWS = [["acik", "Açık"], ["teslim", "Teslim teyidi bekleyen"], ["geciken", "Geciken"], ["kapandi", "Kapanan"], ["tumu", "Tümü"]] as const;
type Params = Promise<Record<string, string | string[] | undefined>>;

async function FindingsContent({ searchParams }: { searchParams: Params }) {
  const { supabase, isDirector } = await requireFull();
  const q = await searchParams;
  const view = VIEWS.find(([k]) => k === q.durum)?.[0] ?? "acik";
  let query = supabase.from("findings_status").select(PROVIDER_FINDING_COLUMNS).not("provider_service_id", "is", null);
  if (view === "kapandi") query = query.eq("status", "kapandi");
  else if (view !== "tumu") query = query.neq("status", "kapandi");
  if (view === "teslim") query = query.eq("awaiting_delivery", true);
  if (view === "geciken") query = query.eq("due_status", "overdue");
  const { data, error } = await query.order("due_date", { nullsFirst: true }).order("number").returns<ProviderFinding[]>();
  if (error) {
    console.error("sağlayıcı bulgusu sorgusu başarısız:", error.message);
    return <p className="text-red-700">Bulgular yüklenemedi, sayfayı yenileyin.</p>;
  }
  return (
    <>
      <form className="mb-4 flex items-end gap-3 text-sm">
        <label className="flex flex-col gap-1">Göster
          <select name="durum" defaultValue={view} className={INPUT}>{VIEWS.map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select>
        </label>
        <button type="submit" className="rounded border px-3 py-2">Süz</button>
      </form>
      <FindingCards supabase={supabase} findings={data ?? []} isDirector={isDirector} today={istanbulToday()} empty="Bu süzgeçle bulgu yok." />
    </>
  );
}

export default function ProviderFindingsPage({ searchParams }: { searchParams: Params }) {
  return <ProviderShell title="Bulgular"><FindingsContent searchParams={searchParams} /></ProviderShell>;
}
