/** 2026-10-10 起百炼不再提供这些模型。环境变量若仍写着旧名字，改用当前可用的模型。 */
const RETIRED = /^(qwen-vl-max|qwen-vl-plus|qwen2\.5-vl-.+|qwen3-max)(-|$)/;

export function currentModel(configured: string | undefined, fallback: string) {
  const name = (configured ?? '').trim();
  if (!name || RETIRED.test(name)) return fallback;
  return name;
}

/** 兼容字符串回复，以及视觉模型返回的分段 content。 */
export function messageText(content: unknown): string {
  const text = collect(content).trim();
  if (!text) throw Error('invalid provider response');
  return text;
}

function collect(content: unknown): string {
  if (typeof content === 'string') return content;
  if (Array.isArray(content)) return content.map(collect).filter(Boolean).join('\n');
  if (content && typeof content === 'object' && typeof (content as { text?: unknown }).text === 'string') {
    return (content as { text: string }).text;
  }
  return '';
}
