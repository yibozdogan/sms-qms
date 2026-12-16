// Baseline uygulanabilirlik kararlarını veritabanındaki maddelere eşler. Saf işlev: veritabanına dokunmaz.

export type Decision = "applicable" | "not_applicable";
export type BaselineDecision = { belge: string; ref: string; karar: Decision | null; not: string };
export type BaselineDecisions = { baseline: string; items: BaselineDecision[] };

export type DbRequirement = {
  id: string;
  ref: string;
  applicability: "undetermined" | "applicable" | "not_applicable";
  applicability_suggestion: Decision | null;
  applicability_suggestion_note: string | null;
  verification: "verified" | "unverified" | "rejected";
};

export type Plan = {
  /** Öneriyle birebir aynı karar: mevcut toplu onay işleviyle kaydedilir. */
  acceptIds: string[];
  /** Öneriden farklı karar ya da öneri yok: tek tek kaydedilir. */
  overrides: { id: string; applicability: Decision; note: string }[];
  /** Baseline'da karar yok (çelişki): karar bekler. */
  conflicts: { id: string; ref: string }[];
  /** Zaten karar verilmiş, reddedilmiş ya da baseline'da olmayan maddeler: dokunulmaz. */
  skipped: number;
};

export function planDecisions(rows: DbRequirement[], decisions: Map<string, BaselineDecision>): Plan {
  const plan: Plan = { acceptIds: [], overrides: [], conflicts: [], skipped: 0 };
  for (const r of rows) {
    const d = decisions.get(r.ref);
    if (!d || r.applicability !== "undetermined" || r.verification === "rejected") {
      plan.skipped += 1;
      continue;
    }
    if (d.karar === null) {
      plan.conflicts.push({ id: r.id, ref: r.ref });
      continue;
    }
    const note = d.not.trim();
    if (r.applicability_suggestion === d.karar && (r.applicability_suggestion_note ?? "").trim() === note) {
      plan.acceptIds.push(r.id);
    } else {
      plan.overrides.push({ id: r.id, applicability: d.karar, note: note || "Baseline kararı" });
    }
  }
  return plan;
}

export function decisionsByDocument(data: BaselineDecisions): Map<string, Map<string, BaselineDecision>> {
  const out = new Map<string, Map<string, BaselineDecision>>();
  for (const d of data.items) {
    if (!out.has(d.belge)) out.set(d.belge, new Map());
    out.get(d.belge)!.set(d.ref, d);
  }
  return out;
}
