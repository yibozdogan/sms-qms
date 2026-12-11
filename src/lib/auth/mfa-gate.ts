export type GateDecision = "allow" | "login" | "mfa" | "home";

const PUBLIC_PATHS = ["/login"];

export function mfaGate(input: { path: string; hasUser: boolean; currentLevel: string | null }): GateDecision {
  const isAal2 = input.hasUser && input.currentLevel === "aal2";
  if (isAal2 && (input.path === "/login" || input.path === "/mfa")) return "home";
  if (PUBLIC_PATHS.includes(input.path)) return "allow";
  if (!input.hasUser) return "login";
  if (input.path === "/mfa") return "allow";
  if (input.currentLevel !== "aal2") return "mfa";
  return "allow";
}
