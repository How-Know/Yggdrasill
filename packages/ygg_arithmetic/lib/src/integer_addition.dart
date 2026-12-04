import 'features.dart' show ArithmeticOp, digitCount;
import 'natural_addition/addition_training.dart' show analyzeOperands;
import 'natural_calculation.dart';
import 'natural_subtraction.dart';

const integerAdditionCutoffVersion = 'integer-addition-v0.1';

enum IntegerAdditionSkill {
  positive('두 양수'),
  negative('두 음수'),
  negativeFirstPositiveSum('음수 + 양수 · 양수인 합'),
  negativeFirstNegativeSum('음수 + 양수 · 음수인 합'),
  positiveFirstPositiveSum('양수 + 음수 · 양수인 합'),
  positiveFirstNegativeSum('양수 + 음수 · 음수인 합'),
  cancel('합이 0인 두 수'),
  zero('0을 더하는 식');

  const IntegerAdditionSkill(this.label);
  final String label;
  String get id => 'integer.addition.$name';
}

abstract interface class SignedCalculation implements NaturalCalculation, SkillCalculation {}

class IntegerAddition implements SignedCalculation {
  IntegerAddition._(this.operands, this.skill, this.base, this.timeMs,
      this.costMilli, this.signMs);

  @override
  final List<BigInt> operands;
  final IntegerAdditionSkill skill;
  @override
  String get skillId => skill.id;
  @override
  String get skillLabel => skill.label;
  final NaturalCalculation? base;
  final int signMs;
  @override
  final int timeMs;
  @override
  final int costMilli;
  @override
  BigInt get answer => operands.first + operands.last;
  @override
  String get display =>
      operands.map((n) => n.isNegative ? '($n)' : '$n').join('+');
  @override
  bool get hasRegrouping => base?.hasRegrouping ?? false;
  @override
  int cutoffMs({int? targetGrade}) => base == null
      ? trainingCutoffMs(timeMs, targetGrade, basic: false, allowanceMs: 0)
      : base!.cutoffMs(targetGrade: targetGrade) + signMs;
}

IntegerAddition? analyzeIntegerAddition(BigInt a, BigInt b) {
  final x = a.abs(), y = b.abs();
  final digits = digitCount(x) > digitCount(y) ? digitCount(x) : digitCount(y);
  if (digits > 8) return null;
  final operands = List<BigInt>.unmodifiable([a, b]);
  final sum = a + b;
  if (a == BigInt.zero || b == BigInt.zero || sum == BigInt.zero) {
    final cancel = a != BigInt.zero && b != BigInt.zero;
    // Compare matching digits for opposites; for zero, read and copy the other operand.
    final time = (cancel ? 1250 : 1000) +
        (digits - 1) * (cancel ? 150 : 260) +
        (sum.isNegative ? 250 : 0);
    return IntegerAddition._(
        operands,
        cancel ? IntegerAdditionSkill.cancel : IntegerAdditionSkill.zero,
        null,
        time,
        (cancel ? 85 : 65) + 10 * (digits - 1),
        0);
  }
  final sameSign = a.isNegative == b.isNegative;
  final base = sameSign
      ? analyzeOperands([x, y])
      : analyzeSubtractionOperands(x > y ? [x, y] : [y, x])!;
  final skill = switch ((a.isNegative, b.isNegative, sum.isNegative)) {
    (false, false, _) => IntegerAdditionSkill.positive,
    (true, true, _) => IntegerAdditionSkill.negative,
    (true, false, true) => IntegerAdditionSkill.negativeFirstNegativeSum,
    (true, false, false) => IntegerAdditionSkill.negativeFirstPositiveSum,
    (false, true, true) => IntegerAdditionSkill.positiveFirstNegativeSum,
    (false, true, false) => IntegerAdditionSkill.positiveFirstPositiveSum,
  };
  final signMs =
      (sameSign ? (a.isNegative ? 500 : 0) : 1250) + (sum.isNegative ? 250 : 0);
  return IntegerAddition._(operands, skill, base, base.timeMs + signMs,
      base.costMilli + signMs ~/ 25, signMs);
}

const _number = r'[+-]?(?:0|[1-9][0-9]{0,7})';
const _term = '(?:$_number|\\(\\s*$_number\\s*\\))';
final _sumPattern = RegExp('^\\s*($_term)\\s*\\+\\s*($_term)\\s*\$');
final _differencePattern = RegExp('^\\s*($_term)\\s*-\\s*($_term)\\s*\$');

final _productPattern = RegExp('^\\s*($_term)\\s*[×*xX]\\s*($_term)\\s*\$');
final _quotientPattern = RegExp('^\\s*($_term)\\s*[÷/]\\s*($_term)\\s*\$');

(BigInt, BigInt)? parseIntegerPair(String raw, ArithmeticOp op) {
  final pattern = switch (op) {
    ArithmeticOp.integerAdd => _sumPattern,
    ArithmeticOp.integerSub => _differencePattern,
    ArithmeticOp.integerMul => _productPattern,
    ArithmeticOp.integerDiv => _quotientPattern,
    _ => null,
  };
  if (pattern == null) return null;
  final match = pattern.firstMatch(raw.replaceAll('−', '-'));
  if (match == null) return null;
  BigInt term(int i) =>
      BigInt.parse(match[i]!.replaceAll(RegExp(r'[()\s]'), ''));
  return (term(1), term(2));
}

IntegerAddition? parseIntegerAddition(String raw) {
  final pair = parseIntegerPair(raw, ArithmeticOp.integerAdd);
  return pair == null ? null : analyzeIntegerAddition(pair.$1, pair.$2);
}

BigInt? parseSignedAnswer(String raw) {
  final value = raw.trim().replaceAll('−', '-').replaceAll('－', '-');
  return RegExp(r'^[+-]?[0-9]+$').hasMatch(value)
      ? BigInt.tryParse(value)
      : null;
}
