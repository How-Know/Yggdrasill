import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_student/widgets/math_latex_view.dart';
import 'package:yggdrasill_student/services/addition_profile.dart';
import 'package:yggdrasill_student/widgets/student_addition_profile_card.dart';
import 'package:yggdrasill_student/widgets/student_attendance_score_card.dart';

AdditionProfileRun run(Map<String, dynamic> result,
        {int day = 28, String version = 'v2', int grade = 4}) =>
    AdditionProfileRun.fromRow({
      'finished_at': '2026-11-${day}T03:00:00Z',
      'result': {
        'cutoffVersion': version,
        'targetGrade': grade,
        ...result,
      }
    });

AdditionProfile sampleProfile() => AdditionProfile([
      for (final (day, count) in [(28, 8), (25, 7), (22, 5), (19, 4)])
        run({
          'strengths': ['두 수 덧셈'],
          'practice': ['세 수 덧셈'],
          'unmeasured': ['연쇄 받아올림'],
          'itemOutcomes': [
            for (var i = 0; i < 10; i++)
              {
                'expression': '19+18+51',
                'outcome': i < count ? 'correct' : 'timeout'
              },
            {'expression': '2+3', 'outcome': 'correct'},
          ]
        }, day: day),
    ]);

void main() {
  test('과거 시간 초과 정답의 중복을 제거하고 유형이 누락된 응시는 전체로만 계산한다', () {
    final mixed = run({
      'answered': 2,
      'correct': 2,
      'timeouts': 2,
      'skipped': 1,
      'reviewItems': [
        {'expression': '19+18+51', 'reason': 'timeout', 'correct': true},
        {'expression': '21+18+51', 'reason': 'timeout'},
        {'expression': '2+3', 'reason': 'skip'},
      ]
    });
    expect(mixed.overall, (correct: 1, total: 4));
    expect(mixed.byType, isEmpty);
    expect(AdditionProfile([mixed]).historyLabel, '자연수 덧셈');
    final old = run({
      'answered': 0,
      'timeouts': 1,
      'reviewItems': [
        {'expression': '19+18+51', 'reason': 'timeout'}
      ]
    });
    expect(old.byType['2+2+2'], (correct: 0, total: 1));
  });

  test('같은 유형, 시간 기준 버전, 목표 등급의 응시만 비교하고 인식 실패를 제외한다', () {
    Map<String, dynamic> outcomes(String expression) => {
          'itemOutcomes': [
            {'expression': expression, 'outcome': 'wrong'},
            {'expression': expression, 'outcome': 'unreadable'},
          ]
        };
    final profile = AdditionProfile([
      sampleProfile().runs.first,
      run(outcomes('19+18+51'), version: 'v1'),
      run(outcomes('19+18+51'), grade: 1),
      run(outcomes('2+3')),
      run(outcomes('29+12+22'))
    ]);
    expect(profile.history.map((r) => r.tally),
        [(correct: 8, total: 10), (correct: 0, total: 1)]);
    expect(profile.example?.display, '19+18+51');
  });

  testWidgets('0/1과 0/3의 접힌 카드 높이는 출석과 같고 펼치면 기록과 연습만 표시한다', (tester) async {
    final profile = AdditionProfile([
      for (final (day, total) in [(29, 1), (28, 3)])
        run({
          'itemOutcomes': [
            for (var i = 0; i < total; i++)
              {'expression': '32+73+14', 'outcome': 'timeout'}
          ]
        }, day: day),
    ]);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [
      StudentAdditionProfileCard(
          profile: profile, failed: false, onRetry: () {}),
      const StudentAttendanceScoreCard(
          title: '출석 점수', score100: 73, subtitle: '상위 76.5% · 62등'),
    ]))));
    final cards = find.byType(StudentAttendanceScoreCard);
    expect(
        tester.getSize(cards.first).height, tester.getSize(cards.last).height);
    expect(find.text('0.0'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    await tester.tap(find.text('나의 연산'));
    await tester.pumpAndSettle();
    expect(find.text('3문제 연습'), findsOneWidget);
    expect(find.text('최근 시간 내 정답'), findsOneWidget);
    expect(find.text('유형별 현황'), findsNothing);
    expect(find.textContaining('11.29', findRichText: true), findsOneWidget);
    expect(find.textContaining('11.28', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('요약을 누르면 같은 카드 내부에서 펼쳐지고 폭과 글자 크기에 맞춰 단이 바뀐다', (tester) async {
    addTearDown(() => tester.view.resetPhysicalSize());
    addTearDown(() => tester.view.resetDevicePixelRatio());
    tester.view.devicePixelRatio = 1;
    for (final (width, scale, stacked) in [
      (820.0, 1.0, false),
      (320.0, 1.4, true)
    ]) {
      tester.view.physicalSize = Size(width, 1300);
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: StudentAdditionProfileCard(
                          key: ValueKey(width),
                          profile: sampleProfile(),
                          failed: false,
                          onRetry: () {}))))));
      expect(find.text('유형별 현황'), findsNothing);
      final unitRight = tester.getTopRight(find.text('%')).dx;
      final cardRight =
          tester.getTopRight(find.byType(StudentAdditionProfileCard)).dx;
      expect(cardRight - unitRight, closeTo(16, 1));
      await tester.tap(find.text('나의 연산'));
      await tester.pumpAndSettle();
      final history = tester.getTopLeft(find.text('시간 안에 맞힌 문제'));
      final practice = tester.getTopLeft(find.text('다음 연습'));
      if (stacked) {
        expect(practice.dy, greaterThan(history.dy));
      } else {
        expect(practice.dx, greaterThan(history.dx));
      }
      expect(find.text('목표 시간 10.75초'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('나의 연산'));
      await tester.pumpAndSettle();
      expect(find.text('유형별 현황'), findsNothing);
    }
  });

  testWidgets('추천 연습 세 문항을 풀고 돌아와도 같은 카드가 펼쳐져 있다', (tester) async {
    final profile = AdditionProfile([
      run({
        'itemOutcomes': [
          {'expression': '2+3', 'outcome': 'wrong'}
        ]
      })
    ]);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [
      StudentAdditionProfileCard(
          profile: profile, failed: false, onRetry: () {}),
    ]))));
    await tester.tap(find.text('나의 연산'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3문제 연습'));
    await tester.pump();
    for (var i = 0; i < 100 && find.byType(TextField).evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    final expressions = <String>{};
    for (var i = 0; i < 3; i++) {
      final expression =
          tester.widget<MathLatexView>(find.byType(MathLatexView)).latex;
      expressions.add(expression);
      if (i == 0) {
        await tester.enterText(find.byType(TextField), '999');
        await tester.tap(find.text('확인'));
        await tester.pump();
        expect(find.text('합을 다시 확인해 보세요.'), findsOneWidget);
      }
      await tester.enterText(find.byType(TextField),
          parseAdditionList(expression)!.sum.toString());
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(i == 2 ? '연습 마치기' : '다음 문제'));
      await tester.pumpAndSettle();
    }
    expect(expressions.length, 3);
    expect(find.text('다음 연습'), findsOneWidget);
  });
}
