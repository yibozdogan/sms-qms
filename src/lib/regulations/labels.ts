export const VERIFICATION_LABEL = { unverified: "Doğrulanmadı", verified: "Doğrulandı", rejected: "Reddedildi" } as const;
export const VERIFICATION_CLASS = {
  unverified: "bg-yellow-100 text-yellow-800",
  verified: "bg-green-100 text-green-800",
  rejected: "bg-red-100 text-red-800",
} as const;
export const AI_CHECK_LABEL = { pending: "Ajan bekliyor", match: "Ajan: uyumlu", mismatch: "Ajan: uyumsuz" } as const;
export const AI_CHECK_CLASS = {
  pending: "bg-slate-100 text-slate-700",
  match: "bg-emerald-50 text-emerald-800",
  mismatch: "bg-orange-100 text-orange-800",
} as const;
export const APPLICABILITY_LABEL = { undetermined: "Karar bekliyor", applicable: "Uygulanır", not_applicable: "Uygulanmaz" } as const;
export const STATUS_LABEL = { draft: "Taslak", current: "Yürürlükte", superseded: "Eski" } as const;
export const CHANGE_LABEL = { new: "Yeni", modified: "Değişti", unchanged: "Aynı" } as const;
export const PHASE_LABEL = { faz_1a: "Faz 1a", faz_1b: "Faz 1b", faz_2: "Faz 2", kapsam_disi: "Kapsam dışı" } as const;

export type Verification = keyof typeof VERIFICATION_LABEL;
export type AiCheck = keyof typeof AI_CHECK_LABEL;
export type Applicability = keyof typeof APPLICABILITY_LABEL;
export type RevisionStatus = keyof typeof STATUS_LABEL;
export type Change = keyof typeof CHANGE_LABEL;
export type Phase = keyof typeof PHASE_LABEL;
