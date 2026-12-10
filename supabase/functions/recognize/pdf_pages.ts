/** 把 PDF 每一页画成 JPEG，交给视觉模型。不在这里做文字识别。
 *  wasm 必须在模块加载时读取。请求回调里再 import 会触发 readFileSync 警告，
 *  之后的运行时还会直接拒绝同步读文件。
 */
let mupdf: typeof import('npm:mupdf@1.28.6') | null = null;
try {
  mupdf = await import('npm:mupdf@1.28.6');
} catch (_) {
  console.error('mupdf_load_failed');
}

export function pdfHeaderDamaged(bytes: Uint8Array) {
  if (bytes.length < 5) return true;
  return bytes[0] !== 0x25 || bytes[1] !== 0x50 || bytes[2] !== 0x44 || bytes[3] !== 0x46 || bytes[4] !== 0x2d;
}

export class PdfError extends Error {
  constructor(readonly code: 'pdf_password' | 'pdf_damaged' | 'pdf_render_unavailable') {
    super(code);
  }
}

export async function renderPdfJpegs(bytes: Uint8Array, maxPages: number): Promise<{ jpegs: Uint8Array[]; truncated: boolean; pageCount: number }> {
  if (pdfHeaderDamaged(bytes)) throw new PdfError('pdf_damaged');
  const lib = mupdf;
  if (!lib) throw new PdfError('pdf_render_unavailable');
  let doc: ReturnType<typeof lib.Document.openDocument>;
  try {
    doc = lib.Document.openDocument(bytes, 'application/pdf');
  } catch (_) {
    throw new PdfError('pdf_damaged');
  }
  try {
    if (doc.needsPassword() && !doc.authenticatePassword('')) throw new PdfError('pdf_password');
    const pageCount = doc.countPages();
    if (!pageCount) throw new PdfError('pdf_damaged');
    const n = Math.min(pageCount, maxPages);
    const jpegs: Uint8Array[] = [];
    for (let i = 0; i < n; i++) {
      const page = doc.loadPage(i);
      const bounds = page.getBounds();
      const width = Math.max(1, bounds[2] - bounds[0]);
      const scale = Math.min(2, 1400 / width);
      const pix = page.toPixmap(lib.Matrix.scale(scale, scale), lib.ColorSpace.DeviceRGB, false);
      const jpeg = pix.asJPEG(75);
      if (jpeg.length < 4 || jpeg[0] !== 0xff || jpeg[1] !== 0xd8) throw new PdfError('pdf_damaged');
      jpegs.push(jpeg);
    }
    return { jpegs, truncated: pageCount > maxPages, pageCount };
  } catch (e) {
    if (e instanceof PdfError) throw e;
    throw new PdfError('pdf_damaged');
  }
}
