// Üç aylık raporun dönem hesabı. Veritabanına dokunmaz.
export type Quarter = { key: string; label: string; from: string; to: string };

function quarter(year: number, n: number): Quarter {
  const month = (m: number) => String(m).padStart(2, "0");
  const lastDay = n === 1 || n === 4 ? 31 : 30;
  return { key: `${year}-${n}`, label: `${year} ${n}. çeyrek`, from: `${year}-${month(n * 3 - 2)}-01`, to: `${year}-${month(n * 3)}-${lastDay}` };
}

/** Adresteki dönem (2026-4); geçersizse bugünden önce biten son çeyrek. */
export function quarterOf(value: unknown, today: string): Quarter {
  const m = typeof value === "string" ? /^(20\d{2})-([1-4])$/.exec(value) : null;
  if (m) return quarter(Number(m[1]), Number(m[2]));
  const current = Math.ceil(Number(today.slice(5, 7)) / 3);
  return current === 1 ? quarter(Number(today.slice(0, 4)) - 1, 4) : quarter(Number(today.slice(0, 4)), current - 1);
}

export function shiftQuarter(q: Quarter, by: -1 | 1): string {
  const [y, n] = q.key.split("-").map(Number);
  return n + by === 0 ? `${y - 1}-4` : n + by === 5 ? `${y + 1}-1` : `${y}-${n + by}`;
}

export const istanbulDay = (ts: string) => new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/Istanbul" }).format(new Date(ts));

/** Dönem içinde süresi geçmiş durumda olan bulgular ve dönem sonuna (veya kapanışa, bugüne) kadar geçen gün. */
export function overdueIn<T extends { due_date: string | null; closed_at: string | null }>(findings: T[], q: Quarter, today: string): (T & { late: number; closed_on: string | null })[] {
  return findings.flatMap((f) => {
    if (!f.due_date) return [];
    const closed = f.closed_at ? istanbulDay(f.closed_at) : null;
    const until = [closed ?? today, q.to, today].sort()[0];
    if (until <= f.due_date || (closed && closed < q.from)) return [];
    return [{ ...f, closed_on: closed && closed <= q.to ? closed : null, late: Math.round((Date.parse(until) - Date.parse(f.due_date)) / 86_400_000) }];
  }).sort((a, b) => b.late - a.late);
}
