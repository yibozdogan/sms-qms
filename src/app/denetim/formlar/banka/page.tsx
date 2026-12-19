import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { io } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { AppNav } from "@/components/app-nav";
import { RefBadges } from "@/components/ref-badges";
import { ActionForm } from "@/app/bulgular/action-form";
import { addBankQuestion, addBankRef, deactivateBankRef, toggleBankQuestion } from "../../actions";

const INPUT = "rounded border px-2 py-1";
const BTN = "rounded bg-slate-900 px-3 py-1 text-white";
const BTN2 = "rounded border px-2 py-0.5 text-xs";
const CODE = /^[A-Z0-9-]+$/;

type Search = Promise<Record<string, string | string[] | undefined>>;
type Question = {
  id: string; key: string; topic: string; section: string | null; sort_order: number; question: string;
  checkpoints: string | null; evidence: string | null; active: boolean;
};
type Ref = {
  id: string; question_id: string; sort_order: number; note: string | null; active: boolean;
  authority_code: string; regulation_code: string; ref: string; needs_review: boolean;
};

async function BankContent({ searchParams }: { searchParams: Search }) {
  await io();
  const sp = await searchParams;
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const { data: all, error } = await supabase.from("checklist_questions").select("topic");
  if (error) {
    console.error("soru bankası sorgusu başarısız:", error.message);
    return <p className="text-red-700">Soru bankası yüklenemedi.</p>;
  }
  const topics = [...new Set((all ?? []).map((q) => q.topic))].sort();
  const want = typeof sp.konu === "string" ? sp.konu.toUpperCase() : "";
  const topic = CODE.test(want) ? want : topics[0] ?? "";

  const [questions, refs, revisions, isCm] = await Promise.all([
    supabase.from("checklist_questions").select("id, key, topic, section, sort_order, question, checkpoints, evidence, active")
      .eq("topic", topic).order("sort_order").returns<Question[]>(),
    supabase.from("checklist_question_refs_status")
      .select("id, question_id, sort_order, note, active, authority_code, regulation_code, ref, needs_review")
      .eq("active", true).order("sort_order").returns<Ref[]>(),
    supabase.from("regulation_revision_stats").select("revision_id, code, label").eq("status", "current").order("code"),
    supabase.rpc("is_cm_editor"),
  ]);
  const cm = !!isCm.data;
  const refsOf = (qid: string) => (refs.data ?? []).filter((r) => r.question_id === qid);

  return (
    <>
      <nav className="mb-4 flex flex-wrap gap-2 text-sm">
        {topics.map((t) => (
          <Link key={t} href={`/denetim/formlar/banka?konu=${t}`}
            className={`rounded border px-2 py-0.5 ${t === topic ? "bg-slate-900 text-white" : "hover:bg-slate-100"}`}>{t}</Link>
        ))}
        {topics.length === 0 && <span className="text-slate-500">Bankada soru yok. Soruları içe aktarın ya da aşağıdan ekleyin.</span>}
      </nav>

      <ol className="space-y-3 text-sm">
        {(questions.data ?? []).map((q, n, list) => {
          const head = q.section && (n === 0 || list[n - 1].section !== q.section) ? q.section : null;
          return (
            <li key={q.id}>
              {head && <h2 className="mb-2 mt-4 font-semibold">{head}</h2>}
              <div className={`rounded border p-3 ${q.active ? "" : "opacity-50"}`}>
                <div className="flex flex-wrap items-start justify-between gap-2">
                  <p className="font-medium"><span className="text-slate-500">{q.key}</span> {q.question}</p>
                  {cm && (
                    <ActionForm action={toggleBankQuestion} className="inline">
                      <input type="hidden" name="question_id" value={q.id} />
                      <input type="hidden" name="active" value={q.active ? "false" : "true"} />
                      <button type="submit" className={BTN2}>{q.active ? "Pasifleştir" : "Etkinleştir"}</button>
                    </ActionForm>
                  )}
                </div>
                <RefBadges refs={refsOf(q.id).map((r) => ({
                  key: r.id, label: `${r.regulation_code} ${r.ref}`, authority: r.authority_code, note: r.note, stale: r.needs_review,
                }))} />
                {(q.checkpoints || q.evidence) && (
                  <details className="mt-1 text-xs text-slate-700">
                    <summary className="cursor-pointer text-slate-500">Kontrol noktaları ve beklenen kanıt</summary>
                    {q.checkpoints && <p className="mt-1">{q.checkpoints}</p>}
                    {q.evidence && <p className="mt-1"><span className="font-medium">Kanıt:</span> {q.evidence}</p>}
                  </details>
                )}
                {cm && (
                  <details className="mt-2 text-xs">
                    <summary className="cursor-pointer text-slate-500">Referansları düzenle</summary>
                    <ul className="my-2 space-y-1">
                      {refsOf(q.id).map((r) => (
                        <li key={r.id} className="flex items-center gap-2">
                          {r.authority_code} · {r.regulation_code} {r.ref}
                          <ActionForm action={deactivateBankRef} className="inline">
                            <input type="hidden" name="ref_id" value={r.id} />
                            <button type="submit" className={BTN2}>Kaldır</button>
                          </ActionForm>
                        </li>
                      ))}
                    </ul>
                    <ActionForm action={addBankRef} okText="Referans eklendi." className="flex flex-wrap items-end gap-2">
                      <input type="hidden" name="question_id" value={q.id} />
                      <label className="flex flex-col gap-1">Mevzuat
                        <select name="revision_id" className={INPUT} required defaultValue="">
                          <option value="" disabled>Seçin</option>
                          {(revisions.data ?? []).map((v) => <option key={v.revision_id} value={v.revision_id}>{v.code} {v.label}</option>)}
                        </select>
                      </label>
                      <label className="flex flex-col gap-1">Madde<input name="ref" className={`${INPUT} w-36`} placeholder="Madde 7" required /></label>
                      <label className="flex min-w-48 flex-1 flex-col gap-1">Yetki alanına özel not<input name="note" className={INPUT} /></label>
                      <button type="submit" className={BTN2}>Ekle</button>
                    </ActionForm>
                  </details>
                )}
              </div>
            </li>
          );
        })}
      </ol>

      {cm && (
        <section className="mt-8 text-sm">
          <h2 className="mb-2 text-lg font-semibold">Bankaya soru ekle</h2>
          <ActionForm action={addBankQuestion} okText="Soru eklendi. Referanslarını sorunun altından ekleyin." className="grid grid-cols-2 gap-3">
            <label className="flex flex-col gap-1">Konu (saha kodu)<input name="topic" className={INPUT} defaultValue={topic} required /></label>
            <label className="flex flex-col gap-1">Bölüm<input name="section" className={INPUT} /></label>
            <label className="col-span-2 flex flex-col gap-1">Soru<input name="question" className={INPUT} required /></label>
            <label className="col-span-2 flex flex-col gap-1">Kontrol noktaları<textarea name="checkpoints" rows={2} className={INPUT} /></label>
            <label className="col-span-2 flex flex-col gap-1">Beklenen kanıt<input name="evidence" className={INPUT} /></label>
            <div><button type="submit" className={BTN}>Ekle</button></div>
          </ActionForm>
        </section>
      )}
    </>
  );
}

export default function BankPage({ searchParams }: { searchParams: Search }) {
  return (
    <main className="mx-auto w-full max-w-5xl p-6">
      <AppNav />
      <p className="mb-4 text-sm"><Link href="/denetim/formlar" className="hover:underline">← Kontrol formları</Link></p>
      <h1 className="mb-2 text-2xl font-semibold">Soru bankası</h1>
      <p className="mb-4 text-sm text-slate-500">
        Sorular konuya (saha koduna) göre tutulur. Bir soru farklı yetki alanlarındaki birden fazla maddeye bağlanabilir;
        form oluştururken hangi otoritelerin referanslarının görüneceği seçilir. Eski revizyona bağlı referans sarı görünür.
      </p>
      <Suspense fallback={<p className="text-slate-500">Yükleniyor…</p>}>
        <BankContent searchParams={searchParams} />
      </Suspense>
    </main>
  );
}
