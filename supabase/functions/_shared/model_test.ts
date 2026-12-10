import { currentModel, messageText } from './model.ts';

function assert(v: boolean) {
  if (!v) throw Error('assertion failed');
}

Deno.test('retired vision and note models fall back', () => {
  assert(currentModel(undefined, 'qwen3.7-plus') === 'qwen3.7-plus');
  assert(currentModel('  ', 'qwen3.7-plus') === 'qwen3.7-plus');
  assert(currentModel('qwen-vl-max', 'qwen3.7-plus') === 'qwen3.7-plus');
  assert(currentModel('qwen-vl-max-latest', 'qwen3.7-plus') === 'qwen3.7-plus');
  assert(currentModel('qwen-vl-plus-2025-01-25', 'qwen3.7-plus') === 'qwen3.7-plus');
  assert(currentModel('qwen3-max', 'qwen3.7-plus') === 'qwen3.7-plus');
  assert(currentModel('qwen3-max-2025-09-23', 'qwen3.7-plus') === 'qwen3.7-plus');
  assert(currentModel('qwen3.7-plus', 'qwen3.8-flash') === 'qwen3.7-plus');
});

Deno.test('reads string and segmented model content', () => {
  assert(messageText(' {"a":1} ') === '{"a":1}');
  assert(messageText([{ type: 'text', text: '第一段' }, { type: 'text', text: '第二段' }]) === '第一段\n第二段');
  let empty = false;
  try {
    messageText([{ type: 'image' }]);
  } catch {
    empty = true;
  }
  assert(empty);
});
