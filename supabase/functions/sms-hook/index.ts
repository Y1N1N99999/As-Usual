import { Webhook } from 'npm:standardwebhooks@1.0.0';
import { hmacSha1 } from '../_shared/crypto.ts';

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
    await sendAliyunSms(phone, sms.otp);
    return new Response('{}', { headers: { 'Content-Type': 'application/json' } });
  } catch (e) {
    return new Response(JSON.stringify({ error: { http_code: 500, message: String((e as Error).message ?? e) } }), { status: 500, headers: { 'Content-Type': 'application/json' } });
  }
});
