import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import {
  assignProblemItems,
  assignSolutionSections,
  electiveStartPageFromText,
  expectedNumbers,
  normalizeAnswer,
  normalizeProblemPage,
  normalizeSolutionPage,
  sectionFromLabel,
} from '../src/mock_exam/mock_pages.js';
import { buildPrompt } from '../src/problem_bank/extract_engines/vlm/prompt.js';

test('구간 이름과 정답 표기를 맞춘다', () => {
  assert.equal(sectionFromLabel('[선택: 확률과 통계]'), 'probstats');
  assert.equal(sectionFromLabel('■ [선택: 미적분]'), 'calculus');
  assert.equal(sectionFromLabel('기하'), 'geometry');
  assert.equal(sectionFromLabel('[공통: 수학Ⅰ·수학Ⅱ]'), 'common');
  assert.equal(sectionFromLabel('정답'), '');
  assert.deepEqual(normalizeAnswer('⑤'), { kind: 'objective', text: '⑤' });
  assert.deepEqual(normalizeAnswer('(3)'), { kind: 'objective', text: '③' });
  assert.deepEqual(normalizeAnswer(' 64 '), { kind: 'subjective', text: '64' });
  assert.equal(normalizeAnswer(''), null);
});

test('학년별 기대 번호: 고3 공통 22·선택 8, 고1·고2 30', () => {
  assert.equal(expectedNumbers(3, 'common').length, 22);
  assert.deepEqual(expectedNumbers(3, 'calculus'), [23, 24, 25, 26, 27, 28, 29, 30]);
  assert.equal(expectedNumbers(1, 'common').length, 30);
  assert.deepEqual(expectedNumbers(2, 'probstats'), []);
});

test('문제지: 공통은 첫 문제지에서만, 선택 문항은 지면 선택과목으로 간다', () => {
  const page = (number, title) => ({
    page: number <= 22 ? 1 : 9,
    result: normalizeProblemPage({
      page_title: title,
      items: [{ number, region: [100, 50, 400, 480] }],
    }),
  });
  const first = assignProblemItems({
    grade: 3,
    paperElective: 'probstats',
    pages: [page(1, '수학 영역'), page(23, '수학 영역(확률과 통계)')],
    takeCommon: true,
  });
  assert.deepEqual(first.map((i) => `${i.section}${i.number}`), ['common1', 'probstats23']);
  const second = assignProblemItems({
    grade: 3,
    paperElective: 'calculus',
    pages: [page(1, '수학 영역'), page(23, '수학 영역(미적분)')],
    takeCommon: false,
  });
  assert.deepEqual(second.map((i) => `${i.section}${i.number}`), ['calculus23']);
  const g1 = assignProblemItems({
    grade: 1,
    paperElective: '',
    pages: [page(25, '수학 영역')],
    takeCommon: true,
  });
  assert.deepEqual(g1.map((i) => `${i.section}${i.number}`), ['common25']);
});

test('문제지 판독: 좌표가 없거나 겹친 번호는 버린다', () => {
  const out = normalizeProblemPage({
    items: [
      { number: '3.', region: [10, 520, 300, 980] },
      { number: 3, region: [310, 520, 600, 980] },
      { number: 4, region: [1, 2, 3] },
      { number: 5, region: [[10, 20, 100, 200]] },
    ],
  });
  assert.deepEqual(out.items.map((i) => i.number), [3, 5]);
});

test('해설: 공통 정답 상자와 선택 정답 상자, 해설 시작점을 구간에 배정한다', () => {
  // 2024 수능 확통 해설 1쪽·12쪽 모양.
  const p1 = normalizeSolutionPage({
    answer_tables: [
      {
        label: '[공통: 수학Ⅰ·수학Ⅱ]',
        region: [60, 40, 200, 480],
        entries: [
          { number: 1, answer: '⑤' },
          { number: 16, answer: '7' },
        ],
      },
    ],
    blocks: [
      { number: 1, number_region: [300, 40, 320, 60], content_region: [300, 40, 600, 480] },
      { number: 3, number_region: [60, 520, 80, 540], content_region: [60, 520, 500, 980] },
    ],
  });
  const p12 = normalizeSolutionPage({
    answer_tables: [
      {
        label: '[선택: 확률과 통계]',
        region: [60, 40, 160, 480],
        entries: [
          { number: 23, answer: '⑤' },
          { number: 30, answer: '19' },
        ],
      },
    ],
    blocks: [
      { number: 23, number_region: [300, 40, 320, 60], content_region: [300, 40, 500, 480] },
      { number: 25, number_region: [100, 520, 120, 540], content_region: [100, 520, 400, 980] },
    ],
  });
  const { answers, solutions } = assignSolutionSections({
    grade: 3,
    paperElective: 'probstats',
    pages: [
      { page: 1, result: p1 },
      { page: 12, result: p12 },
    ],
  });
  assert.equal(answers.get('common|1').text, '⑤');
  assert.equal(answers.get('common|16').kind, 'subjective');
  assert.equal(answers.get('probstats|30').text, '19');
  assert.equal(solutions.get('common|3').page, 1);
  assert.equal(solutions.get('probstats|25').page, 12);
});

test('해설 한 권에 세 선택과목이 다 있으면 머리마다 구간이 바뀐다', () => {
  const block = (number, y, x = 40) => ({
    number,
    number_region: [y, x, y + 20, x + 20],
    content_region: [y, x, y + 200, x + 440],
  });
  const pages = [
    {
      page: 12,
      result: normalizeSolutionPage({
        section_headers: [{ label: '■ [선택: 확률과 통계]', region: [40, 40, 60, 480] }],
        blocks: [block(23, 100)],
      }),
    },
    {
      page: 14,
      result: normalizeSolutionPage({
        blocks: [block(30, 100)],
        section_headers: [{ label: '■ [선택: 미적분]', region: [400, 40, 420, 480] }],
      }),
    },
    {
      page: 15,
      result: normalizeSolutionPage({
        blocks: [block(23, 100), block(24, 600)],
      }),
    },
    {
      page: 17,
      result: normalizeSolutionPage({
        section_headers: [{ label: '기하', region: [40, 520, 60, 980] }],
        blocks: [block(30, 100), block(23, 100, 520)],
      }),
    },
  ];
  // 미적분 해설지라도 머리가 앞서므로 확통 해설이 확통에 들어간다.
  const { solutions } = assignSolutionSections({ grade: 3, paperElective: 'calculus', pages });
  assert.equal(solutions.get('probstats|23').page, 12);
  assert.equal(solutions.get('probstats|30').page, 14);
  assert.equal(solutions.get('calculus|23').page, 15);
  assert.equal(solutions.get('calculus|30').page, 17);
  assert.equal(solutions.get('geometry|23').page, 17);
});

test('고1·고2 해설은 머리와 상관없이 모두 공통이다', () => {
  const { answers } = assignSolutionSections({
    grade: 2,
    pages: [
      {
        page: 1,
        result: normalizeSolutionPage({
          answer_tables: [
            { label: '', region: [60, 40, 200, 480], entries: [{ number: 29, answer: '12' }] },
          ],
        }),
      },
    ],
  });
  assert.equal(answers.get('common|29').text, '12');
});

test('가형·나형: 시험지 한 부(1~30번)가 그 유형 구간 하나다', () => {
  assert.equal(expectedNumbers(3, 'ga').length, 30);
  assert.deepEqual(expectedNumbers(3, 'na').slice(0, 2), [1, 2]);
  assert.deepEqual(expectedNumbers(1, 'ga'), []);
  const page = (number) => ({
    page: number <= 15 ? 2 : 8,
    result: normalizeProblemPage({
      page_title: '수학 영역(가형)',
      items: [{ number, region: [100, 50, 400, 480] }],
    }),
  });
  // 가형이 첫 문제지여도 공통으로 가는 문항이 없고, 나형은 1번부터 다 받는다.
  const ga = assignProblemItems({ grade: 3, paperElective: 'ga', pages: [page(1), page(30)], takeCommon: true });
  assert.deepEqual(ga.map((i) => `${i.section}${i.number}`), ['ga1', 'ga30']);
  const na = assignProblemItems({ grade: 3, paperElective: 'na', pages: [page(1), page(22)], takeCommon: false });
  assert.deepEqual(na.map((i) => `${i.section}${i.number}`), ['na1', 'na22']);

  // 해설지: 번호나 머리와 상관없이 그 유형으로 간다.
  const { answers, solutions } = assignSolutionSections({
    grade: 3,
    paperElective: 'na',
    pages: [
      {
        page: 1,
        result: normalizeSolutionPage({
          answer_tables: [
            {
              label: '',
              region: [60, 40, 200, 480],
              entries: [{ number: 3, answer: '②' }, { number: 30, answer: '16' }],
            },
          ],
          section_headers: [{ label: '확률과 통계', region: [210, 40, 230, 480] }],
          blocks: [
            { number: 3, number_region: [240, 40, 255, 60], content_region: [240, 40, 400, 480] },
            { number: 25, number_region: [410, 40, 425, 60], content_region: [410, 40, 600, 480] },
          ],
        }),
      },
    ],
  });
  assert.deepEqual([...answers.keys()], ['na|3', 'na|30']);
  assert.deepEqual([...solutions.keys()], ['na|3', 'na|25']);
  assert.equal(electiveStartPageFromText(['가형 해설', '나형 정답'], 'ga'), null);
});

test('해설 텍스트에서 선택과목 시작 쪽을 찾는다', () => {
  const texts = ['■ [공통: 수학Ⅰ·수학Ⅱ]', '...', '■ [선택: 확률과 통계]\n23. 출제의도'];
  assert.equal(electiveStartPageFromText(texts, 'probstats'), 3);
  assert.equal(electiveStartPageFromText(texts, 'geometry'), null);
  assert.equal(electiveStartPageFromText(['1쪽', '[미적분]\n23.'], 'calculus'), 2);
  assert.equal(electiveStartPageFromText(['1쪽', '확률과 통계 해설\n23.'], 'probstats'), 2);
});

test('3단 해설 지면에서 1단 중간이 기하로 바뀔 때 2단 위쪽 기하 26~28번도 기하로 들어간다', () => {
  const p5 = normalizeSolutionPage({
    section_headers: [{ label: '[기하]', region: [600, 104, 620, 200] }],
    blocks: [
      { number: 30, number_region: [200, 104, 210, 119], content_region: [200, 104, 580, 350] },
      { number: 23, number_region: [693, 104, 703, 119], content_region: [693, 104, 740, 350] },
      { number: 26, number_region: [292, 372, 302, 387], content_region: [292, 372, 700, 620] },
      { number: 29, number_region: [773, 372, 783, 387], content_region: [773, 372, 950, 620] },
      { number: 30, number_region: [497, 641, 507, 656], content_region: [497, 641, 900, 900] },
    ],
  });
  const p4 = normalizeSolutionPage({
    section_headers: [{ label: '[미적분]', region: [450, 104, 470, 200] }],
    blocks: [
      { number: 23, number_region: [498, 104, 508, 120], content_region: [498, 104, 550, 350] },
    ],
  });
  const { solutions } = assignSolutionSections({
    grade: 3,
    paperElective: 'calculus',
    pages: [
      { page: 4, result: p4 },
      { page: 5, result: p5 },
    ],
  });
  // p.5 1단 상단은 미적분 30번, 1단 하단 [기하] 뒤와 2단 상단(y=292)·하단·3단은 모두 기하에 배정된다.
  assert.equal(solutions.get('calculus|30')?.page, 5);
  assert.equal(solutions.get('geometry|23')?.page, 5);
  assert.equal(solutions.get('geometry|26')?.page, 5);
  assert.equal(solutions.get('geometry|29')?.page, 5);
  assert.equal(solutions.get('geometry|30')?.page, 5);
});

test('문제은행 추출 프롬프트에 모의고사 규칙이 실린다', () => {
  const prompt = buildPrompt({
    mockScope: { exam_id: 'e', section: 'common', raw_page_from: 1, raw_page_to: 2 },
    expectedQuestionNumbers: ['1', '2'],
  });
  assert.match(prompt, /모의고사 문제지 추출 범위/);
  assert.doesNotMatch(prompt, /교재 소단원 추출 범위/);
});

// 2022 고3 3월: 4쪽에 [미적분] 23~30 과 [기하] 23 이 함께 있는데 AI 가 머리를 잘못 읽어
// 미적분 해설이 기하로 붙었다. 번호 흐름으로 바로잡는다.
function marchElectivePages(page4Headers) {
  const block = (number, y, x = 104) => ({
    number,
    number_region: [y, x, y + 9, x + 15],
    content_region: [y, x, y + 50, x + 250],
  });
  return [
    {
      page: 3,
      result: normalizeSolutionPage({
        section_headers: [{ label: '[확률과 통계]', region: [150, 372, 160, 626] }],
        blocks: [block(22, 249), block(23, 188, 372), block(27, 578, 372), block(30, 613, 641)],
      }),
    },
    {
      page: 4,
      result: normalizeSolutionPage({
        section_headers: page4Headers,
        blocks: [block(23, 187), block(27, 748), block(28, 148, 372), block(30, 253, 641), block(23, 800, 641)],
      }),
    },
    { page: 5, result: normalizeSolutionPage({ blocks: [block(24, 60), block(30, 400, 641)] }) },
  ];
}

test('과목 머리를 못 읽어도 번호가 다시 시작하면 다음 과목으로 넘어간다', () => {
  for (const paperElective of ['probstats', 'calculus', 'geometry']) {
    const { solutions } = assignSolutionSections({ grade: 3, paperElective, pages: marchElectivePages([]) });
    assert.equal(solutions.get('probstats|23').page, 3);
    assert.deepEqual(solutions.get('calculus|23').numberRegion.slice(0, 2), [187, 104]);
    assert.equal(solutions.get('calculus|30').page, 4);
    assert.deepEqual(solutions.get('geometry|23').numberRegion.slice(0, 2), [800, 641]);
    assert.equal(solutions.get('geometry|30').page, 5);
  }
});

test('미적분 머리를 기하로 잘못 읽어도 미적분 해설이 기하로 붙지 않는다', () => {
  const { solutions } = assignSolutionSections({
    grade: 3,
    paperElective: 'geometry',
    pages: marchElectivePages([{ label: '[기하]', region: [150, 104, 160, 358] }]),
  });
  assert.deepEqual(solutions.get('calculus|23').numberRegion.slice(0, 2), [187, 104]);
  assert.equal(solutions.get('calculus|28').page, 4);
  assert.deepEqual(solutions.get('geometry|23').numberRegion.slice(0, 2), [800, 641]);
  assert.equal(solutions.get('geometry|24').page, 5);
});

test('같은 자리의 번호를 두 번 읽은 것은 다음 과목으로 넘기지 않는다', () => {
  const block = (number, y, x = 104) => ({
    number,
    number_region: [y, x, y + 9, x + 15],
    content_region: [y, x, y + 50, x + 250],
  });
  const { solutions } = assignSolutionSections({
    grade: 3,
    paperElective: 'probstats',
    pages: [
      {
        page: 3,
        result: normalizeSolutionPage({
          section_headers: [{ label: '[확률과 통계]', region: [150, 104, 160, 358] }],
          blocks: [block(23, 188), block(24, 300), block(23, 190)],
        }),
      },
    ],
  });
  assert.equal(solutions.has('calculus|23'), false);
});

test('한 쪽에 과목 머리가 둘이면 글자 층 머리를 차례대로 각 과목의 23번 위에 놓는다', async () => {
  const { ensureElectiveHeadersFromText } = await import('../src/mock_exam/mock_pages.js');
  const pages = marchElectivePages([]);
  const added = ensureElectiveHeadersFromText(pages[1], '[미적분]\n23. [출제의도] ...\n[기하]\n23. [출제의도] ...');
  assert.deepEqual(added.map((a) => [a.elective, a.region[1]]), [['calculus', 104], ['geometry', 641]]);
  // 머리만으로도(번호 흐름 보정 없이) 미적분·기하가 제자리에 들어간다.
  ensureElectiveHeadersFromText(pages[0], '[확률과 통계]\n23. ...');
  const { solutions } = assignSolutionSections({ grade: 3, paperElective: 'probstats', pages });
  assert.deepEqual(solutions.get('calculus|23').numberRegion.slice(0, 2), [187, 104]);
  assert.deepEqual(solutions.get('geometry|23').numberRegion.slice(0, 2), [800, 641]);
  assert.equal(solutions.get('geometry|30').page, 5);
  // 머리가 하나뿐인 쪽은 그 23번 위에 놓는다.
  const single = marchElectivePages([]);
  const one = ensureElectiveHeadersFromText(single[0], '[확률과 통계]');
  assert.deepEqual(one.map((a) => [a.elective, a.region[1]]), [['probstats', 372]]);
});
