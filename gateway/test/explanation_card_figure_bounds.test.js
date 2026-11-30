import test from 'node:test';
import assert from 'node:assert/strict';
import sharp from 'sharp';
import { attachFigureBounds, readFigureBounds } from '../src/problem_bank/render_engine/xelatex_v2/figure_bounds.js';

test('only complete, unambiguous final figure positions are used', () => {
  const marks = (id, edges) => Object.entries(edges).map(([k, x]) => 'YGGFIG:' + id + ':' + k + ':' + x).join('\n');
  const valid = marks(1, { s: 500, l: 700, r: 1100, e: 1500 });
  assert.deepEqual(readFigureBounds([valid, marks(2, { s: 0, r: 10 }),
    marks(3, { s: 0, l: 5, r: 4, e: 10 }), marks(4, { s: 0, l: 1, r: 8, e: 10 }), 'YGGFIG:4:l:3'].join('\n')),
    [[1, 200, 600]]);
});

test('embedding measurements preserves the decoded student image', async () => {
  const png = await sharp({ create: { width: 7, height: 5, channels: 3, background: '#885533' } }).png().toBuffer();
  assert.equal(attachFigureBounds(png, []), png);
  const tagged = attachFigureBounds(png, [[2, 200, 600]]);
  assert.deepEqual(await sharp(tagged).raw().toBuffer(), await sharp(png).raw().toBuffer());
  assert.ok(tagged.includes(Buffer.from('ygg.figure.bounds\0[[2,200,600]]')));
});
