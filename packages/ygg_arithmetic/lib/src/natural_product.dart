import 'dart:math' as math;

import 'catalog.dart';
import 'classifier.dart';
import 'features.dart';
import 'natural_calculation.dart';
import 'natural_addition/addition_engine.dart' show additionOperandDigitCap;

const multiplicationCutoffVersion = 'multiplication-v0.1';
const divisionCutoffVersion = 'division-v0.1';

/// In division [answer] is the quotient. A nonzero remainder is a second
/// required answer throughout training, assessment and practice.
class ProductCalculation implements NaturalCalculation {
  ProductCalculation(this.features, this.skillId, this.timeMs, this.costMilli);
  final NaturalFeatures features;
  final String skillId;
  String get skillLabel => productSkillLabels[skillId]!;
  @override
  final int timeMs;
  @override
  final int costMilli;
  @override
  List<BigInt> get operands => [features.left, features.right];
  @override
  BigInt get answer => features.quotient ?? features.left * features.right;
  BigInt? get remainder => features.remainder;
  bool get needsRemainder => features.hasRemainder;
  bool accepts(String first, [String second = '']) =>
      BigInt.tryParse(first.trim()) == answer &&
      (!needsRemainder || BigInt.tryParse(second.trim()) == remainder);
  String get answerLabel =>
      needsRemainder ? '몫 $answer · 나머지 $remainder' : '$answer';
  @override
  String get display => features.display;
  @override
  bool get hasRegrouping => features.op == ArithmeticOp.div
      ? needsRemainder
      : (features.multiplicationCarryCount ?? 0) +
              (features.partialSumCarryCount ?? 0) >
          0;
  @override
  int cutoffMs({int? targetGrade}) => trainingCutoffMs(timeMs, targetGrade,
      basic: _basicSkills.contains(skillId),
      allowanceMs: needsRemainder ? 1250 : 0);
}

const _basicSkills = {
  'nat_mul_1d_1d',
  'nat_div_table_exact',
  'mul_identity',
  'div_identity',
  'div_small'
};
const _trainingDrafts = {'draft_div_pow10', 'draft_div_tens_exact_rem'};
final _seeds = {
  for (final s
      in naturalSeeds.where((s) => s.family == 'mul' || s.family == 'div'))
    s.code: (
      name: s.name,
      cost: s.cost,
      time: s.initialTimeMs,
      example: s.example
    ),
  for (final s in draftSeeds.where((s) => _trainingDrafts.contains(s.code)))
    s.code: (
      name: s.name,
      cost: s.cost,
      time: s.initialTimeMs,
      example: s.example
    ),
};
final productSkillLabels = <String, String>{
  for (final e in _seeds.entries) e.key: e.value.name,
  'mul_identity': '0 또는 1 곱하기',
  'mul_long': '여러 자리 곱셈',
  'div_identity': '0, 1 또는 같은 수의 나눗셈',
  'div_small': '몫이 0인 나눗셈',
  'div_long': '여러 자리 나눗셈',
};

// Measure extra written work relative to each catalog example; the example
// itself always keeps its published seed time and cost.
int _work(NaturalFeatures f) => f.op == ArithmeticOp.mul
    ? 450 * (f.nontrivialDigitMultiplicationCount ?? 0) +
        300 * (f.multiplicationCarryCount ?? 0) +
        400 * (f.partialSumCarryCount ?? 0) +
        250 * (f.nonzeroPartialProductCount ?? 0) +
        80 * (f.resultDigits ?? 1)
    : 500 * (f.quotientDigits ?? 1) * f.rightDigits +
        450 * (f.bringDownCount ?? 0) +
        450 * (f.internalQuotientZeroCount ?? 0) +
        (f.hasRemainder ? 700 : 0);

NaturalFeatures _features(BigInt a, BigInt b, ArithmeticOp op) {
  final display = '$a${op == ArithmeticOp.mul ? '×' : '÷'}$b';
  return featuresOf(a, b, op, display);
}

// Use digit magnitude only to order equally structured items inside a training pool.
int _digitLoad(NaturalFeatures f) => [
      ...f.left.toString().codeUnits,
      ...f.right.toString().codeUnits
    ].fold(0, (sum, digit) => sum + digit - 48);

final _anchors = {
  for (final e in _seeds.entries) e.key: _seedShape(e.value.example)
};
NaturalFeatures _seedShape(String example) {
  final p = parseNaturalExpression(example);
  return _oriented(_features(p.left!, p.right!, p.op!));
}

NaturalFeatures _oriented(NaturalFeatures f) =>
    f.op == ArithmeticOp.mul && f.left < f.right
        ? featuresOf(f.right, f.left, f.op, f.display)
        : f;

String _catalogSkill(NaturalFeatures f) {
  final classification = classifyFeatures(f);
  if (classification.candidates.contains('draft_div_pow10')) {
    return 'draft_div_pow10';
  }
  return classification.code ??
      classification.candidates.where(_trainingDrafts.contains).firstOrNull ??
      (f.op == ArithmeticOp.mul ? 'mul_long' : 'div_long');
}

ProductCalculation? analyzeProductOperands(List<BigInt> nums, ArithmeticOp op) {
  if (nums.length != 2 ||
      (op != ArithmeticOp.mul && op != ArithmeticOp.div) ||
      nums.any(
          (n) => n.isNegative || digitCount(n) > additionOperandDigitCap)) {
    return null;
  }
  final a = nums.first, b = nums.last;
  if (op == ArithmeticOp.div && b == BigInt.zero) return null;
  final f = _features(a, b, op);
  // Orient the written multiplication consistently, while preserving its displayed order.
  final shape = _oriented(f);
  final id = switch (op) {
    ArithmeticOp.mul when f.containsZeroOperand || f.containsOneOperand =>
      'mul_identity',
    ArithmeticOp.div
        when a == BigInt.zero || f.divisorIsOne || f.equalOperands =>
      'div_identity',
    ArithmeticOp.div when a < b => 'div_small',
    _ => _catalogSkill(shape),
  };
  final seed = _seeds[id];
  final int time, cost;
  if (seed != null) {
    final anchor = _anchors[id]!;
    final delta = id == 'draft_div_pow10'
        ? 80 * (shape.leftDigits - anchor.leftDigits) +
            100 * (shape.rightDigits - anchor.rightDigits)
        : _work(shape) - _work(anchor);
    time = math.max(900, seed.time + delta);
    cost = math.max(
        50,
        (seed.cost * 1000).round() +
            delta ~/ 16 +
            _digitLoad(shape) -
            _digitLoad(anchor));
  } else if (_basicSkills.contains(id)) {
    time = 1000 + 100 * (math.max(f.leftDigits, f.rightDigits) - 1);
    cost = time ~/ 10 + _digitLoad(shape);
  } else {
    time = 1400 + 2 * _work(shape);
    cost = time ~/ 12 + _digitLoad(shape);
  }
  return ProductCalculation(f, id, time, cost);
}

ProductCalculation? parseProduct(String expression, [ArithmeticOp? expected]) {
  final p = parseNaturalExpression(expression);
  if (!p.ok || (expected != null && expected != p.op)) return null;
  return analyzeProductOperands([p.left!, p.right!], p.op!);
}

String arithmeticLatex(String expression) => expression
    .replaceAllMapped(RegExp(r'(?:(\d+)\s+)?(\d+)/(\d+)'), (m) {
      final whole = m[1] == null ? '' : '${m[1]}\\,';
      return '$whole\\frac{${m[2]}}{${m[3]}}';
    })
    .replaceAllMapped(RegExp(r'(\d+\.\d*)\((\d+)\)'), (m) => '${m[1]}\\overline{${m[2]}}')
    .replaceAll('×', r' \times ')
    .replaceAll('÷', r' \div ')
    .replaceAll('+', ' + ');
