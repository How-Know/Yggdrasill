import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart' show AdditionAssessmentSettings;

import '../../widgets/dialog_tokens.dart';

/// 각 덧셈 하위 과제에 저장된 마지막 응시를 한 번씩 집계한다.
String? additionGroupResultSummary(Iterable<String?> contents) {
  var answered = 0;
  var correct = 0;
  var saved = 0;
  var points = 0;
  var timeouts = 0;
  var hasReview = true;
  var hasTimeouts = true;
  for (final content in contents) {
    if (content == null) {
      continue;
    }
    final Object? plan;
    try {
      plan = jsonDecode(content);
    } on FormatException {
      continue;
    }
    if (plan is! Map || !AdditionAssessmentSettings.supportsKind(plan['kind'])) {
      continue;
    }
    final result = plan['result'];
    if (result is! Map ||
        result['answered'] is! int ||
        result['correct'] is! int) {
      continue;
    }
    saved++;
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
  if (saved == 0) return null;
  return [
    answered == 0 ? '채점 0문항' : '정답 $correct/$answered',
    if (hasTimeouts) '시간 초과 $timeouts회',
    if (hasReview) '재연습 $points점',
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
          title: const Text('연산 테스트 결과')),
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
          _block('잘하는 부분', result?['strengths']),
          _block('추가 연습이 필요한 부분', result?['practice']),
          _block('아직 충분히 확인하지 못한 부분', result?['unmeasured']),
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
