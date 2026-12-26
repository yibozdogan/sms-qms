// Denetim takviminin ay hesabı. Tarihler "YYYY-MM-DD", aylar "YYYY-MM" metnidir; saat dilimi karışmasın diye UTC ile hesaplanır.
export const WEEKDAYS = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"] as const;
const MONTH = /^20\d{2}-(0[1-9]|1[0-2])$/;

export const isMonth = (v: unknown): v is string => typeof v === "string" && MONTH.test(v);
export const shiftMonth = (month: string, by: number) => new Date(Date.UTC(Number(month.slice(0, 4)), Number(month.slice(5)) - 1 + by, 1)).toISOString().slice(0, 7);
export const monthTitle = (month: string) => new Intl.DateTimeFormat("tr-TR", { month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${month}-01T00:00:00Z`));

/** Pazartesiyle başlayan haftalar; ayın dışında kalan günler null. */
export function monthWeeks(month: string): (string | null)[][] {
  const [y, m] = [Number(month.slice(0, 4)), Number(month.slice(5))];
  const lead = (new Date(Date.UTC(y, m - 1, 1)).getUTCDay() + 6) % 7;
  const days = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return Array.from({ length: Math.ceil((lead + days) / 7) }, (_, w) =>
    Array.from({ length: 7 }, (_, d) => {
      const n = w * 7 + d - lead + 1;
      return n >= 1 && n <= days ? `${month}-${String(n).padStart(2, "0")}` : null;
    }));
}
