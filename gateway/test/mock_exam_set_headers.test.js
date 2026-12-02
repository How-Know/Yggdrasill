import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import {
  assignProblemSetHeaders,
  buildProblemPagePrompt,
  normalizeProblemPage,
} from '../src/mock_exam/mock_pages.js';
import { buildDocumentTexSource } from '../src/problem_bank/render_engine/xelatex_v2/template.js';

// 2016 고3 7월 나형 5쪽: "[13~14] 이차함수 … 13번과 14번의 두 물음에 답하시오." 와 그래프, 그 아래 13번·14번.
const page = {
  page_title: '수학 영역(나형)',
  items: [
    { number: 13, region: [403, 105, 508, 489] },
    { number: 14, region: [509, 143, 881, 374] },
  ],
  set_headers: [{ from: 13, to: 14, region: [148, 105, 400, 489] }],
};

test('the page prompt asks for the shared instruction of a set', () => {
  assert.match(buildProblemPagePrompt({ grade: 3, page: 5 }), /set_headers/);
});

test('a shared instruction is read with its range and region', () => {
  const out = normalizeProblemPage(page);
  assert.deepEqual(out.setHeaders, [{ from: 13, to: 14, region: [148, 105, 400, 489] }]);
});

test('a range that does not start at a question on the page, or is not a range, is dropped', () => {
  const out = normalizeProblemPage({
    ...page,
    set_headers: [
      { from: 20, to: 21, region: [10, 10, 100, 400] },
      { from: 13, to: 13, region: [10, 10, 100, 400] },
      { from: 13, to: 25, region: [10, 10, 100, 400] },
      { from: 14, to: 15, region: [0, 0, 0, 0] },
    ],
  });
  assert.deepEqual(out.setHeaders, []);
});

test('a page without shared instructions has none', () => {
  assert.deepEqual(normalizeProblemPage({ items: page.items }).setHeaders, []);
});

test('shared instructions go to the section of their questions', () => {
  const pages = [{ page: 5, result: normalizeProblemPage(page) }];
  assert.deepEqual(
    assignProblemSetHeaders({ grade: 3, paperElective: 'na', pages, takeCommon: true }),
    [{ section: 'na', from: 13, to: 14, page: 5, region: [148, 105, 400, 489] }],
  );
  // 선택과목 문제지에서 공통 구간의 머리는 다시 받지 않는다.
  assert.deepEqual(assignProblemSetHeaders({ grade: 3, paperElective: 'calculus', pages, takeCommon: false }), []);
});

const single = { showQuestionNumber: true, disableIndependentSetGrouping: true, previewIndependentSetCommonStem: true };

function setItem(number, withRange) {
  return {
    id: `q${number}`,
    question_number: String(number),
    stem: `${number}번 발문`,
    choices: [],
    meta: {
      set_model: {
        version: 1,
        set_type: 'independent_set',
        set_key: 'mock:13-14',
        common_stem: '이차함수 f(x)에 대하여 13번과 14번의 두 물음에 답하시오.',
        ...(withRange ? { header_number: '13~14', range_from: 13, range_to: 14 } : {}),
      },
    },
  };
}

test('a single card of a set shows the range of the whole set', () => {
  const tex = buildDocumentTexSource([setItem(13, true)], single);
  assert.ok(tex.includes(String.raw`\questionnumber{[13\textasciitilde{}14]}`));
  assert.ok(!tex.includes(String.raw`\questionnumber{[13]}`));
});

test('without a stored range the label comes from the questions shown', () => {
  assert.ok(buildDocumentTexSource([setItem(13, false)], single).includes(String.raw`\questionnumber{[13]}`));
  assert.ok(buildDocumentTexSource([setItem(13, true), setItem(14, true)], {})
    .includes(String.raw`\questionnumber{[13\textasciitilde{}14]}`));
});
