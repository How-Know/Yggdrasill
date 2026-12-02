import test from 'node:test';
import assert from 'node:assert/strict';

import { applyQuestionOverride, overridePreviewKey } from '../src/problem_bank/preview_overrides.js';

const row = {
  id: 'q1',
  stem: '옛 본문[그림]',
  choices: [],
  question_type: '주관식',
  allow_objective: false,
  allow_subjective: true,
  figure_refs: ['[그림]'],
  meta: { figure_assets: [{ figure_index: 1, path: 'a.png' }], set_model: { commonStem: '옛 지시문', set_type: 'independent_set' } },
};

test('반영 대기 값이 없으면 문항 행을 그대로 쓴다', () => {
  assert.equal(applyQuestionOverride(row, undefined), row);
});

test('반영 대기 본문·그림·공통 발문·유형을 덮어 그리고 원래 행은 바꾸지 않는다', () => {
  const out = applyQuestionOverride(row, {
    stem: '새 본문[그림]\n[그림]',
    common_stem: '새 지시문',
    figure_assets: [{ figure_index: 1, path: 'a.png' }, { figure_index: 2, path: 'b.png' }],
    figure_layout: { items: [{ assetKey: 'idx:1', widthEm: 12 }] },
    question_type: '객관식',
    allow_objective: true,
  });
  assert.equal(out.stem, '새 본문[그림]\n[그림]');
  assert.equal(out.question_type, '객관식');
  assert.equal(out.allow_objective, true);
  assert.equal(out.meta.figure_count, 2);
  assert.deepEqual(out.figure_refs, ['[그림]', '[그림]']);
  assert.equal(out.meta.set_model.common_stem, '새 지시문');
  assert.equal(out.meta.set_model.commonStem, undefined);
  assert.equal(out.meta.set_model.set_type, 'independent_set');
  assert.equal(row.stem, '옛 본문[그림]');
  assert.equal(row.meta.set_model.commonStem, '옛 지시문');
});

test('반영 대기 세트 공통 그림 배치는 공통 발문을 지우지 않고 공통 배치만 덮어쓴다', () => {
  const layout = { version: 1, items: [{ assetKey: 'idx:1', widthEm: 9.5 }] };
  const out = applyQuestionOverride(row, { common_figure_layout: layout });
  assert.deepEqual(out.meta.set_model.common_figure_layout, layout);
  assert.equal(out.meta.set_model.commonStem, '옛 지시문');
  assert.equal(row.meta.set_model.common_figure_layout, undefined);
});

test('덮어쓴 카드 경로는 내용이 바뀌면 달라진다', () => {
  assert.notEqual(overridePreviewKey('q1', { stem: 'a' }), overridePreviewKey('q1', { stem: 'b' }));
  assert.equal(overridePreviewKey('q1', { stem: 'a' }), overridePreviewKey('q1', { stem: 'a' }));
});

test('반영 대기 표 선지 제목(2~4개)을 덮어쓰고, 개수가 맞지 않으면 무시한다', () => {
  const labels = ['닮은 도형', '닮음조건', '\\overline{DC}의 길이'];
  const out = applyQuestionOverride(row, { blank_choice_labels: labels });
  assert.deepEqual(out.meta.blank_choice_labels, labels);
  assert.equal(row.meta.blank_choice_labels, undefined);
  assert.equal(applyQuestionOverride(row, { blank_choice_labels: ['하나'] }).meta.blank_choice_labels, undefined);
});

// 2016 고3 7월 나형 13~14번: 14번은 공통 그래프와 자기 그림(주머니)을 둘 다 가진다.
test('a set question with its own figure and a common figure slot needs a borrowed common figure', async () => {
  const { needsBorrowedCommonFigure, commonFigureDonor } = await import('../src/problem_bank/preview_overrides.js');
  const model = { set_type: 'independent_set', set_key: 'k', common_stem: '이차함수 f(x)에 대하여 답하시오.\n[그림]' };
  const own = { stem: '주머니 A와 B\n[그림]', meta: { set_model: model, figure_assets: [{ path: 'bag.png', figure_index: 1 }] } };
  assert.equal(needsBorrowedCommonFigure(own), true);
  // 본문에 그림 자리가 없는 문항(그림은 공통 그림의 사본), 공통 그림이 이미 있는 문항, 세트가 아닌 문항은 아니다.
  assert.equal(needsBorrowedCommonFigure({ ...own, stem: '수열의 합' }), false);
  assert.equal(needsBorrowedCommonFigure({ ...own, meta: { set_model: { ...model, common_figure_assets: [{ path: 'g.png' }] } } }), false);
  assert.equal(needsBorrowedCommonFigure({ stem: '[그림]', meta: {} }), false);

  const sibling = { stem: '수열의 합', meta: { figure_assets: [{ path: 'graph.png', figure_index: 1 }], figure_layout: { version: 1, items: [] } } };
  assert.deepEqual(commonFigureDonor([own, sibling]), { assets: sibling.meta.figure_assets, layout: sibling.meta.figure_layout });
  // 형제가 모두 자기 그림 자리를 가지면 공통 그림으로 쓸 그림이 없다.
  assert.equal(commonFigureDonor([own]), null);
});
