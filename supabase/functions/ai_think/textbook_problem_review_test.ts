import { assert, assertEquals } from 'jsr:@std/assert@1';
import {
  cleanSolutionTranscribedText,
  combineStem,
  commonStemFix,
  compareFigureImages,
  sourceCorrectionInput,
  solutionCorrectionInput,
  effectiveSolution,
  figureMarkerCount,
  figureReviewVerdict,
  figureSizeRatioOk,
  foldCommonStemIntoStem,
  isCorruptedCommonStem,
  isDataFixableSymptom,
  isFalseBlankComplaint,
  isFillInBlankProblem,
  isLogicRecheckTarget,
  isMathResolveTarget,
  isReviewTodo,
  itemHasFigures,
  normalizeIssueKind,
  normalizeProposedChoices,
  parseReviewImages,
  sameOwnerReviewedIssue,
  solutionDetailParts,
  figureComparison,
  formulaPairParts,
  equalityParts,
  changesFigureLabel,
  pbQuestionFiguresAreChoicesOnly,
  pbQuestionHasFigures,
  pbQuestionHasImageChoices,
  sanitizeProblemMarkup,
  SOLUTION_CARD_ERROR_TITLE,
  solutionCardErrorOf,
  solutionCardFailureChecks,
  solutionFigureVerdict,
  solutionLinesToParagraphs,
  stripCommonStem,
  stripGuidedSolution,
  stripScoreMarks,
  withoutDependentSetCommonStem,
} from './textbook_problem_review.ts';

const CROP = '0f6a2c1e-7b3d-4e8f-9a1b-2c3d4e5f6a7b';

Deno.test('조각 표식 치환을 막고 기존 연산자와 글꼴 지정은 보존한다', () => {
  const text = '조각 중 ○, ☆, ◎가 있다. 단, ◎가 그려진 조각은 같다.';
  assert(changesFigureLabel(text, text.replace('☆','\\star').replaceAll('◎','\\odot')));
  assert(changesFigureLabel(text, '조건. ' + text.replace('☆','⋆')));
  assert(changesFigureLabel('☆, ⋆가 있다.', '⋆, ☆가 있다.'));
  assert(!changesFigureLabel(text, text.replace('☆','$\\text{☆}$').replaceAll('◎','$\\text{◎}$')));
  assert(!changesFigureLabel('☆ 모양과 a \\star b', '☆ 모양과 a \\star b = c'));
  assert(!changesFigureLabel('a \\odot b', 'a \\odot b = c'));
  assert(!changesFigureLabel('☆가 하나 있다', '전혀 다른 수식 a \\star b'));
});

Deno.test('항과 획이 있는 실측 확대본은 좌표를 검증하고 한쪽에 빠진 기호도 나타낸다', () => {
  const side = {width:100,height:50,rows:[{boxes:[[10,10,22,16],[66,11,78,17]],jpeg:'AQID'}]};
  const empty = {...side,rows:[]};
  assertEquals(equalityParts(CROP,'해설',{original:side,student:empty}).filter((p)=>p.type==='image').length,1);
  for (const boxes of [[[90,2,120,6]],[[10,12,20,17],[5,10,13,18]]]) {
    assertEquals(equalityParts(CROP,'문항',{original:side,student:{...side,rows:[{boxes,jpeg:'AQID'}]}}),[]);
  }
});

Deno.test('원본과 학생 확대본을 모두 받은 경우만 두 자료를 짝지어 보낸다', () => {
  const a = ['AQID', 'BAUG'];
  const b = ['BwgJ', 'CgsM'];
  assertEquals(formulaPairParts(CROP, '문항', a, []).length, 0);
  assertEquals(formulaPairParts(CROP, '문항', a, ['bad:', 'CgsM']).length, 0);
  const images = formulaPairParts(CROP, '문항', a, b).filter((x) => x.type === 'image');
  assertEquals(images.map((x) => x.url.split(',')[1]), [...a, ...b]);
});

Deno.test('같은 원본에 대해 실측된 가운데와 왼쪽 배치를 구분한다', () => {
  const [center] = figureComparison([[1,128,691,219,781]]);
  const [fixed] = figureComparison([[1,128,691,128,691]]);
  assertEquals(center.original.left_share_of_free_space, 293);
  assertEquals(center.student.left_share_of_free_space, 500);
  assertEquals(fixed.student, fixed.original);
  assertEquals(figureComparison([[1,10,200,300,1200],[2,0,900,10,600],[2,0,900,15,620]]), []);
});

Deno.test('같은 카드·같은 지적만 기존 운영자 판정에 대응한다', () => {
  const current = { card_signature: 'a'.repeat(64), issue_title: '조건', issue_detail: '세 번째 경우',
    original_compared: true, checked_answer_solution: true, solution_ok: false };
  const previous = { ...current, owner_review: { card_signature: current.card_signature, fields: ['solution_ok'] } };
  assert(sameOwnerReviewedIssue(previous, current));
  for (const changed of [{ card_signature: 'b'.repeat(64) }, { issue_detail: '다른 식' }, { answer_ok: false },
    { checked_answer_solution: false }, { issue_title: null }]) {
    assert(!sameOwnerReviewedIssue(previous, { ...current, ...changed }));
  }
});

Deno.test('확대본의 출처·문항·읽는 순서를 유지하고 잘못된 묶음은 제외한다', () => {
  const parts = solutionDetailParts(CROP, '원본 해설', ['AQID','BAUG']);
  assertEquals(parts.length, 4);
  assert(parts[0].type === 'text' && parts[0].text.includes(CROP) && parts[0].text.includes('원본 해설') && parts[0].text.includes('1/2'));
  assert(parts[3].type === 'image' && parts[3].url.endsWith('BAUG'));
  for (const invalid of [null, ['AQID','bad:'], Array(7).fill('AQID')]) {
    assertEquals(solutionDetailParts(CROP, '카드', invalid), []);
  }
});

Deno.test('종속형 세트는 공통 발문을 따로 넘기지 않고, 공통 지시문 제안은 본문 앞에 붙인다', () => {
  const dep = withoutDependentSetCommonStem({ set_type: 'dependent_set', common_stem: '다음을 읽고, 물음에 답하여라.', stem: '1) 표를 채워라.' });
  assertEquals(dep.common_stem, '');
  const ind = withoutDependentSetCommonStem({ set_type: 'independent_set', common_stem: '다음 수의 약수를 구하여라.', stem: '7' });
  assertEquals(ind.common_stem, '다음 수의 약수를 구하여라.');
  assertEquals(foldCommonStemIntoStem('다음을 읽고, 물음에 답하여라.', '1) 표를 채워라.'), '다음을 읽고, 물음에 답하여라.\n[문단]\n1) 표를 채워라.');
  const already = '다음을 읽고, 물음에 답하여라.\n[문단]\n1) 표를 채워라.';
  assertEquals(foldCommonStemIntoStem('다음을 읽고, 물음에 답하여라.', already), already);
});

Deno.test("'해' 빈칸 풀이 안내와 그것만 감싼 상자를 본문에서 빼고 뒤 소문항은 남긴다", () => {
  const stem = [
    '다음을 읽고, 물음에 답하여라.', '[문단]', '[박스시작]', '포도를 x\\text{ kg} 산다.', '[박스끝]', '[문단]',
    '2) 5\\text{ kg} 살 때 금액을 구하여라.', '[문단]', '[박스시작]', '해 y=box{~~}에 x=5를 대입하면', '[문단]',
    'y=box{~~}\\times 5', '[문단]', '3) 6000원일 때 몇 kg 산 것인지 구하여라.', '[문단]',
    '해 y=box{~~}에 y=6000을 대입하면', '[박스끝]',
  ].join('\n');
  assertEquals(
    stripGuidedSolution(stem),
    [
      '다음을 읽고, 물음에 답하여라.', '[문단]', '[박스시작]', '포도를 x\\text{ kg} 산다.', '[박스끝]', '[문단]',
      '2) 5\\text{ kg} 살 때 금액을 구하여라.', '[문단]', '3) 6000원일 때 몇 kg 산 것인지 구하여라.',
    ].join('\n'),
  );
  const unboxed = '1) 관계식을 구하여라.\n[문단]\n해 y=ax 꼴이다.\n[문단]\n[소문항2]\n2) 거리를 구하여라.';
  assertEquals(stripGuidedSolution(unboxed), '1) 관계식을 구하여라.\n[문단]\n[소문항2]\n2) 거리를 구하여라.');
  const inline = '\\overline{AB}=□\\,\\overline{NM}[문단][박스시작]\n해 점 N은 중점이므로 □배이다.[문단]\\therefore □\n[박스끝]';
  assertEquals(stripGuidedSolution(inline), '\\overline{AB}=□\\,\\overline{NM}');
  const plain = '해 뜨는 시각을 x라 할 때\n[문단]\n[박스시작]\n해마다 1분씩 늦어진다.\n[박스끝]';
  assertEquals(stripGuidedSolution(plain), plain);
  assertEquals(stripGuidedSolution(plain, { afterCommonStem: true }), plain);
  const setItem = '[그림]\n[문단]\n해 $l\\parallel m$이므로 $box{~~}$의 크기는 같다.\n[문단]\n$\\therefore \\angle x=box{~~}^{\\circ}$';
  assertEquals(stripGuidedSolution(setItem), setItem);
  assertEquals(stripGuidedSolution(setItem, { afterCommonStem: true }), '[그림]');
  const boxedSetItem = '[그림][문단][박스시작]해 엇각이므로 $\\angle x=□^{\\circ}$[박스끝]';
  assertEquals(stripGuidedSolution(boxedSetItem, { afterCommonStem: true }), '[그림]');
});

Deno.test('해설 크롭 base64 와 V2 서명 URL 만 받는다 (잘못된 키·형식은 버린다)', () => {
  const m = parseReviewImages({
    [CROP]: { solution_image_base64: 'iVBORw0KGgo=', solution_image_mime: 'image/png', v2_problem_url: 'https://x.supabase.co/a.png' },
    'not-a-uuid': { solution_image_base64: 'AAAA' },
    '1f6a2c1e-7b3d-4e8f-9a1b-2c3d4e5f6a7b': { solution_image_base64: 'not base64!!', v2_problem_url: 'http://insecure/a.png' },
  });
  assertEquals(m.size, 2);
  const a = m.get(CROP)!;
  assert(a.solutionImageDataUrl!.startsWith('data:image/png;base64,iVBOR'));
  assertEquals(a.v2ProblemUrl, 'https://x.supabase.co/a.png');
  const b = m.get('1f6a2c1e-7b3d-4e8f-9a1b-2c3d4e5f6a7b')!;
  assertEquals(b.solutionImageDataUrl, null);
  assertEquals(b.v2ProblemUrl, null);
  assertEquals(b.originalImageDataUrl, null);
});

Deno.test('정답 대조 단계에는 그림 문항의 이미지만 보낸다 (원본 우선, 없으면 V2)', () => {
  const B = '1f6a2c1e-7b3d-4e8f-9a1b-2c3d4e5f6a7b';
  const C = '2f6a2c1e-7b3d-4e8f-9a1b-2c3d4e5f6a7b';
  const D = '3f6a2c1e-7b3d-4e8f-9a1b-2c3d4e5f6a7b';
  const images = parseReviewImages({
    [CROP]: { original_image_base64: 'iVBORw0KGgo=', v2_problem_url: 'https://x.supabase.co/a.png' },
    [B]: { v2_problem_url: 'https://x.supabase.co/b.png' },
    [C]: { original_image_base64: 'iVBORw0KGgo=', v2_problem_url: 'https://x.supabase.co/c.png' },
  });
  const out = compareFigureImages(
    [
      { crop_id: CROP, problem_number: '2', stem: '넓이는?\n[문단]\n[그림]' },
      { crop_id: B, problem_number: '3', stem: '값은?', pb_figure_assets: [{ figure_index: 1 }] },
      { crop_id: C, problem_number: '4', stem: '$x+1=3$ 의 해는?' },
      { crop_id: D, problem_number: '5', stem: '길이는?\n[그림]' },
    ],
    images,
  );
  assertEquals(out.map((x) => [x.cropId, x.problemNumber, x.kind]), [[CROP, '2', 'original'], [B, '3', 'v2']]);
  assert(out[0].url.startsWith('data:image/png;base64,'));
  assertEquals(out[1].url, 'https://x.supabase.co/b.png');
});

Deno.test('교재 원본 이미지는 앱이 보낸 base64 와 픽셀 크기·쪽 좌표를 함께 받는다', () => {
  const m = parseReviewImages({
    [CROP]: {
      original_image_base64: 'iVBORw0KGgo=',
      original_width_px: 1100,
      original_height_px: 420,
      original_region_1k: [100, 40, 300, 520],
      original_raw_page: 12,
      set_header_image_base64: 'iVBORw0KGgo=',
    },
  });
  const a = m.get(CROP)!;
  assert(a.originalImageDataUrl!.startsWith('data:image/png;base64,'));
  assertEquals(a.originalSize, { width: 1100, height: 420 });
  assertEquals(a.originalRegion1k, [100, 40, 300, 520]);
  assertEquals(a.originalRawPage, 12);
  assert(a.setHeaderImageDataUrl!.startsWith('data:image/png;base64,'));
  assertEquals(a.solutionImageDataUrl, null);
});

Deno.test('그림 마커 수와 그림 크기 비율 허용 범위', () => {
  assertEquals(figureMarkerCount('다음 그림에서[그림] x 는? [[PB_FIG_3]] [도형]'), 3);
  assertEquals(figureMarkerCount('그림 없음'), 0);
  assert(figureSizeRatioOk(null));
  // 사양 5-4: 원본 대비 ±30% 안이면 통과
  assert(figureSizeRatioOk(1.3));
  assert(figureSizeRatioOk(0.7));
  assert(figureSizeRatioOk(1.12));
  assert(figureSizeRatioOk(0.88));
  assert(!figureSizeRatioOk(1.35));
  assert(!figureSizeRatioOk(0.65));
  assert(!figureSizeRatioOk(2));
});

Deno.test('해설 그림은 원본 해설과 대조해 크기 ±30%·위치가 맞을 때만 통과다', () => {
  const v = (o: Partial<Parameters<typeof solutionFigureVerdict>[0]>) =>
    solutionFigureVerdict({ hasSolutionFigures: true, compared: true, positionOk: true, sizeRatio: 1, ...o });
  assert(v({ hasSolutionFigures: false, compared: false }).ok);
  assert(v({}).ok);
  assert(!v({ compared: false }).ok);
  assert(!v({ sizeRatio: null }).ok);
  assert(v({ sizeRatio: 1.2 }).ok);
  assert(!v({ sizeRatio: 1.4 }).ok);
  assert(!v({ positionOk: false }).ok);
});

Deno.test('세트 문항은 공통 지시문과 개별 문항을 합쳐 읽는다', () => {
  assertEquals(combineStem('다음 수의 약수를 모두 구하여라.', '7'), '[공통 지시문] 다음 수의 약수를 모두 구하여라.\n[문항] 7');
  assertEquals(combineStem('', 'x+1=2'), 'x+1=2');
  assertEquals(combineStem('A', 'A 그리고 B'), 'A 그리고 B');
});

Deno.test('공통 발문이 개별 발문에 중복되면 공통 부분을 뗀 본문을 제안한다', () => {
  const common = '다음 수의 약수를 모두 구하고, 소수인지 합성수인지 ([공백:2]) 안에 써넣어라.';
  assertEquals(
    stripCommonStem(common, '다음 수의 약수를 모두 구하고, 소수인지 합성수인지 ([공백:2]) 안에 써넣어라.\n[문단]\n9\n약수: box(~~)'),
    '9\n약수: box(~~)',
  );
  // 공백·[문단] 차이는 무시한다
  assertEquals(stripCommonStem('다음을 구하여라.', '다음을  구하여라.[문단]7'), '7');
  // 중복이 없으면 null
  assertEquals(stripCommonStem(common, '9\n약수: box(~~)'), null);
  assertEquals(stripCommonStem('', '9'), null);
  // 떼어내면 본문이 비는 경우는 건드리지 않는다
  assertEquals(stripCommonStem('다음을 구하여라.', '다음을 구하여라.'), null);
  // 앞머리가 아니어도 정확히 같은 문자열이면 제거한다
  assertEquals(stripCommonStem('다음을 구하여라.', '[문단]7\n다음을 구하여라.'), '7');
});

Deno.test('공통 발문에 개별 본문까지 통째로 들어 있으면 공통 발문은 지시문만, 개별 발문은 나머지만 남긴다', () => {
  const full = '다음 수의 약수를 모두 구하고, 소수인지 합성수인지 ([공백:2]) 안에 써넣어라.\n[문단]\n9\n약수: box(~~)';
  // common_stem == stem
  assertEquals(commonStemFix(full, full), {
    stem: '9\n약수: box(~~)',
    commonStem: '다음 수의 약수를 모두 구하고, 소수인지 합성수인지 ([공백:2]) 안에 써넣어라.',
  });
  // 지시문만 중복이면 공통 발문은 그대로
  assertEquals(commonStemFix('다음을 구하여라.', '다음을 구하여라.[문단]7'), { stem: '7', commonStem: null });
  // [문단] 없이 한 줄로 붙은 경우
  assertEquals(commonStemFix('다음 수를 소인수분해하여라. 48', '다음 수를 소인수분해하여라. 48'), {
    stem: '48',
    commonStem: '다음 수를 소인수분해하여라.',
  });
  assertEquals(commonStemFix('다음 수를 소인수분해하여라.', '48'), null);
  // 조건 상자처럼 여러 문단으로 된 정당한 공통 발문은 건드리지 않는다
  assertEquals(commonStemFix('다음 물음에 답하여라.[문단][박스시작]a>0[박스끝]', '12'), null);
  // 공통 발문이 다른 문항(9번)의 본문을 담고 있으면 이 문항(12번)에서는 판단하지 않는다
  assertEquals(commonStemFix(full, '다음 수의 약수를 모두 구하고, 소수인지 합성수인지 ([공백:2]) 안에 써넣어라.\n[문단]\n12\n약수: box(~~)'), null);
  // 첫 문단이 지시문이 아니라 숫자·식('36=2^2×3^2')이고 두 번째 문단이 지시문이면 숫자·식으로 줄이지 않고 지시문을 살린다
  const tableStem = '다음 표의 빈칸에 알맞은 수를 써넣어라.\n[문단]15=3\\times5[표시작]×|1[표끝]';
  assertEquals(commonStemFix(`36=2^{2}\\times3^{2}\n[문단]\n${tableStem}`, tableStem), {
    stem: '15=3\\times5[표시작]×|1[표끝]',
    commonStem: '다음 표의 빈칸에 알맞은 수를 써넣어라.',
  });
  // 이미 잘못 줄어든 공통 발문('36=2^2×3^2'만 남은 상태)인데 개별 발문 첫 문단에 실제 공통 지시문이 남아 있으면 지시문을 복구한다
  assertEquals(commonStemFix('36=2^{2}\\times3^{2}', tableStem), {
    stem: '15=3\\times5[표시작]×|1[표끝]',
    commonStem: '다음 표의 빈칸에 알맞은 수를 써넣어라.',
  });
  assertEquals(commonStemFix('36', '36\n480'), null);
  assert(isCorruptedCommonStem('36'));
  assert(isCorruptedCommonStem('36=2^{2}\\times3^{2}'));
  assert(!isCorruptedCommonStem('다음 수의 약수의 개수를 구하여라.'));
  assert(!isCorruptedCommonStem(''));
});

Deno.test('원본 해설 전사 정리: [해설] 머리말과 문항번호·답/정답 줄 이중 추출을 제거한다', () => {
  assertEquals(
    cleanSolutionTranscribedText('16 답 $\\times$\n$\\boxed{2}$는 소수이지만, 나머지 짝수는 합성수이다.', '16', '$\\times$'),
    '$\\boxed{2}$는 소수이지만, 나머지 짝수는 합성수이다.',
  );
  assertEquals(
    cleanSolutionTranscribedText('[정답] ③\n[해설]\n$2^3=8$이므로 답은 ③이다.', '05', '③'),
    '$2^3=8$이므로 답은 ③이다.',
  );
  assertEquals(
    cleanSolutionTranscribedText('[해설] 16 답 × [문단] [해설] 2는 소수이다.', '16', '×'),
    '2는 소수이다.',
  );
  assertEquals(
    cleanSolutionTranscribedText('16 답 $\\times$', '16', '$\\times$'),
    '',
  );
});

Deno.test('그림 문항 판별: 그림 자산·[그림] 마커·AI figure 판정이 있으면 무조건 그림 문항으로 분류한다', () => {
  assert(itemHasFigures({ pb_figure_assets: [{ figure_index: 1, path: 'a.png' }], stem: 'x' }));
  assert(itemHasFigures({ pb_figure_assets: [], stem: '다음 그림에서[그림]' }));
  assert(itemHasFigures({ pb_figure_assets: [], stem: 'x' }, { issue_kind: 'figure' }));
  assert(!itemHasFigures({ pb_figure_assets: [], stem: '그림 없는 문항' }, { issue_kind: 'none', figure_ok: true }));
});

Deno.test('문제은행 문항 그림 유무: 표만 있는 문항은 그림 문항이 아니다', () => {
  const table = '다음 표를 완성하여라.[표시작]\\begin{tabular}{|c|c|}\\hline x & y \\\\ \\hline\\end{tabular}[표끝]';
  assert(!pbQuestionHasFigures({ stem: table, meta: { figure_assets: [] } }));
  assert(!pbQuestionHasFigures({ stem: table, meta: null }));
  assert(pbQuestionHasFigures({ stem: 'x', meta: { figure_assets: [{ figure_index: 1, path: 'a.png' }] } }));
  assert(pbQuestionHasFigures({ stem: '오른쪽 그림에서[그림]', meta: {} }));
  assert(pbQuestionHasFigures({ stem: 'x', meta: { common_stem: '다음 그림을 보고[그림]' } }));
});

Deno.test('빈칸형 문항 판별 및 빈칸 오판 필터링: 발문·수식의 □ 빈칸은 정상으로 보고 실제 마크업 노출만 오류로 남긴다', () => {
  assert(isFillInBlankProblem('', '90을 소인수분해 하는 과정이다. □ 안에 알맞은 수를 써넣어라.\n[그림]\n$\\Rightarrow 90 = 2 \\times \\square \\times 5$'));
  assert(isFillInBlankProblem('다음 표의 빈칸에 알맞은 수를 써넣어라.', '15=3\\times5'));
  assert(!isFillInBlankProblem('', '다음 수를 소인수분해하여라. 90'));

  assert(
    isFalseBlankComplaint(
      true,
      '도형 외에 용도가 불명확한 빈칸이 추가됨',
      '결론 식 위에 단독 빈칸이 하나 더 보입니다. 아래 수형도 안에는 실제 답을 쓰는 빈칸 두 개가 따로 있어, 학생은 위쪽 빈칸에 무엇을 써야 하는지 알 수 없습니다.',
    ),
  );
  // 실제 [[공백:1]] 마크업 글자 노출은 진짜 오류다
  assert(!isFalseBlankComplaint(true, '마크업 노출', '화면에 [[공백:1]] 글자가 그대로 보입니다.'));
});

Deno.test('재검수 대상: 미검수·풀이 없음·해설 미전사(시도 전)만, 승인·전사 시도 후는 제외', () => {
  assert(isReviewTodo({ math_status: 'pending' }, false));
  assert(isReviewTodo({ math_status: 'clean', ai_solution: null }, false));
  assert(isReviewTodo({ math_status: 'clean', ai_solution: 'x', has_solution_ref: true, solution_transcribed: null }, false));
  assert(!isReviewTodo({ math_status: 'clean', ai_solution: 'x', has_solution_ref: true, solution_transcribed: '해설' }, false));
  assert(!isReviewTodo({ math_status: 'approved', ai_solution: 'x', has_solution_ref: true, solution_transcribed: null }, false));
  assert(!isReviewTodo({
    math_status: 'issue', ai_solution: 'x', has_solution_ref: true, solution_transcribed: null,
    quality_checks: { solution_vision: { found: false } },
  }, false));
  assert(!isReviewTodo({ math_status: 'clean', ai_solution: 'x', has_solution_ref: false }, false));
  assert(isReviewTodo({ math_status: 'approved', ai_solution: 'x' }, true));
});

Deno.test('수학만 다시 풀 대상은 수학 오류 문항뿐이다', () => {
  assert(isMathResolveTarget({ math_status: 'issue', ai_solution: 'x' }));
  assert(!isMathResolveTarget({ math_status: 'approved' }));
  assert(!isMathResolveTarget({ math_status: 'clean' }));
  assert(!isMathResolveTarget({ math_status: 'pending' }));
  assert(!isMathResolveTarget({}));
});

Deno.test('해설 논리 오류 재확인 대상: 마지막 풀이 뒤에 본문·선지·공통 발문이 바뀐 문항만', () => {
  const logic = { math_status: 'clean', findings: [{ error_type: 'solution_logic', proposal: null }] };
  const staged = (at: string, fields: string[]) => ({
    analyzed_at: '2026-11-23T12:00:00+00:00',
    staged_changes: { notes: [{ at, fields, note: '원본 대조 수정안' }] },
  });
  // 2024 고3 10월 공통 20: 풀이 뒤에 본문(적분 아래끝)이 고쳐졌다. 정답 축은 정답 수정안으로 통과가 돼 있다.
  assert(isLogicRecheckTarget(logic, staged('2026-11-23T12:39:06.994077+00:00', ['stem'])));
  assert(isLogicRecheckTarget(logic, staged('2026-11-23T12:39:06+00:00', ['figure_layout', 'choices'])));
  assert(isLogicRecheckTarget({ ...logic, math_status: 'issue' }, staged('2026-11-23T12:39:06+00:00', ['common_stem'])));
  // 고친 본문으로 이미 다시 풀었으면 되풀이하지 않는다.
  assert(!isLogicRecheckTarget(logic, staged('2026-11-23T11:00:00+00:00', ['stem'])));
  // 본문이 아닌 값(정답·그림 크기)만 바뀐 문항, 반영 대기가 없는 문항
  assert(!isLogicRecheckTarget(logic, staged('2026-11-23T12:39:06+00:00', ['answer', 'figure_layout'])));
  assert(!isLogicRecheckTarget(logic, { analyzed_at: '2026-11-23T12:00:00+00:00', staged_changes: {} }));
  assert(!isLogicRecheckTarget(logic, null));
  // 해설 논리 오류가 없거나 교정 의견뿐인 문항, 승인된 문항
  const after = staged('2026-11-23T12:39:06+00:00', ['stem']);
  assert(!isLogicRecheckTarget({ math_status: 'clean', findings: [] }, after));
  assert(!isLogicRecheckTarget({
    math_status: 'clean',
    findings: [{ error_type: 'solution_logic', proposal: { target: 'correction_note' } }],
  }, after));
  assert(!isLogicRecheckTarget({ ...logic, math_status: 'approved' }, after));
});

Deno.test('정답 대조 해설: 직접 고친 해설 → 이번 Vision 전사 → 저장된 Vision 전사', () => {
  const vision = { found: true, solution_transcribed: ' 새 전사 ', solution_answer: ' ③ ' };
  // 직접 고친 해설은 이번 전사보다 우선한다
  assertEquals(
    effectiveSolution({ solution_source: 'manual', solution_transcribed: '직접', solution_answer: '②' }, vision),
    { text: '직접', answer: '②' },
  );
  assertEquals(effectiveSolution({ solution_source: 'textbook_vision', solution_transcribed: '옛 전사' }, vision), {
    text: '새 전사',
    answer: '③',
  });
  // 이번에 해설 이미지를 안 보냈거나 못 읽었으면 저장된 전사로 3자 대조한다
  const stored = { solution_source: 'textbook_vision', solution_transcribed: '옛 전사', solution_answer: '$\\times$' };
  assertEquals(effectiveSolution(stored, undefined), { text: '옛 전사', answer: '$\\times$' });
  assertEquals(effectiveSolution(stored, { found: false, solution_transcribed: '' }), { text: '옛 전사', answer: '$\\times$' });
  assertEquals(effectiveSolution({ solution_source: 'textbook_vision', solution_transcribed: '답 없음', solution_answer: ' ' }, undefined), {
    text: '답 없음',
    answer: null,
  });
  assertEquals(effectiveSolution({}, undefined), null);
  assertEquals(effectiveSolution({ solution_source: 'manual', solution_transcribed: '  ' }, undefined), null);
});

Deno.test('이상 원인 분류: 이상이 없으면 none, 모르는 값은 data 로 본다', () => {
  assertEquals(normalizeIssueKind('engine', false), 'none');
  assertEquals(normalizeIssueKind('engine', true), 'engine');
  assertEquals(normalizeIssueKind('figure', true), 'figure');
  assertEquals(normalizeIssueKind('weird', true), 'data');
  assertEquals(normalizeIssueKind(undefined, true), 'data');
});

Deno.test('선지 수정안은 label 이 있는 {label,text} 배열만 받는다', () => {
  assertEquals(normalizeProposedChoices(null), null);
  assertEquals(normalizeProposedChoices([]), null);
  assertEquals(normalizeProposedChoices([{ label: '①', text: ' 2 ' }, { label: '②', text: '3' }]), [
    { label: '①', text: '2' },
    { label: '②', text: '3' },
  ]);
  assertEquals(normalizeProposedChoices([{ label: '', text: '2' }]), null);
  assertEquals(normalizeProposedChoices(['①']), null);
});

Deno.test('해설 전체 페이지 폴백 이미지 파싱 및 답만 있는 해설 문항(isReviewTodo) 판별', () => {
  const id = '00000000-0000-4000-8000-000000000001';
  const parsed = parseReviewImages({
    [id]: {
      solution_page_image_base64: 'aGVsbG8=',
      solution_page_image_mime: 'image/png',
      solution_page_raw_page: 4,
    },
  });
  assertEquals(parsed.get(id)?.solutionPageImageDataUrl, 'data:image/png;base64,aGVsbG8=');
  assertEquals(parsed.get(id)?.solutionPageRawPage, 4);

  // 해설지에 풀이 없이 정답만 인쇄된 문항(solution_answer 가 있으면 이미 전사된 것으로 본다)
  assertEquals(
    isReviewTodo({
      math_status: 'clean',
      ai_solution: '풀이',
      has_solution_ref: true,
      solution_transcribed: null,
      solution_answer: '$-4$',
      quality_checks: {},
    }, false),
    false,
  );
});

Deno.test('렌더 엔진 문법 정규화(sanitizeProblemMarkup)와 데이터 수정 가능 증상(isDataFixableSymptom) 판별', () => {
  // 1) 삼중 대괄호 공백 마커 → 단일 대괄호 빈칸 [[공백:N]]
  assertEquals(
    sanitizeProblemMarkup('두 수의 [ [[공백:3]] ]의 합에 [ [[공백:2]] ]인 부호를 붙인다.'),
    '두 수의 [[공백:3]]의 합에 [[공백:2]]인 부호를 붙인다.',
  );
  // 2) 수식 블록 안 날한글 라벨 (가)~(라) → \text{(가)}
  assertEquals(
    sanitizeProblemMarkup('\\begin{aligned}\n& = (-7) \\leftarrow (가) \\\\\n& = -10 \\leftarrow (나)\n\\end{aligned}'),
    '\\begin{aligned}\n& = (-7) \\leftarrow \\text{(가)} \\\\\n& = -10 \\leftarrow \\text{(나)}\n\\end{aligned}',
  );
  // 3) \text{box{~~}} → box{~~}
  assertEquals(sanitizeProblemMarkup('= \\text{box{~~}}'), '= box{~~}');

  // 본문 수정으로 해결 가능한 증상은 engine 이 아니라 data 로 분류해야 한다
  assert(isDataFixableSymptom('빈칸 마크업이 이중 대괄호로 노출됨', '[[ ]] 형태로 표시됨', '빈칸 마크업 노출'));
  assert(isDataFixableSymptom('계산 단계의 한글 표지 누락', '(가), (나)가 빈 괄호로 보임', null));
  assert(isDataFixableSymptom(null, null, '저장된 common_stem 대신 개별 계산식을 표시하여 공통 지시문이 누락되고 계산식이 두 번 표시됨.'));
  assert(!isDataFixableSymptom('분수 기호 세로 겹침', '분자와 분모가 겹쳐 보임', '분수 겹침', '\\frac{1}{2}', ''));
});

Deno.test('그림 문항은 원본과 대조해 크기 비율·위치가 맞을 때만 1차 검수를 통과한다', () => {
  assert(figureReviewVerdict({ hasFigures: false, originalCompared: false, positionOk: null, sizeRatio: null }).verified);

  const ok = figureReviewVerdict({ hasFigures: true, originalCompared: true, positionOk: true, sizeRatio: 1.04 });
  assertEquals([ok.verified, ok.sizeRatio, ok.issueTitle], [true, 1.04, null]);

  const big = figureReviewVerdict({ hasFigures: true, originalCompared: true, positionOk: true, sizeRatio: 1.8 });
  assertEquals([big.verified, big.sizeRatio], [false, 1.8]);
  assert(big.issueTitle?.includes('1.8'));

  assertEquals(figureReviewVerdict({ hasFigures: true, originalCompared: true, positionOk: false, sizeRatio: 1 }).verified, false);
  assertEquals(figureReviewVerdict({ hasFigures: true, originalCompared: true, positionOk: true, sizeRatio: null }).verified, false);

  const noOriginal = figureReviewVerdict({ hasFigures: true, originalCompared: false, positionOk: true, sizeRatio: 1 });
  assertEquals([noOriginal.verified, noOriginal.sizeRatio], [false, null]);
});



Deno.test('원본 오류 교정으로 표시한 문항만 교정 전 본문을 AI 입력에 싣는다', () => {
  assertEquals(sourceCorrectionInput(null), {});
  assertEquals(sourceCorrectionInput('x'), {});
  assertEquals(sourceCorrectionInput({ stem: '선분 EH 로 접는다', choices: [] }), {
    source_corrected: true,
    printed_stem: '선분 EH 로 접는다',
  });
  const withChoices = sourceCorrectionInput({ stem: 'a', choices: [{ label: '①', text: '1' }] });
  assertEquals(withChoices.printed_choices, [{ label: '①', text: '1' }]);
});
Deno.test('해설을 교정한 문항은 렌더 검수 입력에 교정 사실과 지적 내용을 싣는다', () => {
  // 교정하지 않은 문항(원본 전사 보관본 없음)과 AI 풀이 카드는 싣지 않는다.
  assertEquals(solutionCorrectionInput(null, 'textbook', '지적'), {});
  assertEquals(solutionCorrectionInput('  ', 'textbook', '지적'), {});
  assertEquals(solutionCorrectionInput('원본 해설', 'ai', '지적'), {});
  assertEquals(solutionCorrectionInput('원본 해설', 'textbook', ' 마지막 문장의 근거가 틀렸다. '), {
    solution_corrected: true,
    solution_correction: '마지막 문장의 근거가 틀렸다.',
  });
  // 지적 내용을 찾지 못해도 교정 사실은 싣는다.
  assertEquals(solutionCorrectionInput('원본 해설', 'textbook'), { solution_corrected: true });
});
Deno.test('공통 발문에 상자가 섞여 있으면 지시문만 공통으로 두고 상자는 개별 발문에 남긴다', () => {
  const stem = '다음 조건을 모두 만족시키는 입체도형을 구하여라.\n[문단]\n[박스시작]\n(가) 밑면이 1개이다.\n(나) 옆면의 모양이 삼각형이다.\n[박스끝]';
  const common = '다음 조건을 모두 만족시키는 입체도형을 구하여라.\n[문단]\n[박스시작]\n(가) 밑면이 1개이다.\n(나) 옆면의 모양이 삼각형이다.';
  const fix = commonStemFix(common, stem);
  assertEquals(fix?.commonStem, '다음 조건을 모두 만족시키는 입체도형을 구하여라.');
  assert(fix!.stem.startsWith('[박스시작]') && fix!.stem.endsWith('[박스끝]'));
});

Deno.test('그림 선지 문항: 선지가 모두 그림이면 그림 선지로 보고, 발문에 그림이 따로 있으면 선지만 그림인 문항이 아니다', () => {
  const pics = ['①', '②', '③', '④', '⑤'].map((label) => ({ label, text: '[그림]' }));
  assert(pbQuestionHasImageChoices({ stem: 'x', choices: pics, meta: {} }));
  assert(pbQuestionHasImageChoices({ stem: 'x', choices: [], meta: { choice_layout: 'image_table' } }));
  assert(!pbQuestionHasImageChoices({ stem: 'x', choices: pics.map((c) => ({ ...c, text: '3' })), meta: {} }));
  assert(pbQuestionFiguresAreChoicesOnly({ stem: '다음 중 가장 큰 것은?', choices: pics, meta: {} }));
  assert(!pbQuestionFiguresAreChoicesOnly({ stem: '그림에서\n[그림]', choices: pics, meta: {} }));
});

Deno.test('해설은 줄마다 문단으로 나눠 원본처럼 한 줄씩 보이게 한다', () => {
  // 줄바꿈 하나·[문단]·빈 줄 여러 개 모두 빈 줄 하나로 맞춘다
  assertEquals(
    solutionLinesToParagraphs('[출제의도] 극한값을 계산한다.\n$f(1)=2$\r\n$f(2)=5$[문단]따라서 $7$\n\n\n끝'),
    '[출제의도] 극한값을 계산한다.\n\n$f(1)=2$\n\n$f(2)=5$\n\n따라서 $7$\n\n끝',
  );
  // 이미 나눈 글에 다시 써도 같다
  const once = solutionLinesToParagraphs('가\n나\n\n다');
  assertEquals(solutionLinesToParagraphs(once), once);
  assertEquals(solutionLinesToParagraphs('한 줄'), '한 줄');
  assertEquals(solutionLinesToParagraphs(null), '');
});

Deno.test('여러 줄에 걸친 수식과 표는 한 덩어리로 둔다', () => {
  // \begin…\end
  assertEquals(
    solutionLinesToParagraphs('$a_n=\\begin{cases}\n1 & (n=1)\\\\\n2 & (n\\geq 2)\n\\end{cases}$\n이므로'),
    '$a_n=\\begin{cases}\n1 & (n=1)\\\\\n2 & (n\\geq 2)\n\\end{cases}$\n\n이므로',
  );
  // $ 가 다음 줄에서 닫힘
  assertEquals(solutionLinesToParagraphs('$x=1\n+2$\n다음'), '$x=1\n+2$\n\n다음');
  // \[ … \]
  assertEquals(solutionLinesToParagraphs('\\[\nx=1\n\\]\n다음'), '\\[\nx=1\n\\]\n\n다음');
  // 표의 행
  assertEquals(
    solutionLinesToParagraphs('증감표는\n| $x$ | $1$ |\n| $f(x)$ | $\\nearrow$ |\n이다.'),
    '증감표는\n\n| $x$ | $1$ |\n| $f(x)$ | $\\nearrow$ |\n\n이다.',
  );
  // 짝 없는 $ 는 뒤 줄을 끌어오지 않는다
  assertEquals(solutionLinesToParagraphs('값은 $3\n다음 줄\n끝'), '값은 $3\n\n다음 줄\n\n끝');
});

Deno.test('배점을 따로 보관하는 문항의 본문 수정안에서는 배점 표기를 뗀다', () => {
  assertEquals(stripScoreMarks('$f(2)$의 값은? [4점]'), '$f(2)$의 값은?');
  assertEquals(stripScoreMarks('값을 구하시오. [ 3 점 ]\n[문단]\n[그림]'), '값을 구하시오.\n[문단]\n[그림]');
  // 배점이 아닌 대괄호는 그대로
  assertEquals(stripScoreMarks('[[공백:3]] 에 알맞은 수 [그림]'), '[[공백:3]] 에 알맞은 수 [그림]');
});

Deno.test('정답·해설 카드를 못 만든 이유: 카드가 있으면 없고, 이번에 다루지 않았으면 지난 실패를 둔다', () => {
  assertEquals(solutionCardErrorOf({ hasCard: true, reported: '오류', previous: '지난 오류' }), null);
  assertEquals(solutionCardErrorOf({ hasCard: false, reported: ' 오류 ', previous: '지난 오류' }), '오류');
  assertEquals(solutionCardErrorOf({ hasCard: false, reported: null, previous: '지난 오류' }), '지난 오류');
  assertEquals(solutionCardErrorOf({ hasCard: false, reported: '', previous: undefined }), null);
});

Deno.test('모델 판정 없이 카드 실패만 남길 때: 해설은 통과가 아니고 지난 본문·그림 지적은 그대로 둔다', () => {
  const fresh = solutionCardFailureChecks('! Missing $ inserted.', {});
  assertEquals(fresh.solution_ok, false);
  assertEquals(fresh.answer_solution_error, '! Missing $ inserted.');
  assertEquals(fresh.issue_title, SOLUTION_CARD_ERROR_TITLE);
  assertEquals(fresh.issue_kind, 'engine');
  const kept = solutionCardFailureChecks('오류', { issue_title: '그림 크기가 원본과 다름', issue_detail: '0.5배', issue_kind: 'figure' });
  assertEquals(kept.solution_ok, false);
  assertEquals(kept.issue_title, '그림 크기가 원본과 다름');
  assertEquals(kept.issue_kind, 'figure');
  assertEquals(kept.answer_solution_error, '오류');
});
