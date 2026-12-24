import { formatForModel, prompt, toLines, validateSummary } from './parse.ts';
function assert(v: boolean) { if (!v) throw Error('assertion failed'); }

Deno.test('merges consecutive sentences from the same speaker', () => {
  const lines = toLines({ transcripts: [{ sentences: [
    { begin_time: 1000, text: '血常规我看了。', speaker_id: 0 },
    { begin_time: 4000, text: '比上次好。', speaker_id: 0 },
    { begin_time: 9000, text: '那下次什么时候来？', speaker_id: 1 },
  ] }] });
  assert(lines.length === 2); assert(lines[0].text === '血常规我看了。比上次好。'); assert(lines[1].speaker === '1' && lines[1].start === 9);
  assert(formatForModel(lines).startsWith('[0 00:01]'));
});
Deno.test('summary keeps only allowed fields and sane dates', () => {
  const s = validateSummary({
    roles: { '0': '医生', '1': '病人' },
    judge: ['可以按时化疗'],
    todos: [
      { text: '查血常规', date: '2026-11-03', type: '抽血', key: '血常规' },
      { text: '昨天的事', date: '2026-10-01', type: '复查' },
      { text: '每天记手指发麻', date: '2026-11-01', daily: true },
      { text: '', date: '2026-11-05' },
    ],
  }, '2026-10-24', ['0', '1']);
  assert(s.roles['0'] === '医生'); assert(s.roles['1'] === '说话人');
  assert(s.todos.length === 3); assert(s.todos[0].date === '2026-11-03'); assert(s.todos[1].date === ''); assert(s.todos[2].daily && s.todos[2].date === '');
  assert(s.highlights.length === 0);
});
Deno.test('new notes do not depend on sentence marks', () => {
  const lines = [
    { speaker: '0', start: 0, text: '他说说什么嘛？' },
    { speaker: '1', start: 20, text: '血常规比上次好，这个药继续吃。' },
  ];
  const text = formatForModel(lines);
  assert(text.includes('[0 00:00] 他说说什么嘛？'));
  assert(!text.includes('这句重要'));
  const summary = validateSummary({
    roles: { '0': '自己', '1': '医生' },
    title: '呼吸内科复诊',
    highlights: ['他说说什么嘛？'],
    judge: ['血常规比上次好'],
    meds: ['这个药继续吃'],
  }, '2026-12-11', ['0', '1']);
  assert(summary.highlights.length === 0);
  assert(summary.judge[0] === '血常规比上次好');
  assert(summary.meds[0] === '这个药继续吃');
  const words = prompt('2026-12-11');
  assert(!words.includes('这句重要'));
  assert(words.includes('一段对话'));
  assert(words.includes('不编造'));
  assert(words.includes('不要自己评价病情'));
  assert(words.includes('好转'));
});
