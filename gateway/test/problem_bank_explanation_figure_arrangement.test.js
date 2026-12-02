import test from 'node:test';
import assert from 'node:assert/strict';

import {
  buildDocumentTexSource,
  buildTexSource,
  explanationFigureIncludes,
  explanationSideBySideTex,
  placeExplanationFigureTokens,
} from '../src/problem_bank/render_engine/xelatex_v2/template.js';

function withExplanation(explanation, assets) {
  return {
    id: 'q-1',
    question_uid: 'q-1',
    question_number: '1',
    stem: '문항',
    equations: [],
    choices: [],
    objective_choices: [],
    allow_objective: false,
    allow_subjective: true,
    export_mode: 'subjective',
    export_answer: '3',
    explanation,
    explanation_figure_assets: assets.map((a, k) => ({ figure_index: k + 1, width_em: 8, ...a })),
    explanation_figure_local_infos: assets.map((_, k) => ({ path: `f${k + 1}.png`, figureIndex: k + 1 })),
    meta: {},
  };
}

function explanationTex(explanation, assets) {
  return buildDocumentTexSource([withExplanation(explanation, assets)], {
    includeQuickAnswer: true,
    includeExplanation: true,
  });
}

test('오른쪽 해설 그림이 지정한 풀이 문단들하고만 나란히 놓인다', () => {
  const tex = explanationTex('출제의도\n\n앞 조건\n\n첫 계산\n\n둘째 계산\n\n[그림]\n\n결론',
    [{ placement: 'right', side_paragraphs: 2 }]);
  const fig = tex.indexOf('f1.png');
  const start = tex.lastIndexOf('\\begin{minipage}[t]{\\dimexpr', fig);
  assert.ok(start > tex.indexOf('앞 조건') && tex.indexOf('첫 계산') > start);
  assert.ok(tex.indexOf('둘째 계산') < fig && tex.indexOf('결론') > fig);
});

test('단독 그림 뒤 문장 속 도형 두 개는 각 표시에서 본문과 같은 기준선으로 찍는다', () => {
  const tex = explanationTex('[그림]\n\n색칠되는\n\n[그림]\n\n모양의 넓이는 $a_n$이고 [그림] 모양은 남는다.',
    [{}, { placement: 'inline', height_em: 1.4 }, { placement: 'inline', height_em: 1.2 }]);
  assert.match(tex, /색칠되는[^\n]*\\raisebox[^\n]*height=1\.40em[^\n]*f2\.png[^\n]*모양의[^\n]*a_n[^\n]*height=1\.20em[^\n]*f3\.png[^\n]*남는다/);
  assert.equal((tex.match(/f[123]\.png/g) || []).length, 3);
  assert.doesNotMatch(tex.slice(tex.indexOf('색칠되는'), tex.indexOf('남는다')), /\\par\b|\\begin\{minipage\}|[\ue100-\ue1ff]/);
});

test('그림 표시 뒤 같은 줄 글이 있을 때만 SAME 표시를 남긴다', () => {
  const out = placeExplanationFigureTokens('[그림]⇒ 평행하다.\n[그림]\n다음 줄', 2);
  assert.match(out, /@@YGGEXPLFIG0@@\n\n@@YGGEXPLSAME@@⇒ 평행하다\./);
  assert.match(out, /@@YGGEXPLFIG1@@\n\n\n다음 줄/);
});

test('아래 그림은 align 쪽으로 붙고, 없으면 가운데', () => {
  const [left, right, center] = explanationFigureIncludes(withExplanation('', [{ align: 'left' }, { align: 'right' }, {}]));
  assert.match(left, /^\{\\noindent\\includegraphics/);
  assert.match(right, /^\{\\noindent\\hfill\\includegraphics[^\n]*\.png\}\\par\}$/);
  // 가운데는 \centering 이 아니라 양쪽 \hfill: 번호 너비 \leftskip 을 지우지 않아 풀이 글 폭의 가운데에 놓인다.
  assert.match(center, /^\{\\noindent\\hfill\\includegraphics[^\n]*max width=\\dimexpr\\linewidth-\\leftskip\\relax[^\n]*\.png\}\\hfill\\null\\par\}$/);
  assert.doesNotMatch(center, /\\centering/);
});

test('왼쪽 그림은 그림 상자가 글 상자 앞에 온다', () => {
  const tex = explanationSideBySideTex('풀이', { path: 'f1.png', widthEm: 8, placement: 'left' });
  assert.ok(tex.indexOf('f1.png') < tex.indexOf('풀이'));
});

test('해설이 오른쪽 그림 표시로 시작하면 뒤 풀이 글과 나란히 놓는다', () => {
  const tex = explanationTex('[그림]\n동위각의 크기가 같으므로\n$\\angle x=65^{\\circ}$', [{ placement: 'right' }]);
  assert.match(tex, /\\begin\{minipage\}\[t\]\{\\dimexpr\\linewidth-\\leftskip-8\.00em-1em\\relax\}\\vspace\{0pt\}[^\n]*동위각[^\n]*\\end\{minipage\}\\hfill\\begin\{minipage\}\[t\]\{8\.00em\}[^\n]*f1\.png/);
  assert.doesNotMatch(tex, /f1\.png\}\\hfill\\null\\par/);
});

test('가로 묶음 그림은 한 줄에 놓고 같은 줄 글을 그림 밑 설명으로 둔다, 왼쪽 그림은 같은 줄 글만 옆에 둔다', () => {
  const tex = explanationTex(
    '[그림]⇒ 한 점에서 만난다.\n[그림]⇒ 평행하다.\n[그림]⇒ 꼬인 위치에 있다.\n[그림]⇒ 평행하다.\n꼬인 위치일 수도 있다.',
    [{ row: 1 }, { row: 1 }, { row: 1 }, { placement: 'left' }],
  );
  const row = tex.slice(tex.indexOf('f1.png') - 200, tex.indexOf('f4.png'));
  assert.match(row, /\\adjustbox\{max width=\\linewidth,center\}\{\\begin\{tabular\}\{@\{\}c@\{\\hspace\{1\.00em\}\}c@\{\\hspace\{1\.00em\}\}c@\{\}\}[^\n]*f1\.png[^\n]*& [^\n]*f2\.png[^\n]*& [^\n]*f3\.png[^\n]*\\\\\[0\.2em\]\n[^\n]*한 점에서 만난다[^\n]*&[^\n]*평행하다[^\n]*&[^\n]*꼬인 위치에 있다[^\n]*\\end\{tabular\}\}/);
  const side = tex.slice(tex.indexOf('f4.png') - 120);
  assert.match(side, /\\begin\{minipage\}\[t\]\{8\.00em\}\\vspace\{0pt\}\\includegraphics\[width=\\linewidth,keepaspectratio\]\{f4\.png\}\\end\{minipage\}\\hfill\\begin\{minipage\}[^\n]*평행하다[^\n]*\\end\{minipage\}\\par/);
  assert.match(side, /꼬인 위치일 수도 있다/);
  assert.doesNotMatch(side.slice(0, side.indexOf('꼬인 위치일')), /꼬인 위치일/);
});

// 2018 고3 7월 가형 30번 해설: 가로 묶음 그림마다 앞에 이름표가 한 줄씩 있다.
test('가로 묶음 그림 사이의 이름표는 그림 설명으로 옮겨 묶음을 지킨다', () => {
  const tex = explanationTex(
    '개형은 다음과 같다.\n\n(ⅰ) $a>0$\n\n[그림]\n\n(ⅱ) $a<0$\n\n[그림]\n\n따라서 $a<0$이다.',
    [{ row: 1 }, { row: 1 }],
  );
  // 이름표는 그림 위 줄에 둔다.
  assert.match(tex, /\\begin\{tabular\}[^\n]*\\multicolumn\{1\}\{@\{\}l@\{\\hspace\{1\.00em\}\}\}\{[^\n]*a>0[^\n]*& \\multicolumn\{1\}\{l@\{\}\}\{[^\n]*a<0[^\n]*\\\\\[0\.2em\]\n[^\n]*f1\.png[^\n]*& [^\n]*f2\.png[^\n]*\\end\{tabular\}/);
  assert.ok(tex.indexOf('개형은') < tex.indexOf('f1.png'));
  assert.ok(tex.indexOf('따라서') > tex.indexOf('f2.png'));
  assert.equal(tex.split('a>0').length, 2);
});

// 2023 고3 7월 공통 22번 해설: 가로 묶음 그림마다 밑에 설명이 두 줄씩 있다.
test('가로 묶음 그림 사이의 짧은 설명 줄은 각 그림 밑 설명으로 옮긴다', () => {
  const tex = explanationTex(
    '(ⅱ) 경우\n\n[그림]\n\n$p=2$이므로\n\n$q=0$\n\n[그림]\n\n$p=4$이므로\n\n$q=2$\n\n따라서 조건을 만족시키는 값을 모두 구하면 다음과 같이 정리할 수 있다는 것을 알 수 있다.',
    [{ row: 3 }, { row: 3 }],
  );
  assert.match(tex, /\\begin\{tabular\}[^\n]*f1\.png[^\n]*& [^\n]*f2\.png[^\n]*\\\\\[0\.2em\]\n[^\n]*p=2[^\n]*q=0[^\n]*&[^\n]*p=4[^\n]*q=2[^\n]*\\end\{tabular\}/);
  assert.ok(tex.indexOf('따라서') > tex.indexOf('f2.png'));
});

test('가로 묶음 그림 사이에 긴 풀이 글이 있으면 그대로 둔다', () => {
  const tex = explanationTex(
    '[그림]\n\n이때 함수의 그래프는 다음과 같이 여러 줄에 걸쳐 설명되는 긴 풀이 글이 이어지므로 이름표가 아니다.\n\n[그림]',
    [{ row: 1 }, { row: 1 }],
  );
  assert.doesNotMatch(tex, /f1\.png[^\n]*& [^\n]*f2\.png/);
  assert.match(tex, /이름표가 아니다/);
});

test('카드 가로 묶음 배치에 caption 이 있으면 그림 줄 아래 설명 줄을 둔다', () => {
  const item = (k, extra = {}) => ({ assetKey: `idx:${k}`, position: 'below-stem', widthEm: 6, ...extra });
  const tex = buildTexSource({
    stem: '[해설][문단][그림][문단][그림][문단]끝',
    choices: [],
    figure_local_paths: ['a.png', 'b.png'],
    figure_local_infos: [{ path: 'a.png', figureIndex: 1 }, { path: 'b.png', figureIndex: 2 }],
    meta: {
      figure_layout: {
        version: 1,
        items: [item(1, { caption: '⇒ 한 점에서 만난다.' }), item(2, { caption: '⇒ 평행하다.' })],
        groups: [{ type: 'horizontal', members: ['idx:1', 'idx:2'], gap: 1 }],
      },
    },
  }, {});
  assert.match(tex, /\\begin\{tabular\}[^\n]*a\.png[^\n]*& [^\n]*b\.png[^\n]*\\\\\[0\.2em\]\n[^\n]*한 점에서 만난다[^\n]*&[^\n]*평행하다/);
});

test('글자로 적힌 식 참조 기호 (★) 는 수식 안에서도 본문 글자로 찍는다', () => {
  // "(★)" 는 수식으로 조판되는데 수식 글꼴에는 ★ 글리프가 없어 빈 괄호로 찍혔다.
  const tex = explanationTex('항 중 적어도 하나는 짝수이다. ⋯ (★)\n\n$a_2$가 홀수이므로 (★)에 의하여 $a_1$은 짝수이다.', []);
  assert.match(tex, /\(\\text\{★\}\)[^\n]*에 의하여/);
  assert.doesNotMatch(tex, /\(★\)/);
  assert.doesNotMatch(tex, /\\text\{\\text\{★\}\}/);
});
