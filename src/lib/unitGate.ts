/**
 * Primeiro filtro da instância: o login só abre para quem passou pelo código
 * da unidade em "Selecione sua unidade" do PassoMed (www.passomed.com.br/entrar),
 * que redireciona para cá com ?k=<resumo do código>.
 *
 * Vale só no endereço publicado da instância; em desenvolvimento e em outros
 * endereços o login abre direto. É um filtro de cortesia — a proteção dos
 * dados continua sendo o usuário e a senha de cada profissional.
 */
import { ROUTER_BASENAME } from "@/lib/basePath";

const UNIT_SLUG = "hapmap";
export const CODE_HASH = "de259891f38a45e986ea41f205cf9f27fcf2ef51d6dd981794a4d5056876ff3f";
const STORAGE_KEY = `passomed.unit-access.${UNIT_SLUG}`;
const GATED_HOST = "hapmap.passomed.com.br";

export const UNIT_SELECT_URL = `https://www.passomed.com.br/entrar?unidade=${UNIT_SLUG}`;
export const SWITCH_UNIT_URL = "https://www.passomed.com.br/entrar";

/** Endereços do PassoMed que repassam /hapmap para a VPS (vercel.json do PassoMed). */
const PASSOMED_HOSTS = ["passomed.com.br", "www.passomed.com.br"];

export function isGatedHost(hostname: string = window.location.hostname): boolean {
  const host = hostname.toLowerCase();
  return host === GATED_HOST || (PASSOMED_HOSTS.includes(host) && ROUTER_BASENAME !== "");
}

/** true quando o visitante pode ver o login. Consome o ?k= do endereço. */
export function passUnitGate(location: Location = window.location): boolean {
  if (!isGatedHost(location.hostname)) return true;
  try {
    const params = new URLSearchParams(location.search);
    if (params.get("k") === CODE_HASH) {
      sessionStorage.setItem(STORAGE_KEY, "1");
      params.delete("k");
      const query = params.toString();
      window.history.replaceState(null, "", location.pathname + (query ? `?${query}` : "") + location.hash);
      return true;
    }
    return sessionStorage.getItem(STORAGE_KEY) === "1";
  } catch {
    return false;
  }
}
