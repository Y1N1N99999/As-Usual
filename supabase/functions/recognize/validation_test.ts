import { mergeReports, validateReport } from './validation.ts';
function assert(v: boolean) { if (!v) throw Error('assertion failed'); }

Deno.test('keeps qualified results and drops non-numeric bounds', () => {
  const r = validateReport({ category: '肿瘤标志物', date: '2026-10-14', items: [{ name: 'CEA', value: '<0.1', low: '未知', high: '5', unit: 'ng/mL' }] }, '2026-10-20');
  assert(r.items[0].value === '<0.1'); assert(r.items[0].low === ''); assert(r.items[0].high === '5'); assert(r.category === '肿瘤标志物');
});
Deno.test('unknown category becomes 其他 and future dates are dropped', () => {
  const r = validateReport({ category: '心电图', date: '2030-01-01', items: [] }, '2026-10-20');
  assert(r.category === '其他'); assert(r.date === ''); assert(r.title === '其他');
});
Deno.test('skips items without a result', () => {
  const r = validateReport({ category: '血常规', items: [{ name: 'WBC' }, { name: 'HGB', value: '114' }] }, '2026-10-20');
  assert(r.items.length === 1 && r.items[0].name === 'HGB');
});
Deno.test('merges pages and keeps the first real category', () => {
  const a = validateReport({ category: '其他', title: '其他', items: [] }, '2026-10-20');
  const b = validateReport({ category: '血常规', title: '血常规', date: '2026-10-01', items: [{ name: 'WBC', value: '4.4' }] }, '2026-10-20');
  const c = validateReport({ category: '血常规', items: [{ name: 'WBC', value: '4.4' }, { name: 'HGB', value: '114' }] }, '2026-10-20');
  const m = mergeReports([a, b, c]);
  assert(m.category === '血常规');
  assert(m.date === '2026-10-01');
  assert(m.items.length === 2);
  assert(m.items[1].name === 'HGB');
});
Deno.test('imaging sizes must be positive numbers', () => {
  const r = validateReport({ category: '影像', size1: '12', size2: '-3', findings: '左乳病灶较前缩小' }, '2026-10-20');
  assert(r.size1 === '12'); assert(r.size2 === ''); assert(r.findings.length > 0);
});
