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

/** 数字版 PDF 抽文字。画不出页面时，仍把这些文字交给模型分条目。 */
export async function extractPdfText(bytes: Uint8Array): Promise<string[]> {
  try {
    const { extractText, getDocumentProxy } = await import('npm:unpdf@3.0.0');
    const pdf = await getDocumentProxy(bytes.slice());
    try {
      const result = await extractText(pdf, { mergePages: false });
      const text = result.text;
      if (Array.isArray(text)) return text.map((page: string) => `${page ?? ''}`.trim());
      const one = `${text ?? ''}`.trim();
      return one ? [one] : [];
    } finally {
      try {
        await pdf.loadingTask?.destroy?.();
      } catch {
        // 释放文档失败不影响已经抽出的文字。
      }
    }
  } catch (e) {
    const name = e instanceof Error ? e.name : '';
    if (name === 'PasswordException') throw new PdfError('pdf_password');
    console.error('pdf_text_failed');
    return [];
  }
}

/** 优先得到每一页的 JPEG。画不出来时退回文字，保证后面还会调用模型。 */
export async function jobsForPdf(bytes: Uint8Array, maxPages: number): Promise<{ images: Uint8Array[]; text: string; texts: string[]; pageCount: number; truncated: boolean }> {
  if (pdfHeaderDamaged(bytes)) throw new PdfError('pdf_damaged');
  let images: Uint8Array[] = [];
  let truncated = false;
  let pageCount = 0;
  let renderError: PdfError | null = null;
  try {
    const rendered = await renderPdfJpegs(bytes, maxPages);
    images = rendered.jpegs;
    truncated = rendered.truncated;
    pageCount = rendered.pageCount;
  } catch (e) {
    if (e instanceof PdfError && e.code === 'pdf_password') throw e;
    renderError = e instanceof PdfError ? e : new PdfError('pdf_damaged');
  }
  let text = '';
  let texts: string[] = [];
  if (!images.length) {
    const pages = (await extractPdfText(bytes)).map((page) => page.trim()).filter(Boolean);
    pageCount = pageCount || pages.length;
    const limited = pages.slice(0, maxPages);
    truncated = truncated || pages.length > maxPages;
    texts = limited;
    text = limited.map((page, i) => `第${i + 1}页\n${page}`).join('\n\n').trim();
  }
  if (!images.length && text.length < 8) throw renderError ?? new PdfError('pdf_render_unavailable');
  return { images, text, texts, pageCount, truncated };
}
