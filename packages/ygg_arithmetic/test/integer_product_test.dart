import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

const mul = ArithmeticOp.integerMul, div = ArithmeticOp.integerDiv;
TrainingRequest scope(List<int> digits,
        {CarryFilter filter = CarryFilter.mixed,
        bool zero = true,
        int count = 12}) =>
    TrainingRequest(
        digits: digits,
        carry: filter,
        allowZero: zero,
        count: count,
        bands: List.filled(5, true),
        weights: List.filled(5, 1),
        seed: 123);

void main() {
  for (final shape in IntegerProductShape.values) {
    test(
        '${shape.name} has distinct same-skill practice for each applicable sign order',
        () {
      final op = shape.isDivision ? div : mul;
      for (final (l, r) in [(-1, 1), (1, -1), (-1, -1), (1, 1)]) {
        final ids = <String>{}, expressions = <String>{};
        for (final (x, y) in shape.examples) {
          final a = BigInt.from(x * l), b = BigInt.from(y * r);
          final item = analyzeIntegerProduct(a, b, op)!;
          expect(item.shape, shape, reason: item.display);
          ids.add(item.skillId);
          expressions.add(item.display);
          expect(parseTrainingCalculation(op, item.display)!.answer,
              op == div ? a ~/ b : a * b);
          expect(item.skillLabel, contains(shape.label));
          for (final grade in [1, 2, 3, 4]) {
            expect(item.cutoffMs(targetGrade: grade),
                item.base.cutoffMs(targetGrade: grade) + item.signMs);
          }
          if (op == mul) {
            final mirror = analyzeIntegerProduct(b, a, op)!;
            expect(mirror.shape, shape);
            expect(mirror.timeMs, item.timeMs);
            final others = {
              for (final (x, y) in shape.examples) mirror.withMagnitudes(x, y)
            };
            expect(others.length, 3);
            for (final (x, y) in others) {
              expect(analyzeIntegerProduct(x, y, op)!.skillId, mirror.skillId);
            }
          }
        }
        expect(ids.length, 1);
        expect(expressions.length, 3);
      }
    });
  }
  test(
      'one signed integer is required and exact division is closed over the bank',
      () {
    expect(parseIntegerProduct(' (+56) / (−7) ', div)!.answer, BigInt.from(-8));
    expect(parseIntegerProduct('(-2) * (-3)', mul)!.answer, BigInt.from(6));
    expect(parseIntegerProduct('(-7)÷2', div), isNull);
    for (final s in [
      '1÷0',
      '0÷0',
      '(−3÷3)',
      '3÷1÷1',
      '100000000÷1',
      '1.5÷1',
      '(-6)×2'
    ]) {
      expect(parseIntegerProduct(s, div), isNull, reason: s);
    }
    expect(parseIntegerProduct('0÷(-3)', div)!.answer, BigInt.zero);
    expect(parseIntegerProduct('7×(-8)', mul)!.skillId,
        isNot(parseIntegerProduct('(-8)×7', mul)!.skillId));
    expect(parseIntegerProduct('(-408)÷4', div)!.hasRegrouping, true);
    expect(parseIntegerProduct('0÷(-4)', div)!.hasRegrouping, false);
  });
  test('published timing examples use the same grade-four cutoff as the apps',
      () {
    final product = parseIntegerProduct('(-7)×8', mul)!;
    final quotient = parseIntegerProduct('(-56)÷(-7)', div)!;
    expect([product.timeMs, product.cutoffMs(targetGrade: 4)], [1950, 3000]);
    expect([quotient.timeMs, quotient.cutoffMs(targetGrade: 4)], [2250, 3500]);
  });
  test(
      'all 90 signed skills have reachable examples under their actual digit scopes',
      () {
    final known = <(ArithmeticOp, int, int), Set<String>>{};
    for (final op in [mul, div]) {
      final ids = <String>{};
      for (final shape in IntegerProductShape.values
          .where((s) => s.isDivision == (op == div))) {
        for (final (a, b) in shape.examples) {
          for (final (x, y) in [
            (-a, b),
            (a, -b),
            (-a, -b),
            if (op == mul) (-b, a),
            if (op == mul) (b, -a)
          ]) {
            if (x >= 0 && y >= 0) continue;
            final item =
                analyzeIntegerProduct(BigInt.from(x), BigInt.from(y), op)!;
            final da = x.abs().toString().length,
                db = y.abs().toString().length;
            final bank = known.putIfAbsent(
                (op, da, db),
                () => operationAssessmentPool(scope([da, db]), op)
                    .map((i) => i.expr)
                    .toSet());
            expect(bank, contains(item.display));
            ids.add(item.skillId);
          }
        }
      }
      expect(ids.length, op == mul ? 50 : 40);
    }
  });
  for (final op in [mul, div]) {
    test(
        '${op.name} fixed and adaptive items respect widths, filters and signed scope',
        () {
      for (final request in [
        scope([2, 1]),
        scope([8, 1], filter: CarryFilter.some, zero: false),
        scope([8, 8], zero: false)
      ]) {
        final bank = operationAssessmentPool(request, op);
        expect(bank, isNotEmpty);
        expect(bank.map((q) => q.expr).toSet().length, bank.length);
        for (final row in bank) {
          final item = parseIntegerProduct(row.expr, op)!;
          expect(item.operands.any((n) => n.isNegative), isTrue);
          expect(item.operands.map((n) => digitCount(n.abs())), request.digits);
          expect(row.answer, item.answer.toString());
          expect(row.skillId, item.skillId);
          expect(row.toJson()['skillId'], item.skillId);
          if (request.carry == CarryFilter.some) {
            expect(item.hasRegrouping, true);
          }
          if (op == div) {
            expect(item.answer * item.operands.last, item.operands.first);
          }
        }
        final generated = generateTrainingSet(request, op);
        expect(generated.short, false, reason: generated.note);
        expect(
            generated.items.map((q) => q.expr).toSet().length, request.count);
      }
      final deck = NaturalAssessmentDeck(scope([2, 1]), operation: op);
      final first = {
        for (var i = 0; i < 6; i++)
          parseIntegerProduct(deck.next(estimates: {})!.expr, op)!.skillId
      };
      expect(first.length, 6);
    });
  }
}
