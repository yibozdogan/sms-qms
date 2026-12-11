export function withDepth<T extends { id: string; parent_id: string | null }>(items: T[]): (T & { depth: number })[] {
  const parents = new Map(items.map((i) => [i.id, i.parent_id]));
  return items.map((item) => {
    let depth = 0;
    let parent = item.parent_id;
    const seen = new Set<string>();
    while (parent && parents.has(parent) && !seen.has(parent)) {
      seen.add(parent);
      depth++;
      parent = parents.get(parent) ?? null;
    }
    return { ...item, depth };
  });
}
