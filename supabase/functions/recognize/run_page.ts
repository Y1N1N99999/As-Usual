import { encodeBase64 } from 'jsr:@std/encoding@1/base64';
import { chat, extractJson } from '../_shared/common.ts';
import { ProviderHttpError } from '../_shared/provider_retry.ts';
import { type ImageJob } from './assemble.ts';
import { messagesFor } from './prompt.ts';
import { validateReport, type Report } from './validation.ts';

const QUALITY = new Set(['ok', 'dark', 'blur', 'skew']);

export type PageSlot = { report?: Report; failed: boolean; quality: string };

function qualityOf(raw: unknown) {
  if (!raw || typeof raw !== 'object') return 'ok';
  const q = String((raw as { quality?: unknown }).quality ?? '').trim().toLowerCase().slice(0, 12);
  return QUALITY.has(q) ? q : 'ok';
}

function useful(report: Report) {
  if (report.support === 'unsupported') return true;
  return report.support === 'item_list' && report.items.length > 0;
}

/** 认一页。忙或 429 在 chat 里已经按时间预算重试过；propagateBusy 时把这个结果交回调用方，不再当成普通失败页。 */
export async function runPage(opts: {
  base: string;
  key: string;
  model: string;
  job: ImageJob;
  timeoutMs: number;
  propagateBusy?: boolean;
}): Promise<PageSlot> {
  try {
    const dataUrl = opts.job.bytes ? `data:${opts.job.mime};base64,${encodeBase64(opts.job.bytes)}` : undefined;
    const content = await chat({
      base: opts.base,
      key: opts.key,
      model: opts.model,
      timeoutMs: opts.timeoutMs,
      json: true,
      maxTokens: 12000,
      extra: dataUrl ? { vl_high_resolution_images: true } : undefined,
      messages: messagesFor({ text: opts.job.text, dataUrl }),
    });
    const raw = extractJson(content);
    const quality = qualityOf(raw);
    const report = validateReport(raw);
    if (quality !== 'ok' || !useful(report)) return { failed: true, quality };
    return { report, failed: false, quality };
  } catch (e) {
    if (opts.propagateBusy && e instanceof ProviderHttpError && e.busy) throw e;
    return { failed: true, quality: 'ok' };
  }
}
