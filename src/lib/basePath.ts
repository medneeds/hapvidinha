/**
 * O HapMap é publicado sob /hapmap (hapmap.com.br/hapmap e passomed.com.br/hapmap,
 * este por repasse da Vercel para a VPS). Os arquivos de public/ ficam sob esse caminho;
 * as rotas aceitam tanto /hapmap quanto a raiz, para não quebrar endereços antigos.
 */
export const BASE_PATH = import.meta.env.BASE_URL.replace(/\/$/, "");

/** Endereço de um arquivo de public/ (ex.: publicUrl("/documents/x.pdf")). */
export const publicUrl = (path: string): string => `${BASE_PATH}${path}`;

const p = typeof window !== "undefined" ? window.location.pathname : "";
/** Base das rotas: /hapmap quando a página foi aberta nesse caminho; senão a raiz. */
export const ROUTER_BASENAME =
  BASE_PATH && (p === BASE_PATH || p.startsWith(`${BASE_PATH}/`)) ? BASE_PATH : "";
