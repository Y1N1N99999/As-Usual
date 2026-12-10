import { createClient } from 'npm:@supabase/supabase-js@2';
import { messageText } from './model.ts';

export const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Content-Type': 'application/json',
};
export const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers });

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
  const r = await fetch(opts.base.replace(/\/$/, '') + '/chat/completions', {
    method: 'POST',
    headers: { Authorization: `Bearer ${opts.key}`, 'Content-Type': 'application/json' },
    signal: AbortSignal.timeout(opts.timeoutMs ?? 90000),
    body: JSON.stringify(body),
  });
  if (!r.ok) {
    let code = '';
    try {
      const errBody = await r.json();
      const raw = errBody?.error?.code ?? errBody?.code ?? '';
      if (typeof raw === 'string') code = raw.replace(/[^\w.-]/g, '').slice(0, 80);
    } catch {
      // 错误正文可能含报告内容，不写入日志。
    }
    console.error(`provider_http ${r.status}${code ? ` ${code}` : ''}`);
    throw Error(`provider ${r.status}`);
  }
  const json = await r.json();
  return messageText(json.choices?.[0]?.message?.content);
}

/** 从模型回复里取出 JSON（模型偶尔会包一层 ```json）。 */
export function extractJson(text: string): unknown {
  const start = text.indexOf('{'), end = text.lastIndexOf('}');
  if (start < 0 || end <= start) throw Error('no json');
  return JSON.parse(text.slice(start, end + 1));
}

export const str = (v: unknown, max = 200) => (typeof v === 'string' ? v.trim().slice(0, max) : typeof v === 'number' ? String(v) : '');
export const isDate = (s: string) => /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(Date.parse(s));
