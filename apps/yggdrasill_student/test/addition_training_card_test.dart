import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasill_student/screens/homework_screen.dart';
import 'package:yggdrasill_student/services/homework_session.dart';
import 'package:yggdrasill_student/services/student_api.dart';
import 'package:yggdrasill_student/widgets/addition_training_cover.dart';

void main() {
  testWidgets('과제 카드가 실제 배정 설정과 기존 문항 수 과제를 표시한다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 1800);
    addTearDown(tester.view.reset);
    HomeworkGroup group(String id, Map<String, Object> settings) =>
        HomeworkGroup.fromRow({
          'group_id': id,
          'group_title': '임의 과제명',
          'phase': 1,
          'content': jsonEncode(
              {'kind': 'natural_addition_assessment_v4', ...settings}),
        });
    HomeworkSession.instance.syncFromGroups([
      group('timed',
          {'stop': 'time', 'operationLabel': '받아올림 덧셈', 'timeLimitSec': 420}),
      group('old', {'stop': 'count', 'timeLimitSec': 300, 'questionLimit': 18}),
    ]);
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: HomeworkScreen())));
    await tester.pump();
    expect(find.text('연산 트레이닝'), findsNWidgets(2));
    expect(find.text('받아올림 덧셈, 7분'), findsOneWidget);
    expect(find.text('자연수 덧셈, 18문항'), findsOneWidget);
    expect(find.byType(AdditionTrainingCover), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
    HomeworkSession.instance.syncFromGroups([]);
  });

  testWidgets('표지 크기에 비례해 같은 간격의 모눈과 두 칸짜리 기호를 그린다', (tester) async {
    for (final side in [80.0, 126.72]) {
      await tester.pumpWidget(Center(
          child: SizedBox.square(
        dimension: side,
        child: const AdditionTrainingCover(),
      )));
      final u = side / 4;
      final ink = paints;
      for (var i = 1; i < 4; i++) {
        ink.line(p1: Offset(i * u, 0), p2: Offset(i * u, side));
      }
      for (var i = 1; i < 4; i++) {
        ink.line(p1: Offset(0, i * u), p2: Offset(side, i * u));
      }
      ink.rect(
          rect: Rect.fromCenter(
              center: Offset(side - u, u), width: 2 * u, height: u / 4));
      ink.rect(
          rect: Rect.fromCenter(
              center: Offset(side - u, u), width: u / 4, height: 2 * u));
      expect(find.byType(CustomPaint), ink);
    }
  });
}
