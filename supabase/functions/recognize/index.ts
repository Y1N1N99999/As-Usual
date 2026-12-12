import { encodeBase64 } from 'jsr:@std/encoding@1/base64';
import { chat, dashscopeKey, extractJson, headers, reply, str, userClient } from '../_shared/common.ts';
import { currentModel } from '../_shared/model.ts';
import { jobsForImage, jobsForRenderedPdf, type ImageJob } from './assemble.ts';
import { jobsForPdf, PdfError } from './pdf_pages.ts';
import { ORIGINAL_PATH } from './path.ts';
import { messagesFor } from './prompt.ts';
import { recognizeUnits } from './quota.ts';
import { mergeReports, validateReport, type Report } from './validation.ts';

const MAX_PAGES = 8;
const MAX_FILE = 20_000_000;
const MAX_IMAGE = 12_000_000;

const QUALITY = new Set(['ok', 'dark', 'blur', 'skew']);
const RECOGNIZE_CONCURRENCY = 4;

function imageMime(path: string) {
  if (/\.png$/i.test(path)) return 'image/png';
  if (/\.webp$/i.test(path)) return 'image/webp';
  return 'image/jpeg';
}

function qualityOf(raw: unknown) {
  if (!raw || typeof raw !== 'object') return 'ok';
  const q = str((raw as Record<string, unknown>).quality, 12).toLowerCase();
  return QUALITY.has(q) ? q : 'ok';
}

function useful(report: Report) {
  if (report.support === 'unsupported') return true;
  return report.support === 'item_list' && report.items.length > 0;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers });
  if (req.method !== 'POST') return reply({ error: 'method' }, 405);
  try {
    const who = await userClient(req);
    if (!who) return reply({ error: 'unauthorized' }, 401);
    const { client } = who;
    const key = dashscopeKey('OCR_API_KEY');
    const base = Deno.env.get('OCR_BASE_URL') ?? 'https://dashscope.aliyuncs.com/compatible-mode/v1';
    const requested = (Deno.env.get('OCR_MODEL') ?? '').trim();
    const model = currentModel(requested, 'qwen3.7-plus');
    if (requested && model !== requested) console.warn('ocr_model_retired');
    if (!key) return reply({ error: 'recognition_not_configured' }, 503);
    if (!base.startsWith('https://')) return reply({ error: 'invalid_provider_url' }, 503);

    const body = await req.json();
    const paths = Array.isArray(body.paths)
      ? body.paths.filter((p: unknown) => typeof p === 'string') as string[]
      : typeof body.path === 'string' ? [body.path] : [];
    if (!paths.length || paths.length > 10 || paths.some((p) => !ORIGINAL_PATH.test(p))) return reply({ error: 'invalid_path' }, 400);

    const jobs: ImageJob[] = [];
    let truncated = false;
    let pageCount = 0;
    for (const path of paths) {
      const { data: file, error: dlError } = await client.storage.from('originals').download(path);
      if (dlError || !file) return reply({ error: 'file_not_found' }, 404);
      if (file.size > MAX_FILE) return reply({ error: 'too_large' }, 413);
      const bytes = new Uint8Array(await file.arrayBuffer());
      if (/\.pdf$/i.test(path)) {
        try {
          const loaded = await jobsForPdf(bytes, MAX_PAGES);
          truncated = truncated || loaded.truncated;
          pageCount += loaded.pageCount;
          const texts = loaded.texts.length ? loaded.texts : (loaded.text ? [loaded.text] : []);
          jobs.push(...jobsForRenderedPdf(loaded.images, texts));
        } catch (e) {
          if (e instanceof PdfError) return reply({ error: e.code }, e.code === 'pdf_render_unavailable' ? 503 : 400);
          return reply({ error: 'pdf_damaged' }, 400);
        }
      } else {
        if (file.size > MAX_IMAGE) return reply({ error: 'photo_too_large' }, 413);
        pageCount += 1;
        jobs.push(...jobsForImage(bytes, imageMime(path)));
      }
    }
    if (!jobs.length) return reply({ error: 'pdf_damaged' }, 400);
    jobs.forEach((job, i) => { job.page = i + 1; });
    const units = recognizeUnits(jobs.length);
    if (units == null) return reply({ error: 'invalid_path' }, 400);

    const { data: allowed, error: limitError } = await client.rpc('claim_ai', { p_kind: 'recognize', p_units: units });
    if (limitError) return reply({ error: 'rate_limit_unavailable' }, 503);
    if (!allowed) return reply({ error: 'quota' }, 429);

    const slot: Array<{ report?: Report; failed: boolean; quality: string }> = jobs.map(() => ({ failed: false, quality: 'ok' }));
    let cursor = 0;
    async function recognizeOne() {
      while (cursor < jobs.length) {
        const index = cursor++;
        const job = jobs[index];
        try {
          const dataUrl = job.bytes ? `data:${job.mime};base64,${encodeBase64(job.bytes)}` : undefined;
          const content = await chat({
            base, key, model, timeoutMs: 45000, json: true, maxTokens: 12000,
            extra: dataUrl ? { vl_high_resolution_images: true } : undefined,
            messages: messagesFor({ text: job.text, dataUrl }),
          });
          const raw = extractJson(content);
          const q = qualityOf(raw);
          const report = validateReport(raw);
          if (q !== 'ok' || !useful(report)) {
            slot[index] = { failed: true, quality: q };
            continue;
          }
          slot[index] = { report, failed: false, quality: q };
        } catch (_) {
          slot[index] = { failed: true, quality: 'ok' };
        }
      }
    }
    const workers = Math.min(RECOGNIZE_CONCURRENCY, jobs.length);
    await Promise.all(Array.from({ length: workers }, () => recognizeOne()));
    const reports: Report[] = [];
    const failed: number[] = [];
    let quality = 'ok';
    slot.forEach((item, index) => {
      if (item.quality !== 'ok' && quality === 'ok') quality = item.quality;
      if (item.report) reports.push(item.report);
      else if (item.failed) failed.push(index + 1);
    });

    if (!reports.length) {
      const code = quality === 'dark' || quality === 'blur' || quality === 'skew' ? `photo_${quality}` : 'recognition_failed';
      return reply({ error: code, failed_pages: failed }, 422);
    }
    const merged = mergeReports(reports);
    return reply({
      ...merged,
      failed_pages: failed,
      quality,
      page_count: pageCount,
      truncated: truncated || jobs.length > reports.length + failed.length,
    });
  } catch (_) {
    return reply({ error: 'recognition_failed' }, 422);
  }
});
