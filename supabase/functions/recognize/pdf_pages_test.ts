import { jobsForPdf, pdfHeaderDamaged } from './pdf_pages.ts';
import { ORIGINAL_PATH } from './path.ts';

function assert(v: boolean, message = 'assertion failed') {
  if (!v) throw Error(message);
}

function minimalPdf(text: string): Uint8Array {
  const stream = `BT /F1 12 Tf 40 120 Td (${text}) Tj ET`;
  const objects = [
    '1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n',
    '2 0 obj<</Type/Pages/Count 1/Kids[3 0 R]>>endobj\n',
    '3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 240]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n',
    `4 0 obj<</Length ${stream.length}>>stream\n${stream}\nendstream\nendobj\n`,
    '5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\n',
  ];
  let body = '%PDF-1.4\n';
  const offsets = [0];
  for (const obj of objects) {
    offsets.push(body.length);
    body += obj;
  }
  const xrefAt = body.length;
  let xref = `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (let i = 1; i < offsets.length; i++) xref += `${offsets[i].toString().padStart(10, '0')} 00000 n \n`;
  const trailer = `trailer<</Size ${objects.length + 1}/Root 1 0 R>>\nstartxref\n${xrefAt}\n%%EOF`;
  return new TextEncoder().encode(body + xref + trailer);
}

Deno.test('storage path keeps owner and member uuids, including pdf', () => {
  const id = '11111111-2222-4333-8444-555555555555';
  assert(ORIGINAL_PATH.test(`${id}/${id}/abc.pdf`));
  assert(ORIGINAL_PATH.test(`${id}/${id}/abc.JPG`));
  assert(!ORIGINAL_PATH.test(`${id}/abc.pdf`));
  assert(!ORIGINAL_PATH.test(`not-a-uuid/${id}/abc.pdf`));
  assert(!ORIGINAL_PATH.test(`${id}/${id}/nested/abc.pdf`));
});

Deno.test('a text pdf becomes model input even before a live model call', async () => {
  const bytes = minimalPdf('WBC 6.5 HGB 128 PLT 210');
  assert(!pdfHeaderDamaged(bytes));
  const job = await jobsForPdf(bytes, 2);
  const jpeg = job.images[0];
  const rendered = !!jpeg && jpeg.length > 4 && jpeg[0] === 0xff && jpeg[1] === 0xd8;
  const transcribed = job.text.includes('WBC');
  assert(rendered || transcribed, 'pdf was neither rendered nor transcribed');
  assert(job.pageCount >= 1);
});
