import 'features.dart';
import 'natural_calculation.dart';
import 'natural_addition/addition_engine.dart';
import 'natural_addition/skill_catalog.dart';
import 'natural_product.dart';
import 'natural_subtraction.dart';

part 'rational_work.dart';

/// Canonical exact value. The denominator is positive, including 0/1.
class RationalNumber {
  factory RationalNumber(BigInt numerator, BigInt denominator) {
    if (denominator == BigInt.zero) throw ArgumentError('분모는 0일 수 없습니다.');
    final gcd = numerator.gcd(denominator);
    final scale = denominator.isNegative ? -gcd : gcd;
    return RationalNumber._(numerator ~/ scale, denominator ~/ scale);
  }
  const RationalNumber._(this.numerator, this.denominator);
  final BigInt numerator, denominator;
  bool get isInteger => denominator == BigInt.one;
  bool get isZero => numerator == BigInt.zero;
  bool get isNegative => numerator.isNegative;
  RationalNumber operator +(RationalNumber b) => RationalNumber(
      numerator * b.denominator + b.numerator * denominator,
      denominator * b.denominator);
  RationalNumber operator -(RationalNumber b) => RationalNumber(
      numerator * b.denominator - b.numerator * denominator,
      denominator * b.denominator);
  RationalNumber operator *(RationalNumber b) =>
      RationalNumber(numerator * b.numerator, denominator * b.denominator);
  RationalNumber operator /(RationalNumber b) =>
      RationalNumber(numerator * b.denominator, denominator * b.numerator);
  @override
  bool operator ==(Object other) =>
      other is RationalNumber &&
      numerator == other.numerator &&
      denominator == other.denominator;
  @override
  int get hashCode => Object.hash(numerator, denominator);
  @override
  String toString() => isInteger ? '$numerator' : '$numerator/$denominator';
}

enum RationalNotation { integer, fraction, mixed, decimal, recurring }

final _latexFraction = RegExp(
    r'\\(?:dfrac|tfrac|frac)\s*\{\s*([+-]?\d+)\s*\}\s*\{\s*([+-]?\d+)\s*\}');
String _linear(String raw) => raw
    .trim()
    .replaceAll('−', '-')
    .replaceAll('－', '-')
    .replaceAll('⁄', '/')
    .replaceAll('∕', '/')
    .replaceAll(r'\left', '')
    .replaceAll(r'\right', '')
    .replaceAll(r'\,', ' ')
    .replaceAll(r'\times', '×')
    .replaceAll(r'\cdot', '×')
    .replaceAll(r'\div', '÷')
    .replaceAllMapped(RegExp(r'\(([+-]?\d+)\)\s*/\s*\(([+-]?\d+)\)'),
        (m) => ' ${m[1]!}/${m[2]!}')
    .replaceAllMapped(RegExp(r'\\overline\s*\{(\d+)\}'), (m) => '(${m[1]!})')
    .replaceAllMapped(RegExp(r'\\dot\{(\d)\}'), (m) => '${m[1]!}\u0307')
    .replaceAllMapped(RegExp(r'(\d)\u0307(\d*?)(\d)\u0307'),
        (m) => '(${m[1]!}${m[2]!}${m[3]!})')
    .replaceAllMapped(RegExp(r'(\d)\u0307'), (m) => '(${m[1]!})')
    .replaceAllMapped(_latexFraction, (m) => ' ${m[1]!}/${m[2]!}')
    .replaceAll(RegExp(r'(?<=[+-])\s+(?=\d)'), '')
    .trim();

class RationalTerm {
  const RationalTerm._(this.value, this.notation, this.text, this.rawNumerator,
      this.rawDenominator, this.places);
  final RationalNumber value;
  final RationalNotation notation;
  final String text;
  // Unsigned magnitude before reducing. For mixed numbers this is the improper numerator.
  final BigInt rawNumerator, rawDenominator;
  final int places;
  bool get writtenFraction =>
      notation == RationalNotation.fraction ||
      notation == RationalNotation.mixed;
  bool get reducible =>
      writtenFraction && rawNumerator.gcd(rawDenominator) > BigInt.one;

  static RationalTerm? read(String raw, {int maxDigits = 64}) {
    if (raw.length > 256) return null;
    var text = _linear(raw);
    if (text.startsWith('(') && text.endsWith(')')) {
      text = text.substring(1, text.length - 1).trim();
    }
    final repeat = _repeat.firstMatch(text);
    if (repeat != null) {
      final whole = repeat[2]!, prefix = repeat[3]!, cycle = repeat[4]!;
      if ([whole, prefix, cycle].any((s) => s.length > maxDigits)) return null;
      final n =
          BigInt.parse(whole + prefix + cycle) - BigInt.parse(whole + prefix);
      final d = BigInt.from(10).pow(prefix.length) *
          (BigInt.from(10).pow(cycle.length) - BigInt.one);
      return RationalTerm._(RationalNumber(repeat[1] == '-' ? -n : n, d),
          RationalNotation.recurring, text, n, d, prefix.length);
    }
    final match = _term.firstMatch(text);
    if (match == null ||
        RegExp(r'\d+').allMatches(text).any((m) => m[0]!.length > maxDigits)) {
      return null;
    }
    final neg = match[1] == '-';
    BigInt n, d = BigInt.one;
    var places = 0;
    late RationalNotation notation;
    if (match[4] != null) {
      final whole = match[2];
      n = BigInt.parse(match[3]!);
      final signedD = BigInt.parse(match[4]!);
      if (signedD == BigInt.zero) return null;
      d = signedD.abs();
      if (whole != null) {
        if (n >= d || signedD.isNegative) return null;
        n += BigInt.parse(whole) * d;
        notation = RationalNotation.mixed;
      } else {
        notation = RationalNotation.fraction;
      }
      if (signedD.isNegative) n = -n;
    } else {
      final number = match[5]!;
      final dot = number.indexOf('.');
      places = dot < 0 ? 0 : number.length - dot - 1;
      notation = dot < 0 ? RationalNotation.integer : RationalNotation.decimal;
      n = BigInt.parse(number.replaceAll('.', ''));
      d = BigInt.from(10).pow(places);
    }
    if (neg) n = -n;
    return RationalTerm._(
        RationalNumber(n, d),
        notation,
        text
            .replaceAll(RegExp(r'\s*/\s*'), '/')
            .replaceAll(RegExp(r'\s+'), ' '),
        n.abs(),
        d,
        places);
  }

  static final _repeat = RegExp(r'^([+-]?)(\d+)\.(\d*)\((\d+)\)$');
  static final _term = RegExp(
      r'^([+-]?)(?:(?:(\d+)\s+)?(\d+)\s*/\s*([+-]?\d+)|(\d*\.\d+|\d+))$');
}

RationalNumber? parseRationalAnswer(String text) =>
    RationalTerm.read(text)?.value;

enum RationalShape {
  zeroLeft('앞의 수가 0'),
  zeroRight('뒤의 수가 0'),
  cancellation('절댓값이 같아 0이 되는 계산'),
  unit('절댓값 1 활용'),
  inverse('서로 역수인 두 수'),
  equalQuotient('절댓값이 같아 몫의 절댓값이 1'),
  integerRatio('정수 두 개를 나누어 분수 만들기'),
  pureRepeat('순환마디가 바로 시작하는 소수'),
  delayedRepeat('순환마디 앞에 자릿수가 있는 소수'),
  twoRepeat('두 순환소수를 분수로 바꾸기'),
  decimalFraction('소수와 분수 표기 맞추기'),
  decimalInteger('정수와 소수 더하고 빼기'),
  decimalAligned('소수점 아래 자릿수 같음'),
  decimalPadded('소수점 아래 자릿수 맞추기'),
  decimalAlignedCarry('같은 소수 자릿수 · 올림'),
  decimalPaddedCarry('소수 자릿수 맞추고 올림'),
  decimalAlignedBorrow('같은 소수 자릿수 · 내림'),
  decimalPaddedBorrow('소수 자릿수 맞추고 내림'),
  decimalScale('10의 거듭제곱과 소수점 이동'),
  decimalProductInteger('소수와 정수 곱하기'),
  decimalProduct('두 소수의 소수점 위치 정하기'),
  decimalByInteger('소수를 정수로 나누기'),
  integerByDecimal('정수를 소수로 나누기'),
  decimalByDecimal('두 소수의 소수점 옮겨 나누기'),
  mixedPlain('대분수의 정수 부분과 분수 부분'),
  mixedCarry('대분수 · 분수 부분에서 1 올리기'),
  mixedBorrow('대분수 · 정수 부분에서 1 빌리기'),
  mixedImproper('대분수를 가분수로 바꾸기'),
  integerFraction('정수와 분수 더하고 빼기'),
  sameDenominator('같은 분모에서 분자 계산'),
  expandLeft('앞 분수만 통분'),
  expandRight('뒤 분수만 통분'),
  sharedFactor('공약수가 있는 두 분모 통분'),
  coprime('서로소인 두 분모 통분'),
  fractionTimesInteger('분수와 정수 곱하기'),
  fractionByInteger('분수를 정수로 나누기'),
  integerByFraction('정수를 분수로 나누기'),
  noCross('교차약분 없이 곱하기'),
  crossFirst('앞 분자와 뒤 분모 약분'),
  crossSecond('뒤 분자와 앞 분모 약분'),
  crossBoth('두 방향 모두 교차약분'),
  reciprocalPlain('뒤집어 곱하기 · 교차약분 없음'),
  reciprocalFirst('뒤집은 뒤 분자끼리 약분'),
  reciprocalSecond('뒤집은 뒤 분모끼리 약분'),
  reciprocalBoth('뒤집은 뒤 두 방향 모두 약분');

  const RationalShape(this.label);
  final String label;
}

extension RationalOperation on ArithmeticOp {
  bool get isRational =>
      this == ArithmeticOp.rationalAdd ||
      this == ArithmeticOp.rationalSub ||
      this == ArithmeticOp.rationalMul ||
      this == ArithmeticOp.rationalDiv;
  String get rationalSymbol => switch (this) {
        ArithmeticOp.rationalAdd => '+',
        ArithmeticOp.rationalSub => '-',
        ArithmeticOp.rationalMul => '×',
        ArithmeticOp.rationalDiv => '÷',
        _ => throw ArgumentError.value(this)
      };
}

enum RationalAnswerPattern {
  oppositeSign('절댓값이 같아요. 답의 부호를 다시 확인해 보세요.'),
  combineDenominators('두 분모를 그대로 더하거나 빼면 단위가 달라져요. 먼저 분모를 맞춰 보세요.'),
  noReciprocal('나누는 수를 뒤집어 곱했는지 확인해 보세요.'),
  reciprocalOfDividend('나누는 수와 나누어지는 수 중 어느 쪽을 뒤집는지 확인해 보세요.'),
  decimalShift('소수점을 한 자리 옮겨 적었는지 확인해 보세요.');

  const RationalAnswerPattern(this.hint);
  final String hint;
}

class RationalCalculation implements SkillCalculation {
  RationalCalculation._(
      this.operation,
      this.operands,
      this.answer,
      this.shape,
      this.commonDenominator,
      this.crossCount,
      this.resultReduction,
      this.naturalSteps,
      this.timeMs);
  final ArithmeticOp operation;
  @override
  final List<RationalTerm> operands;
  @override
  final RationalNumber answer;
  final RationalShape shape;
  final bool commonDenominator, resultReduction;
  final int crossCount;
  final List<RationalNaturalStep> naturalSteps;
  @override
  final int timeMs;
  bool get additive =>
      operation == ArithmeticOp.rationalAdd ||
      operation == ArithmeticOp.rationalSub;
  @override
  bool get hasRegrouping => additive
      ? commonDenominator
      : resultReduction || crossCount > 0 || operands.any((t) => t.reducible);
  @override
  int get costMilli => timeMs ~/ 12;
  @override
  int cutoffMs({int? targetGrade}) => trainingCutoffMs(timeMs, targetGrade,
      basic: false, allowanceMs: answer.isInteger ? 500 : 1500);
  @override
  String get display => operands
      .map((t) => t.text.startsWith('-') ? '(${t.text})' : t.text)
      .join(' ${operation.rationalSymbol} ');
  String _sign(RationalTerm t) => t.value.isZero
      ? 'zero'
      : t.value.isNegative
          ? 'neg'
          : 'pos';
  String? get magnitudeCase {
    if (!additive || operands.any((t) => t.value.isZero)) return null;
    final negativeLeft = operands.first.value.isNegative;
    final negativeRight = operation == ArithmeticOp.rationalSub
        ? !operands.last.value.isNegative
        : operands.last.value.isNegative;
    if (negativeLeft == negativeRight) return null;
    return answer.isZero
        ? 'equal'
        : answer.isNegative
            ? 'negativeLarger'
            : 'positiveLarger';
  }

  RationalNaturalStep? get _primaryMagnitude => switch (shape) {
        RationalShape.sameDenominator ||
        RationalShape.decimalInteger =>
          naturalSteps.lastOrNull,
        _ => null,
      };
  String? get magnitudeLabel => switch (magnitudeCase) {
        'equal' => '두 절댓값이 같음',
        'negativeLarger' => '음수의 절댓값이 큼',
        'positiveLarger' => '양수의 절댓값이 큼',
        _ => null,
      };
  @override
  String get skillId => [
        operation.name,
        shape.name,
        ...operands.map(_sign),
        if (magnitudeCase != null) magnitudeCase!,
        if (_primaryMagnitude case final step?)
          step.regroups == 0 ? 'plain' : 'regroup',
      ].join('.');
  @override
  String get skillLabel {
    String sign(RationalTerm t) => t.value.isZero
        ? '0'
        : t.value.isNegative
            ? '음수'
            : '양수';
    return [
      operands.map(sign).join(' ${operation.rationalSymbol} '),
      shape.label,
      if (_primaryMagnitude case final step?)
        step.operation == ArithmeticOp.add
            ? (step.regroups > 0 ? '받아올림 있음' : '받아올림 없음')
            : (step.regroups > 0 ? '받아내림 있음' : '받아내림 없음'),
      if (magnitudeLabel case final label?)
        operation == ArithmeticOp.rationalSub ? '덧셈으로 바꾸면 $label' : label,
    ].join(' · ');
  }

  List<String> get steps => [
        if (operands.any((t) => t.notation == RationalNotation.mixed))
          switch (shape) {
            RationalShape.mixedCarry => '분수 부분에서 1 올리기',
            RationalShape.mixedBorrow => '정수 부분에서 1 빌리기',
            RationalShape.mixedPlain => '정수 부분과 분수 부분 계산',
            _ => '대분수 변환',
          },
        if (operands.any((t) => t.reducible)) '입력 분수 약분',
        if (operands.any((t) => t.notation == RationalNotation.recurring))
          '순환소수를 분수로 변환',
        if (commonDenominator) '통분',
        if (operation == ArithmeticOp.rationalDiv &&
            (operands.any((t) =>
                t.writtenFraction ||
                t.notation == RationalNotation.recurring)) &&
            ![
              RationalShape.unit,
              RationalShape.equalQuotient,
              RationalShape.zeroLeft
            ].contains(shape))
          '역수',
        if (crossCount > 0) '교차약분 $crossCount방향',
        if (resultReduction) '계산 결과 약분',
      ];
  bool accepts(String raw) => parseRationalAnswer(raw) == answer;

  /// A match describes the submitted value. It does not establish the student's method.
  List<RationalAnswerPattern> possibleErrors(String raw) {
    final given = parseRationalAnswer(raw);
    if (given == null || given == answer) return const [];
    final x = operands.first.value, y = operands.last.value;
    final patterns = <RationalAnswerPattern>[];
    if (given.numerator == -answer.numerator &&
        given.denominator == answer.denominator) {
      patterns.add(RationalAnswerPattern.oppositeSign);
    }
    if (additive &&
        operands.every((t) => t.notation == RationalNotation.fraction)) {
      final a = operands.first, b = operands.last;
      final sign =
          operation == ArithmeticOp.rationalAdd ? BigInt.one : -BigInt.one;
      final d = a.rawDenominator + sign * b.rawDenominator;
      final n = (x.isNegative ? -a.rawNumerator : a.rawNumerator) +
          sign * (y.isNegative ? -b.rawNumerator : b.rawNumerator);
      if (d != BigInt.zero && given == RationalNumber(n, d)) {
        patterns.add(RationalAnswerPattern.combineDenominators);
      }
    }
    if (operation == ArithmeticOp.rationalDiv) {
      if (given == x * y) patterns.add(RationalAnswerPattern.noReciprocal);
      if (!x.isZero && given == y / x) {
        patterns.add(RationalAnswerPattern.reciprocalOfDividend);
      }
    }
    if (operands.any((t) => t.notation == RationalNotation.decimal) &&
        !answer.isZero) {
      final ten = RationalNumber(BigInt.from(10), BigInt.one);
      if (given == answer * ten || given == answer / ten) {
        patterns.add(RationalAnswerPattern.decimalShift);
      }
    }
    return patterns;
  }
}

RationalCalculation? parseRationalCalculation(
    ArithmeticOp op, String expression) {
  if (!op.isRational || expression.length > 256) return null;
  final symbol = op.rationalSymbol;
  var raw = _linear(expression).replaceAll('*', '×');
  // A bare slash within an operand belongs to the fraction. ASCII division
  // between fractions is supported with surrounding spaces.
  if (op == ArithmeticOp.rationalDiv && !raw.contains('÷')) {
    if (RegExp(r'\s+/\s+').hasMatch(raw)) {
      raw = raw.replaceFirst(RegExp(r'\s+/\s+'), '÷');
    } else if ('/'.allMatches(raw).length == 1) {
      raw = raw.replaceFirst('/', '÷');
    }
  }
  for (var i = 1; i < raw.length - 1; i++) {
    if (raw[i] != symbol) continue;
    final a = RationalTerm.read(raw.substring(0, i), maxDigits: 8),
        b = RationalTerm.read(raw.substring(i + 1), maxDigits: 8);
    if (a != null && b != null) return analyzeRational(op, a, b);
  }
  return null;
}

RationalCalculation? analyzeRational(
    ArithmeticOp op, RationalTerm a, RationalTerm b) {
  if (!op.isRational) return null;
  final x = a.value, y = b.value;
  if (op == ArithmeticOp.rationalDiv && y.isZero) return null;
  final add = op == ArithmeticOp.rationalAdd || op == ArithmeticOp.rationalSub;
  final div = op == ArithmeticOp.rationalDiv;
  final result = switch (op) {
    ArithmeticOp.rationalAdd => x + y,
    ArithmeticOp.rationalSub => x - y,
    ArithmeticOp.rationalMul => x * y,
    _ => x / y
  };
  if (a.notation == RationalNotation.integer &&
      b.notation == RationalNotation.integer &&
      (!div || result.isInteger)) {
    return null;
  }
  final fractions = a.writtenFraction ||
      b.writtenFraction ||
      a.notation == RationalNotation.recurring ||
      b.notation == RationalNotation.recurring;
  final d1 = a.writtenFraction ? a.rawDenominator : x.denominator;
  final d2 = b.writtenFraction ? b.rawDenominator : y.denominator;
  final common =
      add && fractions && d1 != BigInt.one && d2 != BigInt.one && d1 != d2;
  final lcm = d1 ~/ d1.gcd(d2) * d2;
  final integerRatio = div &&
      a.notation == RationalNotation.integer &&
      b.notation == RationalNotation.integer;
  final reduce = integerRatio
      ? x.numerator.gcd(y.numerator) > BigInt.one
      : add && fractions && !result.isZero && lcm > result.denominator;
  final c1 =
      (div ? x.numerator.gcd(y.numerator) : x.numerator.gcd(y.denominator)) >
          BigInt.one;
  final c2 = (div
          ? x.denominator.gcd(y.denominator)
          : y.numerator.gcd(x.denominator)) >
      BigInt.one;
  final crosses = add || !fractions || x.isZero || y.isZero
      ? 0
      : (c1 ? 1 : 0) + (c2 ? 1 : 0);
  final shape = _shape(op, a, b, result, c1, c2);
  final simple = [
    RationalShape.zeroLeft,
    RationalShape.zeroRight,
    RationalShape.cancellation,
    RationalShape.unit,
    RationalShape.inverse,
    RationalShape.equalQuotient
  ].contains(shape);
  final work = simple
      ? <RationalNaturalStep>[]
      : _naturalWork(op, a, b, shape, fractions, lcm, d1, d2);
  final width = [
    a.rawNumerator,
    a.rawDenominator,
    b.rawNumerator,
    b.rawDenominator
  ].fold<int>(0, (sum, n) => sum + n.toString().length - 1);
  // Charge only the extra digit products. Reading the question and entering
  // the final answer are already in the rational base time.
  int extraProduct(BigInt p, BigInt q) {
    if (p.abs() <= BigInt.one || q.abs() <= BigInt.one) return 0;
    return (p.abs().toString().length * q.abs().toString().length - 1) * 450;
  }

  final magnitudeWork = work
      .where((s) => s.operation == ArithmeticOp.mul)
      .fold<int>(0, (sum, s) => sum + extraProduct(s.left, s.right));
  final regroupMs = work.fold<int>(0, (sum, s) => sum + s.regroupMs);
  final time = magnitudeWork +
      regroupMs +
      (simple ? 1800 : 3000) +
      width * 240 +
      (x.isNegative ? 350 : 0) +
      (y.isNegative ? 350 : 0) +
      (result.isNegative ? 200 : 0) +
      (simple
          ? 0
          : (common
                  ? (d1 % d2 == BigInt.zero || d2 % d1 == BigInt.zero
                      ? 1000
                      : 1900)
                  : 0) +
              (div ? 900 : 0) +
              [a, b]
                  .where((t) => t.notation == RationalNotation.recurring)
                  .fold<int>(0, (ms, t) => ms + (t.places == 0 ? 2200 : 3200)) +
              crosses * 650 +
              (reduce ? 800 : 0) +
              (a.reducible || b.reducible ? 500 : 0) +
              (a.notation == RationalNotation.mixed ||
                      b.notation == RationalNotation.mixed
                  ? 1400
                  : 0) +
              (shape == RationalShape.decimalFraction ? 1250 : 0) +
              ([
                RationalShape.mixedBorrow,
                RationalShape.mixedCarry,
              ].contains(shape)
                  ? 600
                  : 0)) +
      (result.isInteger ? 0 : 800);
  return RationalCalculation._(op, List.unmodifiable([a, b]), result, shape,
      common, crosses, reduce, List.unmodifiable(work), time);
}

RationalShape _shape(ArithmeticOp op, RationalTerm a, RationalTerm b,
    RationalNumber result, bool c1, bool c2) {
  final x = a.value, y = b.value;
  final add = op == ArithmeticOp.rationalAdd || op == ArithmeticOp.rationalSub,
      div = op == ArithmeticOp.rationalDiv;
  if (x.isZero) return RationalShape.zeroLeft;
  if (y.isZero) return RationalShape.zeroRight;
  if (add && result.isZero) return RationalShape.cancellation;
  final ai = a.notation == RationalNotation.integer,
      bi = b.notation == RationalNotation.integer;
  if (div && ai && bi && !result.isInteger) return RationalShape.integerRatio;
  if (!add &&
      (y.numerator.abs() == y.denominator ||
          (!div && x.numerator.abs() == x.denominator))) {
    return RationalShape.unit;
  }
  if (div &&
      x.numerator.abs() == y.numerator.abs() &&
      x.denominator == y.denominator) {
    return RationalShape.equalQuotient;
  }
  if (!add && !div && result.numerator == result.denominator) {
    return RationalShape.inverse;
  }
  final ar = a.notation == RationalNotation.recurring,
      br = b.notation == RationalNotation.recurring;
  if (ar && br) return RationalShape.twoRepeat;
  if (ar || br) {
    return (ar ? a : b).places == 0
        ? RationalShape.pureRepeat
        : RationalShape.delayedRepeat;
  }
  final ad = a.notation == RationalNotation.decimal,
      bd = b.notation == RationalNotation.decimal;
  if ((ad && b.writtenFraction) || (bd && a.writtenFraction)) {
    return RationalShape.decimalFraction;
  }
  final magnitudeAdd =
      (op == ArithmeticOp.rationalAdd) == (x.isNegative == y.isNegative);
  if (ad || bd) {
    if (!add) {
      final scaled = div
          ? b
          : ad
              ? a
              : b;
      bool power(RationalTerm t) => RegExp(r'^(?:10+|0\.0*1)$')
          .hasMatch(t.text.replaceFirst(RegExp(r'^[+-]'), ''));
      if (power(scaled) || (!div && (power(a) || power(b)))) {
        return RationalShape.decimalScale;
      }
      if (div) {
        return ad
            ? (bd
                ? RationalShape.decimalByDecimal
                : RationalShape.decimalByInteger)
            : RationalShape.integerByDecimal;
      }
      return ad && bd
          ? RationalShape.decimalProduct
          : RationalShape.decimalProductInteger;
    }
    if (ai || bi) return RationalShape.decimalInteger;
    final places = a.places > b.places ? a.places : b.places;
    final scale = BigInt.from(10).pow(places);
    final left = (x.numerator.abs() * scale ~/ x.denominator);
    final right = (y.numerator.abs() * scale ~/ y.denominator);
    final regroup =
        _magnitudeStep('소수 자릿값', left, right, magnitudeAdd).regroups > 0;
    final same = a.places == b.places;
    if (!regroup) {
      return same ? RationalShape.decimalAligned : RationalShape.decimalPadded;
    }
    if (magnitudeAdd) {
      return same
          ? RationalShape.decimalAlignedCarry
          : RationalShape.decimalPaddedCarry;
    }
    return same
        ? RationalShape.decimalAlignedBorrow
        : RationalShape.decimalPaddedBorrow;
  }
  if (a.notation == RationalNotation.mixed ||
      b.notation == RationalNotation.mixed) {
    if (!add) return RationalShape.mixedImproper;
    final fa = (x.numerator.abs() % x.denominator) * y.denominator,
        fb = (y.numerator.abs() % y.denominator) * x.denominator;
    if (magnitudeAdd && fa + fb >= x.denominator * y.denominator) {
      return RationalShape.mixedCarry;
    }
    final leftLarger =
        x.numerator.abs() * y.denominator >= y.numerator.abs() * x.denominator;
    if (!magnitudeAdd && (leftLarger ? fa < fb : fb < fa)) {
      return RationalShape.mixedBorrow;
    }
    return RationalShape.mixedPlain;
  }
  if (ai || bi) {
    if (add) return RationalShape.integerFraction;
    if (!div) return RationalShape.fractionTimesInteger;
    return ai
        ? RationalShape.integerByFraction
        : RationalShape.fractionByInteger;
  }
  if (add) {
    final l = a.rawDenominator, r = b.rawDenominator;
    if (l == r) return RationalShape.sameDenominator;
    if (r % l == BigInt.zero) return RationalShape.expandLeft;
    if (l % r == BigInt.zero) return RationalShape.expandRight;
    return l.gcd(r) == BigInt.one
        ? RationalShape.coprime
        : RationalShape.sharedFactor;
  }
  if (div) {
    return c1
        ? (c2 ? RationalShape.reciprocalBoth : RationalShape.reciprocalFirst)
        : (c2 ? RationalShape.reciprocalSecond : RationalShape.reciprocalPlain);
  }
  return c1
      ? (c2 ? RationalShape.crossBoth : RationalShape.crossFirst)
      : (c2 ? RationalShape.crossSecond : RationalShape.noCross);
}
