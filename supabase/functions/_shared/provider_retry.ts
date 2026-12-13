/** 百炼忙或 429 时最多再试几次。等待时间必须放进这次调用的时间预算，不能把请求拖过函数时限。 */
export const PROVIDER_MAX_ATTEMPTS = 3;

export class ProviderHttpError extends Error {
  constructor(readonly status: number, readonly code = '') {
    super(`provider ${status}`);
    this.name = 'ProviderHttpError';
  }

  get busy(): boolean {
    return providerBusy(this.status, this.code);
  }
}

export function providerBusy(status: number, code: string): boolean {
  if (status === 429) return true;
  const marked = /throttl|ratequota|rate_quota|too[._\s-]*many|burst|limitrequests|busy|overloaded|unavailable/.test(code.toLowerCase());
  if (marked && (status === 500 || status === 502 || status === 503)) return true;
  return status === 503 && code === '';
}

/** 这一次失败后要等多久。返回 null 表示不再试。attempt 从 1 开始。 */
export function providerRetryWait(opts: {
  status: number;
  code: string;
  attempt: number;
  elapsedMs: number;
  budgetMs: number;
  maxAttempts?: number;
}): number | null {
  const max = opts.maxAttempts ?? PROVIDER_MAX_ATTEMPTS;
  if (opts.attempt < 1 || opts.attempt >= max) return null;
  if (!providerBusy(opts.status, opts.code)) return null;
  const backoff = Math.min(4000, 400 * 2 ** (opts.attempt - 1));
  const remaining = opts.budgetMs - opts.elapsedMs;
  if (remaining < backoff + 1000) return null;
  return backoff;
}

export async function providerErrorCode(response: Response): Promise<string> {
  try {
    const errBody = await response.json();
    const raw = errBody?.error?.code ?? errBody?.code ?? errBody?.error?.message ?? '';
    if (typeof raw === 'string') return raw.replace(/[^\w.-]/g, '').slice(0, 80);
  } catch {
    // 错误正文可能含报告或对话，不写入日志。
  }
  return '';
}

export type ProviderDeps = {
  fetch?: typeof fetch;
  now?: () => number;
  sleep?: (ms: number) => Promise<void>;
};

export async function providerFetch(url: string, init: RequestInit, budgetMs: number, deps: ProviderDeps = {}): Promise<Response> {
  const doFetch = deps.fetch ?? fetch;
  const now = deps.now ?? Date.now;
  const sleep = deps.sleep ?? ((ms: number) => new Promise((resolve) => setTimeout(resolve, ms)));
  const started = now();
  let last: ProviderHttpError | null = null;
  for (let attempt = 1; attempt <= PROVIDER_MAX_ATTEMPTS; attempt++) {
    const remaining = budgetMs - (now() - started);
    if (remaining < 500) throw last ?? new ProviderHttpError(429, 'budget');
    const response = await doFetch(url, { ...init, signal: AbortSignal.timeout(remaining) });
    if (response.ok) return response;
    const code = await providerErrorCode(response);
    last = new ProviderHttpError(response.status, code);
    const wait = providerRetryWait({
      status: response.status,
      code,
      attempt,
      elapsedMs: now() - started,
      budgetMs,
    });
    if (wait == null) {
      console.error(`provider_http ${response.status}${code ? ` ${code}` : ''}`);
      throw last;
    }
    console.warn(`provider_retry ${response.status} attempt ${attempt}`);
    try {
      await response.body?.cancel();
    } catch {
      // 取消失败不影响下一次请求。
    }
    await sleep(wait);
  }
  throw last ?? new ProviderHttpError(429);
}
