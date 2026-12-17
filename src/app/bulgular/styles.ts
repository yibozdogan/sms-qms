import type { DueStatus, Level } from "@/lib/findings/labels";

export const DUE_CLASS: Record<DueStatus, string> = {
  overdue: "bg-red-100 text-red-800",
  due_today: "bg-orange-100 text-orange-800",
  due_soon: "bg-yellow-100 text-yellow-800",
  on_track: "bg-green-100 text-green-800",
  no_due: "bg-slate-100 text-slate-700",
  closed: "bg-slate-100 text-slate-500",
};
export const LEVEL_CLASS: Record<Level, string> = {
  seviye_1: "bg-red-600 text-white",
  seviye_2: "bg-amber-400 text-amber-950",
  gozlem: "bg-sky-100 text-sky-900",
};
