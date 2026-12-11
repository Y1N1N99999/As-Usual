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

/** 离标记秒数最近的一段；距离相同留更早的一段。 */
export function lineIndexesForMarks(lines: Line[], marks: number[]): number[] {
  const out: number[] = [];
  const seen = new Set<number>();
  if (!lines.length) return out;
  for (const raw of marks) {
    if (!Number.isFinite(raw)) continue;
    const mark = Math.max(0, raw);
    let best = 0;
    let bestD = Math.abs(lines[0].start - mark);
    for (let i = 1; i < lines.length; i++) {
      const d = Math.abs(lines[i].start - mark);
      if (d < bestD) { best = i; bestD = d; }
    }
    if (seen.has(best)) continue;
    seen.add(best);
    out.push(best);
  }
  return out;
}

export function formatForModel(lines: Line[], marks: number[] = []) {
  const marked = new Set(lineIndexesForMarks(lines, marks));
  return lines.map((l, i) => {
    const clock = `${String(Math.floor(l.start / 60)).padStart(2, '0')}:${String(l.start % 60).padStart(2, '0')}`;
    const flag = marked.has(i) ? ' ★这句重要' : '';
    return `[${l.speaker} ${clock}${flag}] ${l.text}`;
  }).join('\n');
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
  return {
    roles,
    title: str(r.title, 30),
    highlights: list(r.highlights, 20),
    judge: list(r.judge),
    meds: list(r.meds),
    care: list(r.care),
    todos,
  };
}

export function prompt(visitDate: string) {
  return `你在帮患者和家属把一次看病录音整理成笔记。文字来自语音识别，可能有错字，方言已转成普通话。
说话人是编号。roles 里每个编号只能写：医生、自己、家属、其他。
只有在解释检查、病情、用药，或交代下一步的人，才标成医生。
整段只有一个人在闲聊、问路、说自己要走，这个人写「自己」，不要写成医生，也不要写成其他。
听不出是看病，就不要假装这是门诊。

只整理对话里真正说过的话。不补充医学建议，不推测诊断，不编造日期、数字或药名。听不清就不写。
用患者听得懂的大白话，每条一句话。患者自己的担心和提问不要写进 judge。

带有「★这句重要」的句子，是用户在录音时点过的重点。这些原话必须按时间顺序写入 highlights，一条对应一处标记。
不是医生说的也要写。不要把没标的句子写进 highlights，也不要给这些句子加上对话里没有的医学含义。
没有「★这句重要」时，highlights 为空数组。

医生说过的话要分开归类，不要只堆在 judge 里把其他几项留空：
病情和检查结果放 judge，用药变化放 meds，交代要注意的事放 care，要去做的事放 todos。
一句话里同时有用药和注意，可以两边都写这句的原意，但不要写出对话里没有的内容。
没有医生时，judge、meds、care、todos 全部是空数组。

只返回一个 JSON 对象：
{"roles":{"0":"医生","1":"自己"},
 "title":"根据内容起的短标题。真是看病就写科室或事由，如 呼吸内科复诊。听不出是看病就写 一段对话",
 "highlights":["用户标为重要的原话，按时间顺序"],
 "judge":["医生对病情、检查结果怎么说；没有就是空数组"],
 "meds":["用药变化，药名照原话；没提到就是空数组"],
 "care":["医生交代要注意的事；没有就是空数组"],
 "todos":[{"text":"要做的事","date":"YYYY-MM-DD 或空字符串","type":"复查|化疗|入院|抽血|吃药|其他","title":"放进日程的短标题","key":"和已有日程比对用的关键词，如 血常规、核磁、复诊","daily":false}]}

这次录音对应的日期是 ${visitDate}。医生说“下周三”“两周后”这类时间，按这一天换算成具体日期；说不清的 date 留空。
需要每天做的事，daily 为 true，date 留空。`;
}
