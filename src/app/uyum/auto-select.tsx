"use client";

import type { ReactNode } from "react";

// Seçim değişince süzgeç formunu hemen gönderir; "Süz" düğmesi yine de çalışır.
export function AutoSelect({ name, defaultValue, children }: { name: string; defaultValue: string; children: ReactNode }) {
  return (
    <select name={name} defaultValue={defaultValue} onChange={(e) => e.currentTarget.form?.requestSubmit()} className="rounded border px-2 py-1">
      {children}
    </select>
  );
}
