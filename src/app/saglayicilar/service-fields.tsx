"use client";

import { useState } from "react";
import { APPROVAL_STATE_LABEL, SERVICE_TYPE_LABEL, STATION_SERVICES, TIER_LABEL, type ServiceType } from "@/lib/providers/labels";
import { Field, Grid, INPUT, Label, Select, Text } from "./fields";

/** Hizmet alanları: istasyon ve kademe yalnız yer hizmeti ve FBO'da, SHGM sözleşme onayı yalnız bakımda sorulur. */
export function ServiceFields({ types }: { types: ServiceType[] }) {
  const [type, setType] = useState<ServiceType>(types[0]);
  return (
    <>
      <Grid>
        <Label text="Hizmet türü">
          <select name="service_type" value={type} onChange={(e) => setType(e.target.value as ServiceType)} className={INPUT}>
            {types.map((t) => <option key={t} value={t}>{SERVICE_TYPE_LABEL[t]}</option>)}
          </select>
        </Label>
        <Field label="Hizmet kapsamı" name="scope" required />
        <Select label="Onay durumu" name="approval_state" options={Object.entries(APPROVAL_STATE_LABEL)} defaultValue="otorite_onayli" required />
        {STATION_SERVICES.includes(type) && (
          <>
            <Field label="İstasyon (ICAO)" name="station" pattern="[A-Za-z]{4}" maxLength={4} title="Dört harfli ICAO kodu" required />
            <Select label="Kademe" name="tier" options={Object.entries(TIER_LABEL)} defaultValue="2" required />
          </>
        )}
        {type === "bakim" && (
          <Select label="Üs, planlı hat veya motor bakımı sözleşmesi mi? (SHGM onayı gerekir)" name="contract_needs_authority" options={[["evet", "Evet"], ["hayir", "Hayır"]]} defaultValue="evet" />
        )}
      </Grid>
      <Text label="Açıklama (isteğe bağlı)" name="note" />
    </>
  );
}
