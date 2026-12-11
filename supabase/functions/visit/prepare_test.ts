import { acceptDrafts, draftTextAllowed, normalizeMaterials, preparePrompt } from './prepare.ts';

function assert(v: boolean, message = 'assertion failed') {
  if (!v) throw Error(message);
}

const materials = normalizeMaterials([
  { id: 'm1', kind: 'visit', label: '下次看病', text: '下次看病是 12月12日 周六。' },
  { id: 'm2', kind: 'report', label: '12月8日 血常规，对照 11月1日 血常规', text: '血红蛋白比上次低了。' },
  { id: 'm3', kind: 'med', label: '就诊包里的「止吐药」', text: '就诊包里记下了「止吐药」。具体怎么吃、剂量是什么意思，只能问医生。' },
  { id: 'm4', kind: 'note', label: '12月1日 看病笔记', text: '还没做完：查血常规。' },
  { id: 'bad', kind: 'med', label: '不该进来', text: '不该进来' },
  { id: 'm5', kind: 'chat', label: '闲聊', text: '闲聊' },
]);

Deno.test('prepare only keeps numbered materials the app already listed', () => {
  assert(materials.map((m) => m.id).join(',') === 'm1,m2,m3,m4');
  assert(normalizeMaterials({ id: 'm1' }).length === 0);
});

Deno.test('drafts without a real source or with advice are dropped', () => {
  const kept = acceptDrafts({
    questions: [
      { text: '可以问医生这份血红蛋白和上次有什么不同吗？', sources: ['m2'] },
      { text: '明天去哪家医院？', sources: ['m1'] },
      { text: '建议挂肿瘤科吗？', sources: ['m2'] },
      { text: '这个药每天两片，可以问医生吗？', sources: ['m3'] },
      { text: '可以问医生这个药怎么吃吗？', sources: ['m3'] },
      { text: '只根据日期问什么？', sources: ['m1'] },
      { text: '没有出处的问题吗？', sources: ['m9'] },
      { text: '这也没有出处吗？', sources: [] },
    ],
    prompts: [
      { text: '可以问医生：记下的药怎么吃吗？剂量是什么意思吗？', sources: ['m3'] },
      { text: '可以问医生这份报告吗？', sources: ['m2'] },
      { text: '这严重吗？', sources: ['m4'] },
      { text: '可以问医生：上次记下的交代，还要不要做？', sources: ['m4'] },
    ],
  }, materials);
  assert(kept.questions.map((q) => q.sources[0]).join(',') === 'm2,m3', kept.questions.map((q) => q.text).join(' | '));
  assert(kept.prompts.length === 2);
  assert(kept.prompts[0].sources[0] === 'm3');
  assert(kept.prompts[1].sources[0] === 'm4');
  assert(!draftTextAllowed('把剂量改成 2 片可以吗？'));
  assert(!draftTextAllowed('你可以停药吗？'));
  assert(draftTextAllowed('可以问医生：记下的药怎么吃吗？'));
  assert(!preparePrompt.includes('这句重要'));
  assert(preparePrompt.includes('不做') || preparePrompt.includes('不要诊断'));
});
