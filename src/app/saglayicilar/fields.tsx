import type { InputHTMLAttributes, ReactNode } from "react";
import { EVIDENCE_ACCEPT } from "@/lib/audits/evidence";

export const INPUT = "w-full rounded border px-2 py-2";

export function Label({ text, children }: { text: string; children: ReactNode }) {
  return <label className="flex flex-col gap-1"><span>{text}</span>{children}</label>;
}

export function Field({ label, ...input }: { label: string } & InputHTMLAttributes<HTMLInputElement>) {
  return <Label text={label}><input {...input} className={INPUT} /></Label>;
}

export function Text({ label, name, required, defaultValue }: { label: string; name: string; required?: boolean; defaultValue?: string }) {
  return <Label text={label}><textarea name={name} rows={3} required={required} defaultValue={defaultValue} className={INPUT} /></Label>;
}

export function Select({ label, name, options, defaultValue, required, empty }: {
  label: string; name: string; options: readonly (readonly [string, string])[]; defaultValue?: string; required?: boolean; empty?: string;
}) {
  return (
    <Label text={label}>
      <select name={name} defaultValue={defaultValue ?? ""} required={required} className={INPUT}>
        {empty !== undefined && <option value="">{empty}</option>}
        {options.map(([value, text]) => <option key={value} value={value}>{text}</option>)}
      </select>
    </Label>
  );
}

export function FileField({ label, name, required }: { label: string; name: string; required?: boolean }) {
  return <Label text={label}><input type="file" name={name} accept={EVIDENCE_ACCEPT} required={required} className={INPUT} /></Label>;
}

export function Grid({ children }: { children: ReactNode }) {
  return <div className="grid gap-3 sm:grid-cols-2">{children}</div>;
}

/** Açılır form kutusu: ekran sade kalır, form istenince görünür. */
export function Panel({ title, children }: { title: string; children: ReactNode }) {
  return (
    <details className="rounded border">
      <summary className="cursor-pointer px-3 py-2 text-sm font-medium">{title}</summary>
      <div className="border-t p-3">{children}</div>
    </details>
  );
}
