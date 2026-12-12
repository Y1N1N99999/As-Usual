import { applePurchaseDecision, appleRefreshDecision } from './apple_entitlement.ts';

function assert(v: boolean, message: string) {
  if (!v) throw Error(message);
}

const now = Date.parse('2026-12-12T00:00:00Z');
const later = now + 86_400_000;
const earlier = now - 86_400_000;

Deno.test('sandbox purchases do not grant production entitlement', () => {
  const decision = applePurchaseDecision({ env: 'sandbox', expiresAt: later, now });
  assert(decision.action === 'ignore', 'sandbox must be ignored');
});

Deno.test('a revoked production transaction ends entitlement', () => {
  const decision = applePurchaseDecision({ env: 'production', revokedAt: earlier, expiresAt: later, now });
  assert(decision.action === 'revoke', 'revocation must revoke');
  if (decision.action === 'revoke') assert(decision.until === new Date(earlier).toISOString(), 'until');
});

Deno.test('an active production transaction can extend entitlement', () => {
  const decision = applePurchaseDecision({ env: 'production', expiresAt: later, now });
  assert(decision.action === 'grant', 'active production grants');
});

Deno.test('refresh ignores sandbox subscriptions', () => {
  const decision = appleRefreshDecision([
    { env: 'sandbox', transactions: [{ expiresAt: later }] },
  ], now);
  assert(decision.action === 'ignore', 'sandbox refresh ignored');
});

Deno.test('refresh revokes when every production transaction is revoked', () => {
  const decision = appleRefreshDecision([
    { env: 'production', transactions: [{ revokedAt: earlier, expiresAt: later }] },
    { env: 'sandbox', transactions: [{ expiresAt: later }] },
  ], now);
  assert(decision.action === 'revoke', 'revoked production refresh');
});

Deno.test('an active production subscription wins over a revoked one', () => {
  const decision = appleRefreshDecision([
    { env: 'production', transactions: [{ revokedAt: earlier }, { expiresAt: later }] },
  ], now);
  assert(decision.action === 'grant', 'active sub still grants');
});
