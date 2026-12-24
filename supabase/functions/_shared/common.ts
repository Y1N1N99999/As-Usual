import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2';
import { messageText } from './model.ts';
import { providerFetch } from './provider_retry.ts';

export const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Content-Type': 'application/json',
};
export const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers });

/** 只给云函数写任务和临时文件。不拿它去读用户的报告原件。 */
export function serviceClient(): SupabaseClient | null {
  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) return null;
  return createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
}

/** 用调用者自己的登录身份建客户端：数据库和存储的权限规则照常生效。 */
export async function userClient(req: Request) {
  const authorization = req.headers.get('Authorization') ?? '';
  if (!authorization.startsWith('Bearer ')) return null;
  const client = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: authorization } },
  });
  const { data: { user }, error } = await client.auth.getUser();
  if (error || !user) return null;
  return { client, user };
}

/** 阿里云百炼的密钥；也可以分别给识别和整理配置不同的密钥。 */
export const dashscopeKey = (specific?: string) => (specific ? Deno.env.get(specific) : undefined) ?? Deno.env.get('DASHSCOPE_API_KEY');

/** 兼容 OpenAI 格式的对话接口（百炼的 compatible-mode）。 */
export async function chat(opts: { base: string; key: string; model: string; messages: unknown[]; timeoutMs?: number; json?: boolean; maxTokens?: number; extra?: Record<string, unknown> }) {
  const body: Record<string, unknown> = {
    model: opts.model,
    temperature: 0,
    messages: opts.messages,
    ...opts.extra,
    // 新版千问默认会先思考。非流式调用必须关掉，否则正文为空，等于没有识别结果。
    enable_thinking: false,
  };
  if (opts.maxTokens) body.max_tokens = opts.maxTokens;
  if (opts.json) body.response_format = { type: 'json_object' };
  const budgetMs = opts.timeoutMs ?? 90000;
  const r = await providerFetch(opts.base.replace(/\/$/, '') + '/chat/completions', {
    method: 'POST',
    headers: { Authorization: `Bearer ${opts.key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  }, budgetMs);
  const json = await r.json();
  return messageText(json.choices?.[0]?.message?.content);
}

/** ok 继续；user 是这个人自己的额度；global 是全站天花板。 */
export async function claimModel(
  client: { rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> },
  kind: string,
  units: number,
) {
  const { data, error } = await client.rpc('claim_model', { p_kind: kind, p_units: units });
  if (error) return reply({ error: 'rate_limit_unavailable' }, 503);
  if (data === 'ok') return null;
  if (data === 'global') return reply({ error: 'capacity' }, 429);
  return reply({ error: 'quota' }, 429);
}

/** 从模型回复里取出 JSON（模型偶尔会包一层 ```json）。 */
export function extractJson(text: string): unknown {
  const start = text.indexOf('{'), end = text.lastIndexOf('}');
  if (start < 0 || end <= start) throw Error('no json');
  return JSON.parse(text.slice(start, end + 1));
}

export const str = (v: unknown, max = 200) => (typeof v === 'string' ? v.trim().slice(0, max) : typeof v === 'number' ? String(v) : '');
export const isDate = (s: string) => {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s)) return false;
  const [y, m, d] = s.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d));
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === d;
};
