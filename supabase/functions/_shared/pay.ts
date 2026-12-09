import { createClient } from 'npm:@supabase/supabase-js@2';
import { nonce, rsaSign } from './crypto.ts';

export const service = () => createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

/** 价格（分）和天数。礼品卡买的是一个一年的兑换码。 */
export const PRODUCTS: Record<string, { fen: number; days: number; title: string }> = {
  family_month: { fen: Number(Deno.env.get('PRICE_MONTH_FEN') ?? 1200), days: 30, title: '病程记录家庭版（1个月）' },
  family_year: { fen: Number(Deno.env.get('PRICE_YEAR_FEN') ?? 9800), days: 365, title: '病程记录家庭版（1年）' },
  gift_year: { fen: Number(Deno.env.get('PRICE_GIFT_FEN') ?? 9800), days: 365, title: '病程记录家庭版礼品卡（1年）' },
};

const yuan = (fen: number) => (fen / 100).toFixed(2);

/** 北京时间 yyyy-MM-dd HH:mm:ss（支付宝要求）。 */
function beijingNow() {
  const d = new Date(Date.now() + 8 * 3600 * 1000).toISOString();
  return `${d.slice(0, 10)} ${d.slice(11, 19)}`;
}

/** 支付宝 App 支付：服务端签好 orderString，客户端交给支付宝 SDK。 */
export async function alipayOrderString(orderId: string, product: string) {
  const p = PRODUCTS[product];
  const params: Record<string, string> = {
    app_id: Deno.env.get('ALIPAY_APP_ID')!,
    method: 'alipay.trade.app.pay',
    format: 'JSON',
    charset: 'utf-8',
    sign_type: 'RSA2',
    timestamp: beijingNow(),
    version: '1.0',
    notify_url: `${Deno.env.get('SUPABASE_URL')}/functions/v1/pay-notify?p=alipay`,
    biz_content: JSON.stringify({ out_trade_no: orderId.replace(/-/g, ''), total_amount: yuan(p.fen), subject: p.title, product_code: 'QUICK_MSECURITY_PAY' }),
  };
  const keys = Object.keys(params).sort();
  const toSign = keys.map((k) => `${k}=${params[k]}`).join('&');
  const sign = await rsaSign(Deno.env.get('ALIPAY_APP_PRIVATE_KEY')!, toSign);
  return keys.map((k) => `${k}=${encodeURIComponent(params[k])}`).join('&') + `&sign=${encodeURIComponent(sign)}`;
}

/** 微信支付 APIv3 签名请求头。 */
async function wechatAuth(method: string, path: string, body: string) {
  const mchid = Deno.env.get('WECHAT_MCH_ID')!;
  const serial = Deno.env.get('WECHAT_MCH_SERIAL')!;
  const ts = Math.floor(Date.now() / 1000).toString();
  const n = nonce();
  const sig = await rsaSign(Deno.env.get('WECHAT_MCH_PRIVATE_KEY')!, `${method}\n${path}\n${ts}\n${n}\n${body}\n`);
  return `WECHATPAY2-SHA256-RSA2048 mchid="${mchid}",nonce_str="${n}",signature="${sig}",timestamp="${ts}",serial_no="${serial}"`;
}

/** 微信支付 App 下单，返回客户端调起支付需要的参数。 */
export async function wechatAppParams(orderId: string, product: string) {
  const p = PRODUCTS[product];
  const appid = Deno.env.get('WECHAT_APP_ID')!;
  const mchid = Deno.env.get('WECHAT_MCH_ID')!;
  const path = '/v3/pay/transactions/app';
  const body = JSON.stringify({
    appid,
    mchid,
    description: p.title,
    out_trade_no: orderId.replace(/-/g, ''),
    notify_url: `${Deno.env.get('SUPABASE_URL')}/functions/v1/pay-notify?p=wechat`,
    amount: { total: p.fen, currency: 'CNY' },
  });
  const r = await fetch(`https://api.mch.weixin.qq.com${path}`, {
    method: 'POST',
    headers: { Authorization: await wechatAuth('POST', path, body), 'Content-Type': 'application/json', Accept: 'application/json' },
    body,
    signal: AbortSignal.timeout(15000),
  });
  if (!r.ok) throw Error(`wechat ${r.status}`);
  const prepayid = (await r.json()).prepay_id as string;
  const timestamp = Math.floor(Date.now() / 1000).toString();
  const noncestr = nonce();
  const sign = await rsaSign(Deno.env.get('WECHAT_MCH_PRIVATE_KEY')!, `${appid}\n${timestamp}\n${noncestr}\n${prepayid}\n`);
  return { appid, partnerid: mchid, prepayid, package: 'Sign=WXPay', noncestr, timestamp, sign };
}

/** 订单付款成功：数据库函数在一个事务里开通家庭版或生成礼品兑换码，重复通知只处理一次。 */
export async function fulfill(outTradeNo: string, paidFen: number, providerTxn: string) {
  const id = outTradeNo.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
  const { error } = await service().rpc('fulfill_order', { p_id: id, p_fen: paidFen, p_txn: providerTxn });
  if (error) throw error;
}
