import { createClient } from 'npm:@supabase/supabase-js@2';
import { Webhook } from 'npm:standardwebhooks@1.0.0';
import { hmacSha1 } from '../_shared/crypto.ts';

// 每个手机号每小时最多 5 条，两条至少间隔 60 秒。全局短信额度和人机验证
// 只在 Supabase 控制台：Authentication → Rate Limits，以及 Bot and Abuse Protection。
// 这里没有验证码服务的密钥，不能代替打开那两项。

async function phoneHash(phone: string) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(phone));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function allowSms(phone: string) {
  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) return false;
  const db = createClient(url, key);
  const { data, error } = await db.rpc('claim_sms_send', { p_hash: await phoneHash(phone) });
  if (error) return false;
  return data === true;
}

// Supabase 发验证码时调用这里，由这里用阿里云短信发出去。
const pct = (s: string) => encodeURIComponent(s).replace(/\+/g, '%20').replace(/\*/g, '%2A').replace(/%7E/g, '~');

async function sendAliyunSms(phone: string, code: string) {
  const params: Record<string, string> = {
    AccessKeyId: Deno.env.get('ALIYUN_ACCESS_KEY_ID')!,
    Action: 'SendSms',
    Format: 'JSON',
    PhoneNumbers: phone,
    RegionId: 'cn-hangzhou',
    SignName: Deno.env.get('ALIYUN_SMS_SIGN')!,
    SignatureMethod: 'HMAC-SHA1',
    SignatureNonce: crypto.randomUUID(),
    SignatureVersion: '1.0',
    TemplateCode: Deno.env.get('ALIYUN_SMS_TEMPLATE')!,
    TemplateParam: JSON.stringify({ code }),
    Timestamp: new Date().toISOString().replace(/\.\d{3}Z$/, 'Z'),
    Version: '2017-05-25',
  };
  const query = Object.keys(params).sort().map((k) => `${pct(k)}=${pct(params[k])}`).join('&');
  const signature = await hmacSha1(`${Deno.env.get('ALIYUN_ACCESS_KEY_SECRET')}&`, `GET&${pct('/')}&${pct(query)}`);
  const r = await fetch(`https://dysmsapi.aliyuncs.com/?Signature=${pct(signature)}&${query}`, { signal: AbortSignal.timeout(10000) });
  const json = await r.json();
  if (json.Code !== 'OK') throw Error(json.Code ?? 'sms_failed');
}

Deno.serve(async (req) => {
  try {
    const raw = await req.text();
    const secret = (Deno.env.get('SEND_SMS_HOOK_SECRET') ?? '').replace('v1,whsec_', '');
    const { user, sms } = new Webhook(secret).verify(raw, Object.fromEntries(req.headers)) as { user: { phone?: string }; sms: { otp: string; phone?: string } };
    let phone = String(sms.phone ?? user.phone ?? '').replace(/\D/g, '');
    if (phone.length === 13 && phone.startsWith('86')) phone = phone.slice(2);
    if (!/^1\d{10}$/.test(phone)) throw Error('unsupported_phone');
    if (!await allowSms(phone)) throw Error('sms_rate_limited');
    await sendAliyunSms(phone, sms.otp);
    return new Response('{}', { headers: { 'Content-Type': 'application/json' } });
  } catch (e) {
    return new Response(JSON.stringify({ error: { http_code: 500, message: String((e as Error).message ?? e) } }), { status: 500, headers: { 'Content-Type': 'application/json' } });
  }
});
