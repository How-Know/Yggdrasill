import 'dart:math' as math;

import 'features.dart';
import 'natural_calculation.dart';

const subtractionCutoffVersion = 'subtraction-v0.1';

enum SubtractionSkill {
  basic('한 자리 뺄셈'),
  plain('받아내림 없는 뺄셈'),
  borrow('받아내림 한 번'),
  multiple('여러 자리 받아내림'),
  chain('연속 받아내림'),
  zeroCross('0을 거치는 받아내림'),
  subtractZero('0 빼기'),
  same('같은 수 빼기'),
  previous('바로 앞 수'),
  near('가까운 두 수의 차이'),
  sequence('여러 수의 연속 뺄셈');

  const SubtractionSkill(this.label);
  final String label;
  String get id => 'subtraction.$name';
}

class SubtractionCalculation implements NaturalCalculation {
  const SubtractionCalculation._(
      this.operands,
      this.answer,
      this.costMilli,
      this.timeMs,
      this.borrows,
      this.zeroCrossings,
      this.allowanceMs,
      this.skill);
  @override
  final List<BigInt> operands;
  @override
  final BigInt answer;
  @override
  final int costMilli;
  @override
  final int timeMs;
  final int borrows;
  final int zeroCrossings;
  final int allowanceMs;

  /// Only this skill receives direct evidence from the final answer.
  final SubtractionSkill skill;
  @override
  String get display => operands.join('-');
  @override
  bool get hasRegrouping => borrows > 0;
  @override
  int cutoffMs({int? targetGrade}) => trainingCutoffMs(timeMs, targetGrade,
      basic: operands.length == 2 && operands.first < BigInt.from(10),
      allowanceMs: allowanceMs);
}

SubtractionCalculation? parseSubtractionList(String expression) {
  final fields = expression.trim().split(RegExp(r'\s*[-−]\s*'));
  final digit = RegExp(r'^(0|[1-9][0-9]{0,7})$');
  if (fields.length < 2 || fields.any((s) => !digit.hasMatch(s))) return null;
  return analyzeSubtractionOperands(fields.map(BigInt.parse).toList());
}

SubtractionCalculation? analyzeSubtractionOperands(List<BigInt> operands) {
  if (operands.length < 2 ||
      operands.any((n) => n.isNegative || digitCount(n) > 8)) {
    return null;
  }
  var left = operands.first;
  var time = 700 + 150 * (operands.length - 2);
  var cost = 0;
  var borrows = 0;
  var crossings = 0;
  var allowance = 0;
  var skill = SubtractionSkill.sequence;
  final ten = BigInt.from(10);
  for (var i = 1; i < operands.length; i++) {
    final right = operands[i];
    if (left < right) return null;
    final diff = left - right;
    final f = featuresOf(left, right, ArithmeticOp.sub, '$left-$right');
    final borrowed = f.borrowCount!;
    final zero = f.zeroCrossingCount!;
    final links = math.max(0, f.borrowChainLength! - 1);
    borrows += borrowed;
    crossings += zero;
    final shortcut = right == BigInt.zero
        ? SubtractionSkill.subtractZero
        : left == right
            ? SubtractionSkill.same
            : right == BigInt.one
                ? SubtractionSkill.previous
                : null;
    time += 500;
    if (shortcut != null) {
      cost += 75;
    } else {
      final paired = f.rightDigits - 1;
      final solo = f.leftDigits - f.rightDigits;
      time +=
          450 * paired + 180 * solo + 500 * borrowed + 200 * links + 150 * zero;
      // Magnitude of nontrivial digit facts distinguishes generation bands.
      // Reading/writing time affects the timer only.
      var digitWork = 0;
      for (final digit in right.toString().codeUnits) {
        digitWork += digit - 48;
      }
      cost += 100 +
          70 * paired +
          35 * solo +
          55 * borrowed +
          25 * links +
          15 * zero +
          2 * (digitWork - 3);
      if (right >= ten) allowance += i == 1 ? 2000 : 3000;
    }
    if (operands.length == 2) {
      skill = shortcut ?? switch (borrowed) {
        _ when right >= ten && diff <= BigInt.from(5) => SubtractionSkill.near,
        _ when left < ten => SubtractionSkill.basic,
        _ when zero > 0 => SubtractionSkill.zeroCross,
        _ when links > 0 => SubtractionSkill.chain,
        > 1 => SubtractionSkill.multiple,
        1 => SubtractionSkill.borrow,
        _ => SubtractionSkill.plain,
      };
    }
    left = diff;
  }
  time += 80 * (operands.fold<int>(0, (n, v) => n + digitCount(v)) - 2) +
      180 * (digitCount(left) - 1);
  return SubtractionCalculation._(List.unmodifiable(operands), left, cost, time,
      borrows, crossings, allowance, skill);
}
