"use client";

import { useRef, useState, type ReactNode } from "react";
import { CHECKLIST_RESULT_LABEL, PROVIDER_RESULTS, type ProviderResult } from "@/lib/audits/labels";
import { LEVEL_LABEL } from "@/lib/findings/labels";
import { bySection, itemGap, type AuditItem } from "@/lib/providers/audits";
import { finishAudit, reportLevel1, saveAnswer, type AnswerState, type StoredAnswer } from "@/app/saglayicilar/audit-actions";

export type ChecklistItem = AuditItem & { id: string; updated_at: string; section: string | null; question: string; extra: ReactNode };
type Value = Pick<AuditItem, "result" | "evidence_note" | "proposed_level">;
type SaveState = "bekliyor" | "kaydedildi" | { error: string; theirs?: StoredAnswer };

const valueOf = (i: Value): Value => ({ result: i.result, evidence_note: i.evidence_note, proposed_level: i.proposed_level });
const newer = (a: string | undefined, b: string) => (a && a > b ? a : b);
const same = (a: Value, b: Value) => a.result === b.result && (a.evidence_note?.trim() || null) === (b.evidence_note?.trim() || null) && a.proposed_level === b.proposed_level;

const SHORT: Record<ProviderResult, string> = { uygun: "U", uygunsuz: "UD", uygulanmaz: "UY", sorulmadi: "S" };
const NOTE_LABEL: Record<ProviderResult, string> = {
  uygun: "Kanıt (isteğe bağlı)", uygunsuz: "Bulgu: ne, nerede, hangi kanıtla?", uygulanmaz: "Neden uygulanamaz?", sorulmadi: "Neden sorulmadı?",
};

/** Kontrol listesi: yanıt seçilince, açıklama alandan çıkınca kendiliğinden kaydedilir. */
export function ProviderChecklist({ auditId, items, startedOn, today }: { auditId: string; items: ChecklistItem[]; startedOn: string; today: string }) {
  const [values, setValues] = useState<Record<string, Value>>(() => Object.fromEntries(items.map((i) => [i.id, valueOf(i)])));
  // Sunucudaki son bilinen hal; başka ekranda değişen satırın üzerine yazılmasını önler.
  const [stored, setStored] = useState<Record<string, StoredAnswer>>(() => Object.fromEntries(items.map((i) => [i.id, i])));
  const versions = useRef<Record<string, string>>({});
  const [seen, setSeen] = useState(items);
  const [saves, setSaves] = useState<Record<string, SaveState>>({});
  const [missing, setMissing] = useState<number[]>([]);
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [performedOn, setPerformedOn] = useState(startedOn);
  // Aynı satırın kayıtları sırayla gider; sonra yazılan önce varıp eskisiyle ezilmez.
  const queue = useRef<Record<string, Promise<boolean>>>({});

  if (seen !== items) {
    // Sayfa yenilendi: yeni eklenen ek soru listeye girer, yerelde değiştirilmemiş maddeler güncel yanıtı alır.
    setSeen(items);
    const fresh = items.filter((i) => !stored[i.id] || (i.updated_at > stored[i.id].updated_at && same(values[i.id], stored[i.id])));
    if (fresh.length > 0) {
      setStored((all) => ({ ...all, ...Object.fromEntries(fresh.map((i) => [i.id, i])) }));
      setValues((all) => ({ ...all, ...Object.fromEntries(fresh.map((i) => [i.id, valueOf(i)])) }));
    }
  }

  const current = (i: ChecklistItem): Value => (i.finding_id ? i : values[i.id] ?? valueOf(i));
  const answered = items.filter((i) => itemGap(current(i)) === null).length;

  function save(id: string, v: Value, version = stored[id].updated_at) {
    setSaves((s) => ({ ...s, [id]: "bekliyor" }));
    const run = async () => {
      const r = await saveAnswer({ auditId, itemId: id, result: v.result, note: v.evidence_note ?? "", level: v.proposed_level, version: newer(versions.current[id], version) }).catch((): AnswerState => ({ error: "Bağlantı kurulamadı." }));
      const row = r.row;
      if (row && !r.conflict) {
        versions.current[id] = row.updated_at;
        setStored((all) => ({ ...all, [id]: row }));
      }
      setSaves((s) => ({ ...s, [id]: r.error ? { error: r.error, theirs: r.conflict ? row : undefined } : "kaydedildi" }));
      return !r.error;
    };
    queue.current[id] = (queue.current[id] ?? Promise.resolve(true)).then(run);
  }
  function acceptTheirs(id: string, row: StoredAnswer) {
    versions.current[id] = row.updated_at;
    setStored((all) => ({ ...all, [id]: row }));
    setValues((all) => ({ ...all, [id]: valueOf(row) }));
    setSaves((s) => ({ ...s, [id]: "kaydedildi" }));
  }
  function change(id: string, patch: Partial<Value>, store: boolean) {
    const next = { ...values[id], ...patch };
    setValues((all) => ({ ...all, [id]: next }));
    if (store) save(id, next);
  }
  function jump(no: number) {
    const el = document.getElementById(`madde-${no}`);
    el?.scrollIntoView({ block: "center" });
    el?.querySelector<HTMLElement>("input, textarea")?.focus({ preventScroll: true });
  }

  async function finish() {
    setMessage(null);
    const gaps = items.filter((i) => itemGap(current(i)) !== null).map((i) => i.sort_order);
    setMissing(gaps);
    if (gaps.length > 0) return jump(gaps[0]);
    setBusy(true);
    const results = await Promise.all(Object.values(queue.current));
    if (results.includes(false)) setMessage("Bazı yanıtlar kaydedilemedi. Kırmızı uyarılı maddeleri yeniden kaydedin.");
    else {
      const r = await finishAudit(auditId, performedOn).catch(() => ({ error: "Bağlantı kurulamadı." }));
      if (r.error) setMessage(r.error);
    }
    setBusy(false);
  }
  async function level1(i: ChecklistItem) {
    if (!window.confirm("Seviye 1 bulgu şimdi açılacak ve Direktör'e bildirilecek. Bu işlem geri alınamaz.")) return;
    setBusy(true);
    await queue.current[i.id];
    const r = await reportLevel1(i.id, values[i.id].evidence_note ?? "").catch(() => ({ error: "Bağlantı kurulamadı." }));
    if (r.error) setSaves((s) => ({ ...s, [i.id]: { error: r.error! } }));
    setBusy(false);
  }

  return (
    <section className="mb-6 text-sm">
      <div className="sticky top-0 z-10 mb-3 border-b bg-white py-2">
        <p role="status"><b>{answered} / {items.length}</b> madde tamam</p>
        <p className="text-xs text-slate-600">U: Uygun, UD: Uygun değil, UY: Uygulanamaz, S: Sorulmadı</p>
        <progress value={answered} max={items.length} aria-label="Tamamlanan maddeler" className="h-2 w-full" />
        {missing.length > 0 && (
          <p role="alert" className="text-red-800">Eksik maddeler: {missing.map((n) => <button key={n} type="button" onClick={() => jump(n)} className="mr-1 px-1 underline">{n}</button>)}</p>
        )}
      </div>
      {bySection(items).map((s) => (
      <section key={s.items[0].id} className="mb-6">
      {s.title && <h2 className="mb-2 text-lg font-semibold">{s.title}</h2>}
      <ol className="space-y-3">
        {s.items.map((i) => {
          const v = current(i);
          const state = saves[i.id];
          const result = v.result as ProviderResult | null;
          return (
            <li key={i.id} id={`madde-${i.sort_order}`} className={`rounded border p-3 ${missing.includes(i.sort_order) && itemGap(v) ? "border-red-700" : ""}`}>
              <p className="font-medium">{i.sort_order}. {i.question}</p>
              {i.finding_id ? (
                <p className="mt-2">Uygun değil, {LEVEL_LABEL[v.proposed_level ?? "seviye_2"]}: {v.evidence_note}. Bulgu açıldı, satır değiştirilemez.</p>
              ) : (
                <>
                  <fieldset className="mt-2 flex flex-wrap gap-2" disabled={busy}>
                    <legend className="sr-only">{i.sort_order}. maddenin yanıtı</legend>
                    {PROVIDER_RESULTS.map((r) => (
                      <label key={r} title={r === "uygunsuz" ? "Uygun değil" : CHECKLIST_RESULT_LABEL[r]} className={`flex min-w-14 cursor-pointer items-center justify-center rounded border px-3 py-2 has-focus-visible:outline-2 ${result === r ? "border-slate-900 bg-slate-900 text-white" : ""}`}>
                        <input type="radio" name={`sonuc-${i.id}`} checked={result === r} onChange={() => change(i.id, { result: r, proposed_level: r === "uygunsuz" ? v.proposed_level : null }, true)} className="sr-only" />
                        <span aria-hidden>{SHORT[r]}</span><span className="sr-only">{r === "uygunsuz" ? "Uygun değil" : CHECKLIST_RESULT_LABEL[r]}</span>
                      </label>
                    ))}
                  </fieldset>
                  {result && (
                    <label className="mt-2 flex flex-col gap-1">{NOTE_LABEL[result]}
                      <textarea rows={2} value={v.evidence_note ?? ""} disabled={busy} className="w-full rounded border px-2 py-2"
                        onChange={(e) => change(i.id, { evidence_note: e.target.value }, false)} onBlur={() => { if (!same(values[i.id], stored[i.id]) || typeof saves[i.id] === "object") save(i.id, values[i.id]); }} />
                    </label>
                  )}
                  {result === "uygunsuz" && (
                    <div className="mt-2 flex flex-wrap items-center gap-4">
                      {(["seviye_1", "seviye_2"] as const).map((l) => (
                        <label key={l} className="flex items-center gap-2 py-1"><input type="radio" name={`seviye-${i.id}`} disabled={busy} checked={v.proposed_level === l} onChange={() => change(i.id, { proposed_level: l }, true)} />{LEVEL_LABEL[l]}</label>
                      ))}
                      {v.proposed_level === "seviye_1" && (
                        <button type="button" disabled={busy || !v.evidence_note?.trim()} onClick={() => level1(i)} className="rounded bg-red-700 px-3 py-2 text-white disabled:opacity-50">Seviye 1&apos;i hemen bildir</button>
                      )}
                    </div>
                  )}
                  {state && (typeof state === "object"
                    ? state.theirs ? (
                      <div role="alert" className="mt-1 text-red-800">
                        <p>{state.error} Kayıtlı yanıt: {state.theirs.result ? CHECKLIST_RESULT_LABEL[state.theirs.result] : "yok"}{state.theirs.evidence_note && `, "${state.theirs.evidence_note}"`}</p>
                        <button type="button" onClick={() => acceptTheirs(i.id, state.theirs!)} className="mr-3 py-1 underline">Kayıtlı yanıtı al</button>
                        <button type="button" onClick={() => save(i.id, values[i.id], state.theirs!.updated_at)} className="py-1 underline">Benim yanıtımı kaydet</button>
                      </div>
                    ) : <p role="alert" className="mt-1 text-red-800">{state.error} <button type="button" onClick={() => save(i.id, values[i.id])} className="underline">Yeniden kaydet</button></p>
                    : <p className="mt-1 text-xs text-slate-600">{state === "bekliyor" ? "Kaydediliyor…" : "Kaydedildi"}</p>)}
                </>
              )}
              {i.extra}
            </li>
          );
        })}
      </ol>
      </section>
      ))}
      <div className="mt-4 space-y-3 rounded border p-4">
        <label className="flex max-w-xs flex-col gap-1">Denetimin yapıldığı gün
          <input type="date" value={performedOn} min={startedOn} max={today} onChange={(e) => setPerformedOn(e.target.value)} className="rounded border px-2 py-2" />
        </label>
        <p>Bitirince her &quot;Uygun değil&quot; için bir bulgu açılır ve yanıtlar değişmez olur.</p>
        <button type="button" onClick={finish} disabled={busy} className="rounded bg-slate-900 px-3 py-2 text-white disabled:opacity-50">{busy ? "Bekleyin…" : "Denetimi bitir"}</button>
        {message && <p role="alert" className="text-red-800">{message}</p>}
      </div>
    </section>
  );
}
