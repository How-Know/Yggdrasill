import 'features.dart' show ArithmeticOp;
import 'integer_addition.dart';
import 'natural_calculation.dart';
import 'natural_subtraction.dart';

const integerSubtractionCutoffVersion = 'integer-subtraction-v0.1';

enum IntegerSubtractionSkill {
  natural('두 양수의 차 · 0 이상'),
  belowZero('두 양수의 차 · 음수인 답'),
  minusNegative('양수에서 음수 빼기'),
  minusPositive('음수에서 양수 빼기'),
  negativePairPositive('음수에서 음수 빼기 · 양수인 답'),
  negativePairNegative('음수에서 음수 빼기 · 음수인 답'),
  equalNegatives('같은 음수끼리 빼기'),
  zeroMinusPositive('0에서 양수 빼기'),
  zeroMinusNegative('0에서 음수 빼기'),
  subtractZero('0 빼기');

  const IntegerSubtractionSkill(this.label);
  final String label;
  String get id => 'integer.subtraction.$name';
}

class IntegerSubtraction implements SignedCalculation {
  IntegerSubtraction._(this.operands, this.skill, this._base, this.flipMs);

  @override
  final List<BigInt> operands;
  final IntegerSubtractionSkill skill;
  final NaturalCalculation _base;
  final int flipMs;
  @override
  String get skillId => skill.id;
  @override
  String get skillLabel => skill.label;
  @override
  String get display =>
      operands.map((n) => n.isNegative ? '($n)' : '$n').join('-');
  @override
  BigInt get answer => operands.first - operands.last;
  @override
  int get timeMs => _base.timeMs + flipMs;
  @override
  int get costMilli => _base.costMilli + flipMs ~/ 25;
  @override
  bool get hasRegrouping => _base.hasRegrouping;
  @override
  int cutoffMs({int? targetGrade}) =>
      _base.cutoffMs(targetGrade: targetGrade) + flipMs;
}

IntegerSubtraction? analyzeIntegerSubtraction(BigInt a, BigInt b) {
  final skill = switch ((a.sign.toInt(), b.sign.toInt())) {
    (_, 0) => IntegerSubtractionSkill.subtractZero,
    (0, 1) => IntegerSubtractionSkill.zeroMinusPositive,
    (0, -1) => IntegerSubtractionSkill.zeroMinusNegative,
    (1, -1) => IntegerSubtractionSkill.minusNegative,
    (-1, 1) => IntegerSubtractionSkill.minusPositive,
    (-1, -1) when a == b => IntegerSubtractionSkill.equalNegatives,
    (-1, -1) when a > b => IntegerSubtractionSkill.negativePairPositive,
    (-1, -1) => IntegerSubtractionSkill.negativePairNegative,
    _ when a < b => IntegerSubtractionSkill.belowZero,
    _ => IntegerSubtractionSkill.natural,
  };
  final operands = List<BigInt>.unmodifiable([a, b]);
  final base = !a.isNegative && !b.isNegative && a >= b
      ? analyzeSubtractionOperands(operands)
      : analyzeIntegerAddition(a, -b);
  if (base == null) return null;
  return IntegerSubtraction._(operands, skill, base, b.isNegative ? 500 : 0);
}

IntegerSubtraction? parseIntegerSubtraction(String raw) {
  final pair = parseIntegerPair(raw, ArithmeticOp.integerSub);
  return pair == null ? null : analyzeIntegerSubtraction(pair.$1, pair.$2);
}
