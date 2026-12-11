// Düz tarih ('YYYY-MM-DD'); Date ile ayrıştırmak saat dilimine göre bir gün kaydırabilir.
export function formatDate(d: string | null): string {
  if (!d) return "-";
  const [y, m, day] = d.split("-");
  return `${day}.${m}.${y}`;
}
