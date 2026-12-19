"use client";

// Aynı formdaki tüm soru kutularını işaretler ya da kaldırır.
export function SelectAll({ name }: { name: string }) {
  const set = (checked: boolean, el: HTMLElement) => {
    el.closest("form")?.querySelectorAll<HTMLInputElement>(`input[type=checkbox][name="${name}"]`).forEach((c) => { c.checked = checked; });
  };
  return (
    <span className="flex gap-2 text-xs">
      <button type="button" className="rounded border px-2 py-0.5" onClick={(e) => set(true, e.currentTarget)}>Tümünü seç</button>
      <button type="button" className="rounded border px-2 py-0.5" onClick={(e) => set(false, e.currentTarget)}>Hiçbirini seçme</button>
    </span>
  );
}
