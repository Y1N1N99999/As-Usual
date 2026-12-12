// 沙盒交易不写正式环境的家庭版。退款或撤销会结束由苹果开通的资格。

export type AppleEnv = 'production' | 'sandbox';

export type AppleDecision =
  | { action: 'ignore' }
  | { action: 'grant'; until: string }
  | { action: 'revoke'; until: string };

export function applePurchaseDecision(input: {
  env: AppleEnv;
  revokedAt?: number | null;
  expiresAt?: number | null;
  now?: number;
}): AppleDecision {
  if (input.env !== 'production') return { action: 'ignore' };
  if (input.revokedAt) {
    return { action: 'revoke', until: new Date(input.revokedAt).toISOString() };
  }
  const now = input.now ?? Date.now();
  if (input.expiresAt && input.expiresAt > now) {
    return { action: 'grant', until: new Date(input.expiresAt).toISOString() };
  }
  return { action: 'ignore' };
}

export function appleRefreshDecision(
  subs: { env: string; transactions: { revokedAt?: number | null; expiresAt?: number | null }[] }[],
  now = Date.now(),
): AppleDecision {
  let latest = 0;
  let revokedAt = 0;
  let sawProduction = false;
  for (const sub of subs) {
    if (sub.env !== 'production') continue;
    sawProduction = true;
    for (const tx of sub.transactions) {
      if (tx.revokedAt) revokedAt = Math.max(revokedAt, tx.revokedAt);
      else if (tx.expiresAt && tx.expiresAt > latest && !tx.revokedAt) latest = tx.expiresAt;
    }
  }
  if (!sawProduction) return { action: 'ignore' };
  if (latest > now) return { action: 'grant', until: new Date(latest).toISOString() };
  if (revokedAt) return { action: 'revoke', until: new Date(revokedAt).toISOString() };
  return { action: 'ignore' };
}
