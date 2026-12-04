import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

const op = ArithmeticOp.integerSub;
TrainingRequest scope(List<int> digits,
        {bool zero = true, CarryFilter filter = CarryFilter.mixed}) =>
    TrainingRequest(
        digits: digits,
        carry: filter,
        allowZero: zero,
        count: 30,
        bands: List.filled(5, true),
        weights: List.filled(5, 1),
        seed: 17);

void main() {
  test('the original operand order determines the difference and skill', () {
    for (final (text, expected, skill) in [
      ('7−3', 4, IntegerSubtractionSkill.natural),
      ('3−7', -4, IntegerSubtractionSkill.belowZero),
      ('(+3) − (−7)', 10, IntegerSubtractionSkill.minusNegative),
      ('(-7)-3', -10, IntegerSubtractionSkill.minusPositive),
      ('(-3)-(-7)', 4, IntegerSubtractionSkill.negativePairPositive),
      ('(-7)-(-3)', -4, IntegerSubtractionSkill.negativePairNegative),
      ('(-7)-(-7)', 0, IntegerSubtractionSkill.equalNegatives),
      ('0-7', -7, IntegerSubtractionSkill.zeroMinusPositive),
      ('0-(-7)', 7, IntegerSubtractionSkill.zeroMinusNegative),
      ('(-7)-0', -7, IntegerSubtractionSkill.subtractZero),
      ('0-0', 0, IntegerSubtractionSkill.subtractZero),
    ]) {
      final item = parseIntegerSubtraction(text)!;
      expect(item.answer, BigInt.from(expected), reason: text);
      expect(item.skill, skill);
      expect(
          parseTrainingCalculation(op, item.display)!.operands, item.operands);
    }
    for (final bad in [
      '1-2-3',
      '(-1-2)',
      '1-(3',
      '1+(-3)',
      '1.5-1',
      '123456789-0',
      '1-(-999999999)'
    ]) {
      expect(parseIntegerSubtraction(bad), isNull, reason: bad);
    }
  });
  test('negative subtrahends add half a second to the matching signed addition',
      () {
    for (final (expression, equivalent, extra) in [
      ('3-7', '3+(-7)', 0),
      ('(-52)-38', '(-52)+(-38)', 0),
      ('3-(-7)', '3+7', 500),
      ('(-3)-(-7)', '(-3)+7', 500),
      ('(-7)-(-7)', '(-7)+7', 500),
      ('0-(-7)', '0+7', 500)
    ]) {
      final item = parseIntegerSubtraction(expression)!;
      final baseline = parseIntegerAddition(equivalent)!;
      expect(item.timeMs, baseline.timeMs + extra);
      expect(item.hasRegrouping, baseline.hasRegrouping);
      for (final grade in [1, 2, 3, 4]) {
        expect(item.cutoffMs(targetGrade: grade),
            baseline.cutoffMs(targetGrade: grade) + extra);
      }
    }
    expect(parseIntegerSubtraction('52-38')!.cutoffMs(),
        parseSubtractionList('52-38')!.cutoffMs());
  });
  test(
      'signed assessment banks cover nine skills without ordinary natural review',
      () {
    final request = scope([1, 1]);
    final bank = operationAssessmentPool(request, op);
    final expressions = bank.map((item) => item.expr).toSet();
    expect(expressions.length, bank.length);
    expect(
        expressions,
        containsAll([
          '3-7',
          '3-(-7)',
          '(-7)-3',
          '(-7)-(-3)',
          '(-3)-(-7)',
          '(-7)-(-7)',
          '(-7)-0',
          '0-7',
          '0-(-7)'
        ]));
    for (final q in bank) {
      final item = parseIntegerSubtraction(q.expr)!;
      final a = item.operands.first, b = item.operands.last;
      expect(a.isNegative || b.isNegative || a < b, isTrue);
      expect(q.answer, (a - b).toString());
    }
    for (final adaptive in [false, true]) {
      final deck = NaturalAssessmentDeck(request, operation: op);
      final first = {
        for (var i = 0; i < 9; i++)
          parseIntegerSubtraction(
                  deck.next(estimates: adaptive ? {} : null)!.expr)!
              .skill
      };
      expect(first.length, 9);
    }
    final fixed = generateTrainingSet(request, op);
    expect(fixed.short, isFalse);
    final chosen = fixed.items.map((q) => q.expr).toList();
    expect(chosen.toSet().length, 30);
    expect(generateTrainingSet(request, op).items.map((q) => q.expr), chosen);
    expect(expressions.containsAll(chosen), isTrue);
    expect(operationAssessmentPool(scope([1, 1, 1]), op), isEmpty);
  });
  test('width, zero and regrouping constraints also apply to sampled operands',
      () {
    final wide = operationAssessmentPool(
        scope([8, 1], zero: false, filter: CarryFilter.some), op);
    expect(wide, isNotEmpty);
    for (final q in wide) {
      final item = parseIntegerSubtraction(q.expr)!;
      expect(item.hasRegrouping, isTrue);
      expect(item.operands.map((n) => digitCount(n.abs())), [8, 1]);
      expect(item.operands.last, isNot(BigInt.zero));
    }
    final equal = operationAssessmentPool(scope([8, 8]), op);
    expect(
        equal.any((q) =>
            parseIntegerSubtraction(q.expr)!.skill ==
            IntegerSubtractionSkill.equalNegatives),
        isTrue);
  });
}
