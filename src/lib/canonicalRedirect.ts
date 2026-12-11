/**
 * O endereço oficial do HapMap é www.passomed.com.br/hapmap (a Vercel repassa para esta VPS).
 * Quem abre hapmap.com.br no navegador é levado para a tela de login de lá. O redirecionamento
 * é feito aqui, no navegador, porque a Vercel busca o app justamente em hapmap.com.br/hapmap:
 * um redirecionamento no servidor faria o repasse girar em círculo.
 * A chave da unidade vai junto, para quem já usava hapmap.com.br não precisar digitar o código.
 */
import { CODE_HASH } from "@/lib/unitGate";

const OLD_HOSTS = ["hapmap.com.br", "www.hapmap.com.br"];
const TARGET_ORIGIN = "https://www.passomed.com.br";

function redirectTarget(): string | null {
  if (typeof window === "undefined") return null;
  const { hostname } = window.location;
  if (!OLD_HOSTS.includes(hostname.toLowerCase())) return null;
  // O login fica guardado por endereço: no endereço novo todos entram uma vez, então vai direto à tela de login.
  const path = "/hapmap/auth";
  const params = new URLSearchParams({ k: CODE_HASH });
  return `${TARGET_ORIGIN}${path}?${params.toString()}`;
}

const target = redirectTarget();
if (target) window.location.replace(target);

/** true enquanto o navegador está saindo de hapmap.com.br para o endereço oficial. */
export const REDIRECTING = target !== null;
