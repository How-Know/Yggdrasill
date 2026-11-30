import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

void main() {
  test(
      'catalog examples keep their standard times; harder written tasks have more time',
      () {
    for (final seed
        in naturalSeeds.where((s) => s.family == 'mul' || s.family == 'div')) {
      final item = parseProduct(seed.example)!;
      expect(item.skillId, seed.code, reason: seed.example);
      expect(item.timeMs, seed.initialTimeMs, reason: seed.example);
      expect(item.costMilli, (seed.cost * 1000).round(), reason: seed.example);
    }
    expect(parseProduct('7×8')!.cutoffMs(), 2250);
    expect(parseProduct('56÷7')!.cutoffMs(), 2750);
    expect(parseProduct('3700÷100')!.timeMs, 1800);
    expect(parseProduct('85÷4')!.timeMs, 4500);
    expect(parseProduct('29÷4')!.cutoffMs(), 5500);
    expect(parseProduct('87×96')!.cutoffMs(targetGrade: 1),
        lessThan(parseProduct('87×96')!.cutoffMs()));
    expect(parseProduct('408÷4')!.features.internalQuotientZeroCount, 1);
    expect(parseProduct('408÷4')!.timeMs,
        greaterThan(parseProduct('488÷4')!.timeMs));
    expect(parseProduct('3×84')!.costMilli, parseProduct('84×3')!.costMilli);
  });
  test('domain, identity, exact division and quotient/remainder grading', () {
    expect(parseProduct('14÷0'), isNull);
    expect(parseProduct('1÷2÷3'), isNull);
    expect(parseProduct('9+1'), isNull);
    expect(parseProduct('1×2', ArithmeticOp.div), isNull);
    expect(parseProduct('0×81')!.accepts('0'), isTrue);
    expect(parseProduct('0÷9')!.accepts('0'), isTrue);
    expect(parseProduct('1÷7')!.accepts('0', '1'), isTrue);
    expect(parseProduct('56÷7')!.accepts('8'), isTrue);
    final p = parseProduct('29÷4')!;
    expect(p.accepts('7'), isFalse);
    expect(p.accepts('6', '5'), isFalse);
    expect(p.accepts('7', '0'), isFalse);
    expect(p.accepts('7', '1'), isTrue);
  });
  test('fixed and adaptive sets respect filters, shape and deterministic scope',
      () {
    for (final op in [ArithmeticOp.mul, ArithmeticOp.div]) {
      final request = TrainingRequest(
          digits: [2, 1],
          carry: CarryFilter.mixed,
          count: 30,
          bands: List.filled(5, true),
          weights: List.filled(5, 1),
          allowZero: true,
          seed: 74);
      final fixed = generateTrainingSet(request, op);
      expect(fixed.items.length, 30, reason: fixed.note);
      final deck = NaturalAssessmentDeck(request, operation: op);
      final seen = <String>{};
      for (var i = 0; i < 50; i++) {
        final q = deck.next()!;
        expect(seen.add(q.expr), isTrue);
        expect(parseProduct(q.expr, op)!.operands.map(digitCount), [2, 1]);
      }
      expect(NaturalAssessmentDeck(request, operation: op).next()!.expr,
          seen.first);
      final settings =
          AdditionAssessmentSettings.fromPlan({'kind': op.assessmentKind});
      expect(settings.operation, op);
    }
    const table = TrainingRequest(
        digits: [1, 1],
        carry: CarryFilter.mixed,
        count: 30,
        bands: [true, true, true, true, true],
        weights: [1, 1, 1, 1, 1],
        seed: 7);
    final facts = operationAssessmentPool(table, ArithmeticOp.mul);
    expect(facts.length, 45);
    expect(
        facts
            .map((q) => parseProduct(q.expr)!.features.fingerprint)
            .toSet()
            .length,
        facts.length);
    for (final filter in [CarryFilter.some, CarryFilter.none]) {
      final pool = operationAssessmentPool(
          TrainingRequest(
              digits: [4, 3],
              carry: filter,
              count: 5,
              bands: [true, true, true, true, true],
              weights: [1, 1, 1, 1, 1],
              seed: 3),
          ArithmeticOp.div);
      expect(pool.length, greaterThanOrEqualTo(30));
      for (final item in pool.take(50)) {
        final model = parseProduct(item.expr)!;
        expect(model.needsRemainder, filter == CarryFilter.some);
        expect(item.answer, model.answerLabel);
        expect(
            item.toJson(filterKey: ArithmeticOp.div.filterKey)['hasRemainder'],
            model.needsRemainder);
      }
    }
  });
}
