import { messagesFor, PROMPT } from './prompt.ts';

function assert(v: boolean) {
  if (!v) throw Error('assertion failed');
}

Deno.test('prompt transcribes item-list labs and declines every other report', () => {
  assert(PROMPT.includes('逐行'));
  assert(PROMPT.includes('血常规'));
  assert(PROMPT.includes('尿常规'));
  assert(PROMPT.includes('大便常规'));
  assert(PROMPT.includes('unsupported'));
  assert(PROMPT.includes('不要猜项目'));
  assert(PROMPT.includes('不写诊断'));
  assert(PROMPT.includes('不写好转'));
  assert(PROMPT.includes('flag 只抄原单印着的标记'));
  assert(PROMPT.includes('报告单'));
  assert(PROMPT.includes('title 仍写这份报告的短名称'));
  assert(PROMPT.includes('胸部CT'));
  assert(!PROMPT.includes('不是化验单就写空字符串'));
  assert(!PROMPT.includes('磨玻璃'));
});

Deno.test('image jobs carry a data url and text jobs carry the report text', () => {
  const image = messagesFor({ dataUrl: 'data:image/jpeg;base64,abc' });
  const user = image[1] as { content: Array<{ type: string; image_url?: { url: string } }> };
  assert(user.content.some((part) => part.type === 'image_url' && part.image_url?.url.includes('base64,abc')));
  const text = messagesFor({ text: 'WBC 6.5' });
  assert(JSON.stringify(text).includes('WBC 6.5'));
  assert(!JSON.stringify(text).includes('image_url'));
});
