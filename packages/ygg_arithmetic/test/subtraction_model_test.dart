import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

void main() {
  test('large five-term samples keep every intermediate nonnegative and honour borrow and band filters', () {
    const request = TrainingRequest(digits: [2,2,2,2,2], carry: CarryFilter.some, count: 3,
        bands: [false,false,true,false,false], weights: [1,1,1,1,1], seed: 31);
    final items = generateSubtractionSet(request).items;
    expect(items.length, 3);
    for (final item in items) {
      final model = parseSubtractionList(item.expr)!;
      expect(item.band, 3);
      expect(item.toJson(subtraction: true)['hasBorrow'], isTrue);
      expect(item.toJson(subtraction: true).containsKey('hasCarry'), isFalse);
      expect(model.hasRegrouping, isTrue);
      expect(model.operands.map(digitCount), [2,2,2,2,2]);
      expect(model.skill, SubtractionSkill.sequence);
    }
  });
  test('approved subtraction v0.1 examples', () {
    for (final (expr, answer, time, cutoff) in [
      ('8-3', 5, 1200, 2250),
      ('13-8', 5, 1960, 3500),
      ('57-23', 34, 1990, 5500),
      ('52-38', 14, 2490, 6250),
      ('63-59', 4, 2310, 6000),
      ('100-1', 99, 1540, 2750),
      ('403-27', 376, 3780, 8250),
      ('84-27-16', 41, 3750, 11250),
    ]) {
      final item = parseSubtractionList(expr)!;
      expect([
        item.answer.toInt(),
        item.timeMs,
        item.cutoffMs()
      ], [
        answer,
        time,
        cutoff
      ], reason: expr);
    }
  });
  test('natural domain, ordered operands and direct evidence', () {
    for (final expr in [
      '1-4',
      '42-32-11',
      '9--1',
      '1+2',
      '3-01',
      '123456789-0'
    ]) {
      expect(parseSubtractionList(expr), isNull, reason: expr);
    }
    expect(
        parseSubtractionList('84 − 27 − 16')!.skill, SubtractionSkill.sequence);
    expect(parseSubtractionList('52-38')!.skill, SubtractionSkill.borrow);
    expect(parseSubtractionList('63-59')!.skill, SubtractionSkill.near);
    expect(parseSubtractionList('100-1')!.skill, SubtractionSkill.previous);
    expect(parseSubtractionList('403-27')!.skill, SubtractionSkill.zeroCross);
    expect(parseSubtractionList('43-0')!.skill, SubtractionSkill.subtractZero);
    expect(parseSubtractionList('43-43')!.answer, BigInt.zero);
    expect(parseSubtractionList('8-3')!.cutoffMs(targetGrade: 1), 2250);
    expect(parseSubtractionList('52-38')!.cutoffMs(targetGrade: 1), 5750);
  });
  test(
      'generated deck respects scope, does not repeat, and stops when exhausted',
      () {
    const request = TrainingRequest(
        digits: [1, 1],
        carry: CarryFilter.mixed,
        count: 5,
        bands: [true, true, true, true, true],
        weights: [1, 1, 1, 1, 1],
        seed: 17);
    final deck = SubtractionAssessmentDeck(request);
    final seen = <String>{};
    while (!deck.isEmpty) {
      final item = deck.next(estimates: {})!;
      expect(seen.add(item.expr), isTrue);
      expect(item.answer, parseSubtractionList(item.expr)!.answer.toString());
    }
    expect(seen.length, 45);
    expect(deck.next(), isNull);
    expect(
        generateSubtractionSet(request)
            .items
            .every((i) => seen.contains(i.expr)),
        isTrue);
  });
}
