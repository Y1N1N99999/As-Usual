import { examTitle, hospitalInTitle, isFormTitle, mergeReports, validateReport } from './validation.ts';
function assert(v: boolean) { if (!v) throw Error('assertion failed'); }

Deno.test('keeps qualified results and drops non-numeric bounds', () => {
  const r = validateReport({ category: '肿瘤标志物', date: '2026-10-14', items: [{ name: 'CEA', value: '<0.1', low: '未知', high: '5', unit: 'ng/mL' }] }, '2026-10-20');
  assert(r.items[0].value === '<0.1'); assert(r.items[0].low === ''); assert(r.items[0].high === '5'); assert(r.category === '肿瘤标志物');
});
Deno.test('unknown category becomes 其他 and future dates are dropped', () => {
  const r = validateReport({ category: '随便写的', date: '2030-01-01', items: [] }, '2026-10-20');
  assert(r.category === '其他'); assert(r.date === ''); assert(r.title === '其他'); assert(r.support === 'empty');
});
Deno.test('electrocardiogram is not an item list and keeps no guessed rows', () => {
  const r = validateReport({
    category: '心电图',
    date: '2026-10-01',
    findings: '窦性心律',
    items: [{ name: '心率', value: '72' }],
  }, '2026-10-20');
  assert(r.support === 'unsupported');
  assert(r.items.length === 0);
  assert(r.findings === '');
  assert(r.title === '报告');
  assert(r.category === '其他');
});
Deno.test('skips items without a result', () => {
  const r = validateReport({ category: '血常规', items: [{ name: 'WBC' }, { name: 'HGB', value: '114' }] }, '2026-10-20');
  assert(r.items.length === 1 && r.items[0].name === 'HGB');
});
Deno.test('merge keeps later lab pages and drops imaging guesses', () => {
  const a = validateReport({
    category: '血常规', title: '血常规', date: '2026-12-01',
    items: [{ name: '白细胞', value: '4.4', reference: '3.5-9.5' }],
  }, '2026-12-11');
  const b = validateReport({
    category: '血常规', title: '血常规',
    items: [{ name: '血红蛋白', value: '108', reference: '115-150' }],
  }, '2026-12-11');
  const imaging = validateReport({
    category: '影像', title: '胸部CT', site: '胸部', modality: 'CT',
    findings: '右肺结节', follow_up: '3个月后',
    lesions: [{ location: '右肺上叶', size1: '8' }],
    items: [{ name: '备注', value: '无' }],
  }, '2026-12-11');
  const labs = mergeReports([a, b]);
  assert(labs.support === 'item_list');
  assert(labs.items.length === 2 && labs.items[1].name === '血红蛋白');
  assert(labs.findings === '' && labs.lesions.length === 0);
  assert(imaging.support === 'unsupported');
  assert(imaging.items.length === 0 && imaging.findings === '' && imaging.lesions.length === 0);
  assert(imaging.modality === '' && imaging.follow_up === '');
  assert(imaging.title === '胸部CT');
  const declined = mergeReports([imaging, imaging]);
  assert(declined.support === 'unsupported' && declined.items.length === 0 && declined.findings === '');
  assert(declined.title === '胸部CT');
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
Deno.test('imaging narrative is not kept as structured recognition', () => {
  const r = validateReport({ category: '影像', size1: '12', size2: '-3', findings: '左乳病灶较前缩小' }, '2026-10-20');
  assert(r.support === 'unsupported');
  assert(r.size1 === '' && r.size2 === '' && r.findings === '');
  assert(r.items.length === 0);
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
Deno.test('imaging lesions are not extracted', () => {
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
  assert(r.support === 'unsupported');
  assert(r.category === '其他');
  assert(r.modality === '');
  assert(r.site === '');
  assert(r.follow_up === '');
  assert(r.lesions.length === 0);
  assert(r.items.length === 0);
  assert(r.title === '报告');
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
    findings: '右肺上叶结节',
  }, '2026-12-11');
  assert(imaging.support === 'unsupported');
  assert(imaging.title === '胸部CT');
  assert(imaging.hospital === '四川大学华西医院');
  assert(imaging.findings === '');
  assert(imaging.items.length === 0);
  const named = validateReport({
    category: '影像',
    title: '头颅CT平扫',
    findings: '左侧基底节区低密度',
    lesions: [{ location: '左侧基底节', size1: '12' }],
  }, '2026-12-11');
  assert(named.support === 'unsupported');
  assert(named.title === '头颅CT平扫');
  assert(named.findings === '' && named.lesions.length === 0 && named.items.length === 0);
  const already = validateReport({
    category: '影像',
    title: '胸部CT报告',
    findings: '双肺纹理增多',
  }, '2026-12-11');
  assert(already.title === '胸部CT报告' && already.findings === '');
  const unnamed = validateReport({
    category: '影像',
    modality: 'CT',
    site: '胸部',
    findings: '右肺结节',
  }, '2026-12-11');
  assert(unnamed.support === 'unsupported' && unnamed.title === '报告' && unnamed.findings === '');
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
  assert(inferred.support === 'item_list');
});
Deno.test('urine and stool lists are kept, bills and stray rows are not', () => {
  const urine = validateReport({
    category: '尿常规',
    items: [
      { name: '尿蛋白', value: '阴性' },
      { name: '酮体', value: '+' },
    ],
  }, '2026-12-11');
  assert(urine.support === 'item_list' && urine.category === '尿常规' && urine.items.length === 2);
  const stool = validateReport({
    category: '大便常规',
    items: [{ name: '隐血', value: '阴性' }, { name: '颜色', value: '黄色' }],
  }, '2026-12-11');
  assert(stool.support === 'item_list' && stool.items.length === 2);
  const bill = validateReport({
    category: '费用票据',
    items: [{ name: '合计', value: '320' }],
    findings: '门诊发票',
  }, '2026-12-11');
  assert(bill.support === 'unsupported' && bill.items.length === 0 && bill.findings === '');
});
