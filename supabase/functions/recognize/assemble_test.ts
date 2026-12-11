import { jobsForImage, jobsForRenderedPdf } from './assemble.ts';

function assert(v: boolean, message = 'assertion failed') {
  if (!v) throw Error(message);
}

Deno.test('three images in one upload become three jobs', () => {
  const jobs = [
    ...jobsForImage(new Uint8Array([1]), 'image/jpeg'),
    ...jobsForImage(new Uint8Array([2]), 'image/jpeg'),
    ...jobsForImage(new Uint8Array([3]), 'image/jpeg'),
  ];
  assert(jobs.length === 3, 'expected one job per image');
  assert(jobs[0].bytes?.[0] === 1 && jobs[2].bytes?.[0] === 3);
});

Deno.test('one multi-page pdf keeps a job for every page', () => {
  const jobs = jobsForRenderedPdf([
    new Uint8Array([11]),
    new Uint8Array([22]),
    new Uint8Array([33]),
  ], []);
  assert(jobs.length === 3, 'rendered pages must not stop after the first');
  assert(jobs[1].bytes?.[0] === 22);
  const texts = jobsForRenderedPdf([], ['第一页所见', '第二页诊断意见', '第三页补充']);
  assert(texts.length === 3, 'text pages must not be folded into the first page');
  assert(texts[1].text === '第二页诊断意见');
});

Deno.test('multiple one-page pdfs selected together each keep a job', () => {
  const jobs = [
    ...jobsForRenderedPdf([new Uint8Array([1])], []),
    ...jobsForRenderedPdf([new Uint8Array([2])], []),
    ...jobsForRenderedPdf([new Uint8Array([3])], []),
  ];
  assert(jobs.length === 3, 'later pdfs must not be dropped');
  assert(jobs[0].bytes?.[0] === 1 && jobs[1].bytes?.[0] === 2 && jobs[2].bytes?.[0] === 3);
});
