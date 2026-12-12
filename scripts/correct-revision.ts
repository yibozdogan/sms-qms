import { readFile } from "node:fs/promises";
import { createServiceClient } from "@/lib/supabase/service";
import { fetchAll } from "@/lib/supabase/fetch-all";
import { validateRegulationFile } from "@/lib/regulations/file";
import { correctionPayload, planCorrection, type StoredRequirement } from "@/lib/regulations/correction";

// Yürürlükteki revizyonda denetim izli metin düzeltmesi. Yalnız ayrıştırma hatası içindir (mevzuat değişmedi);
// mevzuat değiştiyse yeni revizyon import:regulation ile yüklenir.

function fail(message: string): never {
  console.error(`✗ ${message}`);
  process.exit(1);
}

type Row = { id: string; ref: string; heading: string | null; body: string; parent_id: string | null };

async function main() {
  const args = process.argv.slice(2);
  const reasonAt = args.indexOf("--reason");
  const reason = reasonAt >= 0 ? args[reasonAt + 1] : undefined;
  const file = args.find((a, i) => !a.startsWith("--") && i !== reasonAt + 1);
  if (!file) fail('Kullanım: npm run correct:revision -- <dosya.json> --reason "<gerekçe>"');
  if (!reason || reason.trim() === "") fail('Gerekçe zorunlu: --reason "<gerekçe>"');

  const parsed = validateRegulationFile(JSON.parse(await readFile(file, "utf8")));
  if (!parsed.ok) fail(`Dosya geçersiz:\n  - ${parsed.errors.join("\n  - ")}`);
  const data = parsed.value;
  const db = createServiceClient();

  const { data: authority, error: aErr } = await db.from("authorities").select("id").eq("code", data.authority.code).maybeSingle();
  if (aErr) fail(aErr.message);
  if (!authority) fail(`Otorite bulunamadı: ${data.authority.code}`);
  const { data: regulation, error: rErr } = await db
    .from("regulations")
    .select("id")
    .eq("authority_id", authority.id)
    .eq("code", data.regulation.code)
    .maybeSingle();
  if (rErr) fail(rErr.message);
  if (!regulation) fail(`Mevzuat bulunamadı: ${data.regulation.code}`);
  const { data: revision, error: vErr } = await db
    .from("regulation_revisions")
    .select("id, status")
    .eq("regulation_id", regulation.id)
    .eq("label", data.revision.label)
    .maybeSingle();
  if (vErr) fail(vErr.message);
  if (!revision) fail(`Revizyon bulunamadı: ${data.regulation.code} ${data.revision.label}`);

  const rows = await fetchAll<Row>((from, to) =>
    db
      .from("requirements")
      .select("id, ref, heading, body, parent_id")
      .eq("revision_id", revision.id)
      .order("sort_order")
      .order("id")
      .range(from, to),
  ).catch((e: Error) => fail(e.message));
  const refById = new Map(rows.map((r) => [r.id, r.ref]));
  const stored: StoredRequirement[] = rows.map((r) => ({
    ref: r.ref,
    heading: r.heading,
    body: r.body,
    parent_ref: r.parent_id ? (refById.get(r.parent_id) ?? null) : null,
  }));

  const plan = planCorrection(revision.status, stored, data.requirements);
  if (!plan.ok) fail(`${data.regulation.code} ${data.revision.label}: ${plan.error}`);
  if (plan.changes.length === 0) {
    console.log(`✓ ${data.regulation.code} ${data.revision.label}: değişiklik yok; düzeltme yapılmadı.`);
    return;
  }

  console.log(`${data.regulation.code} ${data.revision.label} (yürürlükte): ${plan.changes.length} madde düzeltilecek`);
  for (const c of plan.changes) {
    console.log(`  ~ ${c.ref}`);
    if (c.old_heading !== c.new_heading) console.log(`    başlık: "${c.old_heading ?? ""}" → "${c.new_heading ?? ""}"`);
    if (c.old_body !== c.new_body) console.log(`    eski: ${c.old_body}\n    yeni: ${c.new_body}`);
  }

  // Tek işlem: kayıt, metin ve bağımlı kayıtların sıfırlanması veritabanı fonksiyonunda birlikte yapılır.
  const { data: count, error } = await db.rpc("correct_requirement_texts", {
    p_revision_id: revision.id,
    p_reason: reason,
    p_requirements: correctionPayload(data.requirements),
  });
  if (error) fail(error.message);

  console.log(`✓ ${Number(count)} madde düzeltildi; gerekçe ve eski/yeni metin requirement_text_corrections'a yazıldı.`);
  console.log("  Düzeltilen maddelerin ajan kontrolü, ikinci kontrolü, uygulanabilirlik önerisi ve kararı yeniden bekleniyor.");
  console.log("  Sırasıyla: npm run record:ai-check, npm run record:second-check, npm run record:applicability (güncel dosyalarla);");
  console.log("  ardından düzeltilen maddelerin uygulanabilirliğini mevzuat ekranından yeniden onaylayın.");
}

main();
