import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mneme_flutter/screens/learning/addition_assessment_report_page.dart';

String plan([Map<String, int>? result]) => jsonEncode({
      'kind': 'natural_addition_assessment_v4',
      if (result != null) 'result': result,
    });

void main() {
  test('저장된 평가가 없는 과제에는 평가 행을 만들지 않는다', () {
    expect(
        additionGroupResultSummary(
            [null, '일반 과제', plan(), '{natural_addition_assessment_v4']),
        isNull);
  });
  test('하위 과제의 최신 결과를 합하고 무응답을 0% 정답률로 표시하지 않는다', () {
    final empty =
        plan({'answered': 0, 'correct': 0, 'reviewPoints': 3, 'timeouts': 3});
    expect(additionGroupResultSummary([empty]), '채점 0문항 · 시간 초과 3회 · 재연습 3점');
    expect(
        additionGroupResultSummary([
          plan({'answered': 5, 'correct': 4, 'reviewPoints': 1, 'timeouts': 0}),
          empty,
          plan(),
          '다른 과제',
        ]),
        '정답 4/5 · 시간 초과 3회 · 재연습 4점');
    expect(
        additionGroupResultSummary([
          empty,
          plan({'answered': 1, 'correct': 1})
        ]),
        '정답 1/1');
  });
}
