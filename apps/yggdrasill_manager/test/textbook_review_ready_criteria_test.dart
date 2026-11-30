import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';
import 'package:image/image.dart' as img;
import 'package:yggdrasill_manager/services/textbook_review_image_details.dart';
import 'package:yggdrasill_manager/services/textbook_problem_review_service.dart';

void main() {
  test('예전 AI 수정안의 도형 기호 치환만 차단한다', () {
    const text = '조각 중 ○, ☆, ◎가 있다. 단, ◎가 그려진 조각은 같다.';
    expect(changesFigureLabel(text, text.replaceAll('◎', r'\odot')), isTrue);
    expect(changesFigureLabel(text, '조건. ${text.replaceAll('☆', '⋆')}'), isTrue);
    expect(changesFigureLabel('☆, ⋆가 있다.', '⋆, ☆가 있다.'), isTrue);
    expect(changesFigureLabel(text, text.replaceAll('☆', r'$\text{☆}$').replaceAll('◎', r'$\text{◎}$')), isFalse);
    expect(changesFigureLabel(r'☆ 모양과 a \star b', r'☆ 모양과 a \star b = c'), isFalse);
    expect(changesFigureLabel('☆가 하나 있다', r'전혀 다른 수식 a \star b'), isFalse);
  });
  TextbookProblemReviewItem item({
    Map<String, dynamic> renderChecks = const {},
    List<Map<String, dynamic>> findings = const [],
    List<Map<String, dynamic>> concepts = const [
      {'id': 'k1'},
    ],
    List<Map<String, dynamic>> thinkings = const [
      {'code': 't1'},
    ],
    List<Map<String, dynamic>> conceptProposals = const [],
    double score = 2,
    double? arithmeticScore,
    List<String> visualTags = const ['없음'],
    String? aiSolution = '풀이',
    String questionType = '주관식',
    String label = '중',
    String? metaCheckedAt = '2026-11-13T00:00:00Z',
    Map<String, dynamic> metaSources = const {},
    List<Map<String, dynamic>> solutionFigures = const [],
    bool hasSolutionRef = false,
    String qualityStatus = 'clean',
    List<Map<String, dynamic>> consistencyIssues = const [],
  }) =>
      TextbookProblemReviewItem.fromJson({
        'crop_id': 'c1',
        'pb_question_id': 'q1',
        'problem_number': '03',
        'stem': '본문',
        'label': label,
        'question_type': questionType,
        'existing_answer': '6',
        'math_status': 'approved',
        'quality_status': qualityStatus,
        'render_checks': renderChecks,
        'render_checked_at': '2026-11-13T00:00:00Z',
        'findings': findings,
        'concepts': concepts,
        'thinkings': thinkings,
        'concept_proposals': conceptProposals,
        'meta_checked_at': metaCheckedAt,
        'meta_sources': metaSources,
        'concept_score': score,
        'thinking_score': score,
        'arithmetic_score': arithmeticScore ?? score,
        'visual_tags': visualTags,
        'ai_solution': aiSolution,
        'solution_figure_assets': solutionFigures,
        'has_solution_ref': hasSolutionRef,
        'consistency_issues': consistencyIssues,
      });

  test('그림 크기 비율은 ±30% 를 넘으면 준비됨을 막는다', () {
    expect(item(renderChecks: {'figure_size_ratio': 1.25}).renderBlocksReady, isFalse);
    expect(item(renderChecks: {'figure_size_ratio': 0.75}).renderBlocksReady, isFalse);
    expect(item(renderChecks: {'figure_size_ratio': 1.35}).renderBlocksReady, isTrue);
    expect(item(renderChecks: {'figure_size_ratio': 0.65}).renderBlocksReady, isTrue);
  });

  test('모의고사 문항이 문항 카드 없이 렌더 검수를 받았으면 준비됨이 아니다', () {
    TextbookProblemReviewItem mock(Map<String, dynamic> renderChecks, {bool scoreOnCard = true}) =>
        TextbookProblemReviewItem.fromJson({
          'crop_id': 'c1',
          'pb_question_id': 'q1',
          'problem_number': '27',
          'existing_answer': '3',
          'math_status': 'approved',
          'quality_status': 'clean',
          'render_checks': renderChecks,
          'render_checked_at': '2026-11-23T00:00:00Z',
          'score_on_card': scoreOnCard,
        });
    // 2026 고3 9월 확통 27: 표가 조판되지 않아 문항 카드 없이 해설 카드만 검수됐다.
    final noCard = mock({'checked_problem': false, 'solution_ok': true});
    expect(noCard.problemCardMissing, isTrue);
    expect(noCard.readyBlockers, contains('문항 카드 없음'));
    expect(mock({'checked_problem': true}).readyBlockers, isNot(contains('문항 카드 없음')));
    // 기록이 없는 옛 검수와 교재 문항에는 걸지 않는다.
    expect(mock({'solution_ok': true}).readyBlockers, isNot(contains('문항 카드 없음')));
    expect(mock({'checked_problem': false}, scoreOnCard: false).readyBlockers, isNot(contains('문항 카드 없음')));
  });

  test('닫힌 지적도 현재 카드에서 다시 처리할 수 있고, 문장이나 그림이 바뀌면 재검수한다', () {
    final failed = {'checked_problem': true, 'checked_answer_solution': true, 'original_compared': true,
      'solution_ok': false, 'issue_title': '단락 조건 숫자'};
    final previous = item(renderChecks: failed, hasSolutionRef: true);
    expect(previous.canAcceptRenderFinding, isTrue);
    final checks = {...failed, 'owner_review': {'fields': ['solution_ok'], 'card_signature': previous.renderCardSignature}};
    final accepted = item(renderChecks: checks, hasSolutionRef: true);
    expect(accepted.readyBlockers, isEmpty);
    expect(accepted.renderChecks['issue_title'], isNull);
    expect(accepted.rawRenderChecks['solution_ok'], isFalse);
    for (final changed in [item(renderChecks: checks, aiSolution: '새 풀이'),
      item(renderChecks: checks, solutionFigures: [{'path': '새 그림'}])]) {
      expect(changed.renderBlocksReady, isTrue);
      expect(changed.needsRenderCheck, isTrue);
      expect(changed.canAcceptRenderFinding, isFalse);
    }
    expect(item(renderChecks: {...checks, 'problem_ok': false}).renderBlocksReady, isTrue);
    expect(item(renderChecks: checks, hasSolutionRef: true, findings: [{'error_type':'solution_logic'}]).readyBlockers, contains('해설 논리 오류'));
    expect(item(renderChecks: {...failed, 'checked_answer_solution': false}).canAcceptRenderFinding, isFalse);
  });

  test('확대 영역 경계에 걸친 부등호에서 등호 획의 유무가 양쪽 타일에 보인다', () {
    final ink = img.ColorRgb8(0, 0, 0);
    List<img.Image> tiles(bool underline) {
      final page = img.Image(width: 200, height: 70);
      img.fill(page, color: img.ColorRgb8(255, 255, 255));
      img.drawLine(page, x1: 94, y1: 20, x2: 106, y2: 28, color: ink, thickness: 2);
      img.drawLine(page, x1: 106, y1: 28, x2: 94, y2: 36, color: ink, thickness: 2);
      if (underline) img.drawLine(page, x1: 94, y1: 42, x2: 106, y2: 42, color: ink, thickness: 2);
      return formulaReadingWindows(img.encodePng(page)).map((s) => img.decodeJpg(base64Decode(s))!).toList();
    }
    final ge = tiles(true), gt = tiles(false);
    expect(ge.length, 2);
    for (var i = 0; i < ge.length; i++) {
      final x = (100 - i * 76) * 2;
      expect(ge[i].getPixel(x, 84).r, lessThan(90));
      expect(gt[i].getPixel(x, 84).r, greaterThan(210));
    }
  });

  test('긴 해설의 확대 구간이 위·아래 끝과 경계 양쪽을 포함한다', () {
    final page = img.Image(width: 120, height: 810);
    for (int y = 0; y < page.height; y++) {
      final v = (y * 250 / page.height).round();
      for (int x = 0; x < page.width; x++) { page.setPixelRgb(x, y, v, v, v); }
    }
    final windows = solutionReadingWindows(img.encodePng(page)).map((s) => img.decodeJpg(base64Decode(s))!).toList();
    expect(windows.length, inInclusiveRange(2, 6));
    expect(windows.first.getPixel(10,0).r, lessThan(4));
    expect(windows.last.getPixel(10,windows.last.height-1).r, greaterThan(245));
    for (var i=1; i<windows.length; i++) {
      expect(windows[i].getPixel(10,0).r, lessThan(windows[i-1].getPixel(10,windows[i-1].height-1).r));
    }
    expect(solutionReadingWindows(img.encodePng(img.Image(width: 120,height: 180))), isEmpty);
  });

  test('승인 여부와 관계없이 같은 범위(±30%)로 크기 조정 대상을 정한다', () {
    expect(item(renderChecks: {'figure_size_ratio': 1.2}, qualityStatus: 'approved').figureNeedsResize, isFalse);
    expect(item(renderChecks: {'figure_size_ratio': 1.2}, qualityStatus: 'clean').figureNeedsResize, isFalse);
    expect(item(renderChecks: {'figure_size_ratio': 1.4}, qualityStatus: 'approved').figureNeedsResize, isTrue);
  });

  test('해설 그림 판정이 실패면 준비됨을 막고, 비율이 벗어나면 크기 조정 대상이다', () {
    expect(item(renderChecks: {'solution_figures_ok': false}).renderBlocksReady, isTrue);
    final it = item(
      renderChecks: {'solution_figure_size_ratio': 1.4},
      solutionFigures: const [
        {'path': 'a.png', 'width_em': 12},
      ],
    );
    expect(it.solutionFigureNeedsResize, isTrue);
    expect(item(renderChecks: {'solution_figure_size_ratio': 1.2}).solutionFigureNeedsResize, isFalse);
  });

  test('처리하지 않은 교정 의견과 해설 논리 오류는 준비됨을 막는다', () {
    final note = item(findings: const [
      {'id': 'f1', 'error_type': 'solution_logic', 'proposal': {'target': 'correction_note'}},
    ]);
    expect(note.readyBlockers, contains('교정 의견 처리 필요'));
    expect(note.readyBlockers, isNot(contains('해설 논리 오류')));
    final logic = item(findings: const [
      {'id': 'f2', 'error_type': 'solution_logic'},
    ]);
    expect(logic.readyBlockers, contains('해설 논리 오류'));
  });

  test('해설 논리 오류가 열린 문항은 본문·선지·공통 발문이 반영 대기로 바뀌었을 때만 재확인 후보다', () {
    TextbookProblemReviewItem logic({
      List<String> stagedFields = const [],
      String mathStatus = 'clean',
      Map<String, dynamic>? proposal,
      bool withFinding = true,
    }) =>
        TextbookProblemReviewItem.fromJson({
          'crop_id': 'c1',
          'pb_question_id': 'q1',
          'problem_number': '20',
          'existing_answer': '54',
          'math_status': mathStatus,
          'quality_status': 'clean',
          'findings': [
            if (withFinding) {'id': 'f1', 'error_type': 'solution_logic', 'proposal': proposal},
          ],
          'staged_changes': {
            for (final f in stagedFields) f: 'x',
            if (stagedFields.isNotEmpty)
              'notes': [
                {'at': '2026-11-23T12:39:06Z', 'fields': stagedFields, 'note': '원본 대조 수정안'},
              ],
          },
        });
    // 2024 고3 10월 공통 20: 본문(적분 아래끝)을 고쳤는데 옛 본문 기준의 해설 논리 지적이 남았다.
    expect(logic(stagedFields: const ['stem']).solutionLogicRecheckCandidate, isTrue);
    expect(logic(stagedFields: const ['figure_layout', 'choices']).solutionLogicRecheckCandidate, isTrue);
    expect(logic(stagedFields: const ['common_stem'], mathStatus: 'issue').solutionLogicRecheckCandidate, isTrue);
    // 본문이 아닌 값만 바뀐 문항, 반영 대기가 없는 문항
    expect(logic(stagedFields: const ['answer', 'solution_transcribed']).solutionLogicRecheckCandidate, isFalse);
    expect(logic().solutionLogicRecheckCandidate, isFalse);
    // 해설 논리 오류가 없거나 교정 의견뿐인 문항, 승인된 문항
    expect(logic(stagedFields: const ['stem'], withFinding: false).solutionLogicRecheckCandidate, isFalse);
    expect(
      logic(stagedFields: const ['stem'], proposal: const {'target': 'correction_note'}).solutionLogicRecheckCandidate,
      isFalse,
    );
    expect(logic(stagedFields: const ['stem'], mathStatus: 'approved').solutionLogicRecheckCandidate, isFalse);
    // 준비됨 기준은 그대로다.
    expect(logic(stagedFields: const ['stem']).readyBlockers, contains('해설 논리 오류'));
  });

  test('열린 정합성 지적은 준비됨을 막고 문제 문항으로 보인다', () {
    expect(item().readyBlockers.where((b) => b.startsWith('정합성')), isEmpty);
    expect(item().hasIssue, isFalse);
    final it = item(consistencyIssues: const [
      {'id': 'f1', 'code': 'figure_slots', 'title': '그림 수와 그림 자리 불일치', 'status': 'open'},
      {'id': 'f2', 'code': 'math_delimiters', 'title': '수식 구분자 오류', 'status': 'open'},
    ]);
    expect(it.readyBlockers.where((b) => b.startsWith('정합성')), hasLength(1));
    expect(it.hasIssue, isTrue);
  });

  test('메타 필수 항목이 비면 준비됨이 아니다', () {
    expect(item().missingMeta, isEmpty);
    expect(item().readyBlockers.where((b) => b.startsWith('메타 누락')), isEmpty);
    final it = item(
      concepts: const [],
      thinkings: const [],
      score: 0,
      questionType: '',
      visualTags: const [],
      aiSolution: null,
    );
    expect(it.missingMeta, ['개념 연결', '사고 코드', '난이도', '시각 태그', '문항 유형']);
    expect(it.readyBlockers, contains('메타 누락: 개념 연결, 사고 코드, 난이도, 시각 태그, 문항 유형'));
    expect(item(questionType: '미분류').missingMeta, ['문항 유형']);
  });

  test('예전 후보 목록에서 고른 개념 태그는 단원 기준으로 다시 고르기 전까지 준비됨이 아니다', () {
    final old = item(metaCheckedAt: null);
    expect(old.missingMeta, ['개념 재선정']);
    expect(old.needsMetaPass, isTrue);
    expect(item(metaCheckedAt: null, metaSources: const {'concepts': 'owner', 'thinkings': 'owner'}).needsMetaPass, isFalse);
    expect(item().needsMetaPass, isFalse);
  });

  test('확정 때 만들 새 개념 초안이 있으면 개념 연결로 본다', () {
    final it = item(concepts: const [], conceptProposals: const [
      {'name': '정수의 덧셈의 교환법칙', 'type': '성질', 'near_concept_id': 'k1'},
    ]);
    expect(it.missingMeta, isEmpty);
  });

  test('계산이 없는 문항의 계산 점수 0은 AI 풀이 뒤 판정값이다', () {
    expect(item(arithmeticScore: 0).missingMeta, isEmpty);
    expect(item(arithmeticScore: 0, aiSolution: null).missingMeta, contains('난이도'));
  });

  test('교재 라벨은 크롭 확정 때 확인하므로 빈 라벨은 "없음"이다', () {
    final none = item(label: '');
    expect(none.missingMeta, isEmpty);
    expect(none.labelDisplay, '없음');
    expect(item(label: '대표유형').labelDisplay, '대표유형');
  });

  test('운영자가 글자 정답을 반영 대기에 넣은 그림 정답은 카드·판정에서 글자 정답이다', () {
    TextbookProblemReviewItem imageAnswer({required String answer, Map<String, dynamic> staged = const {}}) =>
        TextbookProblemReviewItem.fromJson({
          'crop_id': 'c1',
          'pb_question_id': 'q1',
          'problem_number': '01',
          'answer_kind': 'image',
          'answer_image_bucket': 'textbook-crops',
          'answer_image_path': 'a/answer.png',
          'existing_answer': answer,
          'staged_changes': staged,
        });
    final saved = imageAnswer(answer: '[image]');
    expect(saved.hasAnswerImage, isTrue);
    expect(saved.isImageAnswer, isTrue);
    final owner = imageAnswer(answer: '(1) 1000, 1500 (2) 정비례한다.', staged: const {
      'answer': '(1) 1000, 1500 (2) 정비례한다.',
      'sources': {'answer': 'owner'},
    });
    expect(owner.hasAnswerImage, isFalse);
    expect(owner.isImageAnswer, isFalse);
    final ai = imageAnswer(answer: '1000, 1500', staged: const {
      'answer': '1000, 1500',
      'sources': {'answer': 'ai'},
    });
    expect(ai.hasAnswerImage, isTrue);
    expect(ai.isImageAnswer, isTrue);
  });

  group('내신 시험지', () {
    TextbookProblemReviewItem exam({
      String reviewMode = 'answer_only',
      String mathStatus = 'approved',
      String existing = '③',
      String? aiAnswer = '③',
      String? proposedAnswer,
      bool protect = true,
      bool answerManual = false,
      Map<String, dynamic> staged = const {},
    }) =>
        TextbookProblemReviewItem.fromJson({
          'crop_id': 'c1',
          'pb_question_id': 'q1',
          'problem_number': '03',
          'stem': '본문',
          'question_type': '객관식',
          'existing_answer': existing,
          'answer_manual': answerManual,
          'ai_answer': aiAnswer,
          'math_status': mathStatus,
          'quality_status': 'issue',
          'render_checks': const {'problem_ok': false},
          'render_checked_at': '2026-11-13T00:00:00Z',
          'solution_source_kind': 'none',
          'concepts': const [
            {'id': 'k1'},
          ],
          'thinkings': const [
            {'code': 't1'},
          ],
          'meta_checked_at': '2026-11-13T00:00:00Z',
          'concept_score': 2,
          'thinking_score': 2,
          'arithmetic_score': 2,
          'visual_tags': const ['없음'],
          'ai_solution': '풀이',
          'fix_proposal': {if (proposedAnswer != null) 'proposed_answer': proposedAnswer},
          'staged_changes': staged,
          'review_mode': reviewMode,
          'protect_answer_key': protect,
        });

    test('정답만 검수하는 시험지는 문항 검수·V2 렌더 판정이 준비됨을 막지 않는다', () {
      expect(exam().answerOnlyReview, isTrue);
      expect(exam().solutionMarkedNone, isTrue);
      expect(exam().readyBlockers, isEmpty);
      expect(exam(mathStatus: 'issue').readyBlockers, ['정답 검수 미통과']);
      // 새로 올린 시험지(전체 검수)는 시중교재와 같은 기준이다.
      expect(exam(reviewMode: '').readyBlockers, ['문항 검수 미통과', 'V2 렌더 이상']);
    });

    test('정답표를 지키는 문항은 AI 답이 정답표와 같을 때만 정답표 답 그대로 통과시킨다', () {
      // AI 답이 다르다: 자동으로 바꾸지 않고 사람이 고르게 남긴다.
      final differs = exam(mathStatus: 'issue', aiAnswer: '④', proposedAnswer: '④');
      expect(differs.resolvedMathAnswer, '④');
      expect(differs.stageableAnswer('④'), isNull);
      expect(differs.stageableAnswer('③'), isNull);
      // AI 가 풀지 못했다: 정답표 답이 확인되지 않았으므로 통과시키지 않는다.
      final unsolved = exam(mathStatus: 'issue', aiAnswer: '판단불가');
      expect(unsolved.resolvedMathAnswer, '③');
      expect(unsolved.stageableAnswer('③'), isNull);
      // 표기만 다른 같은 답: 정답표 답 그대로 둔다.
      final same = exam(mathStatus: 'issue', existing: r'$x=3$', aiAnswer: 'x = 3');
      expect(same.stageableAnswer('x = 3'), r'$x=3$');
    });

    test('정답표를 지키지 않는 문항(시중교재)은 사람이 고친 정답만 지킨다', () {
      final ai = exam(protect: false, reviewMode: '', mathStatus: 'issue', aiAnswer: '④');
      expect(ai.stageableAnswer('④'), '④');
      final owner = exam(
        protect: false,
        reviewMode: '',
        mathStatus: 'issue',
        aiAnswer: '④',
        staged: const {
          'answer': '③',
          'sources': {'answer': 'owner'},
        },
      );
      expect(owner.stageableAnswer('④'), isNull);
      expect(owner.stageableAnswer('③'), '③');
      final manual = exam(protect: false, reviewMode: '', mathStatus: 'issue', aiAnswer: '④', answerManual: true);
      expect(manual.stageableAnswer('④'), isNull);
    });
  });

  test('시각 태그: 빈 목록은 누락이고, AI 풀이 뒤에 비어 있으면 메타 보충 대상이다', () {
    expect(item().missingMeta, isEmpty);
    final empty = item(visualTags: const []);
    expect(empty.missingMeta, ['시각 태그']);
    expect(empty.needsVisualTags, isTrue);
    expect(empty.needsMetaPass, isTrue);
    final unsolved = item(visualTags: const [], aiSolution: null);
    expect(unsolved.missingMeta, contains('시각 태그'));
    expect(unsolved.needsMetaPass, isFalse);
    expect(
      item(visualTags: const [], metaSources: const {'concepts': 'owner', 'thinkings': 'owner'}).needsMetaPass,
      isTrue,
    );
  });
}
