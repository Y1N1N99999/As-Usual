import { ProviderHttpError, providerBusy, providerFetch, providerRetryWait } from './provider_retry.ts';

function assert(v: boolean, message = 'assertion failed') {
  if (!v) throw Error(message);
}

Deno.test('429 and busy codes can be retried; other errors cannot', () => {
  assert(providerBusy(429, ''));
  assert(providerBusy(429, 'Throttling.RateQuota'));
  assert(providerBusy(503, 'ServiceUnavailable'));
  assert(providerBusy(503, ''));
  assert(providerBusy(500, 'ServerIsBusy'));
  assert(!providerBusy(500, 'InternalError'));
  assert(!providerBusy(400, 'InvalidParameter'));
  assert(!providerBusy(401, ''));
});

Deno.test('backoff stays inside the time budget and stops after three tries', () => {
  assert(providerRetryWait({ status: 429, code: '', attempt: 1, elapsedMs: 100, budgetMs: 25000 }) === 400);
  assert(providerRetryWait({ status: 429, code: '', attempt: 2, elapsedMs: 600, budgetMs: 25000 }) === 800);
  assert(providerRetryWait({ status: 429, code: '', attempt: 3, elapsedMs: 1500, budgetMs: 25000 }) === null);
  assert(providerRetryWait({ status: 400, code: '', attempt: 1, elapsedMs: 10, budgetMs: 25000 }) === null);
  assert(providerRetryWait({ status: 429, code: '', attempt: 1, elapsedMs: 24500, budgetMs: 25000 }) === null);
  assert(providerRetryWait({ status: 503, code: 'busy', attempt: 1, elapsedMs: 0, budgetMs: 25000 }) === 400);
});

Deno.test('fetch retries a 429 once, then returns the next success', async () => {
  const calls: number[] = [];
  const sleeps: number[] = [];
  let clock = 0;
  const response = await providerFetch('https://example.test/chat', { method: 'POST' }, 25000, {
    now: () => clock,
    sleep: (ms) => {
      sleeps.push(ms);
      clock += ms;
      return Promise.resolve();
    },
    fetch: () => {
      calls.push(clock);
      const status = calls.length === 1 ? 429 : 200;
      return Promise.resolve(new Response(JSON.stringify({ error: { code: 'Throttling.RateQuota' }, ok: status === 200 }), {
        status,
        headers: { 'Content-Type': 'application/json' },
      }));
    },
  });
  assert(response.ok);
  assert(calls.length === 2);
  assert(sleeps.length === 1 && sleeps[0] === 400);
});

Deno.test('fetch does not retry a 400 or a 429 that would pass the budget', async () => {
  let calls = 0;
  let slept = false;
  try {
    await providerFetch('https://example.test/chat', { method: 'POST' }, 25000, {
      now: () => 0,
      sleep: () => {
        slept = true;
        return Promise.resolve();
      },
      fetch: () => {
        calls += 1;
        return Promise.resolve(new Response(JSON.stringify({ error: { code: 'InvalidParameter' } }), { status: 400 }));
      },
    });
    assert(false, 'should throw');
  } catch (e) {
    assert(e instanceof ProviderHttpError && e.status === 400);
  }
  assert(calls === 1 && !slept);

  calls = 0;
  try {
    await providerFetch('https://example.test/chat', { method: 'POST' }, 1000, {
      now: () => 0,
      sleep: () => {
        slept = true;
        return Promise.resolve();
      },
      fetch: () => {
        calls += 1;
        return Promise.resolve(new Response('{}', { status: 429 }));
      },
    });
    assert(false, 'should throw');
  } catch (e) {
    assert(e instanceof ProviderHttpError && e.status === 429);
  }
  assert(calls === 1 && !slept);
});

Deno.test('fetch stops after three busy responses', async () => {
  let calls = 0;
  const sleeps: number[] = [];
  let clock = 0;
  try {
    await providerFetch('https://example.test/chat', { method: 'POST' }, 25000, {
      now: () => clock,
      sleep: (ms) => {
        sleeps.push(ms);
        clock += ms;
        return Promise.resolve();
      },
      fetch: () => {
        calls += 1;
        return Promise.resolve(new Response(JSON.stringify({ code: 'Throttling' }), { status: 429 }));
      },
    });
    assert(false, 'should throw');
  } catch (e) {
    assert(e instanceof ProviderHttpError && e.busy);
  }
  assert(calls === 3);
  assert(sleeps.length === 2);
  assert(sleeps[0] === 400 && sleeps[1] === 800);
});
