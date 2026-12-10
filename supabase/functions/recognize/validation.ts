import { isDate, str } from '../_shared/common.ts';

export const CATEGORIES = ['影像', '血常规', '肝肾功能', '血糖血脂', '甲状腺功能', '肿瘤标志物', '尿常规', '大便常规', '病理', '病历', '出院小结', '药单医嘱', '费用票据', '其他'];
export type Item = { name: string; value: string; unit: string; low: string; high: string; reference: string; flag: string };

const num = /^[+-]?(\d+(\.\d*)?|\.\d+)$/;

/** 只保留看得清的内容；不认识的类型归为“其他”，参考上下限必须是纯数字。 */
export function validateReport(input: unknown, today = new Date().toISOString().slice(0, 10)) {
  if (!input || typeof input !== 'object') throw Error('invalid report');
  const r = input as Record<string, unknown>;
  const raw = Array.isArray(r.items) ? r.items : Array.isArray(r.metrics) ? r.metrics : [];
  if (raw.length > 150) throw Error('too many items');
  const items: Item[] = [];
  for (const x of raw) {
    if (!x || typeof x !== 'object') continue;
    const m = x as Record<string, unknown>;
    const it: Item = { name: str(m.name), value: str(m.value), unit: str(m.unit), low: str(m.low), high: str(m.high), reference: str(m.reference), flag: str(m.flag) };
    if (!it.name || !it.value) continue;
    if (it.low && !num.test(it.low)) it.low = '';
    if (it.high && !num.test(it.high)) it.high = '';
    items.push(it);
  }
  const category = CATEGORIES.includes(str(r.category)) ? str(r.category) : '其他';
  let date = str(r.date, 10);
  if (!isDate(date) || date > today) date = '';
  const sizes = ['size1', 'size2'].map((k) => {
    const v = str(r[k], 10);
    return num.test(v) && Number(v) > 0 ? v : '';
  });
  return {
    category,
    title: str(r.title, 40) || category,
    date,
    hospital: str(r.hospital, 60),
    items,
    findings: str(r.findings, 1500),
    lesion: str(r.lesion, 60),
    size1: sizes[0],
    size2: sizes[1],
    birads: str(r.birads, 10),
  };
}

export type Report = ReturnType<typeof validateReport>;

/** 多页认出来的内容并成一份。类型优先用不是“其他”的那一页，同一项不重复。 */
export function mergeReports(parts: Report[]): Report {
  if (!parts.length) throw Error('no pages');
  const category = parts.map((p) => p.category).find((c) => c !== '其他') ?? '其他';
  const title = parts.map((p) => p.title).find((t) => t && t !== '其他') ?? category;
  const date = parts.map((p) => p.date).find((d) => d) ?? '';
  const hospital = parts.map((p) => p.hospital).find((h) => h) ?? '';
  const items: Report['items'] = [];
  const seen = new Set<string>();
  for (const part of parts) {
    for (const it of part.items) {
      const key = `${it.name}|${it.value}|${it.unit}`;
      if (seen.has(key)) continue;
      seen.add(key);
      items.push(it);
      if (items.length >= 150) break;
    }
    if (items.length >= 150) break;
  }
  const findings = [...new Set(parts.map((p) => p.findings).filter(Boolean))].join('\n').slice(0, 1500);
  return {
    category,
    title,
    date,
    hospital,
    items,
    findings,
    lesion: parts.map((p) => p.lesion).find(Boolean) ?? '',
    size1: parts.map((p) => p.size1).find(Boolean) ?? '',
    size2: parts.map((p) => p.size2).find(Boolean) ?? '',
    birads: parts.map((p) => p.birads).find(Boolean) ?? '',
  };
}
