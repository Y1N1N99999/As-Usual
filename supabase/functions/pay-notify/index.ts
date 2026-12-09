import { aesGcmDecrypt, rsaVerify } from '../_shared/crypto.ts';
import { fulfill } from '../_shared/pay.ts';

// 支付宝、微信支付的付款结果通知。没有登录身份，靠验签确认是支付平台发来的。
Deno.serve(async (req) => {
  const which = new URL(req.url).searchParams.get('p');
  const raw = await req.text();

  if (which === 'alipay') {
    try {
      const params = Object.fromEntries(new URLSearchParams(raw));
      const sign = params.sign ?? '';
      const toVerify = Object.keys(params).filter((k) => k !== 'sign' && k !== 'sign_type' && params[k] !== '').sort().map((k) => `${k}=${params[k]}`).join('&');
      if (!(await rsaVerify(Deno.env.get('ALIPAY_PUBLIC_KEY')!, toVerify, sign))) return new Response('fail', { status: 400 });
      if (params.app_id !== Deno.env.get('ALIPAY_APP_ID')) return new Response('fail', { status: 400 });
      if (params.trade_status === 'TRADE_SUCCESS' || params.trade_status === 'TRADE_FINISHED') {
        await fulfill(params.out_trade_no, Math.round(Number(params.total_amount) * 100), `alipay:${params.trade_no}`);
      }
      return new Response('success');
    } catch (_) {
      return new Response('fail', { status: 500 });
    }
  }

  if (which === 'wechat') {
    const fail = () => new Response(JSON.stringify({ code: 'FAIL', message: '失败' }), { status: 500, headers: { 'Content-Type': 'application/json' } });
    try {
      const ts = req.headers.get('Wechatpay-Timestamp') ?? '';
      const nonce = req.headers.get('Wechatpay-Nonce') ?? '';
      const signature = req.headers.get('Wechatpay-Signature') ?? '';
      if (Math.abs(Date.now() / 1000 - Number(ts)) > 300) return fail();
      if (!(await rsaVerify(Deno.env.get('WECHAT_PAY_PUBLIC_KEY')!, `${ts}\n${nonce}\n${raw}\n`, signature))) return fail();
      const body = JSON.parse(raw);
      const r = body.resource;
      const tx = JSON.parse(await aesGcmDecrypt(Deno.env.get('WECHAT_API_V3_KEY')!, r.nonce, r.associated_data ?? '', r.ciphertext));
      if (tx.trade_state === 'SUCCESS' && tx.mchid === Deno.env.get('WECHAT_MCH_ID')) {
        await fulfill(tx.out_trade_no, Number(tx.amount?.total), `wechat:${tx.transaction_id}`);
      }
      return new Response(null, { status: 204 });
    } catch (_) {
      return fail();
    }
  }

  return new Response('not found', { status: 404 });
});
