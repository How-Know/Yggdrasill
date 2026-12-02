import test from 'node:test';
import assert from 'node:assert/strict';

import {
  buildDocumentTexSource,
  collapseBoxedAlignedLines,
} from '../src/problem_bank/render_engine/xelatex_v2/template.js';

const collapse = (text) => collapseBoxedAlignedLines(text.split('\n')).lines;

// 2020 고3 7월 나형 16번: 상자 안에 표시 없이 여러 줄로 적힌 aligned.
const boxed = String.raw`다음은 평균을 구하는 과정이다.
[박스시작]
그러므로 평균은
\begin{aligned}
\text{E}(X) &= \sum_{k=3}^{18}\{k\times\text{P}(X=k)\}\\
&= \boxed{\text{(나)}}\times\sum_{k=3}^{10}\text{P}(X=k)
\end{aligned}
이다.
[박스끝]
값은?`;

test('an aligned environment split over the lines of a box becomes one display line', () => {
  assert.deepEqual(collapse(boxed), [
    '다음은 평균을 구하는 과정이다.',
    '[박스시작]',
    '그러므로 평균은',
    String.raw`[수식제시]\begin{aligned} \text{E}(X) &= \sum_{k=3}^{18}\{k\times\text{P}(X=k)\}\\ &= \boxed{\text{(나)}}\times\sum_{k=3}^{10}\text{P}(X=k) \end{aligned}`,
    '이다.',
    '[박스끝]',
    '값은?',
  ]);
});

test('a row without a row break gets one', () => {
  const out = collapse(String.raw`[박스시작]
\begin{aligned}
a &= b
&= c
\end{aligned}
[박스끝]`);
  assert.equal(out[1], String.raw`[수식제시]\begin{aligned} a &= b \\ &= c \end{aligned}`);
});

test('outside a box the lines are left as written', () => {
  const text = String.raw`평균은
\begin{aligned}
a &= b \\
&= c
\end{aligned}
이다.`;
  assert.deepEqual(collapse(text), text.split('\n'));
});

test('after the box ends the lines are left as written', () => {
  const text = String.raw`[박스시작]
가
[박스끝]
\begin{aligned}
a &= b \\
&= c
\end{aligned}`;
  assert.deepEqual(collapse(text), text.split('\n'));
});

test('an aligned environment without an end is left as written', () => {
  const text = String.raw`[박스시작]
\begin{aligned}
a &= b
[박스끝]`;
  assert.deepEqual(collapse(text), text.split('\n'));
});

test('the document source has no aligned environment cut into separate formulas', () => {
  const tex = buildDocumentTexSource([{ id: 'q1', question_number: '16', stem: boxed, choices: [] }], {});
  assert.doesNotMatch(tex, /\\begin\{aligned\}\s*\$/);
  assert.match(tex, /\\begin\{aligned\}[\s\S]*\\end\{aligned\}/);
});

// 2022 고3 7월 공통 12번·2016 고3 7월 나형 19번: 상자 안의 수식 묶음은 상자를 닫지 않고 한 식이 된다.
test('a display block inside a box becomes one aligned display line', () => {
  const out = collapse([
    '[박스시작]',
    String.raw`n\geq 2인 모든 자연수 n에 대하여`,
    '[수식제시시작]',
    String.raw`a_{n}=S_{n}-S_{n-1}`,
    String.raw`=\frac{3S_{n}}{n+2}`,
    '[수식제시끝]',
    '이다.',
    '[박스끝]',
  ].join('\n'));
  assert.equal(out.length, 5);
  assert.equal(out[2], String.raw`[수식제시]\begin{aligned} a_{n}&=S_{n}-S_{n-1} \\ &=\frac{3S_{n}}{n+2} \end{aligned}`);
});

test('a block whose first line has no equals sign is aligned on the left', () => {
  const out = collapse(['[박스시작]', '[수식제시시작]', String.raw`\sum_{k=1}^{m+1}k`, '=1+2', '[수식제시끝]', '[박스끝]'].join('\n'));
  assert.equal(out[1], String.raw`[수식제시]\begin{aligned} &\sum_{k=1}^{m+1}k \\ &=1+2 \end{aligned}`);
});

test('a display block outside a box is left as written', () => {
  const lines = ['[수식제시시작]', 'a=b', '=c', '[수식제시끝]'];
  assert.deepEqual(collapse(lines.join('\n')), lines);
});

test('a display line in a proof box sits on its own indented line', () => {
  const stem = ['다음은 a_{10}의 값을 구하는 과정이다.', '[박스시작]', '따라서', String.raw`[수식제시]\frac{a_{n}}{a_{n-1}}=box{(가)}`, '이다.', '[박스끝]'].join('\n');
  const tex = buildDocumentTexSource([{ id: 'q1', question_number: '12', stem, choices: [] }], {});
  assert.match(tex, /\\par\\noindent\\hspace\*\{2\.00em\}\$\\displaystyle/);
});
