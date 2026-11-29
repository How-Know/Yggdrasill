import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasill_student/screens/addition_assessment_page.dart';
import 'package:yggdrasill_student/screens/textbook_solve_screen.dart';
import 'package:yggdrasill_student/services/student_api.dart';
import 'package:yggdrasill_student/widgets/addition_combo_indicator.dart';
import 'package:yggdrasill_student/widgets/pencil_input_pad.dart';
import 'package:yggdrasill_student/widgets/student_back_button.dart';

Future<void> openAssessment(WidgetTester tester, int questions,
    {bool repeat = false}) async {
  final group = HomeworkGroup.fromRow({
    'group_id': 'test',
    'content': jsonEncode({
      'mode': 'fixed',
      'stop': 'count',
      'questionLimit': questions,
      'items': [
        for (var i = 1; i <= questions; i++)
          {'expr': repeat ? '2+3' : '$i+1', 'answer': '${repeat ? 5 : i + 1}'},
      ],
    }),
  });
  await tester
      .pumpWidget(MaterialApp(home: AdditionAssessmentPage(group: group)));
  await tester.pump();
}

Future<void> submitAnswer(WidgetTester tester, int answer) async {
  final pad = tester.widget<PencilInputPad>(find.byType(PencilInputPad));
  pad.onStrokeStart!();
  pad.onInkCommitted!(true);
  pad.onRecognized('$answer');
  await tester.pump();
  await tester.tap(find.text('제출'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('두 자리 수 세 항은 10.75초에 하트를 하나 차감한다', (tester) async {
    final group = HomeworkGroup.fromRow({
      'group_id': 'test',
      'content': jsonEncode({
        'mode': 'fixed', 'stop': 'count', 'questionLimit': 2,
        'items': [
          {'expr': '19+18+51', 'answer': '88'},
          {'expr': '2+3', 'answer': '5'},
        ],
      }),
    });
    await tester.pumpWidget(MaterialApp(home: AdditionAssessmentPage(group: group)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10749));
    expect(find.text('제 1문제'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(3));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.text('제 2문제'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(2));
  });

  testWidgets('문항 시간 바와 세로 생명력은 문항별로 갱신된다', (tester) async {
    await openAssessment(tester, 5, repeat: true);
    await tester.pump();
    double remaining() => tester
        .widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .value!;
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(3));
    final hearts = find.byIcon(Icons.favorite_rounded);
    final back = tester.getRect(find.byType(StudentBackButton));
    final bar = tester.getRect(find.byType(LinearProgressIndicator));
    expect(bar.top, greaterThan(back.bottom + 8));
    expect(tester.getRect(hearts.first).top, greaterThan(back.bottom));
    expect(tester.getRect(hearts.first).left, greaterThan(bar.right));
    expect(tester.getRect(hearts.last).bottom,
        greaterThanOrEqualTo(bar.center.dy));
    expect(tester.getCenter(hearts.first).dx, tester.getCenter(hearts.last).dx);
    expect(tester.getCenter(hearts.last).dy,
        greaterThan(tester.getCenter(hearts.first).dy));
    await tester.pump(const Duration(milliseconds: 900));
    expect(remaining(), inExclusiveRange(0, 1));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('제 2문제'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(2));
    await submitAnswer(tester, 5);
    expect(find.text('제 3문제'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(2));
  });

  testWidgets('시간제 응시는 필기 모델 준비 신호 없이 전체 시간과 문항 시간이 흐른다', (tester) async {
    final group = HomeworkGroup.fromRow({
      'group_id': 'test',
      'content': jsonEncode({
        'mode': 'fixed',
        'stop': 'time',
        'timeLimitSec': 300,
        'scope': {
          'digits': [2, 2],
          'maxDigits': 2
        },
      }),
    });
    await tester
        .pumpWidget(MaterialApp(home: AdditionAssessmentPage(group: group)));
    await tester.pump();
    await tester.pump();
    expect(find.text('05:00'), findsOneWidget);
    expect(find.textContaining('필기 인식을 지원하지'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('04:59'), findsOneWidget);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        inExclusiveRange(0, 1));
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(2));
  });

  testWidgets('무응답 세 번이면 생명력 소진, 각 문항에 재연습 한 점', (tester) async {
    await openAssessment(tester, 8);
    for (var i = 0; i < 3; i++) {
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
    }
    expect(find.text('생명력을 모두 사용했어요'), findsOneWidget);
    expect(find.text('재연습 3점 · 시간 초과 3회'), findsOneWidget);
  });

  testWidgets('앱 복귀 시 남은 문항 시간부터 이어서 한 번만 차감한다', (tester) async {
    await openAssessment(tester, 4, repeat: true);
    await tester.pump(const Duration(milliseconds: 700));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.favorite_rounded), findsNWidgets(2));
  });

  testWidgets('필기 모델 준비 전에도 실제 펜 획을 받고 제출을 활성화한다', (tester) async {
    await openAssessment(tester, 2);
    final point = tester.getCenter(find.byType(PencilInputPad));
    final pen =
        await tester.startGesture(point, kind: PointerDeviceKind.stylus);
    await pen.moveBy(const Offset(10, 24));
    await pen.up();
    await tester.pump();
    final actions =
        tester.widget<TextbookSolveFabBar>(find.byType(TextbookSolveFabBar));
    expect(actions.pendingCount, 1);
    tester
        .state<PencilInputPadState>(find.byType(PencilInputPad))
        .clearStrokes();
  });

  testWidgets('시간 내 완성한 필기는 제출 버튼을 누르지 않아도 채점', (tester) async {
    await openAssessment(tester, 1);
    final pad = tester.widget<PencilInputPad>(find.byType(PencilInputPad));
    pad.onStrokeStart!();
    pad.onInkCommitted!(true);
    pad.onRecognized('2');
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.text('100.0%'), findsOneWidget);
    expect(find.text('재연습 0점 · 시간 초과 0회'), findsOneWidget);
  });

  testWidgets('도전 선택과 승급, 오답 및 건너뛰기, 마지막 최고 기록', (tester) async {
    await openAssessment(tester, 24);
    await tester.tap(find.text('콤보 도전'));
    await tester.pump();
    for (var i = 1; i <= 20; i++) {
      await submitAnswer(tester, i + 1);
      final label =
          {3: 'GOOD', 5: 'GREAT', 10: 'SUPER', 15: 'EXPERT', 20: 'PERFECT'}[i];
      if (label != null) expect(find.text(label), findsOneWidget);
      if (i == 19) expect(find.text('정답 · 다음 PERFECT'), findsOneWidget);
    }
    await submitAnswer(tester, 0);
    expect(find.text('오답'), findsOneWidget);
    expect(
        tester
            .widget<AdditionComboIndicator>(find.byType(AdditionComboIndicator))
            .streak,
        0);
    await submitAnswer(tester, 23);
    final swipe = tester.widget<TwoFingerHorizontalSwipe>(
        find.byType(TwoFingerHorizontalSwipe));
    swipe.onSwipe(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('건너뜀'), findsOneWidget);
    expect(
        tester
            .widget<AdditionComboIndicator>(find.byType(AdditionComboIndicator))
            .streak,
        0);
    await submitAnswer(tester, 25);
    expect(find.text('20연속'), findsOneWidget);
    expect(find.text('PERFECT'), findsOneWidget);
  });

  testWidgets('일반 진단은 즉시 피드백 없이 기존 채점을 사용한다', (tester) async {
    await openAssessment(tester, 2);
    await submitAnswer(tester, 2);
    expect(find.byType(AdditionComboIndicator), findsNothing);
    expect(find.text('콤보 도전'), findsNothing);
    await submitAnswer(tester, 0);
    expect(find.textContaining('50.0%'), findsOneWidget);
    expect(find.text('이번 판 최고 콤보'), findsNothing);
  });
}
