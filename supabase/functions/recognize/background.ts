import { dashscopeKey, reply, serviceClient } from '../_shared/common.ts';
import { currentModel } from '../_shared/model.ts';
import { ProviderHttpError } from '../_shared/provider_retry.ts';
import { jobsForImage, jobsForRenderedPdf, type ImageJob } from './assemble.ts';
import { jobsForPdf, PdfError } from './pdf_pages.ts';
import { ORIGINAL_PATH } from './path.ts';
import { recognizeUnits } from './quota.ts';
import { runPage, type PageSlot } from './run_page.ts';
import { mergeReports, type Report } from './validation.ts';

const MAX_PAGES = 8;
const MAX_FILE = 20_000_000;
const MAX_IMAGE = 12_000_000;
const PAGE_BUDGET_MS = 25_000;
const LOCK_SECONDS = 50;
const WORK_BUCKET = 'recognize_work';

type PageRef = { storage_path?: string; mime?: string; text?: string };

class WorkError extends Error {
  constructor(readonly code: string) {
    super(code);
    this.name = 'WorkError';
  }
}

type JobRow = {
  id: string;
  user_id: string;
  status: string;
  paths: string[];
  file_index: number;
  pages: PageRef[];
  page_index: number;
  slot: PageSlot[];
  claimed: boolean;
  page_count: number;
  truncated: boolean;
  quality: string;
  error: string | null;
  result: Record<string, unknown> | null;
  locked_until: string | null;
};

type Who = {
  client: {
    storage: { from: (bucket: string) => { download: (path: string) => Promise<{ data: Blob | null; error: { message?: string } | null }> } };
    rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }>;
  };
  user: { id: string };
};

function imageMime(path: string) {
  if (/\.png$/i.test(path)) return 'image/png';
  if (/\.webp$/i.test(path)) return 'image/webp';
  return 'image/jpeg';
}

export function requestPaths(body: { paths?: unknown; path?: unknown }): string[] | null {
  const paths = Array.isArray(body.paths)
    ? body.paths.filter((p): p is string => typeof p === 'string')
    : typeof body.path === 'string' ? [body.path] : [];
  if (!paths.length || paths.length > 10 || paths.some((p) => !ORIGINAL_PATH.test(p))) return null;
  return paths;
}

function asJob(row: Record<string, unknown> | null): JobRow | null {
  if (!row || typeof row.id !== 'string') return null;
  const paths = Array.isArray(row.paths) ? row.paths.filter((p): p is string => typeof p === 'string') : [];
  const pages = Array.isArray(row.pages) ? row.pages.filter((p): p is PageRef => !!p && typeof p === 'object') : [];
  const slot = Array.isArray(row.slot) ? row.slot as PageSlot[] : [];
  return {
    id: row.id,
    user_id: typeof row.user_id === 'string' ? row.user_id : '',
    status: typeof row.status === 'string' ? row.status : 'preparing',
    paths,
    file_index: Number(row.file_index) || 0,
    pages,
    page_index: Number(row.page_index) || 0,
    slot,
    claimed: row.claimed === true,
    page_count: Number(row.page_count) || 0,
    truncated: row.truncated === true,
    quality: typeof row.quality === 'string' ? row.quality : 'ok',
    error: typeof row.error === 'string' ? row.error : null,
    result: row.result && typeof row.result === 'object' ? row.result as Record<string, unknown> : null,
    locked_until: typeof row.locked_until === 'string' ? row.locked_until : null,
  };
}

function httpFor(code: string) {
  if (code === 'pdf_render_unavailable' || code === 'recognition_not_configured' || code === 'rate_limit_unavailable') return 503;
  if (code === 'quota' || code === 'capacity') return 429;
  if (code === 'file_not_found') return 404;
  if (code === 'too_large' || code === 'photo_too_large') return 413;
  if (code === 'photo_dark' || code === 'photo_blur' || code === 'photo_skew' || code === 'recognition_failed') return 422;
  return 400;
}

export async function handleBackground(who: Who, body: Record<string, unknown>): Promise<Response> {
  const service = serviceClient();
  if (!service) return reply({ error: 'recognition_not_configured' }, 503);
  const action = body.action;
  if (action === 'start') return startJob(service, who.user.id, body);
  if (action === 'step') return stepJob(service, who, body);
  return reply({ error: 'unknown_action' }, 400);
}

async function startJob(service: ReturnType<typeof serviceClient>, userId: string, body: Record<string, unknown>) {
  const db = service!;
  const paths = requestPaths(body);
  if (!paths) return reply({ error: 'invalid_path' }, 400);
  if (!dashscopeKey('OCR_API_KEY')) return reply({ error: 'recognition_not_configured' }, 503);
  await expireOld(db, userId);
  const { data, error } = await db.from('recognize_jobs').insert({ user_id: userId, paths }).select('id').single();
  if (error || !data?.id) return reply({ error: 'recognition_failed' }, 503);
  return reply({ job_id: data.id, status: 'preparing' });
}

async function expireOld(service: NonNullable<ReturnType<typeof serviceClient>>, userId: string) {
  const cutoff = new Date(Date.now() - 2 * 60 * 60 * 1000).toISOString();
  const { data } = await service.from('recognize_jobs').select('id').eq('user_id', userId).lt('created_at', cutoff).in('status', ['preparing', 'running']);
  for (const row of data ?? []) {
    if (typeof row.id !== 'string') continue;
    await removeWork(service, userId, row.id);
    await service.from('recognize_jobs').update({
      status: 'failed',
      error: 'expired',
      locked_until: null,
      updated_at: new Date().toISOString(),
    }).eq('id', row.id).eq('user_id', userId);
  }
}

async function removeWork(service: NonNullable<ReturnType<typeof serviceClient>>, userId: string, jobId: string) {
  const prefix = `${userId}/${jobId}`;
  const { data } = await service.storage.from(WORK_BUCKET).list(prefix);
  const paths = (data ?? []).map((item) => `${prefix}/${item.name}`).filter((path) => !path.endsWith('/'));
  if (paths.length) await service.storage.from(WORK_BUCKET).remove(paths);
}

async function stepJob(service: NonNullable<ReturnType<typeof serviceClient>>, who: Who, body: Record<string, unknown>) {
  const jobId = typeof body.job_id === 'string' ? body.job_id : '';
  if (!/^[0-9a-f-]{36}$/i.test(jobId)) return reply({ error: 'invalid_path' }, 400);
  const userId = who.user.id;
  const { data: existing, error: readError } = await service.from('recognize_jobs').select('*').eq('id', jobId).eq('user_id', userId).maybeSingle();
  if (readError) return reply({ error: 'recognition_failed' }, 503);
  const preview = asJob(existing as Record<string, unknown> | null);
  if (!preview) return reply({ error: 'not_found' }, 404);
  if (preview.status === 'done' && preview.result) return reply({ ...preview.result, status: 'done', job_id: jobId });
  if (preview.status === 'failed') return reply({ error: preview.error ?? 'recognition_failed', status: 'failed' }, httpFor(preview.error ?? 'recognition_failed'));
  if (preview.locked_until && Date.parse(preview.locked_until) > Date.now()) return reply({ status: 'running', job_id: jobId, wait_ms: 1000 });

  const { data: locked, error: lockError } = await service.rpc('recognize_job_take', {
    p_id: jobId,
    p_user: userId,
    p_lock_seconds: LOCK_SECONDS,
  });
  if (lockError) return reply({ error: 'recognition_failed' }, 503);
  const job = asJob(locked as Record<string, unknown> | null);
  if (!job) return reply({ status: 'running', job_id: jobId, wait_ms: 1000 });

  let released = false;
  const release = async (patch: Record<string, unknown>) => {
    released = true;
    await service.from('recognize_jobs').update({ ...patch, locked_until: null, updated_at: new Date().toISOString() }).eq('id', jobId).eq('user_id', userId);
  };
  try {
    if (job.file_index < job.paths.length) return await prepareFile(service, who, job, release);
    if (!job.pages.length) {
      await release({ status: 'failed', error: 'pdf_damaged' });
      await removeWork(service, userId, jobId);
      return reply({ error: 'pdf_damaged', status: 'failed' }, 400);
    }
    if (!job.claimed) {
      const claimed = await claimJob(service, job);
      if (claimed) return claimed;
      job.claimed = true;
      job.status = 'running';
    }
    return await recognizeNext(service, job, release);
  } finally {
    if (!released) {
      await service.from('recognize_jobs').update({ locked_until: null, updated_at: new Date().toISOString() }).eq('id', jobId).eq('user_id', userId);
    }
  }
}

async function prepareFile(
  service: NonNullable<ReturnType<typeof serviceClient>>,
  who: Who,
  job: JobRow,
  release: (patch: Record<string, unknown>) => Promise<void>,
) {
  const path = job.paths[job.file_index];
  const { data: file, error: dlError } = await who.client.storage.from('originals').download(path);
  if (dlError || !file) {
    await release({ status: 'failed', error: 'file_not_found' });
    return reply({ error: 'file_not_found', status: 'failed' }, 404);
  }
  if (file.size > MAX_FILE) {
    await release({ status: 'failed', error: 'too_large' });
    return reply({ error: 'too_large', status: 'failed' }, 413);
  }
  const bytes = new Uint8Array(await file.arrayBuffer());
  const pages = job.pages.slice();
  let pageCount = job.page_count;
  let truncated = job.truncated;
  try {
    if (/\.pdf$/i.test(path)) {
      const loaded = await jobsForPdf(bytes, MAX_PAGES);
      truncated = truncated || loaded.truncated;
      pageCount += loaded.pageCount;
      const texts = loaded.texts.length ? loaded.texts : (loaded.text ? [loaded.text] : []);
      const jobs = jobsForRenderedPdf(loaded.images, texts);
      for (const item of jobs) {
        pages.push(await storePage(service, job, pages.length, item));
      }
    } else {
      if (file.size > MAX_IMAGE) {
        await release({ status: 'failed', error: 'photo_too_large' });
        return reply({ error: 'photo_too_large', status: 'failed' }, 413);
      }
      pageCount += 1;
      const item = jobsForImage(bytes, imageMime(path))[0];
      pages.push(await storePage(service, job, pages.length, item));
    }
  } catch (e) {
    const code = e instanceof PdfError ? e.code : e instanceof WorkError ? e.code : 'pdf_damaged';
    await release({ status: 'failed', error: code });
    await removeWork(service, job.user_id, job.id);
    return reply({ error: code, status: 'failed' }, httpFor(code));
  }
  await release({
    pages,
    file_index: job.file_index + 1,
    page_count: pageCount,
    truncated,
    status: 'preparing',
  });
  return reply({ job_id: job.id, status: 'preparing', done: job.file_index + 1, total: job.paths.length });
}

async function storePage(service: NonNullable<ReturnType<typeof serviceClient>>, job: JobRow, index: number, item: ImageJob): Promise<PageRef> {
  if (item.bytes) {
    const storagePath = `${job.user_id}/${job.id}/${index}.jpg`;
    const { error } = await service.storage.from(WORK_BUCKET).upload(storagePath, item.bytes, {
      contentType: item.mime ?? 'image/jpeg',
      upsert: true,
    });
    if (error) throw new WorkError('recognition_failed');
    return { storage_path: storagePath, mime: item.mime ?? 'image/jpeg' };
  }
  return { text: item.text ?? '' };
}

async function claimJob(service: NonNullable<ReturnType<typeof serviceClient>>, job: JobRow) {
  const units = recognizeUnits(job.pages.length);
  if (units == null) {
    await service.from('recognize_jobs').update({ status: 'failed', error: 'invalid_path', locked_until: null, updated_at: new Date().toISOString() }).eq('id', job.id);
    return reply({ error: 'invalid_path', status: 'failed' }, 400);
  }
  const { data, error } = await service.rpc('recognize_job_claim', { p_id: job.id, p_user: job.user_id, p_units: units });
  if (error) return reply({ error: 'rate_limit_unavailable' }, 503);
  if (data === 'ok' || data === 'already') return null;
  const code = data === 'global' ? 'capacity' : 'quota';
  await service.from('recognize_jobs').update({ status: 'failed', error: code, locked_until: null, updated_at: new Date().toISOString() }).eq('id', job.id);
  return reply({ error: code, status: 'failed' }, 429);
}

async function recognizeNext(
  service: NonNullable<ReturnType<typeof serviceClient>>,
  job: JobRow,
  release: (patch: Record<string, unknown>) => Promise<void>,
) {
  if (job.page_index >= job.pages.length) return await finish(service, job, release);
  const key = dashscopeKey('OCR_API_KEY');
  const base = Deno.env.get('OCR_BASE_URL') ?? 'https://dashscope.aliyuncs.com/compatible-mode/v1';
  const model = currentModel(Deno.env.get('OCR_MODEL'), 'qwen3.7-plus');
  if (!key || !base.startsWith('https://')) {
    await release({ status: 'failed', error: 'recognition_not_configured' });
    return reply({ error: 'recognition_not_configured', status: 'failed' }, 503);
  }
  const page = job.pages[job.page_index];
  let image: ImageJob;
  if (page.storage_path) {
    const { data, error } = await service.storage.from(WORK_BUCKET).download(page.storage_path);
    if (error || !data) {
      await release({ status: 'failed', error: 'recognition_failed' });
      return reply({ error: 'recognition_failed', status: 'failed' }, 422);
    }
    image = { bytes: new Uint8Array(await data.arrayBuffer()), mime: page.mime, page: job.page_index + 1 };
  } else {
    image = { text: page.text ?? '', page: job.page_index + 1 };
  }
  let slotItem: PageSlot;
  try {
    slotItem = await runPage({ base, key, model, job: image, timeoutMs: PAGE_BUDGET_MS, propagateBusy: true });
  } catch (e) {
    if (e instanceof ProviderHttpError && e.busy) {
      await release({ status: 'failed', error: 'capacity' });
      await removeWork(service, job.user_id, job.id);
      return reply({ error: 'capacity', status: 'failed' }, 429);
    }
    slotItem = { failed: true, quality: 'ok' };
  }
  const slot = job.slot.slice();
  slot[job.page_index] = slotItem;
  const quality = slotItem.quality !== 'ok' && job.quality === 'ok' ? slotItem.quality : job.quality;
  const next = job.page_index + 1;
  if (next < job.pages.length) {
    await release({ slot, page_index: next, quality, status: 'running' });
    return reply({ job_id: job.id, status: 'running', done: next, total: job.pages.length });
  }
  job.slot = slot;
  job.page_index = next;
  job.quality = quality;
  return finish(service, job, release);
}

async function finish(
  service: NonNullable<ReturnType<typeof serviceClient>>,
  job: JobRow,
  release: (patch: Record<string, unknown>) => Promise<void>,
) {
  const reports: Report[] = [];
  const failed: number[] = [];
  let quality = job.quality;
  job.slot.forEach((item, index) => {
    if (!item) return;
    if (item.quality !== 'ok' && quality === 'ok') quality = item.quality;
    if (item.report) reports.push(item.report);
    else if (item.failed) failed.push(index + 1);
  });
  await removeWork(service, job.user_id, job.id);
  if (!reports.length) {
    const code = quality === 'dark' || quality === 'blur' || quality === 'skew' ? `photo_${quality}` : 'recognition_failed';
    await release({ status: 'failed', error: code, slot: job.slot, page_index: job.page_index, quality });
    return reply({ error: code, failed_pages: failed, status: 'failed' }, 422);
  }
  const merged = mergeReports(reports);
  const body = {
    ...merged,
    failed_pages: failed,
    quality,
    page_count: job.page_count,
    truncated: job.truncated || job.slot.length > reports.length + failed.length,
    status: 'done',
    job_id: job.id,
  };
  await release({ status: 'done', error: null, result: body, slot: job.slot, page_index: job.page_index, quality });
  return reply(body);
}
