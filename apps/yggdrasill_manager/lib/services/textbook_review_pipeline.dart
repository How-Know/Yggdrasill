import 'dart:async';

import 'textbook_problem_review_service.dart';

/// 검수 파이프라인 한 번의 결과 요약.
class TextbookReviewPipelineSummary {
  const TextbookReviewPipelineSummary({
    required this.total,
    required this.reviewed,
    required this.renderChecked,
    required this.mathApproved,
    required this.qualityApproved,
    required this.notes,
    required this.errors,
  });

  final int total;
  final int reviewed;
  final int renderChecked;
  final int mathApproved;
  final int qualityApproved;
  final List<String> notes;
  final List<String> errors;
}

/// 문항검수 화면 없이 도는 소단원 검수 파이프라인. 화면의 `중단원 문항 검수 실행`과 같은 순서다.
///
/// AI 선풀이·원본 해설 전사·학생 시점 품질 검수 → V2 정답·해설 카드 렌더 검수 → 렌더 엔진 문제 보류
/// → 원본·해설 PDF 대조 수정안 → 정답·본문·그림 수정안을 반영 대기 값으로 쌓음 → 코드 정합성 점검(AI 없음)
/// → 바뀐 문항만 반영 대기 값으로 V2 재렌더·원본 재대조
/// → 메타 보충(단원 기준 개념·사고 태그와 새 개념 초안, 빈 시각 태그).
/// 문제은행·정답 테이블은 쓰지 않는다. 반영과 승인은 소단원 확정(applyForConfirm) 때 한다.
class TextbookReviewPipeline {
  TextbookReviewPipeline({
    required this.service,
    required this.scope,
    required this.matches,
    this.onProgress,
    this.isCancelled,
  });

  static const int _reviewChunkSize = 6;
  static const int _renderCheckChunkSize = 4;
  static const int _renderCheckParallel = 3;
  static const int _fixChunkSize = 3;
  static const int _metaChunkSize = 8;
  static const int _metaParallel = 2;

  final TextbookProblemReviewService service;
  final TextbookReviewUnitScope scope;
  final bool Function(TextbookProblemReviewItem item) matches;
  final void Function(String message)? onProgress;
  final bool Function()? isCancelled;

  /// 중단원 전체 문항(세트 머리·인접 해설 쪽 추론용)
  List<TextbookProblemReviewItem> allItems = const [];

  /// 이 소단원 문항
  List<TextbookProblemReviewItem> items = const [];
  Map<String, String> previewUrls = const {};
  final List<String> errors = [];
  final Map<String, String> _cardUrls = {};

  /// 이번 실행에서 정답·해설 카드를 찍지 못한 문항(crop_id → 이유)
  final Map<String, String> _solutionCardErrors = {};
  final Map<String, String> _mathResolvedSig = {};

  bool get _stopped => isCancelled?.call() ?? false;
  void _say(String message) => onProgress?.call(message);

  Future<void> reload() async {
    final fetched = await service.fetchUnitItems(scope);
    allItems = [...fetched]..sort(compareItemsByPageAndNumber);
    items = [for (final it in allItems) if (matches(it)) it];
  }

  Future<void> loadPreviews(List<TextbookProblemReviewItem> targets, {bool merge = true}) async {
    if (targets.isEmpty) return;
    final urls = await service.fetchEnginePreviewUrls(academyId: scope.academyId, items: targets);
    previewUrls = merge ? {...previewUrls, ...urls} : urls;
  }

  /// [forceRenderCheck]: 렌더 엔진을 고친 뒤처럼 이미 렌더 검수한 문항도 V2 를 다시 찍어 대조한다.
  Future<TextbookReviewPipelineSummary> runAll({bool forceRerun = false, bool forceRenderCheck = false}) async {
    final notes = <String>[];
    var mathApproved = 0;
    var qualityApproved = 0;
    var renderChecked = 0;
    await reload();
    if (items.isEmpty) {
      return TextbookReviewPipelineSummary(
        total: 0,
        reviewed: 0,
        renderChecked: 0,
        mathApproved: 0,
        qualityApproved: 0,
        notes: notes,
        errors: errors,
      );
    }
    _say('원본 PDF 준비');
    await service.ensureSourcePdfs(scope, items, onProgress: _say);
    _say('V2 문항 카드 준비 (${items.length}문항)');
    await loadPreviews(items, merge: false);
    final reviewed = await _reviewRounds(forceRerun: forceRerun);
    // 모의고사: 코드로 맞추는 표기(점 이름·출제의도 머리·선지 아래 그림)를 렌더 검수 전에 먼저 맞춘다.
    // 맨 끝의 정합성 점검에서 처음 고치면 카드가 바뀌어, 고친 문항마다 렌더 검수를 한 번 더 받게 된다.
    if (!_stopped && scope.isMockExam) {
      await _consistencyPass(notes);
      final changed = {for (final f in consistency.fixed) '${f['crop_id'] ?? ''}'};
      final changedItems = [for (final x in items) if (changed.contains(x.cropId)) x];
      if (changedItems.isNotEmpty) await loadPreviews(changedItems);
    }
    final withSolutionFigures = _stopped ? const <String>{} : await _solutionFiguresPass();

    if (!_stopped && service.hasGateway) {
      // 지난 검수에서 남은 렌더 이상 판정도 지금 카드로 다시 받는다(그 뒤 데이터가 고쳐졌을 수 있다).
      renderChecked = await _renderCheckPass(
        only: forceRenderCheck
            ? items
            : [
                for (final x in items)
                  // 문항 카드 없이 검수된 모의고사 문항은 카드가 찍히는지 다시 본다.
                  if (x.needsRenderCheck ||
                      withSolutionFigures.contains(x.cropId) ||
                      x.renderBlocksReady ||
                      x.problemCardMissing)
                    x,
              ],
      );
      // 방금 렌더 검수가 해설 그림 누락을 잡은 문항은 그림을 찾아 붙이고 바로 다시 대조한다.
      // 전에 찾아봤지만 못 찾은 문항도 이번 실행에서 한 번 더 찾는다.
      if (!_stopped && items.any((x) => x.needsSolutionFigures || _retriesSolutionFigures(x))) {
        final more = await _solutionFiguresPass(retryMissed: true);
        if (!_stopped && more.isNotEmpty) {
          renderChecked += await _renderCheckPass(only: [for (final x in items) if (more.contains(x.cropId)) x]);
        }
      }
    }

    if (!_stopped) {
      final engineOnly = [
        for (final x in items)
          if (x.aiSuspectsEngine && !x.hasFigures && !x.commonStemDuplicated && !x.hasPendingFixProposal) x.cropId,
      ];
      if (engineOnly.isNotEmpty) await service.setEngineHold(engineOnly, hold: true);
      await reload();

      final fixTargets = [
        for (final x in items)
          if (!x.isEngineHeld &&
              x.canRenderOriginal &&
              (x.needsFixPass || x.mathStatus == 'issue' || x.qualityStatus == 'issue' || (x.hasFigures && x.fixPassAt == null)))
            x,
      ];
      if (fixTargets.isNotEmpty) {
        await _fixPass(fixTargets);
        await reload();
      }
    }

    if (!_stopped) {
      await _bulkMathFixes(notes);
      await reload();
    }

    if (!_stopped) {
      await _bulkQualityFixes(notes);
      await reload();
    }

    // 해설 논리 판정은 처음 풀 때 한 번 한다. 그 뒤 본문이 고쳐진 문항은 옛 본문 기준의 지적이 남으므로
    // 고친 본문으로 한 번 다시 푼다. 정답 수정안을 쌓으며 정답 축이 통과가 된 문항이라 수학 재풀이 대상에서는 빠져 있다.
    if (!_stopped) {
      final rechecked = await _mathResolvePass(
        [for (final x in items) if (x.solutionLogicRecheckCandidate) x],
        logicRecheck: true,
      );
      if (rechecked > 0) {
        notes.add('본문 수정 뒤 해설 논리 재확인 $rechecked문항');
        await reload();
        // 다시 푼 결과도 처음과 같은 정답 수정 단계를 거친다.
        await _bulkMathFixes(notes, withFixPass: false);
        await reload();
      }
    }

    if (!_stopped) await _consistencyPass(notes);

    // 정답·해설이 반영 대기로 바뀐 문항은 렌더 검수 시각이 지워지므로 바뀐 카드로 다시 대조한다.
    if (!_stopped && service.hasGateway) {
      final stale = [for (final x in items) if (x.needsRenderCheck) x];
      if (stale.isNotEmpty) {
        await loadPreviews(stale);
        renderChecked += await _renderCheckPass(only: stale);
      }
    }

    if (!_stopped) {
      final metaFilled = await _metaPass();
      if (metaFilled > 0) notes.add('메타 보충 $metaFilled문항');
    }

    // 승인은 소단원 확정 때 한다. 여기서는 AI 판정이 통과한 문항 수만 센다.
    mathApproved = items.where((x) => x.mathOk).length;
    qualityApproved = items.where((x) => x.qualityOk).length;

    return TextbookReviewPipelineSummary(
      total: items.length,
      reviewed: reviewed,
      renderChecked: renderChecked,
      mathApproved: mathApproved,
      qualityApproved: qualityApproved,
      notes: notes,
      errors: errors,
    );
  }

  /// 범위의 검수 방식대로 돌린다. 정답만 검수하는 범위는 [runAnswerOnly], 그 밖에는 [runAll].
  Future<TextbookReviewPipelineSummary> run({bool forceRerun = false, bool forceRenderCheck = false}) =>
      scope.reviewMode == TextbookReviewUnitScope.answerOnlyMode
          ? runAnswerOnly(forceRerun: forceRerun)
          : runAll(forceRerun: forceRerun, forceRenderCheck: forceRenderCheck);

  /// 정답만 검수한다(이미 등록해 그림 손질을 마친 내신 시험지).
  /// AI 풀이를 기록해 정답표와 대조하고, 문항 유형 규칙·코드 정합성 점검·메타 보충까지 한다.
  /// 본문·그림 수정안, V2 렌더 대조, 그림 크기 조정은 하지 않는다. 문항 검수 판정은 준비됨을 막지 않는다.
  Future<TextbookReviewPipelineSummary> runAnswerOnly({bool forceRerun = false}) async {
    final notes = <String>[];
    var reviewed = 0;
    await reload();
    if (items.isNotEmpty) {
      _say('원본 PDF 준비');
      await service.ensureSourcePdfs(scope, items, onProgress: _say);
      _say('V2 문항 카드 준비 (${items.length}문항)');
      await loadPreviews(items, merge: false);
      reviewed = await _reviewRounds(forceRerun: forceRerun);
    }
    if (!_stopped && items.isNotEmpty) {
      // 문항 검수를 하지 않는 범위라 AI 검수가 건 렌더 엔진 보류는 푼다(보류는 확정을 막는다).
      final held = [for (final x in items) if (x.isEngineHeld) x.cropId];
      if (held.isNotEmpty) {
        await service.setEngineHold(held, hold: false);
        await reload();
      }
      await _bulkMathFixes(notes, withFixPass: false);
      await reload();
    }
    if (!_stopped && items.isNotEmpty) {
      final kinds = await _applyQuestionKindFixes();
      if (kinds > 0) notes.add('문항 유형 $kinds문항 수정안');
    }
    if (!_stopped) await _consistencyPass(notes);
    if (!_stopped && items.isNotEmpty) {
      final metaFilled = await _metaPass();
      if (metaFilled > 0) notes.add('메타 보충 $metaFilled문항');
    }
    return TextbookReviewPipelineSummary(
      total: items.length,
      reviewed: reviewed,
      renderChecked: 0,
      mathApproved: items.where((x) => x.mathOk).length,
      qualityApproved: items.where((x) => x.qualityOk).length,
      notes: notes,
      errors: errors,
    );
  }

  /// AI 선풀이·원본 해설 전사·학생 시점 품질 검수. 같은 실행에서 이미 보낸 문항은 다시 고르지 않는다.
  Future<int> _reviewRounds({required bool forceRerun}) async {
    var total = 0;
    final sent = <String>{};
    final retried = <String>{};
    for (var round = 0; round < 60; round += 1) {
      if (_stopped) break;
      final todo = [
        for (final x in (forceRerun ? items : items.where((x) => x.isReviewTodo)))
          if (!sent.contains(x.cropId)) x,
      ];
      if (todo.isEmpty) break;
      final chunks = [
        todo.take(_reviewChunkSize).toList(),
        if (todo.length > _reviewChunkSize) todo.skip(_reviewChunkSize).take(_reviewChunkSize).toList(),
      ];
      for (final c in chunks) {
        sent.addAll(c.map((x) => x.cropId));
      }
      _say('AI 풀이·해설 전사·품질 검수 ${items.length - todo.length}/${items.length}');
      final results = await Future.wait([
        for (final chunk in chunks)
          () async {
            try {
              final images = await service.prepareChunkImages(
                scope: scope,
                items: chunk,
                previewUrlsByCropId: previewUrls,
              );
              if (_stopped) return const <String, dynamic>{};
              return await service.runReviewChunk(
                scope,
                chunkSize: chunk.length,
                forceRerun: forceRerun,
                cropIds: [for (final x in chunk) x.cropId],
                images: images,
              );
            } catch (e) {
              // 한 번은 다시 보낸다(시간 초과·연결 끊김). 두 번째도 실패하면 오류로 남긴다.
              final ids = [for (final x in chunk) x.cropId];
              final first = !ids.any(retried.contains);
              retried.addAll(ids);
              if (first) {
                sent.removeAll(ids);
                return const <String, dynamic>{'retry': true};
              }
              errors.add('${chunk.map((x) => x.problemNumber).join(',')}번 검수: $e');
              return const <String, dynamic>{};
            }
          }(),
      ]);
      var processed = 0;
      var retry = false;
      for (final r in results) {
        processed += (r['processed'] as num?)?.toInt() ?? 0;
        if (r['retry'] == true) retry = true;
      }
      total += processed;
      await reload();
      if (processed <= 0 && !retry) break;
    }
    // AI 검수를 끝내 받지 못한 문항은 조용히 넘어가지 않고 알린다(풀이·품질 검수 없이 뒤 단계로 가면 통과할 수 없다).
    if (!_stopped) {
      final left = [for (final x in items) if (x.mathStatus == 'pending' || !x.hasAiSolution) x.problemNumber];
      if (left.isNotEmpty) errors.add('${left.join(',')}번: AI 풀이·품질 검수를 받지 못했습니다. 이 문항만 다시 검수해 주세요.');
    }
    return total;
  }

  /// 이미 검수를 마친 소단원: 코드 정합성 점검 뒤 메타만 보충한다. 제안만 쌓고 반영은 소단원 확정 때 한다.
  /// 정합성 점검 결과는 [consistency] 에 남는다.
  Future<int> runMetaOnly() async {
    await reload();
    if (items.isEmpty) return 0;
    await _consistencyPass(<String>[]);
    if (_stopped) return 0;
    return _metaPass();
  }

  /// 작업 화면의 "V2 렌더 검수 다시"와 같다. 지금 카드로 원본과 다시 대조하고, 그림 크기가 어긋난 문항은
  /// 크기를 반영 대기 값으로 고쳐 한 번 더 대조한다. 반환: 대조한 문항 수
  Future<int> recheckRender() async {
    await reload();
    if (items.isEmpty || !service.hasGateway) return 0;
    await service.ensureSourcePdfs(scope, items, onProgress: _say);
    await loadPreviews(items, merge: false);
    var checked = await _renderCheckPass(only: items);
    if (_stopped) return checked;
    final sized = await _resizeFigures({for (final x in items) x.cropId});
    if (sized.isNotEmpty) {
      await reload();
      final sizedItems = [for (final x in items) if (sized.contains(x.cropId)) x];
      await loadPreviews(sizedItems);
      checked += await _renderCheckPass(only: sizedItems);
    }
    return checked;
  }

  /// 마지막 코드 정합성 점검 결과
  TextbookConsistencyReport consistency = TextbookConsistencyReport.empty;

  /// 코드 정합성 점검(AI 없음, 사양 5-2). 고칠 것은 반영 대기 값으로 쌓고 나머지는 준비됨을 막는 지적으로 남긴다.
  Future<void> _consistencyPass(List<String> notes) async {
    if (items.isEmpty) return;
    _say('정합성 점검 (${items.length}문항)');
    try {
      consistency = await service.runConsistencyCheck(scope, cropIds: [for (final x in items) x.cropId]);
      errors.addAll([for (final e in consistency.errors) '정합성 점검 $e']);
      if (consistency.fixed.isNotEmpty || consistency.flagged.isNotEmpty) notes.add(consistency.summary);
    } catch (e) {
      errors.add('정합성 점검: $e');
    }
    await reload();
  }

  /// 단원 기준 개념 후보로 개념·사고를 아직 고르지 않았거나 AI 풀이 뒤 시각 태그가 빈 문항을 메타 전용 AI 로 채운다.
  Future<int> _metaPass() async {
    var total = 0;
    final sent = <String>{};
    for (var round = 0; round < 60; round += 1) {
      if (_stopped) break;
      final todo = [for (final x in items) if (x.needsMetaPass && !sent.contains(x.cropId)) x];
      if (todo.isEmpty) break;
      final chunks = [
        for (var i = 0; i < todo.length && i < _metaChunkSize * _metaParallel; i += _metaChunkSize)
          todo.skip(i).take(_metaChunkSize).toList(),
      ];
      for (final c in chunks) {
        sent.addAll(c.map((x) => x.cropId));
      }
      _say('메타 보충 ${items.length - todo.length}/${items.length}');
      final results = await Future.wait([
        for (final chunk in chunks)
          () async {
            try {
              return await service.runMetaChunk(scope, cropIds: [for (final x in chunk) x.cropId]);
            } catch (e) {
              errors.add('${chunk.map((x) => x.problemNumber).join(',')}번 메타: $e');
              return const <String, dynamic>{};
            }
          }(),
      ]);
      var processed = 0;
      for (final r in results) {
        processed += (r['processed'] as num?)?.toInt() ?? 0;
      }
      total += processed;
      await reload();
      if (processed <= 0) break;
    }
    return total;
  }

  /// 해설 그림 찾기를 이번 실행에서 다시 해 본 문항(문항마다 한 번만 다시 한다)
  final Set<String> _solutionFigureRetried = {};

  bool _retriesSolutionFigures(TextbookProblemReviewItem x) =>
      x.solutionFigureSearchMissed && !_solutionFigureRetried.contains(x.cropId);

  /// 원본 해설에 그림이 있을 수 있는 문항만 해설 PDF 에서 그림을 찾아 잘라 붙인다. 반환: 그림이 붙은 crop_id.
  /// [retryMissed] 면 전에 찾아봤지만 못 찾았고 렌더 검수가 해설 그림 누락으로 판정한 문항도 한 번 더 찾는다.
  Future<Set<String>> _solutionFiguresPass({bool retryMissed = false}) async {
    // 이미 붙은 해설 그림의 정렬·가로 묶음을 지금 규칙으로 다시 계산한다(AI 없음, 바뀐 것만 저장).
    var rearranged = false;
    for (final x in items) {
      if (_stopped || x.solutionFigureAssets.isEmpty) continue;
      try {
        if (await service.rearrangeSolutionFigures(x)) rearranged = true;
      } catch (e) {
        errors.add('${x.problemNumber}번 해설 그림 정렬: $e');
      }
    }
    if (rearranged) await reload();
    final targets = [
      for (final x in items)
        if (x.needsSolutionFigures || (retryMissed && _retriesSolutionFigures(x))) x,
    ];
    if (targets.isEmpty) return const {};
    _solutionFigureRetried.addAll([for (final x in targets) if (x.solutionFigureSearchMissed) x.cropId]);
    _say('해설 그림 찾기 0/${targets.length}');
    final res = await service.extractSolutionFigures(
      scope,
      targets,
      onProgress: (done, total) => _say('해설 그림 찾기 $done/$total'),
      isCancelled: () => _stopped,
    );
    errors.addAll(res.errors);
    await reload();
    return res.withFigures;
  }

  Future<String> _answerSolutionCardUrl(TextbookProblemReviewItem it) async {
    final text = it.answerSolutionCardSource;
    final key = '${it.cropId}|answer_solution|${text.trim().hashCode}';
    final cached = _cardUrls[key];
    if (cached != null) return cached;
    try {
      final url = await service.renderAnswerSolutionCard(
        academyId: scope.academyId,
        item: it,
        solutionText: it.primarySolutionText,
        solutionKind: it.primarySolutionKind,
      );
      if (url.isNotEmpty) _cardUrls[key] = url;
      _solutionCardErrors.remove(it.cropId);
      return url;
    } catch (e) {
      // 카드를 못 찍은 문항은 해설을 검수할 수 없다. 이유를 렌더 검수에 함께 보내 준비됨을 막고 기록으로 남긴다.
      _solutionCardErrors[it.cropId] = solutionCardErrorText(e);
      errors.add('${it.problemNumber}번 정답·해설 카드: $e');
      return '';
    }
  }

  /// 정답·해설 카드를 V2 로 찍어 문항 카드·교재 원본과 함께 학생 시점 렌더 검수를 맡긴다.
  Future<int> _renderCheckPass({List<TextbookProblemReviewItem>? only}) async {
    final targets = (only ?? items.where((x) => x.needsRenderCheck)).toList();
    if (targets.isEmpty) return 0;

    // 문항 카드를 못 받은 문항은 대조 없이 지나가 고치기 전 판정이 그대로 남는다
    // (게이트웨이 저장소 연결이 잠깐 끊긴 경우). 다시 찍어 보고, 끝내 못 받으면 알린다.
    List<TextbookProblemReviewItem> missingCards() => [
          for (final it in targets)
            if (it.previewLookupKey.isNotEmpty && (previewUrls[it.cropId] ?? '').isEmpty) it,
        ];
    for (var attempt = 0; attempt < 2 && !_stopped; attempt += 1) {
      final missing = missingCards();
      if (missing.isEmpty) break;
      await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
      await loadPreviews(missing);
    }
    final noCard = missingCards();
    if (noCard.isNotEmpty) {
      errors.add('${noCard.map((x) => x.problemNumber).join(',')}번 문항 카드를 찍지 못해 원본 대조를 못 했습니다. 이어서 마무리를 다시 누르세요.');
    }

    Future<Map<String, dynamic>?> payload(TextbookProblemReviewItem it) async {
      final problemUrl = previewUrls[it.cropId] ?? '';
      var solUrl = '';
      var solError = '';
      if (it.primarySolutionText.isNotEmpty || it.displayAnswer.isNotEmpty) {
        solUrl = await _answerSolutionCardUrl(it);
        if (solUrl.isEmpty) solError = _solutionCardErrors[it.cropId] ?? '';
      }
      if (problemUrl.isEmpty && solUrl.isEmpty && solError.isEmpty) return null;
      final original = problemUrl.isEmpty ? const <String, dynamic>{} : await service.originalImagesJson(scope, it, problemUrl: problemUrl);
      final solutionOriginal = solUrl.isEmpty ? const <String, dynamic>{} : await service.solutionOriginalJson(scope, it, answerSolutionUrl: solUrl);
      return {
        'crop_id': it.cropId,
        'card_signature': it.renderCardSignature,
        if (problemUrl.isNotEmpty) 'problem_url': problemUrl,
        if (solUrl.isNotEmpty) 'answer_solution_url': solUrl,
        if (solError.isNotEmpty) 'answer_solution_error': solError,
        'solution_kind': it.primarySolutionKind,
        'has_solution_figures': it.solutionFigureAssets.isNotEmpty,
        'figure_at_card_width': it.figureAtCardWidth,
        'is_fill_in_blank': it.isFillInBlank,
        ...original,
        ...solutionOriginal,
      };
    }

    final chunks = <List<TextbookProblemReviewItem>>[
      for (var i = 0; i < targets.length; i += _renderCheckChunkSize) targets.skip(i).take(_renderCheckChunkSize).toList(),
    ];
    var checked = 0;
    var done = 0;
    var next = 0;
    Future<void> worker() async {
      while (next < chunks.length) {
        if (_stopped) return;
        final chunk = chunks[next++];
        try {
          final body = [
            for (final p in await Future.wait(chunk.map(payload)))
              if (p != null) p,
          ];
          if (body.isNotEmpty) {
            final res = await service.runRenderCheck(academyId: scope.academyId, items: body);
            checked += (res['processed'] as num?)?.toInt() ?? 0;
          }
        } catch (e) {
          errors.add('${chunk.map((x) => x.problemNumber).join(',')}번 V2 렌더 검수: $e');
        }
        done += chunk.length;
        _say('V2 렌더 검수 $done/${targets.length}');
      }
    }

    _say('V2 렌더 검수 0/${targets.length}');
    await Future.wait([
      for (var w = 0; w < _renderCheckParallel && w < chunks.length; w++) worker(),
    ]);
    await reload();
    return checked;
  }

  /// 원본 대조 수정 단계(textbook_problem_fix). 반환: 수정안을 만든 문항 수
  Future<int> _fixPass(List<TextbookProblemReviewItem> targets) async {
    var done = 0;
    final chunks = <List<TextbookProblemReviewItem>>[
      for (var i = 0; i < targets.length; i += _fixChunkSize) targets.skip(i).take(_fixChunkSize).toList(),
    ];
    for (var b = 0; b < chunks.length; b += 2) {
      if (_stopped) break;
      final batch = chunks.skip(b).take(2).toList();
      final end = (b * _fixChunkSize + batch.fold<int>(0, (s, c) => s + c.length)).clamp(1, targets.length);
      _say('원본·해설 PDF 대조 수정안 ${b * _fixChunkSize + 1}~$end/${targets.length}');
      final counts = await Future.wait([
        for (final chunk in batch)
          () async {
            try {
              final images = await service.prepareChunkImages(
                scope: scope,
                items: chunk,
                previewUrlsByCropId: previewUrls,
                includeSolution: true,
                includeSolutionPageFallback: true,
                allItems: allItems,
              );
              final ids = <String>[];
              for (final it in chunk) {
                if (images[it.cropId]?.original != null) {
                  ids.add(it.cropId);
                } else {
                  errors.add('${it.problemNumber}번: 본문 PDF 원본을 찍지 못함');
                }
              }
              if (ids.isEmpty) return 0;
              final res = await service.runFixPass(
                scope,
                cropIds: ids,
                images: {for (final id in ids) id: images[id]!},
              );
              return (res['processed'] as num?)?.toInt() ?? 0;
            } catch (e) {
              errors.add('${chunk.map((x) => x.problemNumber).join(',')}번 원본 대조: $e');
              return 0;
            }
          }(),
      ]);
      for (final c in counts) {
        done += c;
      }
    }
    return done;
  }

  /// 지금 본문·교재 원본으로 다시 풀어(math_only) 채점 정답·해설 정답과 대조한다.
  /// [logicRecheck] 면 해설 논리 오류 재확인이다: 정답 축이 통과여도, 마지막 풀이 뒤에 본문이 바뀐 문항이면 서버가 다시 푼다.
  Future<int> _mathResolvePass(List<TextbookProblemReviewItem> targets, {bool logicRecheck = false}) async {
    final todo = [for (final it in targets) if (_mathResolvedSig[it.cropId] != it.problemTextSignature) it];
    var done = 0;
    for (var i = 0; i < todo.length; i += _reviewChunkSize) {
      if (_stopped) break;
      final chunk = todo.skip(i).take(_reviewChunkSize).toList();
      _say('${logicRecheck ? '해설 논리 재확인' : '수학 재풀이'} ${i + 1}~${i + chunk.length}/${todo.length}');
      try {
        final images = await service.prepareChunkImages(
          scope: scope,
          items: chunk,
          previewUrlsByCropId: previewUrls,
          onlyMissingSolutions: true,
        );
        final res = await service.runReviewChunk(
          scope,
          chunkSize: chunk.length,
          mathOnly: true,
          logicRecheck: logicRecheck,
          cropIds: [for (final x in chunk) x.cropId],
          images: images,
        );
        done += (res['processed'] as num?)?.toInt() ?? 0;
        for (final x in chunk) {
          _mathResolvedSig[x.cropId] = x.problemTextSignature;
        }
      } catch (e) {
        errors.add('${chunk.map((x) => x.problemNumber).join(',')}번 재풀이: $e');
      }
    }
    return done;
  }

  /// 정답(+해설) 수정안을 반영 대기 값으로 쌓고 정답 축을 통과로 둔다.
  Future<void> _stageAnswer(
    TextbookProblemReviewItem it,
    String answer, {
    String? solutionTranscribed,
    String? solutionAnswer,
    required String note,
  }) =>
      service.stageChanges(
        cropId: it.cropId,
        patch: {
          'answer': answer,
          if (solutionTranscribed != null) 'solution_transcribed': solutionTranscribed,
          if (solutionAnswer != null) 'solution_answer': solutionAnswer,
        },
        note: note,
        mathStatus: 'clean',
      );

  /// 정답 수정안(합의된 정답·해설 정답)을 반영 대기 값으로 쌓는다. 반환: 정답 축이 통과가 된 crop id
  /// 넣어도 되는 값은 [TextbookProblemReviewItem.stageableAnswer] 가 정한다(사람이 고친 정답·정답표 보호).
  /// [withFixPass] 가 false 면 원본 대조 수정안 단계를 건너뛰고 수학 재풀이로만 다시 맞춘다.
  Future<List<String>> _bulkMathFixes(List<String> notes, {bool withFixPass = true}) async {
    final approved = <String>{};
    final needProposal = [
      for (final it in items)
        if (withFixPass &&
            it.mathStatus == 'issue' &&
            it.proposedAnswer == null &&
            !it.solutionAndAiAgreeAgainstExisting &&
            !it.existingConfirmedByAi &&
            !it.existingMatchesSolution &&
            it.canRenderOriginal)
          it,
    ];
    if (needProposal.isNotEmpty) {
      final n = await _fixPass(needProposal);
      if (n > 0) notes.add('원본·해설 대조 정답 수정안 $n문항');
      await reload();
    }

    final targets = [
      for (final it in items)
        if (it.mathStatus != 'approved' && it.mathStatus != 'clean' ||
            it.hasOpenFindings &&
                it.findings.any((f) => f['axis'] == 'validity' || '${f['check_key']}'.startsWith('load:answer')))
          it,
    ];
    var applied = 0;
    final modified = <String>{};
    for (var i = 0; i < targets.length; i++) {
      if (_stopped) break;
      final it = targets[i];
      final resolved = it.resolvedMathAnswer ?? it.existingAnswer.trim();
      if (resolved.isEmpty || resolved == '판단불가') continue;
      final ans = it.stageableAnswer(resolved);
      if (ans == null) continue;
      _say('정답 수정안 ${i + 1}/${targets.length}');
      try {
        await _stageAnswer(
          it,
          ans,
          solutionTranscribed: it.stageableSolutionTranscribed,
          solutionAnswer: it.stageableSolutionAnswer,
          note: '정답 수정안',
        );
        applied++;
        modified.add(it.cropId);
        approved.add(it.cropId);
      } catch (e) {
        errors.add('${it.problemNumber}번 정답 수정안: $e');
      }
    }
    if (applied > 0) notes.add('정답 수정안 $applied문항');
    if (_stopped) return approved.toList();
    await reload();

    final still = [for (final it in items) if (it.mathStatus == 'issue' && !modified.contains(it.cropId)) it];
    if (still.isNotEmpty) {
      final resolved = await _mathResolvePass(still);
      if (resolved > 0) {
        notes.add('수학 재풀이 $resolved문항');
        await reload();
        for (final it in items) {
          if (it.mathStatus != 'issue' || it.resolvedMathAnswer == null) continue;
          final ans = it.stageableAnswer(it.resolvedMathAnswer!);
          if (ans == null) continue;
          try {
            await _stageAnswer(it, ans, note: '재풀이 정답');
            approved.add(it.cropId);
          } catch (e) {
            errors.add('${it.problemNumber}번 재풀이 정답: $e');
          }
        }
      }
    }
    return approved.toList();
  }

  /// 공통 발문 중복·문항 유형을 규칙으로 고치고, 원본 대조 수정안(본문·선지·그림)을 반영한 뒤
  /// 바뀐 문항만 V2 로 다시 찍어 원본과 대조한다. 반환: 품질 승인 대상 crop id
  Future<List<String>> _bulkQualityFixes(List<String> notes) async {
    final approvedIds = <String>{};
    final scopedIds = {for (final x in items) x.cropId};

    final falseHeld = [
      for (final x in items)
        if (x.isEngineHeld &&
            (x.issueKind == 'data' ||
                x.hasPendingFixProposal ||
                x.proposalAlreadyReflectedInDb ||
                (x.renderChecks['problem_ok'] == true &&
                    x.renderChecks['fidelity_ok'] != false &&
                    x.renderChecks['issue_kind'] != 'engine')))
          x.cropId,
    ];
    final touched = <String>{};
    if (falseHeld.isNotEmpty) {
      await service.setEngineHold(falseHeld, hold: false);
      touched.addAll(falseHeld);
      await reload();
    }

    final (fixed, approvedByFix, again) = await _applyCommonStemDupFixes();
    if (fixed > 0) notes.add('공통 발문 중복 $fixed문항 수정($approvedByFix문항 승인)');
    touched.addAll(again);
    final kinds = await _applyQuestionKindFixes();
    if (kinds > 0) notes.add('문항 유형 $kinds문항 수정안');

    var recheck = <String>{...touched};
    var proposed = 0;
    var applied = 0;
    var heldEngine = 0;
    final checked = <String>{};
    final resized = <String>{};
    for (var round = 0; round < 2; round++) {
      if (_stopped) break;
      await reload();
      final fixTargets = [for (final x in items) if (x.needsFixPass && !x.figureSizeOnlyIssue) x];
      if (fixTargets.isNotEmpty) {
        proposed += await _fixPass(fixTargets);
        await reload();
      }
      if (_stopped) break;

      final done = await _applyPendingProposals(scopedIds);
      applied += done.length;
      recheck.addAll(done);
      touched.addAll(done);

      await reload();
      final pureEngines = [
        for (final x in items)
          if (!x.isEngineHeld &&
              x.qualityStatus == 'issue' &&
              (x.aiSuspectsEngine || '${x.fixProposal['kind'] ?? ''}' == 'engine') &&
              !_textProposalUsable(x) &&
              !x.hasPendingFigureProposal &&
              !x.hasFigures)
            x.cropId,
      ];
      if (pureEngines.isNotEmpty) {
        heldEngine += await service.setEngineHold(pureEngines, hold: true);
        await reload();
      }

      final changed = [
        for (final x in items)
          if (recheck.contains(x.cropId) && !x.isEngineHeld && x.canRenderOriginal) x,
      ];
      if (changed.isNotEmpty && !_stopped) {
        await loadPreviews(changed);
        await _renderCheckPass(only: changed);
        checked.addAll([for (final x in changed) x.cropId]);
      }
      recheck = {};
      if (_stopped) break;

      final sized = await _resizeFigures(scopedIds);
      if (sized.isNotEmpty) {
        resized.addAll(sized);
        touched.addAll(sized);
        await reload();
        final sizedItems = [for (final x in items) if (sized.contains(x.cropId)) x];
        await loadPreviews(sizedItems);
        await _renderCheckPass(only: sizedItems);
      }
      await reload();

      final postEngines = [
        for (final x in items)
          if (!x.isEngineHeld && x.qualityStatus == 'issue' && x.aiSuspectsEngine && !x.hasFigures) x.cropId,
      ];
      if (postEngines.isNotEmpty) {
        heldEngine += await service.setEngineHold(postEngines, hold: true);
        await reload();
      }
      if (!items.any((x) => x.needsFixPass && !x.figureSizeOnlyIssue)) break;
    }

    for (final x in items) {
      if (x.isEngineHeld) continue;
      if (x.qualityStatus == 'clean') {
        approvedIds.add(x.cropId);
      } else if (x.qualityStatus == 'issue' &&
          !checked.contains(x.cropId) &&
          !resized.contains(x.cropId) &&
          x.issueKind != 'figure' &&
          (x.fixProposal['text_matches_original'] == true || x.proposalAlreadyReflectedInDb)) {
        try {
          await service.stageChanges(cropId: x.cropId, note: '원본 대조 본문 일치', qualityStatus: 'clean');
          approvedIds.add(x.cropId);
        } catch (e) {
          errors.add('${x.problemNumber}번 판정: $e');
        }
      }
    }

    var healedMath = 0;
    for (final x in items) {
      if (x.mathStatus != 'issue' || x.resolvedMathAnswer == null) continue;
      final ans = x.stageableAnswer(x.resolvedMathAnswer!);
      if (ans == null) continue;
      try {
        await _stageAnswer(
          x,
          ans,
          solutionTranscribed: x.stageableSolutionTranscribed,
          solutionAnswer: x.stageableSolutionAnswer,
          note: '정답 수정안',
        );
        healedMath++;
      } catch (e) {
        errors.add('${x.problemNumber}번 정답 수정안: $e');
      }
    }

    if (proposed > 0) notes.add('원본 대조 수정안 $proposed문항');
    if (applied > 0) notes.add('수정안 $applied문항 반영 대기');
    if (checked.isNotEmpty) notes.add('바뀐 문항 재검수 ${checked.length}문항');
    if (resized.isNotEmpty) notes.add('그림 크기 조정 ${resized.length}문항');
    if (heldEngine > 0) notes.add('렌더 엔진 보류 $heldEngine문항');
    if (healedMath > 0) notes.add('복합 오류 정답 $healedMath문항');
    return approvedIds.toList();
  }

  static bool _textProposalUsable(TextbookProblemReviewItem it) =>
      it.hasPendingFixProposal && !it.fixProposalIsCommonStemDup && !it.commonStemDuplicated;

  static bool _onlyIssueIsCommonStemDup(TextbookProblemReviewItem it) {
    final qc = it.qualityChecks;
    final rc = it.renderChecks;
    return qc['choices_ok'] != false &&
        qc['figure_ok'] != false &&
        qc['latex_v2_ok'] != false &&
        qc['fidelity_ok'] != false &&
        rc['answer_ok'] != false &&
        rc['solution_ok'] != false &&
        rc['fidelity_ok'] != false &&
        !it.hasFigures &&
        (!it.hasPendingFixProposal || it.fixProposalIsCommonStemDup);
  }

  List<TextbookProblemReviewItem> get _commonStemDups => [
        for (final it in items)
          if (it.commonStemDuplicated && !it.isEngineHeld && (it.qualityStatus != 'approved' || !it.stage2Superseded)) it,
      ];

  List<TextbookProblemReviewItem> get _pendingProposals => [
        for (final it in items)
          if (!it.isEngineHeld &&
              (it.qualityStatus != 'approved' || !it.stage2Superseded) &&
              (_textProposalUsable(it) ||
                  it.hasPendingFigureProposal ||
                  (it.hasFigures && it.fixAppliedAt == null && (it.proposedFigureLayout != null || it.renderedFigureLayout.isNotEmpty))))
            it,
      ];

  /// 반환: (수정 문항 수, 그중 승인 수, 렌더 재검수할 crop id)
  Future<(int, int, List<String>)> _applyCommonStemDupFixes() async {
    var fixed = 0;
    var approved = 0;
    final recheck = <String>[];
    final touched = <String>{};
    var pending = _commonStemDups;
    for (var round = 0; round < 4 && pending.isNotEmpty; round++) {
      var progressed = false;
      for (final it in pending) {
        final fix = it.commonStemFix;
        if (fix == null) continue;
        final approve = _onlyIssueIsCommonStemDup(it);
        touched.add(it.cropId);
        try {
          await service.stageChanges(
            cropId: it.cropId,
            patch: {
              'stem': fix.stem,
              if (fix.commonStem != null) 'common_stem': fix.commonStem,
            },
            note: '공통 발문 중복 제거',
            qualityStatus: approve ? 'clean' : null,
          );
        } catch (e) {
          errors.add('${it.problemNumber}번: $e');
          continue;
        }
        progressed = true;
        fixed++;
        if (approve) {
          approved++;
        } else {
          recheck.add(it.cropId);
        }
      }
      if (!progressed) break;
      await reload();
      pending = [for (final x in _commonStemDups) if (!touched.contains(x.cropId)) x];
    }
    if (touched.isNotEmpty) {
      await loadPreviews([for (final x in items) if (touched.contains(x.cropId)) x]);
    }
    return (fixed, approved, recheck);
  }

  Future<int> _applyQuestionKindFixes() async {
    var n = 0;
    for (final it in [for (final x in items) if (x.questionKindMismatch) x]) {
      try {
        final kind = it.expectedQuestionKind;
        final changed = await service.stageChanges(
          cropId: it.cropId,
          patch: {
            'question_kind': kind,
            if (kind == 'objective' && it.answerChoiceCount > 0) 'allow_subjective': it.subjectiveAlsoPossible,
          },
          note: '문항 유형 규칙',
        );
        if (changed.isNotEmpty) n++;
      } catch (e) {
        errors.add('${it.problemNumber}번 유형: $e');
      }
    }
    if (n > 0) await reload();
    return n;
  }

  /// 수정안을 반영 대기 값으로 쌓는다. 원본에서 잘라낼 그림은 저장소에 올리고 자산 목록만 반영 대기에 넣는다.
  /// 반환: 바뀐 반영 대기 항목 키
  Future<List<String>> _applyFixFor(
    TextbookProblemReviewItem item, {
    String? stem,
    List<Map<String, dynamic>>? choices,
    List<String>? blankChoiceLabels,
    String? commonStem,
    Map<String, dynamic>? figureLayout,
    List<Map<String, dynamic>> figureCrops = const [],
    String? note,
  }) =>
      service.stageProblemFix(
        scope: scope,
        item: item,
        stem: stem,
        choices: choices,
        blankChoiceLabels: blankChoiceLabels,
        commonStem: commonStem,
        figureLayout: figureLayout,
        figureCrops: figureCrops,
        note: note,
      );

  /// 수정안(본문·선지·공통 발문·그림 배치·원본 크롭 그림)을 반영 대기 값으로 쌓는다(판정은 바꾸지 않음). 반환: 쌓은 crop id
  Future<List<String>> _applyPendingProposals(Set<String> onlyCropIds) async {
    final out = <String>[];
    final targets = [for (final it in _pendingProposals) if (onlyCropIds.contains(it.cropId)) it];
    for (var i = 0; i < targets.length; i++) {
      if (_stopped) break;
      final it = targets[i];
      final text = _textProposalUsable(it);
      final figure = it.hasPendingFigureProposal || (it.hasFigures && it.fixAppliedAt == null);
      _say('수정안 ${i + 1}/${targets.length}');
      try {
        final changed = await _applyFixFor(
          it,
          stem: text ? it.proposedStem : null,
          choices: text ? it.proposedChoices : null,
          blankChoiceLabels: text ? it.proposedBlankChoiceLabels : null,
          commonStem: text ? it.proposedCommonStem : null,
          figureLayout: figure
              ? (it.proposedFigureLayout ?? (it.renderedFigureLayout.isNotEmpty ? it.renderedFigureLayout : null))
              : null,
          figureCrops: figure ? it.proposedFigureCrops : const [],
          note: '원본 대조 수정안',
        );
        if (changed.isNotEmpty || it.hasFigures || it.proposalAlreadyReflectedInDb) {
          out.add(it.cropId);
        }
      } catch (e) {
        errors.add('${it.problemNumber}번 수정안: $e');
      }
    }
    return out;
  }

  /// 원본 대조에서 V2 그림 크기가 원본 비율을 벗어난 문항의 그림 폭을 1/비율 배로 고친다. 반환: 적용한 crop id
  Future<List<String>> _resizeFigures(Set<String> onlyCropIds) async {
    final out = <String>[];
    final doneSets = <String>{};
    for (final it in items) {
      if (_stopped) break;
      if (!onlyCropIds.contains(it.cropId)) continue;
      if (it.isEngineHeld) continue;
      if (it.solutionFigureNeedsResize) {
        try {
          if (await service.resizeSolutionFigures(it)) out.add(it.cropId);
        } catch (e) {
          errors.add('${it.problemNumber}번 해설 그림 크기: $e');
        }
      }
      if (!it.figureNeedsResize) continue;
      try {
        for (final id in await service.resizeFigureFromMeasuredRatio(it, doneSets, items)) {
          if (!out.contains(id)) out.add(id);
        }
      } catch (e) {
        errors.add('${it.problemNumber}번 그림 크기: $e');
      }
    }
    return out;
  }
}
