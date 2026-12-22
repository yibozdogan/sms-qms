// Kontrol formu soru bankasını (regulations/checklists/*.json) servis rolüyle yükler.
// Soru anahtarına (key) göre ekler veya günceller; referanslar mevzuatın YÜRÜRLÜKTEKİ revizyonundaki maddeye bağlanır.
// Dosyada artık olmayan referans pasifleşir. Bankadan silinen soru pasifleştirilmez (elle eklenenlerle karışmasın diye);
// gerekirse ekrandan pasifleştirilir.
import { readFile } from "node:fs/promises";
import { createServiceClient } from "@/lib/supabase/service";
import { refKey, validateBankFile } from "@/lib/audits/question-bank";

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

type Req = { id: string; ref: string; revision: { status: string; regulation: { code: string; authority: { code: string } } } };

async function main() {
  const file = process.argv[2];
  if (!file) fail("Kullanım: npm run import:question-bank -- regulations/checklists/<dosya>.json");
  const parsed = validateBankFile(JSON.parse(await readFile(file, "utf8")));
  if (!parsed.ok) fail(`Dosya geçersiz:\n  - ${parsed.errors.join("\n  - ")}`);
  const bank = parsed.value;
  const db = createServiceClient();

  // Dosyadaki mevzuatların yürürlükteki revizyon maddeleri.
  const codes = [...new Set(bank.questions.flatMap((q) => q.refs.map((r) => r.regulation)))];
  // PostgREST yanıtı sunucu ayarıyla (max-rows, varsayılan 1000) kesilir; maddeler sayfa sayfa okunur.
  const PAGE = 1000;
  const reqs: Req[] = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await db
      .from("requirements")
      .select("id, ref, revision:regulation_revisions!inner(status, regulation:regulations!inner(code, authority:authorities!inner(code)))")
      .eq("revision.status", "current")
      .in("revision.regulation.code", codes)
      .order("id")
      .range(from, from + PAGE - 1)
      .returns<Req[]>();
    if (error) fail(error.message);
    reqs.push(...(data ?? []));
    if (!data || data.length < PAGE) break;
  }
  const idOf = new Map(reqs.map((r) => [refKey({ authority: r.revision.regulation.authority.code, regulation: r.revision.regulation.code, ref: r.ref }), r.id]));
  const missing = bank.questions.flatMap((q) => q.refs.filter((r) => !idOf.has(refKey(r))).map((r) => `${q.key}: ${r.authority} ${r.regulation} ${r.ref}`));
  if (missing.length) {
    fail(`Yürürlükteki revizyonda bulunamayan referanslar (mevzuat yürürlüğe alınmamış olabilir):\n  - ${missing.join("\n  - ")}`);
  }

  let added = 0, updated = 0, refsAdded = 0, refsDeactivated = 0;
  for (const q of bank.questions) {
    const row = { topic: q.topic, section: q.section ?? null, sort_order: q.sort_order, question: q.question, checkpoints: q.checkpoints ?? null, evidence: q.evidence ?? null };
    const { data: existing, error: eErr } = await db.from("checklist_questions").select("id, topic").eq("key", q.key).maybeSingle();
    if (eErr) fail(eErr.message);
    let qid: string;
    if (existing) {
      if (existing.topic !== q.topic) fail(`${q.key}: konu ${existing.topic} → ${q.topic} değiştirilemez; yeni anahtar kullanın`);
      const { error } = await db.from("checklist_questions").update({ ...row, active: true }).eq("id", existing.id);
      if (error) fail(`${q.key}: ${error.message}`);
      qid = existing.id;
      updated++;
    } else {
      const { data, error } = await db.from("checklist_questions").insert({ key: q.key, ...row }).select("id").single();
      if (error) fail(`${q.key}: ${error.message}`);
      qid = data.id;
      added++;
    }

    const { data: current, error: cErr } = await db.from("checklist_question_refs").select("id, requirement_id, active").eq("question_id", qid);
    if (cErr) fail(cErr.message);
    const wanted = q.refs.map((r, i) => ({ requirement_id: idOf.get(refKey(r))!, sort_order: i + 1, note: r.note ?? null }));
    const wantedIds = new Set(wanted.map((w) => w.requirement_id));
    for (const c of current ?? []) {
      if (!wantedIds.has(c.requirement_id) && c.active) {
        const { error } = await db.from("checklist_question_refs").update({ active: false }).eq("id", c.id);
        if (error) fail(error.message);
        refsDeactivated++;
      }
    }
    for (const w of wanted) {
      const c = (current ?? []).find((x) => x.requirement_id === w.requirement_id);
      if (c) {
        const { error } = await db.from("checklist_question_refs").update({ sort_order: w.sort_order, note: w.note, active: true }).eq("id", c.id);
        if (error) fail(error.message);
      } else {
        const { error } = await db.from("checklist_question_refs").insert({ question_id: qid, ...w });
        if (error) fail(error.message);
        refsAdded++;
      }
    }
  }
  console.log(`✓ ${bank.title}: ${added} soru eklendi, ${updated} güncellendi; ${refsAdded} referans eklendi, ${refsDeactivated} pasifleşti.`);
}

main().catch((e: Error) => fail(e.message));
