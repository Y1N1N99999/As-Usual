import { headers, reply, userClient } from '../_shared/common.ts';
import { es256Jwt, jwsPayload } from '../_shared/crypto.ts';
import { applePurchaseDecision, appleRefreshDecision } from '../_shared/apple_entitlement.ts';
import { PRODUCTS, alipayOrderString, service, wechatAppParams } from '../_shared/pay.ts';

// 苹果：客户端用苹果内购付款后，把交易号交给这里；这里向苹果服务器查询核实，再开通家庭版。
const APPLE_PRODUCTS: Record<string, string> = {
  [Deno.env.get('APPLE_PRODUCT_MONTH') ?? 'family.monthly']: 'family_month',
  [Deno.env.get('APPLE_PRODUCT_YEAR') ?? 'family.yearly']: 'family_year',
};
const APPLE_HOSTS = { production: 'https://api.storekit.itunes.apple.com', sandbox: 'https://api.storekit-sandbox.itunes.apple.com' };

async function appleToken() {
  const now = Math.floor(Date.now() / 1000);
  return es256Jwt(
    Deno.env.get('APPLE_PRIVATE_KEY')!,
    { alg: 'ES256', kid: Deno.env.get('APPLE_KEY_ID')!, typ: 'JWT' },
    { iss: Deno.env.get('APPLE_ISSUER_ID')!, iat: now, exp: now + 1200, aud: 'appstoreconnect-v1', bid: Deno.env.get('APPLE_BUNDLE_ID')! },
  );
}
/** 先查正式环境，查不到再查沙盒（苹果审核用沙盒账号）。 */
async function appleGet(path: string, env?: 'production' | 'sandbox') {
  const token = await appleToken();
  for (const e of env ? [env] : (['production', 'sandbox'] as const)) {
    const r = await fetch(APPLE_HOSTS[e] + path, { headers: { Authorization: `Bearer ${token}` }, signal: AbortSignal.timeout(15000) });
    if (r.ok) return { env: e, json: await r.json() };
    if (r.status !== 404) throw Error(`apple ${r.status}`);
  }
  return null;
}
type AppleTx = { bundleId: string; productId: string; transactionId: string; originalTransactionId: string; expiresDate?: number; revocationDate?: number };

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers });
  if (req.method !== 'POST') return reply({ error: 'method' }, 405);
  try {
    const who = await userClient(req);
    if (!who) return reply({ error: 'unauthorized' }, 401);
    const { user } = who;
    const body = await req.json();
    const db = service();

    if (body.action === 'create') {
      const provider = body.provider, product = body.product;
      if (!['alipay', 'wechat'].includes(provider) || !PRODUCTS[product]) return reply({ error: 'bad_request' }, 400);
      const { data: order, error } = await db.from('orders').insert({ user_id: user.id, provider, product, amount_fen: PRODUCTS[product].fen }).select('id').single();
      if (error || !order) return reply({ error: 'order_failed' }, 500);
      if (provider === 'alipay') return reply({ order_id: order.id, order_string: await alipayOrderString(order.id, product) });
      return reply({ order_id: order.id, wechat: await wechatAppParams(order.id, product) });
    }

    if (body.action === 'order') {
      const { data } = await db.from('orders').select('status,product,gift_code').eq('id', body.order_id).eq('user_id', user.id).maybeSingle();
      return data ? reply(data) : reply({ error: 'not_found' }, 404);
    }

    if (body.action === 'apple') {
      const txId = String(body.transaction_id ?? '');
      if (!/^\d{1,30}$/.test(txId)) return reply({ error: 'bad_request' }, 400);
      const got = await appleGet(`/inApps/v1/transactions/${txId}`);
      if (!got) return reply({ error: 'not_found' }, 404);
      const tx = jwsPayload<AppleTx>(got.json.signedTransactionInfo);
      const product = APPLE_PRODUCTS[tx.productId];
      if (tx.bundleId !== Deno.env.get('APPLE_BUNDLE_ID') || !product) return reply({ error: 'invalid_transaction' }, 400);
      const { data: bound } = await db.from('apple_subs').select('user_id').eq('original_transaction_id', tx.originalTransactionId).maybeSingle();
      if (bound && bound.user_id !== user.id) return reply({ error: 'already_bound' }, 409);
      const expires = tx.expiresDate ? new Date(tx.expiresDate).toISOString() : null;
      await db.from('apple_subs').upsert({ original_transaction_id: tx.originalTransactionId, user_id: user.id, product_id: tx.productId, expires_at: expires, env: got.env, updated_at: new Date().toISOString() });
      const decision = applePurchaseDecision({ env: got.env, revokedAt: tx.revocationDate, expiresAt: tx.expiresDate });
      if (decision.action === 'revoke') {
        await db.rpc('set_apple_until', { u: user.id, t: decision.until, p_env: 'production', p_revoked: true });
        return reply({ error: 'revoked' }, 400);
      }
      if (decision.action !== 'grant') return reply({ error: got.env === 'sandbox' ? 'sandbox_ignored' : 'invalid_transaction' }, 400);
      await db.from('orders').upsert({ user_id: user.id, provider: 'apple', product, amount_fen: PRODUCTS[product].fen, status: 'paid', provider_txn: tx.transactionId, paid_at: new Date().toISOString() }, { onConflict: 'provider_txn', ignoreDuplicates: true });
      await db.rpc('set_apple_until', { u: user.id, t: decision.until, p_env: 'production', p_revoked: false });
      return reply({ ok: true, until: decision.until });
    }

    if (body.action === 'apple_refresh') {
      // 打开 App 时调用：查询自动续订后的最新到期时间。
      const { data: subs } = await db.from('apple_subs').select('*').eq('user_id', user.id);
      const production: { revokedAt?: number | null; expiresAt?: number | null }[] = [];
      for (const s of subs ?? []) {
        if (s.env !== 'production') continue;
        const got = await appleGet(`/inApps/v1/subscriptions/${s.original_transaction_id}`, 'production');
        let subLatest = 0;
        for (const group of got?.json?.data ?? []) {
          for (const last of group.lastTransactions ?? []) {
            const tx = jwsPayload<AppleTx>(last.signedTransactionInfo);
            production.push({ revokedAt: tx.revocationDate ?? null, expiresAt: tx.expiresDate ?? null });
            if (!tx.revocationDate && tx.expiresDate && tx.expiresDate > subLatest) subLatest = tx.expiresDate;
          }
        }
        if (subLatest) await db.from('apple_subs').update({ expires_at: new Date(subLatest).toISOString(), updated_at: new Date().toISOString() }).eq('original_transaction_id', s.original_transaction_id);
      }
      const rows = subs ?? [];
      const decision = appleRefreshDecision([{ env: 'production', transactions: production }]);
      const sandboxOnly = rows.some((s) => s.env === 'sandbox') && !rows.some((s) => s.env === 'production');
      if (decision.action === 'grant' || decision.action === 'revoke') {
        await db.rpc('set_apple_until', { u: user.id, t: decision.until, p_env: 'production', p_revoked: decision.action === 'revoke' });
      } else if (sandboxOnly) {
        // 过去的沙盒交易可能已经写成正式资格。没有正式订阅时把它收回。
        await db.rpc('set_apple_until', { u: user.id, t: new Date().toISOString(), p_env: 'production', p_revoked: true });
      }
      return reply({ ok: true, until: decision.action === 'grant' ? decision.until : null });
    }

    return reply({ error: 'unknown_action' }, 400);
  } catch (_) {
    return reply({ error: 'pay_failed' }, 500);
  }
});
