/**
 * Worker do pdf.js para todo o app (hemocomponentes, ficha de sepse, admissão inteligente, conversores).
 * Vem embutido pelo Vite como arquivo .js (import "?worker"), e não pelo endereço do .mjs original:
 * o nginx estático da VPS entrega .mjs como application/octet-stream e o navegador recusa carregar
 * o worker ("Setting up fake worker failed"), o que derrubava a geração dos documentos.
 */
let port: Worker | null = null;

export async function setupPdfWorker(pdfjs: any): Promise<void> {
  if (pdfjs.GlobalWorkerOptions.workerPort) return;
  if (!port) {
    const { default: PdfWorker } = await import("pdfjs-dist/legacy/build/pdf.worker.min.mjs?worker");
    port = new PdfWorker();
  }
  pdfjs.GlobalWorkerOptions.workerPort = port;
}
