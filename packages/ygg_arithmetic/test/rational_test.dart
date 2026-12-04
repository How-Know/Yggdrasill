import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

const add = ArithmeticOp.rationalAdd,
    sub = ArithmeticOp.rationalSub,
    mul = ArithmeticOp.rationalMul,
    div = ArithmeticOp.rationalDiv;
RationalCalculation item(ArithmeticOp op, String expression) =>
    parseRationalCalculation(op, expression)!;
TrainingRequest scope(
        {int limit = 12,
        RationalFormat format = RationalFormat.all,
        RationalCourse course = RationalCourse.middle,
        CarryFilter filter = CarryFilter.mixed,
        int seed = 17}) =>
    TrainingRequest(
        digits: [1, 1],
        carry: filter,
        allowZero: true,
        count: 20,
        bands: List.filled(5, true),
        weights: List.filled(5, 1),
        seed: seed,
        denominatorLimit: limit,
        rationalCourse: course,
        rationalFormat: format);

void main() {
  test('fraction, mixed, decimal, recurring and ink spellings are exact', () {
    for (final (raw, value) in [
      ('2/4', '1/2'),
      ('1/-2', '-1/2'),
      ('−.50', '-1/2'),
      ('-2 1/3', '-7/3'),
      (r'-2\,\frac{1}{3}', '-7/3'),
      ('(−7)/(3)', '-7/3'),
      (r'\frac{-14}{6}', '-7/3'),
      ('0.(3)', '1/3'),
      ('0.1(6)', '1/6'),
      ('0.(9)', '1'),
      ('0.(09)', '1/11'),
      (r'-1.2\overline{34}', '-611/495'),
      (r'0.\dot{1}2\dot{3}', '41/333'),
      ('0.3\u0307', '1/3'),
      ('0/-17', '0'),
      ('1.00000000000000000001', '100000000000000000001/100000000000000000000'),
    ]) {
      expect(parseRationalAnswer(raw).toString(), value, reason: raw);
    }
    for (final bad in [
      '',
      '/',
      '1/0',
      '1/',
      '1..2',
      '3/2/4',
      '1 3/2',
      '0.()',
      '0.333…',
      '2^3',
      '2+1',
      '1e-3',
      'NaN'
    ]) {
      expect(parseRationalAnswer(bad), isNull, reason: bad);
    }
    expect(item(div, '1 ÷ 3').accepts('0.333'), false);
    expect(item(div, '1 ÷ 3').accepts('0.(3)'), true);
  });
  test(
      'operations preserve operands, steps, signs, and notation on a math-widget round trip',
      () {
    for (final (op, expression, answer, shape) in [
      (add, '1/6 + 1/4', '5/12', RationalShape.sharedFactor),
      (add, '1/3 + 1/6', '1/2', RationalShape.expandLeft),
      (sub, '1/6 - 1/3', '-1/6', RationalShape.expandRight),
      (sub, '1/3 - (-1/2)', '5/6', RationalShape.coprime),
      (add, '(-1/2) + 2/4', '0', RationalShape.cancellation),
      (add, '1 3/4 + 2 1/2', '17/4', RationalShape.mixedCarry),
      (sub, '2 1/4 - 1 2/3', '7/12', RationalShape.mixedBorrow),
      (add, '0.8 + 0.35', '23/20', RationalShape.decimalPaddedCarry),
      (sub, '0.6 - 0.29', '31/100', RationalShape.decimalPaddedBorrow),
      (add, '(-1/2) + 0.75', '1/4', RationalShape.decimalFraction),
      (mul, '2/3 × 9/4', '3/2', RationalShape.crossBoth),
      (mul, '0.3 × 0.2', '3/50', RationalShape.decimalProduct),
      (div, '(-7) ÷ 2', '-7/2', RationalShape.integerRatio),
      (div, '2/3 ÷ 4/9', '3/2', RationalShape.reciprocalBoth),
      (div, '0.45 ÷ 0.3', '3/2', RationalShape.decimalByDecimal),
      (div, '0 ÷ (-2/3)', '0', RationalShape.zeroLeft),
      (sub, '0.1(6) - 1/3', '-1/6', RationalShape.delayedRepeat),
      (add, '0.(3) + 0.(6)', '1', RationalShape.twoRepeat),
    ]) {
      final q = item(op, expression);
      expect(q.answer.toString(), answer, reason: expression);
      expect(q.shape, shape, reason: expression);
      final rendered = item(op, arithmeticLatex(q.display));
      expect(rendered.answer, q.answer);
      expect(rendered.skillId, q.skillId);
      expect(q.cutoffMs(targetGrade: 1),
          lessThanOrEqualTo(q.cutoffMs(targetGrade: 4)));
    }
    expect(item(div, '1/2 ÷ 3').steps, contains('역수'));
    expect(item(div, '6 ÷ 8').resultReduction, true);
    expect(item(mul, '0.3 × 0.2').hasRegrouping, false);
    expect(item(add, '1/6 + 1/3').hasRegrouping, true);
    expect(item(mul, '2/3 × 9/4').crossCount, 2);
    for (final expr in [
      '1/2 ÷ 0',
      '1/2 ÷ 0/3',
      '6 ÷ 3',
      '1/0 ÷ 2',
      '1/2 ÷ (3',
      '1 ÷ 2 ÷ 3'
    ]) {
      expect(parseRationalCalculation(div, expr), isNull, reason: expr);
    }
  });
  test(
      'answer-pattern feedback uses exact matches and leaves other errors unclassified',
      () {
    expect(item(add, '1/2 + 1/3').possibleErrors('2/5'),
        [RationalAnswerPattern.combineDenominators]);
    expect(item(div, '2/3 ÷ 4/5').possibleErrors('8/15'),
        contains(RationalAnswerPattern.noReciprocal));
    expect(item(div, '2/3 ÷ 4/5').possibleErrors('6/5'),
        contains(RationalAnswerPattern.reciprocalOfDividend));
    expect(item(mul, '(-1/2) × 0.6').possibleErrors('0.3'),
        contains(RationalAnswerPattern.oppositeSign));
    expect(item(mul, '0.3 × 0.2').possibleErrors('0.6'),
        contains(RationalAnswerPattern.decimalShift));
    expect(item(add, '1/6 + 1/3').possibleErrors('2/4'), isEmpty);
    expect(item(add, '1/6 + 1/3').possibleErrors('99'), isEmpty);
    expect(item(mul, '99999989/99999979 × 99999971/99999941').timeMs,
        greaterThan(30000));
  });
  test(
      'all primary structures are generated; every observed signed skill supports three distinct review items',
      () {
    final shapes = <RationalShape>{};
    for (final op in [add, sub, mul, div]) {
      final bank = rationalCandidates(op,
          denominatorLimit: 24, course: RationalCourse.legacy, seed: 17);
      final bySkill = <String, RationalCalculation>{};
      for (final q in bank) {
        final a = q.operands.first.value, b = q.operands.last.value;
        final n = a.numerator,
            d = a.denominator,
            m = b.numerator,
            e = b.denominator;
        final (num, den) = switch (op) {
          ArithmeticOp.rationalAdd => (n * e + m * d, d * e),
          ArithmeticOp.rationalSub => (n * e - m * d, d * e),
          ArithmeticOp.rationalMul => (n * m, d * e),
          _ => (n * e, d * m)
        };
        expect(q.answer.numerator * den, q.answer.denominator * num);
        expect(q.answer.denominator.sign, 1);
        expect(q.answer.numerator.gcd(q.answer.denominator), BigInt.one);
        bySkill.putIfAbsent(q.skillId, () => q);
        shapes.add(q.shape);
      }
      final shapesPerOp = {add: 23, sub: 23, mul: 17, div: 19};
      expect(bank.map((q) => q.shape).toSet().length, shapesPerOp[op]);
      for (final q in bySkill.values) {
        final review = rationalPractice(q, 17, course: RationalCourse.legacy);
        expect(review.toSet().length, 3, reason: q.display);
        expect(review.first, q.display);
        expect(review.every((s) => item(op, s).skillId == q.skillId), true);
      }
    }
    expect(shapes, RationalShape.values.toSet());
  });
  test('reciprocity and the larger signed magnitude survive review', () {
    for (final (expr, inverse) in [
      ('2/3 × 3/2', true),
      ('(-2/3) × (-3/2)', true),
      ('(-2/3) × 3/2', false),
      ('2/3 × (-3/2)', false),
    ]) {
      expect(item(mul, expr).shape == RationalShape.inverse, inverse);
    }
    for (final (op, expr, expected) in [
      (add, '(-5/8) + 2/3', 'positiveLarger'),
      (add, '(-6/8) + 2/3', 'negativeLarger'),
      (add, '2/3 + (-5/8)', 'positiveLarger'),
      (add, '2/3 + (-2/3)', 'equal'),
      (sub, '5/8 - 2/3', 'negativeLarger'),
      (sub, '(-5/8) - (-2/3)', 'positiveLarger'),
    ]) {
      final q = item(op, expr);
      expect(q.magnitudeCase, expected);
      final review = rationalPractice(q, 42);
      expect(review.toSet().length, 3, reason: expr);
      expect(review.map((s) => item(op, s).skillId), everyElement(q.skillId));
    }
  });
  test(
      'natural steps apply regrouping across the decimal point and integer places',
      () {
    final plain = item(add, '2/11 + 3/11'), carry = item(add, '4/11 + 6/11');
    expect(plain.skillId, isNot(carry.skillId));
    expect(plain.naturalSteps.single.skillIds,
        contains('addition.basic.no_carry'));
    expect(
        carry.naturalSteps.single.skillIds, contains('addition.basic.carry'));
    expect(carry.naturalSteps.single.toJson()['direct'], false);
    expect(carry.timeMs - plain.timeMs, 350);
    expect(carry.cutoffMs(), greaterThan(plain.cutoffMs()));
    final borrow = item(sub, '21/31 - 6/31').naturalSteps.single;
    expect(borrow.regroups, 1);
    expect(
        borrow.skillIds,
        contains(analyzeSubtractionOperands([BigInt.from(21), BigInt.from(6)])!
            .skill
            .id));
    for (final (op, expression, count) in [
      (add, '8.1 + 3.2', 1),
      (add, '9.99 + 0.01', 3),
      (sub, '12.8 - 4.2', 1),
      (sub, '10.00 - 0.01', 3),
      (add, '8.1 + 3', 1),
      (add, '(-12.8) + 4.2', 1),
      (sub, '4.2 - 12.8', 1),
    ]) {
      expect(item(op, expression).naturalSteps.single.regroups, count,
          reason: expression);
    }
    expect(item(add, '8.1 + 3.2').shape, RationalShape.decimalAlignedCarry);
    expect(item(sub, '12.8 - 4.2').shape, RationalShape.decimalAlignedBorrow);
    expect(item(add, '1/6 + 1/4').naturalSteps.map((s) => s.expression),
        ['1×2', '1×3', '2+3']);
    expect(item(div, '2/3 ÷ 4/9').naturalSteps.map((s) => s.expression),
        ['1×3', '1×2']);
  });
  test('course scopes persist through selection and review', () {
    expect(RationalCourse.fromPlan(null), RationalCourse.legacy);
    for (final op in [add, sub, mul, div]) {
      final middle = rationalCandidates(op);
      expect(
          middle
              .expand((q) => q.operands)
              .any((t) => t.notation == RationalNotation.mixed),
          false);
      final elementary =
          rationalCandidates(op, course: RationalCourse.elementary);
      expect(elementary, isNotEmpty);
      expect(elementary.every(RationalCourse.elementary.allows), true);
      final request = scope(course: RationalCourse.elementary);
      final fixed = generateTrainingSet(request, op);
      expect(fixed.short, false);
      final deck = NaturalAssessmentDeck(request, operation: op);
      for (final row in [
        ...fixed.items,
        for (var i = 0; i < 20; i++) deck.next(estimates: i.isOdd ? {} : null)!
      ]) {
        final q = item(op, row.expr);
        expect(q.answer.isNegative, false);
        expect(
            q.operands.any((t) =>
                t.value.isNegative || t.notation == RationalNotation.recurring),
            false);
      }
      final mixed = elementary.where(
          (q) => q.operands.any((t) => t.notation == RationalNotation.mixed));
      expect(mixed, isNotEmpty);
      final focus = op == add
          ? RationalShape.mixedCarry
          : op == sub
              ? RationalShape.mixedBorrow
              : RationalShape.mixedImproper;
      final source = mixed.firstWhere((q) => q.shape == focus);
      expect(rationalPractice(source, 7), isEmpty);
      final review =
          rationalPractice(source, 7, course: RationalCourse.elementary);
      expect(review.toSet().length, 3);
      expect(
          review.map((s) => item(op, s)).every((q) =>
              q.skillId == source.skillId &&
              RationalCourse.elementary.allows(q)),
          true);
    }
  });
  test('versioned timing anchors and required conversion decisions', () {
    for (final (op, expression, time, cutoff) in [
      (add, '1/6 + 1/4', 5700, 10500),
      (sub, '2 1/4 - 1 2/3', 8200, 14250),
      (mul, '2/3 × 9/4', 5100, 9750),
      (div, '(-7) ÷ 2', 5250, 10000),
      (add, '0.1(6) + 1/3', 9280, 16000)
    ]) {
      final q = item(op, expression);
      expect([q.timeMs, q.cutoffMs(targetGrade: 4)], [time, cutoff]);
    }
    expect(item(add, '1/2 + 0.5').commonDenominator, false);
    expect(item(add, '0.(3) + 0.25').commonDenominator, true);
    final zero = item(sub, '0/2 - 0/4');
    expect(rationalPractice(zero, 17).toSet().length, 3);
  });
  for (final op in [add, sub, mul, div]) {
    test('${op.name} scope is preserved by fixed, timed and adaptive selection',
        () {
      final request = scope(
          limit: 6, format: RationalFormat.fractions, filter: CarryFilter.some);
      final fixed = generateTrainingSet(request, op);
      expect(fixed.short, false, reason: fixed.note);
      final bank = operationAssessmentPool(request, op);
      final valid = bank.map((q) => q.expr).toSet();
      expect(valid.length, bank.length);
      expect(valid.containsAll(fixed.items.map((q) => q.expr)), true);
      expect(generateTrainingSet(request, op).items.map((q) => q.expr),
          fixed.items.map((q) => q.expr));
      for (final row in bank) {
        final q = item(op, row.expr);
        expect(row.answer, q.answer.toString());
        expect(row.skillId, q.skillId);
        expect(row.hasCarry, true);
        expect(
            q.operands.every((t) =>
                t.notation == RationalNotation.integer ||
                t.writtenFraction && t.rawDenominator <= BigInt.from(6)),
            true);
      }
      final deck = NaturalAssessmentDeck(request, operation: op);
      final seen = <String>{};
      for (var i = 0; i < 20; i++) {
        final row = deck.next(estimates: i.isEven ? {} : null)!;
        expect(valid, contains(row.expr));
        expect(seen.add(row.expr), true);
      }
      for (final f in [
        RationalFormat.decimals,
        RationalFormat.conversion,
        RationalFormat.recurring
      ]) {
        final rows = operationAssessmentPool(scope(format: f), op);
        expect(rows, isNotEmpty);
        for (final row in rows.take(60)) {
          final operands = item(op, row.expr).operands;
          expect(
              switch (f) {
                RationalFormat.decimals => operands.every((t) => [
                      RationalNotation.integer,
                      RationalNotation.decimal
                    ].contains(t.notation)),
                RationalFormat.recurring =>
                  operands.any((t) => t.notation == RationalNotation.recurring),
                _ => operands.any((t) => t.writtenFraction) &&
                    operands.any((t) => t.notation == RationalNotation.decimal),
              },
              true);
        }
      }
    });
  }
}
