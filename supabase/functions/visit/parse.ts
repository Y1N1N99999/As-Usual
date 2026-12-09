import { isDate, str } from '../_shared/common.ts';

export type Line = { speaker: string; start: number; text: string };
export const TYPES = ['复查', '化疗', '入院', '抽血', '吃药', '其他'];
export const ROLES = ['医生', '自己', '家属', '其他'];

/** 把转文字结果变成对话行；同一个人连续说的、间隔不到 15 秒的合并成一段。 */
export function toLines(result: unknown): Line[] {
  const r = result as { transcripts?: { sentences?: { begin_time?: number; text?: string; speaker_id?: number }[] }[] };
  const sentences = r?.transcripts?.[0]?.sentences ?? [];
  const out: Line[] = [];
  for (const s of sentences) {
    const text = str(s.text, 2000);
    if (!text) continue;
    const speaker = String(s.speaker_id ?? 0);
    const start = Math.max(0, Math.round((s.begin_time ?? 0) / 1000));
    const last = out[out.length - 1];
    if (last && last.speaker === speaker && start - last.start < 15 && last.text.length < 400) last.text += text;
    else out.push({ speaker, start, text });
  }
  return out.slice(0, 600);
}

export function formatForModel(lines: Line[]) {
  return lines.map((l) => `[${l.speaker} ${String(Math.floor(l.start / 60)).padStart(2, '0')}:${String(l.start % 60).padStart(2, '0')}] ${l.text}`).join('\n');
}

const list = (v: unknown, n = 8) => (Array.isArray(v) ? v.map((x) => str(x, 300)).filter(Boolean).slice(0, n) : []);

/** 整理结果只保留规定的字段；日期必须是真实日期且不早于就诊日。 */
export function validateSummary(input: unknown, visitDate: string, speakers: string[]) {
  if (!input || typeof input !== 'object') throw Error('invalid summary');
  const r = input as Record<string, unknown>;
  const roles: Record<string, string> = {};
  const rawRoles = (r.roles && typeof r.roles === 'object') ? r.roles as Record<string, unknown> : {};
  for (const s of speakers) roles[s] = ROLES.includes(str(rawRoles[s])) ? str(rawRoles[s]) : '说话人';
  const todos = (Array.isArray(r.todos) ? r.todos : []).slice(0, 10).flatMap((x) => {
    if (!x || typeof x !== 'object') return [];
    const t = x as Record<string, unknown>;
    const text = str(t.text, 200);
    if (!text) return [];
    let date = str(t.date, 10);
    if (!isDate(date) || date < visitDate) date = '';
    const daily = t.daily === true;
    return [{
      text,
      date: daily ? '' : date,
      type: TYPES.includes(str(t.type)) ? str(t.type) : '其他',
      title: str(t.title, 40) || text.slice(0, 20),
      key: str(t.key, 20),
      daily,
    }];
  });
  return { roles, title: str(r.title, 30), judge: list(r.judge), meds: list(r.meds), care: list(r.care), todos };
}

export function prompt(visitDate: string) {
  return `你在帮患者和家属整理一次看病时的对话笔记。对话来自语音识别，可能有错字，四川话等方言已转成普通话。
说话人用编号表示，请判断每个编号是谁（医生、自己、家属、其他）。
只整理对话里医生明确说过的内容：不补充医学建议，不推测诊断，不编造日期、数字或药名；听不清的就不写。
用患者听得懂的大白话，每条一句话。

只返回一个 JSON 对象：
{"roles":{"0":"医生","1":"自己"},
 "title":"一句话标题，如 呼吸内科复诊",
 "judge":["医生对病情、检查结果怎么说"],
 "meds":["用药有什么变化，药名照原话写；没提到就是空数组"],
 "care":["医生交代要注意的事"],
 "todos":[{"text":"要做的事","date":"YYYY-MM-DD 或空字符串","type":"复查|化疗|入院|抽血|吃药|其他","title":"放进日程的短标题","key":"和已有日程比对用的关键词，如 血常规、核磁、复诊","daily":false}]}

这次看病是 ${visitDate}。医生说“下周三”“两周后”这类时间，按看病当天换算成具体日期；说不清的 date 留空。
需要每天做的事，daily 为 true，date 留空。`;
}
