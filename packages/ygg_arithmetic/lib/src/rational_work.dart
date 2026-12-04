part of 'rational.dart';

/// One possible written calculation within a rational question. Only the
/// complete question has a directly observed answer or elapsed time.
class RationalNaturalStep {
  RationalNaturalStep(this.role, this.operation, this.left, this.right);
  final String role;
  final ArithmeticOp operation;
  final BigInt left, right;
  String get expression => '$left${switch (operation) {
        ArithmeticOp.add => '+',
        ArithmeticOp.sub => '−',
        ArithmeticOp.mul => '×',
        ArithmeticOp.div => '÷',
        _ => throw StateError('자연수 연산이 필요합니다.')
      }}$right';
  late final _features = featuresOf(left, right, operation, expression);
  int get regroups => switch (operation) {
        ArithmeticOp.add => _features.carryCount!,
        ArithmeticOp.sub => _features.borrowCount!,
        _ => 0,
      };
  int get regroupMs => regroups * (operation == ArithmeticOp.add ? 350 : 500);
  late final List<String> skillIds = switch (operation) {
    ArithmeticOp.add => binaryAdditionSkillIds(analyzeAddition(left, right)),
    ArithmeticOp.sub => [
        if (analyzeSubtractionOperands([left, right]) case final s?) s.skill.id,
      ],
    _ => [
        if (analyzeProductOperands([left, right], operation) case final p?)
          p.skillId,
      ],
  };
  Map<String, Object> toJson() => {
        'role': role,
        'expression': expression,
        'operation': operation.name,
        'skillIds': skillIds,
        'regroups': regroups,
        'direct': false,
      };
}

RationalNaturalStep _magnitudeStep(
        String role, BigInt a, BigInt b, bool add) =>
    add
        ? RationalNaturalStep(role, ArithmeticOp.add, a, b)
        : RationalNaturalStep(
            role, ArithmeticOp.sub, a >= b ? a : b, a >= b ? b : a);

List<RationalNaturalStep> _naturalWork(
    ArithmeticOp op,
    RationalTerm a,
    RationalTerm b,
    RationalShape shape,
    bool fractions,
    BigInt lcm,
    BigInt d1,
    BigInt d2) {
  final x = a.value, y = b.value;
  final add = op == ArithmeticOp.rationalAdd || op == ArithmeticOp.rationalSub;
  final magnitudeAdd =
      (op == ArithmeticOp.rationalAdd) == (x.isNegative == y.isNegative);
  final steps = <RationalNaturalStep>[];
  if (!fractions) {
    if (shape == RationalShape.integerRatio) {
      final gcd = x.numerator.gcd(y.numerator);
      if (gcd > BigInt.one) {
        for (final (role, n) in [
          ('분자 약분', x.numerator),
          ('분모 약분', y.numerator)
        ]) {
          steps.add(RationalNaturalStep(role, ArithmeticOp.div, n.abs(), gcd));
        }
      }
    } else if (op == ArithmeticOp.rationalMul) {
      steps.add(RationalNaturalStep('소수점 위치를 정하기 전의 곱', ArithmeticOp.mul,
          a.rawNumerator, b.rawNumerator));
    } else {
      final places = a.places > b.places ? a.places : b.places;
      final scale = BigInt.from(10).pow(places);
      final left = x.numerator.abs() * scale ~/ x.denominator;
      final right = y.numerator.abs() * scale ~/ y.denominator;
      steps.add(add
          ? _magnitudeStep('소수 자릿값', left, right, magnitudeAdd)
          : RationalNaturalStep(
              '소수점을 옮긴 뒤 정수 몫과 나머지', ArithmeticOp.div, left, right));
    }
    return steps;
  }
  if (add) {
    final mixed = shape == RationalShape.mixedPlain ||
        shape == RationalShape.mixedCarry ||
        shape == RationalShape.mixedBorrow;
    BigInt numerator(RationalTerm t, BigInt d, String role) {
      var n = t.value.numerator.abs() * d ~/ t.value.denominator;
      if (mixed) n %= d;
      final scale = lcm ~/ d;
      if (scale > BigInt.one) {
        steps.add(RationalNaturalStep(role, ArithmeticOp.mul, n, scale));
      }
      return n * scale;
    }

    var left = numerator(a, d1, '앞 분자 통분'), right = numerator(b, d2, '뒤 분자 통분');
    if (shape == RationalShape.mixedBorrow) {
      if (x.numerator.abs() * y.denominator >=
          y.numerator.abs() * x.denominator) {
        left += lcm;
      } else {
        right += lcm;
      }
    }
    steps.add(_magnitudeStep('분자 계산', left, right, magnitudeAdd));
    if (mixed) {
      final wholeA = x.numerator.abs() ~/ x.denominator,
          wholeB = y.numerator.abs() ~/ y.denominator;
      steps.add(_magnitudeStep('정수 부분 계산', wholeA, wholeB, magnitudeAdd));
      if (shape == RationalShape.mixedCarry) {
        steps.add(RationalNaturalStep(
            '분수 부분에서 올린 1 더하기', ArithmeticOp.add, wholeA + wholeB, BigInt.one));
      } else if (shape == RationalShape.mixedBorrow) {
        steps.add(RationalNaturalStep(
            '빌린 1 빼기', ArithmeticOp.sub, (wholeA - wholeB).abs(), BigInt.one));
      }
    }
  } else {
    final divide = op == ArithmeticOp.rationalDiv;
    final top = divide ? y.denominator : y.numerator.abs();
    final bottom = divide ? y.numerator.abs() : y.denominator;
    final first = x.numerator.gcd(bottom), second = x.denominator.gcd(top);
    steps.add(RationalNaturalStep(
        '분자 곱', ArithmeticOp.mul, x.numerator.abs() ~/ first, top ~/ second));
    steps.add(RationalNaturalStep(
        '분모 곱', ArithmeticOp.mul, x.denominator ~/ second, bottom ~/ first));
  }
  return steps;
}
