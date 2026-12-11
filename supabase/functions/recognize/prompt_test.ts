import { messagesFor, PROMPT } from './prompt.ts';

function assert(v: boolean) {
  if (!v) throw Error('assertion failed');
}

Deno.test('prompt asks for line items and imaging follow-up words', () => {
  assert(PROMPT.includes('逐行'));
  assert(PROMPT.includes('磨玻璃'));
  assert(PROMPT.includes('毫米'));
  assert(PROMPT.includes('3个月后'));
  assert(PROMPT.includes('不写诊断'));
  assert(PROMPT.includes('报告单'));
  assert(PROMPT.includes('血常规'));
});

Deno.test('image jobs carry a data url and text jobs carry the report text', () => {
  const image = messagesFor({ dataUrl: 'data:image/jpeg;base64,abc' });
  const user = image[1] as { content: Array<{ type: string; image_url?: { url: string } }> };
  assert(user.content.some((part) => part.type === 'image_url' && part.image_url?.url.includes('base64,abc')));
  const text = messagesFor({ text: 'WBC 6.5' });
  assert(JSON.stringify(text).includes('WBC 6.5'));
  assert(!JSON.stringify(text).includes('image_url'));
});
