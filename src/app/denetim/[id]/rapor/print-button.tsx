"use client";

export function PrintButton() {
  return (
    <button type="button" onClick={() => window.print()} className="rounded bg-slate-900 px-3 py-1 text-white print:hidden">
      Yazdır / PDF olarak kaydet
    </button>
  );
}
