import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { RefBadges } from "@/components/ref-badges";
import { ActionForm } from "@/app/bulgular/action-form";
import { createTemplateFromBank } from "../../actions";
import { SelectAll } from "./select-all";

const INPUT = "rounded border px-2 py-1";
const BTN = "rounded bg-slate-900 px-3 py-1 text-white";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CODE = /^[A-Z0-9-]+$/;
// Türkiye yetki alanında birincil otoriteler (uyum matrisindeki JURISDICTIONS.TR ile aynı).
const DEFAULT_AUTHORITIES = ["SHGM", "UAB", "HMB"];

type Search = Promise<Record<string, string | string[] | undefined>>;
type Question = { id: string; key: string; section: string | null; question: string };
type Ref = { id: string; question_id: string; note: string | null; authority_code: string; regulation_code: string; ref: string; needs_review: boolean };

async function NewTemplateContent({ searchParams }: { searchParams: Search }) {
  await io();
  const sp = await searchParams;
  const areaId = typeof sp.saha === "string" && UUID.test(sp.saha) ? sp.saha : null;
  if (!areaId) notFound();
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const [{ data: area }, { data: all }, { data: isCm }, { data: current }] = await Promise.all([
    supabase.from("audit_areas").select("id, code, name").eq("id", areaId).maybeSingle(),
    supabase.from("checklist_questions").select("topic").eq("active", true),
    supabase.rpc("is_cm_editor"),
    supabase.from("checklist_templates").select("title").eq("area_id", areaId).eq("active", true).maybeSingle(),
  ]);
  if (!area) notFound();
  if (!isCm) return <p className="text-slate-500">Kontrol formunu uyum yöneticisi oluşturur.</p>;

  const topics = [...new Set((all ?? []).map((q) => q.topic))].sort();
  const want = typeof sp.konu === "string" ? sp.konu.toUpperCase() : area.code;
  const topic = CODE.test(want) && topics.includes(want) ? want : topics.includes(area.code) ? area.code : topics[0] ?? "";

  const { data: questions } = await supabase.from("checklist_questions").select("id, key, section, question")
    .eq("topic", topic).eq("active", true).order("sort_order").returns<Question[]>();
  const ids = (questions ?? []).map((q) => q.id);
  const { data: refs } = ids.length
    ? await supabase.from("checklist_question_refs_status")
      .select("id, question_id, note, authority_code, regulation_code, ref, needs_review")
      .eq("active", true).in("question_id", ids).order("sort_order").returns<Ref[]>()
    : { data: [] as Ref[] };
  const authorities = [...new Set((refs ?? []).map((r) => r.authority_code))].sort();
  const primary = authorities.filter((a) => DEFAULT_AUTHORITIES.includes(a));
  const defaults = primary.length ? primary : authorities;

  return (
    <>
      <p className="mb-3 text-sm">Saha: <span className="font-medium">{area.code} — {area.name}</span>
        {current && <span className="text-amber-800"> · Bu form etkin “{current.title}” formunun yerine geçer (yapılmış denetimler etkilenmez).</span>}
      </p>
      <nav className="mb-4 flex flex-wrap items-center gap-2 text-sm">
        <span className="text-slate-500">Bankadaki konu:</span>
        {topics.map((t) => (
          <Link key={t} href={`/denetim/formlar/yeni?saha=${area.id}&konu=${t}`}
            className={`rounded border px-2 py-0.5 ${t === topic ? "bg-slate-900 text-white" : "hover:bg-slate-100"}`}>{t}</Link>
        ))}
      </nav>
      {(questions ?? []).length === 0 ? (
        <p className="text-slate-500">Bankada bu konuda soru yok. <Link href="/denetim/formlar/banka" className="underline">Soru bankası</Link></p>
      ) : (
        <ActionForm action={createTemplateFromBank} className="space-y-4 text-sm">
          <input type="hidden" name="area_id" value={area.id} />
          <label className="flex max-w-md flex-col gap-1">Form adı
            <input name="title" className={INPUT} defaultValue={`${area.code} kontrol formu`} required />
          </label>
          <fieldset className="rounded border p-3">
            <legend className="px-1 text-slate-600">Referansları gösterilecek otoriteler</legend>
            <div className="flex flex-wrap gap-4">
              {authorities.map((a) => (
                <label key={a} className="flex items-center gap-1">
                  <input type="checkbox" name="authority" value={a} defaultChecked={defaults.includes(a)} /> {a}
                </label>
              ))}
            </div>
            <p className="mt-1 text-xs text-slate-500">Denetimde her sorunun altında yalnız seçilen otoritelerin maddeleri görünür ve uyum matrisine yalnız onlar işlenir.</p>
          </fieldset>
          <div className="flex items-center justify-between">
            <h2 className="font-semibold">Sorular ({(questions ?? []).length})</h2>
            <SelectAll name="question_id" />
          </div>
          <ol className="space-y-2">
            {(questions ?? []).map((q, n, list) => {
              const head = q.section && (n === 0 || list[n - 1].section !== q.section) ? q.section : null;
              return (
                <li key={q.id}>
                  {head && <h3 className="mb-1 mt-3 font-medium text-slate-700">{head}</h3>}
                  <label className="flex gap-2 rounded border p-2">
                    <input type="checkbox" name="question_id" value={q.id} defaultChecked className="mt-1" />
                    <span>
                      <span className="text-slate-500">{q.key}</span> {q.question}
                      <RefBadges refs={(refs ?? []).filter((r) => r.question_id === q.id).map((r) => ({
                        key: r.id, label: `${r.regulation_code} ${r.ref}`, authority: r.authority_code, note: r.note, stale: r.needs_review,
                      }))} />
                    </span>
                  </label>
                </li>
              );
            })}
          </ol>
          <button type="submit" className={BTN}>Form oluştur</button>
        </ActionForm>
      )}
    </>
  );
}

export default function NewTemplatePage({ searchParams }: { searchParams: Search }) {
  return (
    <main className="mx-auto w-full max-w-5xl p-6">
      <AppNav />
      <p className="mb-4 text-sm"><Link href="/denetim/formlar" className="hover:underline">← Kontrol formları</Link></p>
      <h1 className="mb-4 text-2xl font-semibold">Bankadan kontrol formu oluştur</h1>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <NewTemplateContent searchParams={searchParams} />
      </Suspense>
    </main>
  );
}
