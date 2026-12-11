import { examTitle, hospitalInTitle, isFormTitle, mergeReports, validateReport } from './validation.ts';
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
Deno.test('merge keeps later pages instead of only the first', () => {
  const a = validateReport({
    category: '影像', title: '胸部CT', site: '胸部', modality: 'CT',
    findings: '第一页所见', follow_up: '3个月后',
    lesions: [{ location: '右肺上叶', size1: '8' }],
  }, '2026-12-11');
  const b = validateReport({
    category: '影像', title: '胸部CT', findings: '第二页诊断意见', change_words: '较前缩小',
    lesions: [{ location: '左肺下叶', size1: '12' }],
  }, '2026-12-11');
  const c = validateReport({
    category: '影像', findings: '第三页补充',
    items: [{ name: '备注', value: '无' }],
  }, '2026-12-11');
  const m = mergeReports([a, b, c]);
  assert(m.findings.includes('第一页所见') && m.findings.includes('第二页诊断意见') && m.findings.includes('第三页补充'));
  assert(m.lesions.length === 2 && m.lesions[1].location === '左肺下叶');
  assert(m.follow_up.includes('3个月后') && m.change_words.includes('较前缩小'));
  assert(m.items.length === 1 && m.items[0].name === '备注');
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
Deno.test('reference text fills bounds without turning qualified results into numbers', () => {
  const r = validateReport({
    category: '血常规',
    items: [
      { name: '血红蛋白', value: '108', unit: 'g/L', reference: '115-150' },
      { name: 'CEA', value: '<0.1', unit: 'ng/mL', reference: '<5' },
    ],
  }, '2026-12-10');
  assert(r.items[0].low === '115' && r.items[0].high === '150' && r.items[0].value === '108');
  assert(r.items[1].value === '<0.1' && r.items[1].low === '' && r.items[1].high === '5');
});
Deno.test('imaging lesions stay apart and centimeters become millimeters', () => {
  const r = validateReport({
    category: '影像',
    modality: '胸部CT',
    site: '胸部',
    follow_up: '3个月后',
    change_words: '较前缩小',
    lesions: [
      { location: '右肺上叶', size1: '8', size2: '6', terms: ['磨玻璃结节'] },
      { location: '左肺下叶', size1: '1.2cm', terms: ['钙化'] },
    ],
  }, '2026-12-10');
  assert(r.category === '影像');
  assert(r.modality === 'CT');
  assert(r.site === '胸部');
  assert(r.follow_up === '3个月后');
  assert(r.change_words === '较前缩小');
  assert(r.lesions.length === 2);
  assert(r.lesions[0].location === '右肺上叶' && r.lesions[0].terms[0] === '磨玻璃结节');
  assert(r.lesions[1].location === '左肺下叶' && r.lesions[1].size1 === '12');
  assert(r.lesion === '右肺上叶' && r.size1 === '8');
});
Deno.test('hospital lab-form titles become a short exam name', () => {
  const slip = '四川大学华西医院实验医学科临检与血液检验报告单';
  assert(isFormTitle(slip));
  assert(!isFormTitle('血常规'));
  assert(hospitalInTitle(slip) === '四川大学华西医院');
  const blood = validateReport({
    category: '血常规',
    title: slip,
    hospital: '四川大学华西医院',
    date: '2026-12-08',
    items: [{ name: '血红蛋白', value: '141', reference: '115-150' }],
  }, '2026-12-11');
  assert(blood.title === '血常规');
  assert(blood.hospital === '四川大学华西医院');
  assert(blood.category === '血常规');
  const imaging = validateReport({
    category: '影像',
    title: '四川大学华西医院放射科CT检查报告单',
    modality: 'CT',
    site: '胸部',
  }, '2026-12-11');
  assert(imaging.title === '胸部CT');
  assert(imaging.hospital === '四川大学华西医院');
  const kept = examTitle('妈妈的血常规', '血常规', '', '', []);
  assert(kept === '妈妈的血常规');
  const inferred = validateReport({
    category: '其他',
    title: slip,
    items: [
      { name: '白细胞计数', value: '4.84' },
      { name: '血红蛋白', value: '141' },
    ],
  }, '2026-12-11');
  assert(inferred.title === '血常规');
  assert(inferred.hospital === '四川大学华西医院');
});
