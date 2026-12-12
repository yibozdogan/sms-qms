"use client";

import { useActionState, useState } from "react";
import { setApplicability, setVerification, type ActionState } from "./actions";
import {
  AI_CHECK_CLASS,
  AI_CHECK_LABEL,
  APPLICABILITY_LABEL,
  CHANGE_LABEL,
  VERIFICATION_CLASS,
  VERIFICATION_LABEL,
  type AiCheck,
  type Applicability,
  type Change,
  type Verification,
} from "@/lib/regulations/labels";

export type RequirementView = {
  id: string;
  ref: string;
  heading: string | null;
  body: string;
  verification: Verification;
  verification_note: string | null;
  ai_check: AiCheck;
  ai_check_note: string | null;
  second_check: Exclude<AiCheck, "pending"> | null;
  second_check_note: string | null;
  needs_human_review: boolean;
  applicability: Applicability;
  applicability_note: string | null;
  applicability_suggestion: Exclude<Applicability, "undetermined"> | null;
  applicability_suggestion_note: string | null;
  change: Change;
  depth: number;
  correction: { date: string; reason: string } | null;
};

const initial: ActionState = { error: null };

export function RequirementItem({
  item,
  revisionId,
  canVerify,
  canDecide,
  showChange,
}: {
  item: RequirementView;
  revisionId: string;
  canVerify: boolean;
  canDecide: boolean;
  showChange: boolean;
}) {
  const [verifyState, verifyAction, verifyPending] = useActionState(setVerification, initial);
  const [decideState, decideAction, decidePending] = useActionState(setApplicability, initial);
  const [selected, setSelected] = useState<Applicability>(item.applicability);
  const [reason, setReason] = useState(item.applicability_note ?? "");

  // Gerekçe yalnızca seçim kayıtlı değerle aynıyken önceden doldurulur; değişince eski gerekçe temizlenir.
  function changeApplicability(value: Applicability) {
    setSelected(value);
    setReason(value === item.applicability ? (item.applicability_note ?? "") : "");
  }

  // Kapalı inceleme: ilk ve ikinci ajan uyumlu (insan doğrulaması ayrıca kapatır). Sayfadaki süzgeç ve görünümle aynı kural.
  const reviewOpen =
    item.needs_human_review && item.verification === "unverified" && !(item.ai_check === "match" && item.second_check === "match");

  return (
    <li className="border-b py-4" style={{ marginLeft: `${item.depth * 1.5}rem` }}>
      <div className="flex flex-wrap items-center gap-2">
        <span className="font-semibold">{item.ref}</span>
        {item.heading && <span className="text-slate-700">{item.heading}</span>}
        <span className={`rounded px-2 py-0.5 text-xs ${AI_CHECK_CLASS[item.ai_check]}`}>{AI_CHECK_LABEL[item.ai_check]}</span>
        {item.second_check && (
          <span className={`rounded px-2 py-0.5 text-xs ${AI_CHECK_CLASS[item.second_check]}`}>
            2. ajan: {item.second_check === "match" ? "uyumlu" : "uyumsuz"}
          </span>
        )}
        {reviewOpen ? (
          <span className="rounded bg-purple-100 px-2 py-0.5 text-xs text-purple-800">İnceleme bekliyor</span>
        ) : (
          item.verification !== "unverified" && (
            <span className={`rounded px-2 py-0.5 text-xs ${VERIFICATION_CLASS[item.verification]}`}>
              {VERIFICATION_LABEL[item.verification]}
            </span>
          )
        )}
        {showChange && <span className="rounded bg-slate-100 px-2 py-0.5 text-xs">{CHANGE_LABEL[item.change]}</span>}
        <span className="rounded bg-blue-50 px-2 py-0.5 text-xs text-blue-800">{APPLICABILITY_LABEL[item.applicability]}</span>
      </div>
      <p className="mt-2 whitespace-pre-wrap text-sm">{item.body}</p>
      {item.correction && (
        <p className="mt-1 text-xs text-slate-600">
          Metin düzeltildi ({item.correction.date}): {item.correction.reason}
        </p>
      )}
      {item.ai_check_note && <p className="mt-1 text-xs text-orange-800">Ajan notu: {item.ai_check_note}</p>}
      {item.second_check === "mismatch" && item.second_check_note && (
        <p className="mt-1 text-xs text-orange-800">2. ajan notu: {item.second_check_note}</p>
      )}
      {item.verification_note && <p className="mt-1 text-xs text-slate-600">Doğrulama notu: {item.verification_note}</p>}
      {item.applicability === "undetermined" && item.applicability_suggestion && (
        <p className="mt-1 text-xs text-slate-600">
          <span
            className={`mr-1 rounded px-2 py-0.5 ${item.applicability_suggestion === "applicable" ? "bg-sky-50 text-sky-800" : "bg-amber-50 text-amber-800"}`}
          >
            Öneri: {item.applicability_suggestion === "applicable" ? "uygulanır" : "uygulanmaz"}
          </span>
          {item.applicability_suggestion_note}
        </p>
      )}
      {item.applicability_note && <p className="mt-1 text-xs text-slate-600">Uygulanabilirlik gerekçesi: {item.applicability_note}</p>}

      {canVerify && (
        <form action={verifyAction} className="mt-2 flex flex-wrap items-center gap-2">
          <input type="hidden" name="id" value={item.id} />
          <input type="hidden" name="revisionId" value={revisionId} />
          <input name="note" aria-label="Doğrulama notu" placeholder="Not (ret için zorunlu)" className="w-64 rounded border px-2 py-1 text-xs" />
          <button name="verification" value="verified" disabled={verifyPending} className="rounded bg-green-700 px-2 py-1 text-xs text-white disabled:opacity-50">
            Doğrula
          </button>
          <button name="verification" value="rejected" disabled={verifyPending} className="rounded bg-red-700 px-2 py-1 text-xs text-white disabled:opacity-50">
            Reddet
          </button>
          {item.verification !== "unverified" && (
            <button name="verification" value="unverified" disabled={verifyPending} className="rounded border px-2 py-1 text-xs disabled:opacity-50">
              Geri al
            </button>
          )}
          {verifyState.error && <span role="alert" className="text-xs text-red-700">{verifyState.error}</span>}
        </form>
      )}

      {canDecide && (
        <form action={decideAction} className="mt-2 flex flex-wrap items-center gap-2">
          <input type="hidden" name="id" value={item.id} />
          <input type="hidden" name="revisionId" value={revisionId} />
          <select
            name="applicability"
            aria-label="Uygulanabilirlik"
            value={selected}
            onChange={(e) => changeApplicability(e.target.value as Applicability)}
            className="rounded border px-2 py-1 text-xs"
          >
            {Object.entries(APPLICABILITY_LABEL).map(([value, label]) => (
              <option key={value} value={value}>{label}</option>
            ))}
          </select>
          <input
            name="note"
            aria-label="Uygulanabilirlik gerekçesi"
            value={reason}
            onChange={(e) => setReason(e.target.value)}
            placeholder="Gerekçe (uygulanmaz için zorunlu)"
            className="w-64 rounded border px-2 py-1 text-xs"
          />
          <button type="submit" disabled={decidePending} className="rounded bg-slate-900 px-2 py-1 text-xs text-white disabled:opacity-50">
            Kaydet
          </button>
          {decideState.error && <span role="alert" className="text-xs text-red-700">{decideState.error}</span>}
        </form>
      )}
    </li>
  );
}
