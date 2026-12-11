export type GateDecision = "allow" | "login" | "mfa";

const PUBLIC_PATHS = ["/login"];

export function mfaGate(input: { path: string; hasUser: boolean; currentLevel: string | null }): GateDecision {
  if (PUBLIC_PATHS.includes(input.path)) return "allow";
  if (!input.hasUser) return "login";
  if (input.path === "/mfa") return "allow";
  if (input.currentLevel !== "aal2") return "mfa";
  return "allow";
}
