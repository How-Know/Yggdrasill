import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

const today = '2026-12-05', tomorrow = '2026-12-06';
TrainingEvidence response(AutoQuestion q, String? raw,
        {int ms = 1000,
        int? grade = 4,
        String day = today,
        String key = 'one'}) =>
    q.answer(
        key: key,
        day: day,
        raw: raw,
        inputMs: ms,
        inputMethod: 'keyboard',
        grade: grade);
AutoQuestion next(List<TrainingEvidence> rows,
        {String day = today, int seed = 14}) =>
    nextAutoQuestion(rows, seed: seed, day: day, step: rows.length);
void main() {
  test(
      'worksheet items keep the assessed subtype and a reproducible answer across all operations',
      () {
    final examples = {
      ArithmeticOp.add: '19 + 18 + 51',
      ArithmeticOp.sub: '63 - 27',
      ArithmeticOp.mul: '13 × 4',
      ArithmeticOp.div: '17 ÷ 5',
      ArithmeticOp.integerAdd: '(-7) + 4',
      ArithmeticOp.integerSub: '4 - (-7)',
      ArithmeticOp.integerMul: '(-3) × (-4)',
      ArithmeticOp.integerDiv: '(-24) ÷ 4',
      ArithmeticOp.rationalAdd: '2 1/3 + 1/3',
      ArithmeticOp.rationalSub: '(-1/3) - 1/2',
      ArithmeticOp.rationalMul: '0.1(6) × 1/3',
      ArithmeticOp.rationalDiv: '(-1/3) ÷ 2/5',
    };
    for (final entry in examples.entries) {
      final op = entry.key;
      final source = parseTrainingCalculation(op, entry.value)!;
      final bank = arithmeticWorksheetBank(op, source, 73);
      expect(bank.length, 25);
      expect(bank.first['expr'], source.display);
      expect(bank, arithmeticWorksheetBank(op, source, 73));
      expect(bank.map((q) => q['expr']).toSet().length, greaterThan(1),
          reason: op.name);
      for (final item in bank) {
        final q = parseTrainingCalculation(op, item['expr']!)!;
        expect(autoTrainingType(op, q), autoTrainingType(op, source));
        expect(item['answer'],
            q is ProductCalculation ? q.answerLabel : q.answer.toString());
      }
    }
    final q = AutoQuestion(
        ArithmeticOp.div,
        ArithmeticOp.div,
        TrainingIntent.review,
        null,
        parseTrainingCalculation(ArithmeticOp.div, '17 ÷ 5')!,
        true);
    expect(response(q, '3,2').correct, true);
    expect(response(q, '3,1').correct, false);
  });
  test(
      'new assignments carry sign, denominator, reciprocal and pace evidence independently',
      () {
    final q = next([]);
    final calc = q.calculation as RationalCalculation;
    final opposite = '${-calc.answer.numerator}/${calc.answer.denominator}';
    final sign = response(q, opposite);
    final denominator = response(q, '9999');
    final slow = response(q, calc.answer.toString(),
        ms: calc.cutoffMs(targetGrade: 4) + 1);
    for (final (first, expected, op) in [
      (sign, TrainingIntent.probe, ArithmeticOp.integerAdd),
      (denominator, TrainingIntent.probe, ArithmeticOp.rationalAdd),
      (slow, TrainingIntent.fluency, ArithmeticOp.rationalAdd),
    ]) {
      final history = [first];
      final follow = next(history, day: tomorrow, seed: 71);
      expect(follow.intent, expected);
      expect(follow.op, op);
      history.add(response(follow, follow.calculation.answer.toString(),
          day: tomorrow));
      if (expected == TrainingIntent.probe) {
        final practice = next(history, day: tomorrow);
        expect(practice.intent, TrainingIntent.practice);
        history.add(response(practice, practice.calculation.answer.toString(),
            day: tomorrow));
      }
      final back = next(history, day: tomorrow);
      expect(back.intent, TrainingIntent.transfer);
      expect(back.op, q.op);
      expect(back.calculation.display, isNot(q.calculation.display));
      expect(history.skip(1).every((e) => !e.independent), true);
    }
    final div =
        parseTrainingCalculation(ArithmeticOp.rationalDiv, '2/3 ÷ 4/9')!;
    final d = AutoQuestion(ArithmeticOp.rationalDiv, ArithmeticOp.rationalDiv,
        TrainingIntent.diagnose, null, div, true);
    expect(next([response(d, '8/27')]).focus, TrainingFocus.reciprocal);
  });
  test(
      'all twelve direct baskets, due reviews, deterministic restart and three late answers',
      () {
    final rows = <TrainingEvidence>[];
    for (var i = 0; i < 12; i++) {
      final q = next(rows);
      expect(q.intent, TrainingIntent.diagnose);
      final e = response(q, q.calculation.answer.toString(), key: '$i');
      rows.add(e);
    }
    expect(rows.map((e) => e.op).toSet().length, 12);
    final due = next(rows, day: '2026-12-07');
    expect(due.intent, TrainingIntent.review);
    final restored = rows.map((e) => TrainingEvidence(e.data)).toList();
    expect(next(restored, day: '2026-12-07').calculation.display,
        due.calculation.display);
    final late = <TrainingEvidence>[];
    for (var i = 0; i < 12; i++) {
      final q = next(late);
      late.add(response(q, q.calculation.answer.toString(), ms: 60000));
    }
    expect(late.where((e) => e.slow).length, 12);
  });
  test(
      'score replay of common basket, independent of targets, with no upper cap',
      () {
    for (final (multiple, total) in [
      (0.5, 8000),
      (1.0, 10000),
      (2.0, 11000),
      (4.0, 12000),
      (8.0, 13000)
    ]) {
      for (final grade in [1, 4, null]) {
        final rows = <TrainingEvidence>[];
        for (final day in [today, tomorrow]) {
          for (final op in ArithmeticOp.values) {
            rows.add(TrainingEvidence({
              'domain': 'common',
              'version': autoMeasurementVersion,
              'op': op.name,
              'key': '$day/${op.name}',
              'expression': '$day/${op.name}',
              'day': day,
              'independent': true,
              'outcome': 'correct',
              'commonMs': 8000,
              'inputMs': (8000 / multiple).round(),
              'timeValid': true,
              'targetGrade': grade
            }));
          }
        }
        final score = commonAutoScore([...rows, ...rows], tomorrow)!;
        expect(score.accuracy, 6000);
        expect(score.accuracy + score.speed, total);
        expect(commonAutoScore(rows.skip(1).toList(), tomorrow), isNull);
        rows.first.data['timeValid'] = false;
        expect(commonAutoScore(rows, tomorrow), isNull);
        rows.first.data['timeValid'] = true;
        rows.first.data['domain'] = 'unit';
        expect(commonAutoScore(rows, tomorrow), isNull);
      }
    }
  });
  test(
      'training goals use the existing grade cutoffs on the common score scale',
      () {
    expect(autoTrainingGoalScore(null), 10000);
    for (var grade = 4; grade <= 9; grade++) {
      expect(autoTrainingGoalScore(grade), 10000);
    }
    for (var grade = 1; grade < 4; grade++) {
      expect(autoTrainingGoalScore(grade),
          greaterThan(autoTrainingGoalScore(grade + 1)));
    }
  });
  test('unconfirmed input is retried; no timing-only errors or indirect credit',
      () {
    final q = next([]);
    expect(() => response(q, '1/'), throwsFormatException);
    final e = response(q, null);
    expect(e.data['outcome'], 'unknown');
    expect(e.data['timeValid'], false);
    expect(
        response(q, q.calculation.answer.toString(), ms: 0).data['timeValid'],
        false);
  });
}
