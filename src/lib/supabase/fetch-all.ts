type Page<T> = PromiseLike<{ data: T[] | null; error: { message: string } | null }>;

/**
 * PostgREST bir select'i varsayılan olarak 1000 satırla sınırlar. Kısa bir
 * sayfa gelene kadar .range(from, to) ile sayfalayıp tüm satırları toplar.
 * Çağıran deterministik bir sıralama (ör. .order("sort_order").order("id")) vermelidir.
 */
export async function fetchAll<T>(page: (from: number, to: number) => Page<T>, pageSize = 1000): Promise<T[]> {
  const all: T[] = [];
  for (let from = 0; ; from += pageSize) {
    const { data, error } = await page(from, from + pageSize - 1);
    if (error) throw new Error(error.message);
    const rows = data ?? [];
    all.push(...rows);
    if (rows.length < pageSize) return all;
  }
}
