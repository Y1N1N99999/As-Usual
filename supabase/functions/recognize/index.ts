import { claimModel, dashscopeKey, headers, reply, userClient } from '../_shared/common.ts';
import { currentModel } from '../_shared/model.ts';
import { jobsForImage, jobsForRenderedPdf, type ImageJob } from './assemble.ts';
import { handleBackground, requestPaths } from './background.ts';
import { jobsForPdf, PdfError } from './pdf_pages.ts';
import { recognizeUnits } from './quota.ts';
import { runPage } from './run_page.ts';
import { mergeReports, type Report } from './validation.ts';

const MAX_PAGES = 8;
const MAX_FILE = 20_000_000;
const MAX_IMAGE = 12_000_000;

const RECOGNIZE_CONCURRENCY = 4;

function imageMime(path: string) {
  if (/\.png$/i.test(path)) return 'image/png';
  if (/\.webp$/i.test(path)) return 'image/webp';
  return 'image/jpeg';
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
    if (body.action === 'start' || body.action === 'step') return handleBackground(who, body);
    const paths = requestPaths(body);
    if (!paths) return reply({ error: 'invalid_path' }, 400);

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

    const blocked = await claimModel(client, 'recognize', units);
    if (blocked) return blocked;
    const apiKey = key;

    const slot: Array<{ report?: Report; failed: boolean; quality: string }> = jobs.map(() => ({ failed: false, quality: 'ok' }));
    let cursor = 0;
    async function recognizeOne() {
      while (cursor < jobs.length) {
        const index = cursor++;
        const job = jobs[index];
        slot[index] = await runPage({ base, key: apiKey, model, job, timeoutMs: 45000 });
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
