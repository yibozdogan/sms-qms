import { formatDate } from "@/lib/format";
import { istanbulToday } from "@/lib/notifications/dispatch";
import { missingHolidayYears } from "@/lib/providers/labels";
import { addHoliday, removeHoliday, setupAreas } from "../actions";
import { Field, Grid, Select } from "../fields";
import { BlankForm } from "./blank-form";
import { ProviderForm } from "../provider-form";
import { requireFull } from "../session";
import { ProviderShell } from "../shell";

const AREAS = [
  ["HS-MRO", "Bakım kuruluşları (Sürekli Uçuşa Elverişlilik Direktörü)"],
  ["HS-EGT", "Simülatör ve eğitim (Eğitim Direktörü)"],
  ["HS-YER", "Yer hizmetleri ve FBO (Yer İşletme ve Güvenlik Direktörü)"],
  ["HS-DSP", "Dispatch (Uçuş İşletme Direktörü)"],
] as const;

type Area = { code: string; manager_id: string; manager: { full_name: string } | null };

async function SettingsContent() {
  const { supabase, isDirector } = await requireFull();
  const today = istanbulToday();
  const [{ data: areas }, { data: people }, { data: holidays }] = await Promise.all([
    supabase.from("audit_areas").select("code, manager_id, manager:profiles!audit_areas_manager_id_fkey(full_name)").eq("kind", "saglayici").returns<Area[]>(),
    supabase.from("profiles").select("id, full_name").eq("active", true).order("full_name"),
    supabase.from("public_holidays").select("id, day, name, religious").gte("day", `${today.slice(0, 4)}-01-01`).order("day"),
  ]);
  const areaOf = (code: string) => (areas ?? []).find((a) => a.code === code);
  const missing = missingHolidayYears(holidays ?? [], today);
  return (
    <div className="space-y-8 text-sm">
      <section>
        <h2 className="mb-3 text-lg font-semibold">Saha sorumluları</h2>
        {isDirector ? (
          <ProviderForm action={setupAreas} submitLabel="Kaydet" okText="Sorumlular kaydedildi.">
            <Grid>
              {AREAS.map(([code, label]) => (
                <Select key={code} label={label} name={code} empty="Seçin" required defaultValue={areaOf(code)?.manager_id}
                  options={(people ?? []).map((p) => [p.id, p.full_name] as const)} />
              ))}
            </Grid>
          </ProviderForm>
        ) : (
          <ul>{AREAS.map(([code, label]) => <li key={code}>{label}: {areaOf(code)?.manager?.full_name ?? "tanımlı değil"}</li>)}</ul>
        )}
      </section>
      <section>
        <h2 className="mb-3 text-lg font-semibold">Boş F-QM-012</h2>
        <p className="mb-3">Yazılı denetimde firmaya gönderilen form. <a href="/saglayicilar/form/f-qm-012" className="underline">Güncel formu indir</a></p>
        {isDirector && <BlankForm />}
      </section>
      <section>
        <h2 className="mb-3 text-lg font-semibold">Resmî tatiller</h2>
        {missing.length > 0 && (
          <p role="alert" className="mb-3 rounded bg-amber-100 p-3 text-amber-900">
            {missing.join(" ve ")} yılının dini bayramları girilmemiş. O yıl için 10 iş günü hesabında bu günler iş günü sayılır.
          </p>
        )}
        <ul className="mb-4 divide-y rounded border">
          {(holidays ?? []).map((h) => (
            <li key={h.id} className="flex items-center justify-between gap-3 px-3 py-2">
              <span>{formatDate(h.day)} {h.name}{h.religious && " (dini bayram)"}</span>
              {isDirector && (
                <ProviderForm action={removeHoliday} submitLabel="Sil"><input type="hidden" name="id" value={h.id} /></ProviderForm>
              )}
            </li>
          ))}
        </ul>
        {isDirector && (
          <ProviderForm action={addHoliday} submitLabel="Tatil ekle" okText="Tatil eklendi.">
            <Grid>
              <Field label="Gün" name="day" type="date" required />
              <Field label="Ad" name="name" required />
            </Grid>
            <label className="flex items-center gap-2"><input type="checkbox" name="religious" />Dini bayram</label>
          </ProviderForm>
        )}
      </section>
    </div>
  );
}

export default function SettingsPage() {
  return <ProviderShell title="Sahalar ve tatiller"><SettingsContent /></ProviderShell>;
}
