import { recognizeUnits } from './quota.ts';

function assert(v: boolean) {
  if (!v) throw Error('assertion failed');
}

Deno.test('recognize quota charges one unit per model page', () => {
  assert(recognizeUnits(1) === 1);
  assert(recognizeUnits(8) === 8);
  assert(recognizeUnits(80) === 80);
  assert(recognizeUnits(0) === null);
  assert(recognizeUnits(81) === null);
  assert(recognizeUnits(1.5) === null);
});
