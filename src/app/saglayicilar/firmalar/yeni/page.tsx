import Link from "next/link";
import { SERVICE_TYPES, type ServiceType } from "@/lib/providers/labels";
import { addService } from "../../actions";
import { Field, Grid } from "../../fields";
import { ProviderForm } from "../../provider-form";
import { ServiceFields } from "../../service-fields";
import { requireFull } from "../../session";
import { ProviderShell } from "../../shell";

/** Kişinin kayıt açabildiği hizmet türleri: Direktör hepsi, saha direktörü kendi sahası. */
const AREA_TYPES: Record<string, ServiceType[]> = { "HS-MRO": ["bakim"], "HS-EGT": ["simulator", "egitim"], "HS-YER": ["yer_hizmeti", "fbo"], "HS-DSP": ["dispatch"] };

async function NewCompanyContent() {
  const { supabase, userId, isDirector } = await requireFull();
  const { data: areas } = await supabase.from("audit_areas").select("code, manager_id").eq("kind", "saglayici");
  if (!areas || areas.length === 0) {
    return <p>Önce sağlayıcı sahalarının sorumluları tanımlanmalı. <Link href="/saglayicilar/ayarlar" className="underline">Sahalar ve tatiller</Link></p>;
  }
  const own = areas.filter((a) => a.manager_id === userId).flatMap((a) => AREA_TYPES[a.code] ?? []);
  const types = isDirector ? [...SERVICE_TYPES] : SERVICE_TYPES.filter((t) => own.includes(t));
  if (types.length === 0) return <p>Yeni firmayı Emniyet ve Uyumluluk İzleme Direktörü veya sahanın direktörü ekler.</p>;
  return (
    <ProviderForm action={addService} submitLabel="Aday olarak kaydet">
      <Grid>
        <Field label="Ticari unvan" name="name" required />
        <Field label="Ülke" name="country" required />
        <Field label="Şehir" name="city" required />
        <Field label="İrtibat (isteğe bağlı)" name="contact" />
      </Grid>
      <ServiceFields types={types} />
    </ProviderForm>
  );
}

export default function NewCompanyPage() {
  return <ProviderShell title="Yeni firma"><NewCompanyContent /></ProviderShell>;
}
