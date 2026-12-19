import * as pdfjsLib from 'pdfjs-dist';

/**
 * Self-hosted local PDF.js worker (zero external CDN dependency).
 * Copy `node_modules/pdfjs-dist/build/pdf.worker.min.mjs` into `public/pdf.worker.min.mjs`.
 */
export function configureLocalPdfWorker(): void {
  pdfjsLib.GlobalWorkerOptions.workerSrc = '/pdf.worker.min.mjs';
}

export { pdfjsLib };
