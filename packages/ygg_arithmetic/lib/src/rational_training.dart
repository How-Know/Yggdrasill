import 'dart:math' as math;
import 'features.dart';
import 'rational.dart';

enum RationalCourse {
  middle('중등'),
  elementary('초등'),
  legacy('기존 과제');

  const RationalCourse(this.label);
  final String label;
  static RationalCourse fromPlan(Object? value) =>
      values.where((c) => c.name == value).firstOrNull ?? legacy;
  bool allowsTerms(RationalTerm a, RationalTerm b) => switch (this) {
        middle => a.notation != RationalNotation.mixed &&
            b.notation != RationalNotation.mixed,
        elementary => !a.value.isNegative &&
            !b.value.isNegative &&
            a.notation != RationalNotation.recurring &&
            b.notation != RationalNotation.recurring,
        legacy => true,
      };
  bool allows(RationalCalculation q) =>
      allowsTerms(q.operands.first, q.operands.last) &&
      (this != elementary || !q.answer.isNegative);
}

enum RationalFormat {
  all('전체'),
  fractions('분수 중심'),
  decimals('유한소수 중심'),
  conversion('분수와 소수 함께'),
  recurring('순환소수 포함');

  const RationalFormat(this.label);
  final String label;
  static RationalFormat from(Object? name) =>
      values.where((f) => f.name == name).firstOrNull ?? fractions;
}

const rationalDenominatorLimits = [6, 12, 24];
int rationalDenominatorLimit(Object? value) =>
    rationalDenominatorLimits.contains(value) ? value as int : 12;

List<RationalCalculation> rationalCandidates(ArithmeticOp op,
    {int denominatorLimit = 12,
    RationalFormat format = RationalFormat.all,
    RationalCourse course = RationalCourse.middle,
    bool allowZero = true,
    int seed = 0}) {
  if (!op.isRational || !rationalDenominatorLimits.contains(denominatorLimit)) {
    return [];
  }
  final bank = <String, RationalCalculation>{};
  final terms = <String, RationalTerm>{};
  RationalTerm term(String s) =>
      terms.putIfAbsent(s, () => RationalTerm.read(s)!);
  final random = math.Random(seed);
  void pair(String a, String b) {
    final first = term(a), second = term(b);
    if (!course.allowsTerms(first, second)) return;
    final repeating = first.notation == RationalNotation.recurring ||
        second.notation == RationalNotation.recurring;
    if (format == RationalFormat.recurring && !repeating ||
        repeating &&
            format != RationalFormat.all &&
            format != RationalFormat.recurring) {
      return;
    }
    final decimal = first.notation == RationalNotation.decimal ||
        second.notation == RationalNotation.decimal;
    final fraction = first.writtenFraction || second.writtenFraction;
    if (format == RationalFormat.fractions && decimal ||
        format == RationalFormat.decimals && (!decimal || fraction) ||
        format == RationalFormat.conversion && !(decimal && fraction)) {
      return;
    }
    if (!allowZero && (first.value.isZero || second.value.isZero)) return;
    if ([first, second].any((t) =>
        t.writtenFraction &&
        t.rawDenominator > BigInt.from(denominatorLimit))) {
      return;
    }
    final signed = course != RationalCourse.elementary;
    for (final left in [a, if (signed && !first.value.isZero) '-$a']) {
      for (final right in [b, if (signed && !second.value.isZero) '-$b']) {
        final key = '$left|$right';
        if (bank.containsKey(key)) continue;
        final item = analyzeRational(op, term(left), term(right));
        if (item != null && course.allows(item)) bank[key] = item;
      }
    }
  }

  // Construct denominator relations and special values deliberately. Uniform
  // random pairs rarely have a common factor, are reciprocals or cancel.
  for (var d = 2; d <= denominatorLimit; d++) {
    final next = d == denominatorLimit ? d - 1 : d + 1;
    for (var i = 1; i <= 3; i++) {
      final n = 1 + (d + i - 2) % (d - 1);
      final f = '$n/$d', other = '${d - n}/$d';
      pair(f, other);
      pair(f, f);
      pair(f, '$d/$n');
      pair(f, '$i/$next');
      pair(f, '$i/${d * 2}');
      pair('$i/${d * 2}', f);
      pair('$i/${d * 2}', '${i + 1}/${d * 3}');
      pair(f, '$i');
      pair('$i', f);
      pair(f, '0');
      pair('0', f);
      pair('$i', '$d');
      pair('$i $f', '${i + 1} $other');
      pair('$i $f', other);
      pair(other, '$i $f');
    }
  }
  // Include both numerator skills and regrouping above the decimal point
  // even in banks generated with a different seed.
  pair('2/11', '3/11');
  pair('4/11', '6/11');
  for (final (left, right) in [
    ('8.1', '3.2'),
    ('12.8', '4.2'),
    ('10.00', '0.01')
  ]) {
    pair(left, right);
    pair(right, left);
  }
  for (var i = 0; i < 140; i++) {
    final d = 2 + random.nextInt(denominatorLimit - 1),
        e = 2 + random.nextInt(denominatorLimit - 1);
    final a = 1 + random.nextInt(2 * d), b = 1 + random.nextInt(2 * e);
    pair('$a/$d', '$b/$e');
  }
  for (var i = 1; i <= 9; i++) {
    final d = '${i % 4}.$i', e = '${i % 3}.${10 - i}';
    final longer = '${i % 4}.${i + 10}';
    for (final v in [e, longer, '$i', '10', '0.1', '0', '1', d]) {
      pair(d, v);
      pair(v, d);
    }
    for (final f in ['$i/3', '1/2', '2 1/5', '${i + 1}/7']) {
      pair(d, f);
      pair(f, d);
    }
  }
  for (var i = 1; i <= 8; i++) {
    final pure = '0.($i)', delayed = '0.1($i)';
    for (final t in [pure, delayed]) {
      for (final other in ['1/3', '2/5', '0.2', '2', pure, delayed]) {
        pair(t, other);
        pair(other, t);
      }
    }
  }
  return bank.values.toList();
}

List<String> rationalPractice(RationalCalculation source, int seed,
    {RationalCourse course = RationalCourse.middle}) {
  if (!course.allows(source)) return [];
  final result = {source.display};
  bool consider(RationalCalculation? other) {
    if (other != null &&
        course.allows(other) &&
        other.skillId == source.skillId) {
      result.add(other.display);
    }
    return result.length >= 3;
  }

  final original = source.operands;
  if (original.every((t) => t.value.isZero)) {
    for (final d in [2, 3, 4]) {
      final zero = RationalTerm.read('0/$d')!;
      if (consider(analyzeRational(source.operation, zero, zero))) {
        return result.toList();
      }
    }
  }
  // First vary one magnitude at a time, retaining the original notation and
  // denominator. This also handles operands supplied manually outside the bank.
  for (var delta = 1; delta <= 6; delta++) {
    for (final n in [delta, -delta]) {
      final a = _vary(original[0], n), b = _vary(original[1], n);
      for (final (left, right) in [
        (a, original[1]),
        (original[0], b),
        (a, b)
      ]) {
        if (left != null &&
            right != null &&
            consider(analyzeRational(source.operation, left, right))) {
          return result.toList();
        }
      }
    }
  }
  final candidates = rationalCandidates(source.operation,
          denominatorLimit: 24, course: course, seed: seed & 0x7fffffff)
      .where((item) => item.skillId == source.skillId)
      .toList()
    ..shuffle(math.Random(seed));
  for (final item in candidates) {
    if (consider(item)) break;
  }
  return result.toList();
}

RationalTerm? _vary(RationalTerm t, int change) {
  final magnitude = t.rawNumerator + BigInt.from(change), d = t.rawDenominator;
  if (magnitude <= BigInt.zero) return null;
  final signed = t.value.isNegative ? '-' : '';
  final digits = magnitude.toString().padLeft(t.places + 1, '0');
  final input = switch (t.notation) {
    RationalNotation.recurring => t.text.replaceFirst(RegExp(r'^[+-]?\d+'),
        (int.parse(t.text.split('.').first).abs() + change).abs().toString()),
    RationalNotation.integer => '$magnitude',
    RationalNotation.fraction => '$magnitude/$d',
    RationalNotation.mixed => '${magnitude ~/ d} ${magnitude % d}/$d',
    RationalNotation.decimal =>
      '${digits.substring(0, digits.length - t.places)}.${digits.substring(digits.length - t.places)}',
  };
  if (t.notation == RationalNotation.mixed &&
      (magnitude < d || magnitude % d == BigInt.zero)) {
    return null;
  }
  return RationalTerm.read(signed + input, maxDigits: 8);
}
