import { acceptExpansion, expandPrompt } from './expand.ts';

function assert(v: boolean, message = 'assertion failed') {
  if (!v) throw Error(message);
}

Deno.test('report search expansion cannot invent a report', () => {
  const kept = acceptExpansion({
    related: ['胸部CT', '并不存在的报告', '胸部CT'],
    aliases: ['计算机断层', '报告', '建议复查', 'CT', '片'],
  }, ['胸部CT', '血常规']);
  assert(kept.related.join(',') === '胸部CT', kept.related.join(','));
  assert(kept.aliases.join(',') === '计算机断层,CT', kept.aliases.join(','));
  assert(acceptExpansion({ related: ['胸部CT'] }, []).related.length === 0);
  assert(acceptExpansion(null, ['胸部CT']).related.length === 0);
  assert(expandPrompt.includes('不要编造'));
  assert(expandPrompt.includes('不要写诊断、建议或检查所见'));
});
