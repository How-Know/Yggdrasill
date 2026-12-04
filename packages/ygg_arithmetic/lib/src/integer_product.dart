import 'features.dart';
import 'integer_addition.dart';
import 'natural_product.dart';

/// Each set of reference pairs also supplies same-skill practice for rare
/// structures that a bounded random bank may never reach.
enum IntegerProductShape {
  mulZero('0 곱하기', [(0, 3), (0, 6), (0, 12)]),
  mulUnit('절댓값 1 곱하기', [(1, 3), (1, 6), (1, 12)]),
  mulSquare('구구단 · 같은 수의 곱', [(3, 3), (6, 6), (8, 8)]),
  mulDouble('구구단 · 두 배', [(2, 3), (2, 6), (2, 8)]),
  mulFive('구구단 · 5의 배수', [(5, 3), (5, 4), (5, 6)]),
  mulNine('구구단 · 9의 배수', [(9, 3), (9, 4), (9, 6)]),
  mulTable('구구단 · 일반 곱', [(3, 7), (4, 8), (6, 7)]),
  mulPowerTen('10의 거듭제곱 곱하기', [(10, 3), (100, 7), (1000, 12)]),
  mulTens('끝의 0을 묶어 곱하기', [(20, 3), (30, 7), (60, 12)]),
  mulStraight('한 자리 수 곱하기 · 올림 없음', [(21, 3), (31, 2), (22, 4)]),
  mulOneCarry('한 자리 수 곱하기 · 올림 한 번', [(23, 4), (32, 4), (42, 3)]),
  mulRepeatedCarry('한 자리 수 곱하기 · 올림 여러 번', [(87, 6), (79, 8), (68, 7)]),
  mulInnerZero('여러 자리 곱셈 · 중간에 0인 인수', [(103, 21), (201, 32), (305, 14)]),
  mulPlainRows('부분곱과 합산에 올림 없음', [(12, 12), (21, 12), (22, 11)]),
  mulRowCarry('부분곱에서만 올림', [(16, 12), (15, 12), (15, 13)]),
  mulSumCarry('부분곱 합산에서만 올림', [(19, 11), (29, 11), (38, 11)]),
  mulBothCarry('부분곱과 합산 모두 올림', [(72, 64), (74, 49), (76, 49)]),
  divZero('0을 나누기', [(0, 3), (0, 6), (0, 12)]),
  divUnit('절댓값 1로 나누기', [(3, 1), (6, 1), (12, 1)]),
  divEqual('절댓값이 같은 수로 나누기', [(3, 3), (6, 6), (12, 12)]),
  divPowerTen('10의 거듭제곱으로 나누기', [(30, 10), (700, 100), (12000, 1000)]),
  divCancelTens('두 수 끝의 0을 지워 나누기', [(60, 20), (210, 30), (840, 70)]),
  divTable('구구단으로 몫 찾기', [(56, 7), (42, 6), (72, 9)]),
  divInnerZero('몫 중간에 0 쓰기', [(408, 4), (609, 3), (824, 8)]),
  divTrailingZero('몫 끝에 0 쓰기', [(120, 3), (240, 4), (350, 7)]),
  divStraight('한 자리 수로 나누기 · 각 자리에서 나누어떨어짐', [(84, 4), (66, 3), (96, 3)]),
  divCarry('한 자리 수로 나누기 · 남은 수를 다음 자리로', [(72, 3), (92, 4), (65, 5)]),
  divTwoShort('두 자리 수로 나누기 · 한 자리 몫', [(84, 12), (96, 16), (69, 23)]),
  divTwoLong('두 자리 수로 나누기 · 여러 자리 몫', [(936, 24), (288, 12), (575, 25)]),
  divLongShort('세 자리 이상으로 나누기 · 한 자리 몫', [(369, 123), (624, 312), (756, 108)]),
  divLongLong(
      '세 자리 이상으로 나누기 · 여러 자리 몫', [(1476, 123), (3744, 312), (2592, 108)]);

  const IntegerProductShape(this.label, this.examples);
  bool get isDivision => index >= IntegerProductShape.divZero.index;
  final String label;
  final List<(int, int)> examples;
}

enum IntegerProductSign {
  bothPositive('양수', '양수'),
  negativeFirst('음수', '양수'),
  negativeLast('양수', '음수'),
  bothNegative('음수', '음수');

  const IntegerProductSign(this.first, this.second);
  final String first, second;
}

class IntegerProduct implements SignedCalculation {
  IntegerProduct._(
      this.operation, this.operands, this.base, this.shape, this.sign);
  final ArithmeticOp operation;
  @override
  final List<BigInt> operands;
  final ProductCalculation base;
  final IntegerProductShape shape;
  final IntegerProductSign sign;
  String get _symbol => operation == ArithmeticOp.integerMul ? '×' : '÷';
  @override
  String get display =>
      operands.map((n) => n.isNegative ? '($n)' : '$n').join(_symbol);
  @override
  String get skillId => '${operation.name}.${shape.name}.${sign.name}';
  @override
  String get skillLabel {
    final left = operands.first == BigInt.zero ? '0' : sign.first;
    final right = operands.last == BigInt.zero ? '0' : sign.second;
    return '$left $_symbol $right · ${shape.label}';
  }

  @override
  BigInt get answer => operation == ArithmeticOp.integerMul
      ? operands.first * operands.last
      : operands.first ~/ operands.last;
  int get signMs {
    if (sign == IntegerProductSign.bothPositive) return 0;
    if (base.features.containsZeroOperand) return 250;
    // Two signs to combine, or one sign to read and a minus sign to write.
    return 750;
  }

  @override
  int get timeMs => base.timeMs + signMs;
  @override
  int get costMilli => base.costMilli + signMs ~/ 25;
  @override
  int cutoffMs({int? targetGrade}) =>
      base.cutoffMs(targetGrade: targetGrade) + signMs;
  @override
  bool get hasRegrouping => operation == ArithmeticOp.integerMul
      ? base.hasRegrouping
      : (base.features.internalQuotientZeroCount ?? 0) +
                  (base.features.trailingQuotientZeroCount ?? 0) >
              0 &&
          answer != BigInt.zero;

  /// Change the magnitudes, keep the signs, and put zero in its original
  /// operand position. Division always retains dividend/divisor order.
  (BigInt, BigInt) withMagnitudes(int left, int right) {
    if (operation == ArithmeticOp.integerMul &&
        (operands.first.abs() > operands.last.abs()) != (left > right)) {
      final swap = left;
      left = right;
      right = swap;
    }
    return (
      BigInt.from(operands.first.isNegative ? -left : left),
      BigInt.from(operands.last.isNegative ? -right : right)
    );
  }
}

IntegerProduct? parseIntegerProduct(String text, ArithmeticOp operation) {
  final pair = parseIntegerPair(text, operation);
  return pair == null
      ? null
      : analyzeIntegerProduct(pair.$1, pair.$2, operation);
}

IntegerProduct? analyzeIntegerProduct(BigInt a, BigInt b, ArithmeticOp op) {
  if (op != ArithmeticOp.integerMul && op != ArithmeticOp.integerDiv) {
    return null;
  }
  final mul = op == ArithmeticOp.integerMul;
  final x = a.abs(), y = b.abs();
  if (!mul && (y == BigInt.zero || x % y != BigInt.zero)) return null;
  final magnitudeOperands = mul && x < y ? [y, x] : [x, y];
  final base = analyzeProductOperands(
      magnitudeOperands, mul ? ArithmeticOp.mul : ArithmeticOp.div);
  if (base == null) return null;
  final shape =
      mul ? _multiplicationShape(base.features) : _divisionShape(base.features);
  final sign = switch ((a.isNegative, b.isNegative)) {
    (true, true) => IntegerProductSign.bothNegative,
    (true, false) => IntegerProductSign.negativeFirst,
    (false, true) => IntegerProductSign.negativeLast,
    _ => IntegerProductSign.bothPositive,
  };
  return IntegerProduct._(op, List.unmodifiable([a, b]), base, shape, sign);
}

IntegerProductShape _multiplicationShape(NaturalFeatures f) {
  if (f.containsZeroOperand) return IntegerProductShape.mulZero;
  if (f.containsOneOperand) return IntegerProductShape.mulUnit;
  if (f.powerOfTenOperand) return IntegerProductShape.mulPowerTen;
  if (f.multipleOfTenOperand) return IntegerProductShape.mulTens;
  if (f.leftDigits == 1 && f.rightDigits == 1) {
    if (f.equalOperands) return IntegerProductShape.mulSquare;
    for (final (digit, shape) in [
      (2, IntegerProductShape.mulDouble),
      (5, IntegerProductShape.mulFive),
      (9, IntegerProductShape.mulNine)
    ]) {
      if (f.left == BigInt.from(digit) || f.right == BigInt.from(digit)) {
        return shape;
      }
    }
    return IntegerProductShape.mulTable;
  }
  final row = f.multiplicationCarryCount!;
  if (f.leftDigits == 1 || f.rightDigits == 1) {
    if (row == 0) return IntegerProductShape.mulStraight;
    return row == 1
        ? IntegerProductShape.mulOneCarry
        : IntegerProductShape.mulRepeatedCarry;
  }
  if (f.left.toString().contains('0') || f.right.toString().contains('0')) {
    return IntegerProductShape.mulInnerZero;
  }
  final sum = f.partialSumCarryCount!;
  if (row == 0) {
    return sum == 0
        ? IntegerProductShape.mulPlainRows
        : IntegerProductShape.mulSumCarry;
  }
  return sum == 0
      ? IntegerProductShape.mulRowCarry
      : IntegerProductShape.mulBothCarry;
}

IntegerProductShape _divisionShape(NaturalFeatures f) {
  if (f.left == BigInt.zero) return IntegerProductShape.divZero;
  if (f.divisorIsOne) return IntegerProductShape.divUnit;
  if (f.equalOperands) return IntegerProductShape.divEqual;
  if (RegExp(r'^10*$').hasMatch(f.right.toString())) {
    return IntegerProductShape.divPowerTen;
  }
  if (f.right % BigInt.from(10) == BigInt.zero) {
    return IntegerProductShape.divCancelTens;
  }
  if (f.internalQuotientZeroCount! > 0) return IntegerProductShape.divInnerZero;
  if (f.trailingQuotientZeroCount! > 0) {
    return IntegerProductShape.divTrailingZero;
  }
  if (f.rightDigits == 1) {
    if (f.quotientDigits == 1) return IntegerProductShape.divTable;
    return digitsLsd(f.left).every((digit) => digit % f.right.toInt() == 0)
        ? IntegerProductShape.divStraight
        : IntegerProductShape.divCarry;
  }
  if (f.rightDigits == 2) {
    return f.quotientDigits == 1
        ? IntegerProductShape.divTwoShort
        : IntegerProductShape.divTwoLong;
  }
  return f.quotientDigits == 1
      ? IntegerProductShape.divLongShort
      : IntegerProductShape.divLongLong;
}
