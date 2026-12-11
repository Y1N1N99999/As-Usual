import { isDate, str } from '../_shared/common.ts';

export const CATEGORIES = ['影像', '血常规', '肝肾功能', '血糖血脂', '甲状腺功能', '肿瘤标志物', '尿常规', '大便常规', '病理', '病历', '出院小结', '药单医嘱', '费用票据', '其他'];
export type Item = { name: string; value: string; unit: string; low: string; high: string; reference: string; flag: string };
export type Lesion = { location: string; size1: string; size2: string; terms: string[]; note: string };

const num = /^[+-]?(\d+(\.\d*)?|\.\d+)$/;

function termsOf(v: unknown): string[] {
  const raw = Array.isArray(v) ? v : typeof v === 'string' ? v.split(/[、,，;；]/) : [];
  const out: string[] = [];
  for (const x of raw) {
    const t = str(x, 20);
    if (!t || out.includes(t)) continue;
    out.push(t);
    if (out.length >= 8) break;
  }
  return out;
}

/** 只接受纯数字。带厘米的写法换算成毫米；<0.1 这类不是纯数字，留空。 */
export function sizeField(v: unknown): string {
  const s = str(v, 20).replace(/\s/g, '').toLowerCase();
  const cm = s.match(/^(\d+(?:\.\d+)?)(cm|厘米)$/);
  if (cm) {
    const mm = Number(cm[1]) * 10;
    if (Number.isFinite(mm) && mm > 0) return String(Math.round(mm * 10) / 10);
    return '';
  }
  const mm = s.match(/^(\d+(?:\.\d+)?)(mm|毫米)?$/);
  if (mm && Number(mm[1]) > 0) return mm[1];
  return '';
}

export function modalityOf(v: string): string {
  const s = v.toLowerCase();
  if (/磁共振|mri|(^|[^a-z])mr([^a-z]|$)/.test(s)) return '磁共振';
  if (s.includes('ct')) return 'CT';
  if (/超声|b超|彩超/.test(s)) return '超声';
  if (s.includes('钼靶')) return '钼靶';
  if (s.includes('pet')) return 'PET';
  if (/x线|x光|dr|平片|胸片/.test(s)) return 'X线';
  return '';
}

function splitReference(reference: string): { low: string; high: string } {
  let s = reference.trim().replace(/\s/g, '').replace(/[()（）]/g, '');
  s = s.replace(/[～~—–至到]/g, '-');
  if (!s || /阴性|阳性|正常|未见/.test(s)) return { low: '', high: '' };
  const between = s.match(/^(\d+(?:\.\d+)?|\.\d+)-(\d+(?:\.\d+)?|\.\d+)$/);
  if (between) {
    const a = Number(between[1]);
    const b = Number(between[2]);
    if (Number.isFinite(a) && Number.isFinite(b) && a <= b) return { low: between[1], high: between[2] };
    return { low: '', high: '' };
  }
  const lt = s.match(/^[<≤](\d+(?:\.\d+)?|\.\d+)$/);
  if (lt) return { low: '', high: lt[1] };
  const gt = s.match(/^[>≥](\d+(?:\.\d+)?|\.\d+)$/);
  if (gt) return { low: gt[1], high: '' };
  return { low: '', high: '' };
}

function lesionOf(x: unknown): Lesion | null {
  if (!x || typeof x !== 'object') return null;
  const m = x as Record<string, unknown>;
  const lesion: Lesion = {
    location: str(m.location ?? m.lesion, 60),
    size1: sizeField(m.size1),
    size2: sizeField(m.size2),
    terms: termsOf(m.terms),
    note: str(m.note ?? m.change_words, 80),
  };
  if (!lesion.location && !lesion.size1 && !lesion.size2 && !lesion.terms.length && !lesion.note) return null;
  return lesion;
}

/** 纸质检验单抬头，不是患者能分辨的检查名。 */
export function isFormTitle(title: string): boolean {
  const t = title.trim();
  if (!t) return false;
  if (t.includes('报告单')) return true;
  if (/检验报告|检查报告|化验报告|诊断报告/.test(t) && (t.includes('医院') || t.includes('科') || [...t].length >= 12)) return true;
  if (t.includes('医院') && /检验|检查|化验|报告|实验|临检/.test(t)) return true;
  return false;
}

export function hospitalInTitle(title: string): string {
  const m = title.match(/([\u4e00-\u9fa5A-Za-z0-9]{2,30}医院)/);
  return m?.[1] ?? '';
}

function modalityWord(raw: string): string {
  const s = raw.toLowerCase();
  if (s.includes('磁共振') || s.includes('mri')) return '磁共振';
  if (s.includes('ct')) return 'CT';
  if (s.includes('彩超') || s.includes('b超') || s.includes('超声')) return '超声';
  if (s.includes('钼靶')) return '钼靶';
  if (s.includes('pet')) return 'PET';
  if (s.includes('x线') || s.includes('x光') || s.includes('胸片') || s.includes('平片')) return 'X线';
  return '';
}

function siteWord(raw: string): string {
  const sites = ['甲状腺', '胸部', '肺部', '乳腺', '肝脏', '胆囊', '胰腺', '脾脏', '肾脏', '头颅', '颅脑', '颈部', '心脏', '腹部', '盆腔'];
  for (const site of sites) if (raw.includes(site)) return site === '肺部' ? '胸部' : site;
  return '';
}

function imagingExamName(modality: string, site: string, stored: string): string {
  const mod = modality || modalityWord(stored);
  const place = site || siteWord(stored);
  if (place && mod) return place.toLowerCase().includes(mod.toLowerCase()) ? place : `${place}${mod}`;
  if (mod) return mod;
  if (place) return `${place}影像`;
  return '影像';
}

function examFromItems(items: Item[]): string {
  const groups: Record<string, string[]> = {
    血常规: ['白细胞', '红细胞', '血红蛋白', '血小板', '中性粒', '淋巴', 'wbc', 'rbc', 'hgb', 'plt'],
    肝肾功能: ['转氨酶', '胆红素', '白蛋白', '肌酐', '尿素', '尿酸', 'alt', 'ast'],
    血糖血脂: ['血糖', '葡萄糖', '胆固醇', '甘油三酯', '脂蛋白', '糖化'],
    甲状腺功能: ['甲状腺', 'tsh', 'ft3', 'ft4'],
    肿瘤标志物: ['癌胚抗原', '糖类抗原', 'cea', 'afp', 'ca125', 'ca19'],
  };
  const scores: Record<string, number> = {};
  for (const it of items) {
    const name = it.name.toLowerCase();
    for (const [group, words] of Object.entries(groups)) {
      if (words.some((w) => name.includes(w))) {
        scores[group] = (scores[group] ?? 0) + 1;
        break;
      }
    }
  }
  let best = '';
  let n = 0;
  for (const [group, count] of Object.entries(scores)) {
    if (count > n) { best = group; n = count; }
  }
  return n >= 2 ? best : '';
}

function examFromWords(raw: string): string {
  if (/血液|血常规|血细胞/.test(raw)) return '血常规';
  if (/尿常规|尿液/.test(raw)) return '尿常规';
  if (/大便|粪便/.test(raw)) return '大便常规';
  if (/肝功|肾功|生化/.test(raw)) return '肝肾功能';
  if (/血糖|血脂/.test(raw)) return '血糖血脂';
  if (/甲状腺|甲功/.test(raw)) return '甲状腺功能';
  if (raw.includes('肿瘤')) return '肿瘤标志物';
  if (raw.includes('病理')) return '病理';
  if (raw.includes('出院')) return '出院小结';
  if (/处方|药单/.test(raw)) return '药单医嘱';
  if (/费用|发票|票据/.test(raw)) return '费用票据';
  if (raw.includes('病历')) return '病历';
  return '';
}

function hospitalOnly(title: string): boolean {
  return /^[\u4e00-\u9fa5A-Za-z0-9]{2,30}医院$/.test(title.trim());
}

/** 检验单全称换成短检查名。短标题和用户能分辨的名字保持不变。 */
export function examTitle(stored: string, category: string, modality: string, site: string, items: Item[]): string {
  const keep = stored && !isFormTitle(stored) && !hospitalOnly(stored);
  if (keep) return stored.slice(0, 40);
  if (category === '影像') return imagingExamName(modality, site, stored).slice(0, 40);
  if (category && category !== '其他') return category.slice(0, 40);
  const inferred = examFromItems(items) || examFromWords(stored);
  if (inferred) return inferred.slice(0, 40);
  if (modalityWord(stored) || siteWord(stored)) return imagingExamName(modality, site, stored).slice(0, 40);
  if (category) return category.slice(0, 40);
  if (stored && !isFormTitle(stored)) return stored.slice(0, 40);
  return '其他';
}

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
    if (!it.low && !it.high && it.reference) {
      const parsed = splitReference(it.reference);
      it.low = parsed.low;
      it.high = parsed.high;
    }
    items.push(it);
  }
  let lesions = (Array.isArray(r.lesions) ? r.lesions : []).map(lesionOf).filter((x): x is Lesion => !!x).slice(0, 12);
  if (!lesions.length) {
    const one = lesionOf({ location: r.lesion, size1: r.size1, size2: r.size2, terms: r.terms, note: r.change_words ?? r.changeWords });
    if (one) lesions = [one];
  }
  const modality = modalityOf(str(r.modality, 40));
  const site = str(r.site, 20);
  const followUp = str(r.follow_up ?? r.followUp, 40);
  let category = CATEGORIES.includes(str(r.category)) ? str(r.category) : '其他';
  if (category === '其他' && !items.length && (modality || site || lesions.length)) category = '影像';
  let date = str(r.date, 10);
  if (!isDate(date) || date > today) date = '';
  const sizes = ['size1', 'size2'].map((k) => sizeField(r[k]));
  const first = lesions[0];
  const terms = termsOf(r.terms);
  const rawTitle = str(r.title, 80);
  let hospital = str(r.hospital, 60);
  if (!hospital) hospital = hospitalInTitle(rawTitle).slice(0, 60);
  return {
    category,
    title: examTitle(rawTitle, category, modality, site, items),
    date,
    hospital,
    items,
    findings: str(r.findings, 1500),
    lesion: first?.location || str(r.lesion, 60),
    size1: first?.size1 || sizes[0],
    size2: first?.size2 || sizes[1],
    birads: str(r.birads, 20),
    modality,
    site,
    follow_up: followUp,
    change_words: str(r.change_words ?? r.changeWords, 80) || first?.note || '',
    terms: terms.length ? terms : (first?.terms ?? []),
    lesions,
  };
}

export type Report = ReturnType<typeof validateReport>;

function mergeLesions(parts: Report[]): Lesion[] {
  const out: Lesion[] = [];
  const seen = new Set<string>();
  for (const part of parts) {
    for (const lesion of part.lesions) {
      const key = `${lesion.location}|${lesion.size1}|${lesion.size2}|${lesion.terms.join(',')}`;
      if (seen.has(key)) continue;
      seen.add(key);
      out.push(lesion);
      if (out.length >= 12) return out;
    }
  }
  return out;
}

function joinUnique(values: string[], max: number, sep = '\n') {
  const out: string[] = [];
  for (const value of values) {
    const text = value.trim();
    if (!text || out.includes(text)) continue;
    out.push(text);
  }
  return out.join(sep).slice(0, max);
}

/** 多页认出来的内容并成一份。类型优先用不是“其他”的那一页，同一项不重复。后面几页的所见、病灶和复查建议都留下。 */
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
  const findings = joinUnique(parts.map((p) => p.findings), 4000);
  const lesions = mergeLesions(parts);
  const first = lesions[0];
  const terms = [...new Set(parts.flatMap((p) => p.terms))].slice(0, 8);
  return {
    category,
    title,
    date,
    hospital,
    items,
    findings,
    lesion: first?.location ?? parts.map((p) => p.lesion).find(Boolean) ?? '',
    size1: first?.size1 ?? parts.map((p) => p.size1).find(Boolean) ?? '',
    size2: first?.size2 ?? parts.map((p) => p.size2).find(Boolean) ?? '',
    birads: parts.map((p) => p.birads).find(Boolean) ?? '',
    modality: parts.map((p) => p.modality).find(Boolean) ?? '',
    site: parts.map((p) => p.site).find(Boolean) ?? '',
    follow_up: joinUnique(parts.map((p) => p.follow_up), 80, '；'),
    change_words: joinUnique(parts.map((p) => p.change_words), 120, '；'),
    terms,
    lesions,
  };
}
