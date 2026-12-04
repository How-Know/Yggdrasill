import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

const op = ArithmeticOp.integerAdd;
TrainingRequest request(List<int> digits,
        {CarryFilter carry = CarryFilter.mixed}) =>
    TrainingRequest(
        digits: digits,
        carry: carry,
        allowZero: true,
        count: 30,
        bands: List.filled(5, true),
        weights: List.filled(5, 1),
        seed: 17);

void main() {
  test(
      'signed sums preserve order, signs and the correct absolute-value baseline',
      () {
    for (final (raw, answer, skill) in [
      ('(−7) + (-3)', -10, IntegerAdditionSkill.negative),
      ('(-7)+3', -4, IntegerAdditionSkill.negativeFirstNegativeSum),
      ('3+(-7)', -4, IntegerAdditionSkill.positiveFirstNegativeSum),
      ('(-3)+7', 4, IntegerAdditionSkill.negativeFirstPositiveSum),
      ('7+(-3)', 4, IntegerAdditionSkill.positiveFirstPositiveSum),
      ('(+7) + (−7)', 0, IntegerAdditionSkill.cancel),
      ('0+(-7)', -7, IntegerAdditionSkill.zero),
      ('0+0', 0, IntegerAdditionSkill.zero),
    ]) {
      final item = parseIntegerAddition(raw)!;
      expect(item.answer, BigInt.from(answer));
      expect(item.skill, skill);
      expect(parseIntegerAddition(item.display)!.operands, item.operands);
    }
    for (final invalid in [
      '1+2+3',
      '(-1+2)',
      '(-1)+',
      '(-1+3',
      '1-(-3)',
      '1+100000000',
      '4.5+1'
    ]) {
      expect(parseIntegerAddition(invalid), isNull, reason: invalid);
    }
    final negative = parseIntegerAddition('(-7)+(-3)')!;
    expect(negative.cutoffMs(), parseAdditionList('7+3')!.cutoffMs() + 750);
    final mixed = parseIntegerAddition('(-52)+38')!;
    for (final grade in [1, 2, 3, 4]) {
      expect(mixed.cutoffMs(targetGrade: grade),
          parseSubtractionList('52-38')!.cutoffMs(targetGrade: grade) + 1500);
    }
    expect(mixed.cutoffMs(), parseIntegerAddition('38+(-52)')!.cutoffMs());
    expect(parseIntegerAddition('(-52)+52')!.cutoffMs(),
        lessThan(mixed.cutoffMs()));
    expect(parseSignedAnswer('−4'), BigInt.from(-4));
    expect(parseSignedAnswer('+4'), BigInt.from(4));
    expect(parseSignedAnswer('3-4'), isNull);
    expect(parseSignedAnswer('0xff'), isNull);
  });

  test(
      'fixed, timed and adaptive pools respect scope and both operand positions',
      () {
    final r = request([1, 1]);
    final pool = operationAssessmentPool(r, op);
    final expressions = pool.map((q) => q.expr).toSet();
    expect(expressions.length, pool.length);
    expect(expressions,
        containsAll(['3+(-7)', '(-7)+3', '(-7)+7', '(-7)+0', '0+(-7)']));
    final fixed = generateTrainingSet(r, op);
    expect(fixed.short, isFalse, reason: fixed.note);
    final chosen = fixed.items.map((q) => q.expr).toSet();
    expect(chosen.length, 30);
    expect(fixed.items.any((q) {
      final item = parseIntegerAddition(q.expr)!;
      return item.operands.first.isNegative &&
          item.operands.last.sign > 0 &&
          chosen.contains(
              analyzeIntegerAddition(item.operands.last, item.operands.first)!
                  .display);
    }), isTrue);
    for (final adaptive in [true, false]) {
      final deck = NaturalAssessmentDeck(r, operation: op);
      final skills = {
        for (var i = 0; i < 7; i++)
          parseIntegerAddition(
                  deck.next(estimates: adaptive ? {} : null)!.expr)!
              .skill
      };
      expect(skills.length, 7);
    }
    for (final q
        in operationAssessmentPool(request([8, 1], carry: CarryFilter.some), op)
            .take(32)) {
      final item = parseIntegerAddition(q.expr)!;
      expect(item.operands.map((n) => digitCount(n.abs())), [8, 1]);
      expect(item.hasRegrouping, true);
    }
    expect(operationAssessmentPool(request([1, 1, 1]), op), isEmpty);
  });
}
