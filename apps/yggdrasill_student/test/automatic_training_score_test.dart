import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_student/services/automatic_training_store.dart';
import 'package:yggdrasill_student/widgets/automatic_training_score.dart';
import 'package:yggdrasill_student/widgets/arithmetic_operation_board.dart';
import 'package:yggdrasill_student/widgets/automatic_training_report.dart';

const _expressions = [
  '21 + 12',
  '31 - 12',
  '3 × 4',
  '12 ÷ 3',
  '(-5) + 2',
  '3 - 7',
  '(-3) × 4',
  '(-12) ÷ 3',
  '1/3 + 1/6',
  '1/3 - 1/6',
  '1/3 × 3/5',
  '1/3 ÷ 3/5',
];

Map sampleScoreRow(ArithmeticOp op,
    {String day = '2026-12-04',
    String? expression,
    bool correct = true,
    double timeFactor = 1,
    String method = 'handwriting'}) {
  final calc =
      parseTrainingCalculation(op, expression ?? _expressions[op.index])!;
  final q = AutoQuestion(op, op, TrainingIntent.diagnose, null, calc, true);
  return q
      .answer(
          key: '$day/${op.name}/${calc.display}',
          day: day,
          raw: correct ? calc.answer.toString() : '9999',
          inputMethod: method,
          grade: 2,
          inputMs: (calc.cutoffMs(targetGrade: 4) * timeFactor).round())
      .data;
}

AutoTrainingRun sampleScoreRun(List<Map> history, List<Map> events,
        {int? grade = 2}) =>
    AutoTrainingRun.fromMap({
      'id': '00000014-0000-4000-8000-000000000001',
      'training_day': '2026-12-05',
      'target_grade': grade,
      'revision': 1,
      'budget_ms': 300000,
      'active_ms': 300000,
      'item_ms': 0,
      'done': true,
      'events': events,
      'history': history,
    });

void main() {
  Future<void> show(WidgetTester t, List<Map> prior, List<Map> current,
      {int? grade = 2}) async {
    await t.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: Scaffold(
            body: SingleChildScrollView(
                child: AutomaticTrainingScorePanel(
                    run: sampleScoreRun(prior, current, grade: grade))))));
    await t.pumpAndSettle();
  }

  Future<void> toggle(WidgetTester t, String title) async {
    final header = find.text(title);
    await t.ensureVisible(header);
    await t.pumpAndSettle();
    await t.tap(header);
    await t.pumpAndSettle();
  }

  Future<void> showTypes(WidgetTester t, List<Map> prior, List<Map> current,
      {int? grade = 2}) async {
    // Complete the other operations without introducing timed strength or speed evidence.
    final scored = [...prior, ...current]
        .where((e) =>
            e['inputMethod'] == 'handwriting' &&
            e['independent'] == true &&
            (e['outcome'] == 'correct' || e['outcome'] == 'wrong'))
        .map((e) => e['op'])
        .toSet();
    await show(
        t,
        [
          for (final op
              in ArithmeticOp.values.where((op) => !scored.contains(op.name)))
            {
              ...sampleScoreRow(op,
                  day: '2026-12-01',
                  expression: op == ArithmeticOp.add ? '111 + 222' : null),
              'timeValid': false
            },
          ...prior,
        ],
        current,
        grade: grade);
    await toggle(t, '강한 유형');
    await toggle(t, '약한 유형');
  }

  testWidgets(
      'sections open independently and details list all of the training day in order',
      (t) async {
    final r = sampleScoreRun([
      for (final op
          in ArithmeticOp.values.where((op) => op != ArithmeticOp.add))
        sampleScoreRow(op),
      sampleScoreRow(ArithmeticOp.sub, expression: '31 - 14'),
      sampleScoreRow(ArithmeticOp.add,
          day: '2026-12-05', expression: '23 + 11'),
    ], [
      {
        ...sampleScoreRow(ArithmeticOp.add,
            day: '2026-12-05', expression: '24 + 12', correct: false),
        'inputMs': 2350
      },
      {
        ...sampleScoreRow(ArithmeticOp.mul,
            day: '2026-12-05', expression: '4 × 2'),
        'outcome': 'unknown',
        'inputMs': null,
        'timeValid': false
      },
      {
        ...sampleScoreRow(ArithmeticOp.add,
            day: '2026-12-05', expression: '24 + 12'),
        'intent': 'practice',
        'independent': false,
        'inputMs': 9500,
        'timeValid': false
      },
    ]);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: AutomaticTrainingReport(run: r, onClose: () {}))));
    for (final title in ['강한 유형', '약한 유형', '상세내역']) {
      expect(find.text(title), findsOneWidget);
    }
    final table = find.byType(Table);
    expect(table, findsNothing);
    await toggle(t, '강한 유형');
    expect(table, findsNothing);
    await toggle(t, '상세내역');
    final rows = t.widget<Table>(table).children;
    expect(rows.length, 5);
    String value(int row, int col) =>
        (((rows[row].children[col] as Padding).child) as Text).data!;
    final expected = [...r.previous, ...r.events].where((e) => e.day == r.day);
    expect([for (int i = 1; i < rows.length; i++) value(i, 1)],
        expected.map((e) => e.data['expression']).toList());
    expect([for (int i = 1; i < rows.length; i++) value(i, 2)],
        ['정답', '오답', '건너뜀', '정답']);
    expect(value(2, 3), '2.4초');
    expect(value(3, 3), '미측정');
    expect(value(4, 3), '미측정');
    await toggle(t, '약한 유형');
    expect(table, findsOneWidget);
    await toggle(t, '상세내역');
    expect(table, findsNothing);
  });

  testWidgets(
      'empty day has a collapsed, reopenable history on a narrow screen',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AutomaticTrainingReport(
                run: sampleScoreRun([sampleScoreRow(ArithmeticOp.add)], []),
                onClose: () {}))));
    expect(find.text('0문제'), findsOneWidget);
    expect(find.text('오늘 기록된 풀이가 없어요.'), findsNothing);
    await toggle(t, '상세내역');
    expect(find.text('오늘 기록된 풀이가 없어요.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'weak types distinguish submitted errors, slow corrects and skips',
      (t) async {
    final wrong = sampleScoreRow(ArithmeticOp.add, correct: false);
    final slow =
        sampleScoreRow(ArithmeticOp.add, expression: '23 + 15', timeFactor: 2);
    final unknown = {...wrong, 'outcome': 'unknown', 'response': null};
    await showTypes(t, [], [wrong]);
    expect(find.text('정확도 부족'), findsOneWidget);
    expect(find.textContaining('정답률 0% (0/1)'), findsOneWidget);
    await showTypes(t, [], [slow]);
    expect(find.text('속도 부족'), findsOneWidget);
    expect(find.textContaining('정답률 100% (1/1)'), findsOneWidget);
    await showTypes(t, [], [wrong, slow]);
    expect(find.text('정확도·속도 부족'), findsOneWidget);
    expect(find.textContaining('정답률 50% (1/2)'), findsOneWidget);
    await showTypes(t, [], [unknown]);
    expect(find.text('건너뛴 풀이 확인'), findsOneWidget);
    expect(find.textContaining('정답률'), findsNothing);
    await showTypes(t, [], [
      wrong,
      {...slow, 'timeValid': false}
    ]);
    expect(find.textContaining('정답률 50% (1/2)'), findsOneWidget);
    expect(find.textContaining('시간 초과'), findsNothing);
    await showTypes(t, [], [
      wrong,
      {...slow, 'timeValid': false},
      {
        ...sampleScoreRow(ArithmeticOp.add, expression: '25 + 12'),
        'timeValid': false
      }
    ]);
    expect(find.text('정확도 부족'), findsNothing);
  });
  testWidgets(
      'goal bar locates scores below, at and above their training target',
      (t) async {
    final goal = find.byKey(const ValueKey('training-goal-marker'));
    final current = find.byKey(const ValueKey('training-score-marker'));
    final rows = [for (final op in ArithmeticOp.values) sampleScoreRow(op)];
    await show(t, [], [rows.first]);
    expect(goal, findsNothing);
    await show(t, [], rows, grade: 2);
    expect(find.textContaining('2등급 훈련 목표'), findsOneWidget);
    expect(t.getCenter(current).dx, lessThan(t.getCenter(goal).dx));
    await show(t, [], rows, grade: 4);
    expect(t.getCenter(current).dx, closeTo(t.getCenter(goal).dx, 0.01));
    expect(find.text('목표 도달'), findsOneWidget);
    await show(t, [], rows, grade: null);
    expect(find.text('공통 훈련 기준 10,000점'), findsOneWidget);
    final fast = [
      for (final op in ArithmeticOp.values) sampleScoreRow(op, timeFactor: .125)
    ];
    await show(t, [], fast);
    expect(t.getCenter(current).dx, greaterThan(t.getCenter(goal).dx));
    expect(find.textContaining('점 높아요'), findsOneWidget);
    await show(t, [], [
      ...rows.skip(1),
      {...rows.first, 'timeValid': false}
    ]);
    expect(goal, findsOneWidget);
    expect(current, findsNothing);
    expect(find.text('내 점수 측정 중'), findsOneWidget);
  });
  testWidgets(
      'red deficits use the personal cutoff and only measured correct times',
      (t) async {
    final slow = {
      ...sampleScoreRow(ArithmeticOp.add),
      'targetMs': 6000,
      'inputMs': 9000
    };
    final wrong =
        sampleScoreRow(ArithmeticOp.add, expression: '23 + 15', correct: false);
    await showTypes(t, [], [slow, wrong]);
    expect(find.text('정확도·속도 부족'), findsOneWidget);
    final speed = find.text('속도 −33.3%');
    final accuracy = find.text('정확도 −50%p');
    expect(speed, findsOneWidget);
    expect(accuracy, findsOneWidget);
    for (final f in [accuracy, speed]) {
      final widget = t.widget<Text>(f);
      final spans = (widget.textSpan as TextSpan).children!;
      expect(spans.last.style?.color, Theme.of(t.element(f)).colorScheme.error);
    }
    expect(find.textContaining('내 평균 9.0초 · 목표 평균 6.0초'), findsOneWidget);
    // A previous grade's stored cutoff must not become today's goal.
    await showTypes(
        t,
        [],
        [
          {...slow, 'targetGrade': 3, 'targetMs': 1000},
          wrong
        ],
        grade: 2);
    expect(find.text('속도 −88.9%'), findsNothing);
    await showTypes(t, [], [
      {...slow, 'timeValid': false},
      wrong
    ]);
    expect(find.text('속도 −33.3%'), findsNothing);
  });
  testWidgets('only the three common score lines align to the center',
      (t) async {
    await show(
        t, [for (final op in ArithmeticOp.values) sampleScoreRow(op)], []);
    final middle = t.getCenter(find.byType(AutomaticTrainingScorePanel)).dx;
    for (final f in [
      find.byKey(const ValueKey('score-headline')),
      find.textContaining('정확도 6,000점'),
      find.text('오늘 변동 없음')
    ]) {
      expect(t.getCenter(f).dx, closeTo(middle, 1));
    }
    expect(t.getCenter(find.text('종합 연산력')).dx, lessThan(middle));
    final goal = t.getRect(find.byKey(const ValueKey('training-goal-marker')));
    final badge = t.getRect(find.textContaining('2등급 훈련 목표'));
    expect(goal.center.dx, inInclusiveRange(badge.left - 15, badge.right + 15));
    expect(badge.bottom, lessThan(goal.top));
  });
  testWidgets(
      'operation board counts only independently answered operations and reveals at twelve',
      (t) async {
    final first =
        sampleScoreRow(ArithmeticOp.add, day: '2026-12-05', correct: false);
    final second = sampleScoreRow(ArithmeticOp.sub, day: '2026-12-05');
    for (final (prior, current, count) in <(List<Map>, List<Map>, int)>[
      ([], [], 0),
      ([], [first, first], 1),
      (
        [first],
        [
          second,
          {...sampleScoreRow(ArithmeticOp.mul), 'outcome': 'unknown'},
          {...sampleScoreRow(ArithmeticOp.div), 'independent': false},
          sampleScoreRow(ArithmeticOp.rationalAdd, day: '2026-10-01')
        ],
        2
      ),
    ]) {
      await show(t, prior, current);
      expect(find.text('12개 연산 중 $count개 확인'), findsOneWidget);
      final mark = t.widget<ArithmeticOperationBoard>(
          find.byType(ArithmeticOperationBoard));
      expect(mark.measured.length, count);
      if (count == 2) expect(mark.previous, {ArithmeticOp.add});
      for (final label in ['종합 연산력', '자연수 덧셈 연산력', '강한 유형', '약한 유형', '첫 기준점']) {
        expect(find.text(label), findsNothing);
      }
    }
    final rows = [
      for (final op in ArithmeticOp.values)
        sampleScoreRow(op, day: '2026-12-05')
    ];
    await show(t, rows.take(11).toList(), [
      {...rows.last, 'outcome': 'unknown'}
    ]);
    expect(find.text('12개 연산 중 11개 확인'), findsOneWidget);
    await show(t, rows.take(11).toList(), [rows.last]);
    final full = t.widget<ArithmeticOperationBoard>(
        find.byType(ArithmeticOperationBoard));
    expect(full.compact, true);
    expect(full.measured.length, 12);
    expect(full.previous.length, 11);
    expect(find.text('종합 연산력'), findsOneWidget);
    expect(find.text('약한 유형'), findsOneWidget);
    expect(find.text('잠정 점수'), findsOneWidget);
    expect(find.text('첫 기준점'), findsOneWidget);
  });
  testWidgets(
      'opening a report paints history first, then the new part of each sign',
      (t) async {
    final run = sampleScoreRun([
      sampleScoreRow(ArithmeticOp.add),
      sampleScoreRow(ArithmeticOp.integerAdd),
    ], [
      sampleScoreRow(ArithmeticOp.rationalAdd, day: '2026-12-05'),
      sampleScoreRow(ArithmeticOp.mul, day: '2026-12-05'),
    ]);
    await t.pumpWidget(MaterialApp(
        home:
            Scaffold(body: AutomaticTrainingReport(run: run, onClose: () {}))));
    final board = find.byType(ArithmeticOperationBoard);
    Future<List<bool>?> ink() {
      final paint = t
          .widget<CustomPaint>(
              find.descendant(of: board, matching: find.byType(CustomPaint)))
          .painter!;
      return t.runAsync(() async {
        final recorder = ui.PictureRecorder();
        paint.paint(Canvas(recorder), const Size(108, 108));
        final picture = recorder.endRecording();
        final image = await picture.toImage(108, 108);
        final data =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        bool green(int x, int y) {
          final i = (108 * y + x) * 4;
          return data.getUint8(i + 1) > data.getUint8(i) + 50 &&
              data.getUint8(i + 3) > 230;
        }

        // Low, middle, high on +; low and high on ×; below the unused minus sign.
        final result = [
          green(10, 44),
          green(10, 25),
          green(10, 8),
          green(10, 100),
          green(10, 68),
          green(68, 44)
        ];
        image.dispose();
        picture.dispose();
        return result;
      });
    }

    expect(await ink(), [false, false, false, false, false, false]);
    await t.pump(const Duration(milliseconds: 800));
    expect(await ink(), [true, true, false, false, false, false]);
    expect(find.text('12개 연산 중 2개 확인'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1100));
    expect(await ink(), [true, true, true, true, false, false]);
    expect(find.text('12개 연산 중 4개 확인'), findsOneWidget);
  });

  testWidgets(
      'known progress replays on entry and reduced motion goes directly to the total',
      (t) async {
    final prior = {ArithmeticOp.add, ArithmeticOp.integerAdd};
    Future<void> open({bool reduced = false}) async {
      await t.pumpWidget(MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
              body: MediaQuery(
                  data: MediaQueryData(disableAnimations: reduced),
                  child: ArithmeticOperationBoard(
                      measured: prior, previous: prior, total: 12)))));
    }

    await open();
    expect(find.text('12개 연산 중 0개 확인'), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('12개 연산 중 2개 확인'), findsOneWidget);
    await open(reduced: true);
    expect(find.text('12개 연산 중 2개 확인'), findsOneWidget);
  });

  testWidgets('daily loss, gain and zero use the same measured scope',
      (t) async {
    final yesterday = [
      for (final op in ArithmeticOp.values) sampleScoreRow(op)
    ];
    final miss = sampleScoreRow(ArithmeticOp.add,
        day: '2026-12-05', expression: '23 + 15', correct: false);
    await show(t, yesterday, [miss]);
    expect(find.text('9,583점'), findsOneWidget);
    expect(find.text('오늘 −417점'), findsOneWidget);
    expect(find.textContaining('정확도 5,750점 (−250)'), findsOneWidget);
    expect(find.textContaining('속도 3,833점 (−167)'), findsOneWidget);
    await show(t, [...yesterday, miss], []);
    expect(find.text('오늘 −417점'), findsOneWidget);
    await show(t, yesterday, [
      {...miss, 'independent': false}
    ]);
    expect(find.text('오늘 변동 없음'), findsOneWidget);
    final slow = [
      for (final op in ArithmeticOp.values) sampleScoreRow(op, timeFactor: 2)
    ];
    await show(t, slow, [
      sampleScoreRow(ArithmeticOp.add, day: '2026-12-05', expression: '23 + 15')
    ]);
    expect(find.text('오늘 +83점'), findsOneWidget);
    await show(t, [], [
      {...miss, 'outcome': 'correct', 'timeValid': false}
    ]);
    expect(find.text('12개 연산 중 1개 확인'), findsOneWidget);
    expect(find.text('0점'), findsNothing);
  });
  testWidgets(
      'distinct top three each, no manufactured weaknesses or practice credit',
      (t) async {
    final base = [
      for (final op in ArithmeticOp.values)
        sampleScoreRow(op, correct: op.index < 6, timeFactor: .65)
    ];
    await showTypes(t, base, []);
    expect(find.text('시간 내 정답 1'), findsNWidgets(3));
    expect(find.text('정확도 부족'), findsNWidgets(3));
    final perfect = [
      for (final op in ArithmeticOp.values) sampleScoreRow(op, timeFactor: .65)
    ];
    await showTypes(t, perfect, [
      {...perfect.last, 'independent': false, 'outcome': 'wrong'}
    ]);
    expect(find.text('시간 내 정답 1'), findsNWidgets(3));
    expect(find.text('아직 확인된 유형이 없어요.'), findsOneWidget);
    await show(t, perfect, [
      sampleScoreRow(ArithmeticOp.add, method: 'keyboard', day: '2026-12-05')
    ]);
    expect(find.text('종합 연산력'), findsNothing);
  });
}
