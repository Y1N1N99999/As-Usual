/** 一次识别最多 10 个文件、每个 PDF 最多 8 页，所以一次最多记 80 页。 */
export const RECOGNIZE_MAX_UNITS = 80;

/** 按真正交给模型的页数计费。无法计费时返回 null，调用方不得开始识别。 */
export function recognizeUnits(jobs: number): number | null {
  if (!Number.isInteger(jobs) || jobs < 1 || jobs > RECOGNIZE_MAX_UNITS) return null;
  return jobs;
}
