import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart' show AdditionAssessmentSettings;

import '../../widgets/dialog_tokens.dart';

/// 홈 그룹 카드가 연산 테스트를 기존 5줄에 넣기 위한 값.
class AdditionCardSource {
  const AdditionCardSource({
    this.content,
    this.count,
    this.timeLimitMinutes,
  });

  final String? content;
  final int? count;
  final int? timeLimitMinutes;
}

class AdditionCardFacts {
  const AdditionCardFacts({
    required this.headline,
    required this.amountLabel,
    this.scoreLabel,
    this.lateCorrectCount,
    this.unknownCount,
    this.timeoutCount,
    this.reviewPoints,
  });

  /// 1행. `연산 · 자연수 덧셈`.
  final String headline;

  /// 3행 오른쪽. `10분 · 20문항`.
  final String amountLabel;

  /// 2행 오른쪽. 저장된 응시가 있을 때만.
  final String? scoreLabel;

  /// 펼친 뒤. 모든 저장 결과에 값이 있을 때만.
  final int? lateCorrectCount;
  final int? unknownCount;
  final int? timeoutCount;
  final int? reviewPoints;
}

/// 하위 과제가 모두 연산 테스트일 때만 카드 전체를 그 형식으로 본다.
AdditionCardFacts? additionCardFacts(Iterable<AdditionCardSource> sources) {
  final items = sources.toList(growable: false);
  if (items.isEmpty) return null;
  final plans = <Map>[];
  for (final item in items) {
    final plan = _additionPlan(item.content);
    if (plan == null) return null;
    plans.add(plan);
  }

  final labels = <String>[];
  for (final plan in plans) {
    final label = AdditionAssessmentSettings.fromPlan(plan).operationLabel;
    if (!labels.contains(label)) labels.add(label);
  }
  final headline = labels.length == 1
      ? '연산 · ${labels.first}'
      : '연산 · ${labels.first} 외 ${labels.length - 1}';

  var questions = 0;
  var sawQuestions = false;
  int? minutes;
  var mixedMinutes = false;
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final settings = AdditionAssessmentSettings.fromPlan(plans[i]);
    final count = item.count;
    if (count != null && count > 0) {
      questions += count;
      sawQuestions = true;
    } else if (!settings.byTime) {
      questions += settings.questionLimit;
      sawQuestions = true;
    }
    final planMinutes =
        settings.byTime ? (settings.timeLimitSec / 60).ceil() : null;
    final itemMinutes = item.timeLimitMinutes;
    final resolvedMinutes =
        (itemMinutes != null && itemMinutes > 0) ? itemMinutes : planMinutes;
    if (resolvedMinutes != null && resolvedMinutes > 0) {
      if (minutes == null) {
        minutes = resolvedMinutes;
      } else if (minutes != resolvedMinutes) {
        mixedMinutes = true;
      }
    }
  }
  final amountParts = <String>[
    if (minutes != null && !mixedMinutes) '$minutes분',
    if (sawQuestions && questions > 0) '$questions문항',
  ];

  var answered = 0;
  var correct = 0;
  var saved = 0;
  var points = 0;
  var timeouts = 0;
  var hasReview = true;
  var hasTimeouts = true;
  var autoRuns = 0, late = 0, unknown = 0;
  for (final plan in plans) {
    final result = plan['result'];
    if (result is! Map ||
        result['answered'] is! int ||
        result['correct'] is! int) {
      continue;
    }
    saved++;
    if (result['mode'] == 'automatic') {
      autoRuns++;
      late += (result['lateCorrect'] as int?) ?? 0;
      unknown += (result['skipped'] as int?) ?? 0;
    }
    answered += result['answered'] as int;
    correct += result['correct'] as int;
    if (result['reviewPoints'] case final int value) {
      points += value;
    } else {
      hasReview = false;
    }
    if (result['timeouts'] case final int value) {
      timeouts += value;
    } else {
      hasTimeouts = false;
    }
  }

  return AdditionCardFacts(
    headline: headline,
    amountLabel: amountParts.isEmpty ? '-' : amountParts.join(' · '),
    scoreLabel: saved == 0
        ? null
        : (answered == 0 ? '채점 0문항' : '정답 $correct/$answered'),
    lateCorrectCount: autoRuns == saved && late > 0 ? late : null,
    unknownCount: autoRuns == saved && unknown > 0 ? unknown : null,
    timeoutCount: saved > 0 && hasTimeouts ? timeouts : null,
    reviewPoints: saved > 0 && hasReview ? points : null,
  );
}

/// 펼친 하위 줄의 쪽·문항 자리. 연산 테스트가 아니면 null.
String? additionChildTrailing(AdditionCardSource source) {
  final plan = _additionPlan(source.content);
  if (plan == null) return null;
  final settings = AdditionAssessmentSettings.fromPlan(plan);
  final bits = <String>[];
  final count = source.count;
  if (count != null && count > 0) {
    bits.add('$count문항');
  } else if (!settings.byTime) {
    bits.add('${settings.questionLimit}문항');
  } else if ((source.timeLimitMinutes ?? 0) > 0) {
    bits.add('${source.timeLimitMinutes}분');
  } else if (settings.byTime) {
    bits.add(settings.limitLabel);
  }
  final result = plan['result'];
  if (result is Map && result['answered'] is int && result['correct'] is int) {
    final answered = result['answered'] as int;
    final correct = result['correct'] as int;
    bits.add(answered == 0 ? '채점 0문항' : '정답 $correct/$answered');
  }
  if (bits.isEmpty) return '-';
  return bits.join(' · ');
}

Map? _additionPlan(String? content) {
  if (content == null) return null;
  final Object? plan;
  try {
    plan = jsonDecode(content);
  } on FormatException {
    return null;
  }
  if (plan is! Map || !AdditionAssessmentSettings.supportsKind(plan['kind'])) {
    return null;
  }
  return plan;
}

/// 각 덧셈 하위 과제에 저장된 마지막 응시를 한 번씩 집계한다.
String? additionGroupResultSummary(Iterable<String?> contents) {
  final facts = additionCardFacts([
    for (final content in contents)
      if (_additionPlan(content) != null) AdditionCardSource(content: content),
  ]);
  if (facts == null || facts.scoreLabel == null) return null;
  return [
    facts.scoreLabel,
    if (facts.lateCorrectCount != null) '목표 시간 넘긴 정답 ${facts.lateCorrectCount}',
    if (facts.unknownCount != null) '모르겠어요 ${facts.unknownCount}',
    if (facts.timeoutCount != null) '시간 초과 ${facts.timeoutCount}회',
    if (facts.reviewPoints != null) '재연습 ${facts.reviewPoints}점',
  ].join(' · ');
}

class AdditionAssessmentReportPage extends StatelessWidget {
  const AdditionAssessmentReportPage({super.key, required this.content});

  final String content;

  @override
  Widget build(BuildContext context) {
    final decoded = jsonDecode(content.isEmpty ? '{}' : content);
    final plan = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
    final result = plan['result'] is Map
        ? Map<String, dynamic>.from(plan['result'] as Map)
        : null;
    return Scaffold(
      backgroundColor: kDlgBg,
      appBar: AppBar(
          backgroundColor: kDlgBg,
          foregroundColor: kDlgText,
          title: Text(plan['kind'] == AdditionAssessmentSettings.automaticKind
              ? '자동 연산 훈련 기록'
              : '연산 테스트 결과')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            result == null ? '아직 학생앱에서 응시하기 전입니다.' : _headline(result),
            style: const TextStyle(
                color: kDlgText,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                height: 1.4),
          ),
          if (result != null && result['mode'] == 'adaptive')
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('이번에 출제된 문항 기준입니다. 고정 균형 평가 점수와 직접 비교하지 않습니다.',
                  style: TextStyle(color: kDlgTextSub, height: 1.4)),
            ),
          const SizedBox(height: 16),
          if (result?['reviewItems'] case final List items)
            _block('재연습 ${items.length}점', [
              for (final row in items.whereType<Map>())
                '${row['expression']} · ${switch (row['reason']) {
                  'timeout' when row['inputState'] == 'blank' => '시간 초과 · 무응답',
                  'timeout' when row['correct'] == true => '시간 초과 · 정답',
                  'timeout' => '시간 초과',
                  'wrong' => '오답',
                  _ => '건너뜀',
                }}',
            ]),
          if (result?['mode'] == 'automatic')
            Text('목표 시간을 넘겨 맞힌 문제 ${result?['lateCorrect'] ?? 0}개'),
          if (plan['kind'] != AdditionAssessmentSettings.automaticKind) ...[
            _block('잘하는 부분', result?['strengths']),
            _block('추가 연습이 필요한 부분', result?['practice']),
            _block('아직 충분히 확인하지 못한 부분', result?['unmeasured']),
          ],
        ],
      ),
    );
  }

  String _headline(Map<String, dynamic> result) {
    final answered = result['answered'] ?? 0;
    final correct = result['correct'] ?? 0;
    final skipped = result['skipped'] ?? 0;
    final ms = (result['activeMs'] as num?)?.toInt() ?? 0;
    final seconds = ms ~/ 1000;
    final end = switch (result['status']) {
      'out_of_lives' => '생명력 소진 · ',
      'stopped' => '응시 중단 · ',
      _ => '',
    };
    return '$end응답 $answered · 정답 $correct · 건너뛰기 $skipped\n활성 시간 ${seconds ~/ 60}분 ${seconds % 60}초';
  }

  Widget _block(String title, Object? raw) {
    final lines = raw is List
        ? raw
            .map((value) => '$value')
            .where((value) => value.isNotEmpty)
            .toList()
        : const <String>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  color: kDlgText, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(lines.isEmpty ? '해당 없음' : lines.join('\n'),
              style: const TextStyle(color: kDlgTextSub, height: 1.4)),
        ],
      ),
    );
  }
}
