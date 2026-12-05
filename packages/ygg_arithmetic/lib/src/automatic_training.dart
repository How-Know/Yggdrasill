import 'dart:math' as math;

import 'features.dart';
import 'natural_product.dart';
import 'natural_subtraction.dart';
import 'natural_addition/addition_training.dart';
import 'natural_addition/assessment_settings.dart';
import 'natural_calculation.dart';
import 'rational.dart';

/// Frozen pilot baskets. Each operation contributes 1/12. A probe only
/// describes the operation actually presented to the student.
const autoMeasurementVersion = 'common-12-v1';
const _baskets = [
  ArithmeticOp.rationalAdd,
  ArithmeticOp.rationalSub,
  ArithmeticOp.rationalMul,
  ArithmeticOp.rationalDiv,
  ArithmeticOp.integerAdd,
  ArithmeticOp.integerSub,
  ArithmeticOp.integerMul,
  ArithmeticOp.integerDiv,
  ArithmeticOp.add,
  ArithmeticOp.sub,
  ArithmeticOp.mul,
  ArithmeticOp.div,
];

enum TrainingIntent { diagnose, probe, practice, transfer, fluency, review }

enum TrainingFocus { denominator, sign, reciprocal, magnitude, pace }

class TrainingEvidence {
  TrainingEvidence(Map raw) : data = Map<String, dynamic>.from(raw);
  final Map<String, dynamic> data;
  String get key => data['key'];
  String get day => data['day'];
  ArithmeticOp get op => ArithmeticOp.values.byName(data['op']);
  ArithmeticOp get root => ArithmeticOp.values.byName(data['root']);
  TrainingIntent get intent => TrainingIntent.values.byName(data['intent']);
  TrainingFocus? get focus =>
      data['focus'] == null ? null : TrainingFocus.values.byName(data['focus']);
  bool get correct => data['outcome'] == 'correct';
  bool get slow =>
      correct &&
      data['timeValid'] == true &&
      (data['inputMs'] as int) > (data['targetMs'] as int);
  bool get independent => data['independent'] == true;
}

class AutoQuestion {
  AutoQuestion(this.op, this.root, this.intent, this.focus, this.calculation,
      this.fresh);
  final ArithmeticOp op, root;
  final TrainingIntent intent;
  final TrainingFocus? focus;
  final TrainingCalculation calculation;
  final bool fresh;

  bool get needsRemainder =>
      calculation is ProductCalculation &&
      (calculation as ProductCalculation).needsRemainder;
  String? readAnswer(String text) {
    if (!needsRemainder) return parseRationalAnswer(text)?.toString();
    final pair = RegExp(r'^\s*(\d+)\s*[,，]\s*(\d+)\s*$').firstMatch(text);
    return pair == null
        ? null
        : '${BigInt.parse(pair[1]!)},${BigInt.parse(pair[2]!)}';
  }

  TrainingEvidence answer(
      {required String key,
      required String day,
      required String? raw,
      required int? inputMs,
      required String inputMethod,
      required int? grade,
      bool timeValid = true}) {
    final value = raw == null ? null : readAnswer(raw);
    if (raw != null && value == null) {
      throw const FormatException('unconfirmed answer');
    }
    final correct = value != null &&
        (needsRemainder
            ? (calculation as ProductCalculation)
                .accepts(value.split(',').first, value.split(',').last)
            : value ==
                parseRationalAnswer(calculation.answer.toString())?.toString());
    final pattern =
        !correct && raw != null && calculation is RationalCalculation
            ? (calculation as RationalCalculation).possibleErrors(raw)
            : const <RationalAnswerPattern>[];
    final hypothesis = correct
        ? null
        : pattern.contains(RationalAnswerPattern.oppositeSign)
            ? TrainingFocus.sign
            : pattern.contains(RationalAnswerPattern.combineDenominators)
                ? TrainingFocus.denominator
                : (op == ArithmeticOp.rationalDiv
                    ? TrainingFocus.reciprocal
                    : op.isSigned
                        ? TrainingFocus.sign
                        : (op == ArithmeticOp.rationalAdd ||
                                op == ArithmeticOp.rationalSub)
                            ? TrainingFocus.denominator
                            : TrainingFocus.magnitude);
    return TrainingEvidence({
      'version': autoMeasurementVersion,
      'domain': 'common',
      'key': key,
      'day': day,
      'op': op.name,
      'root': root.name,
      'intent': intent.name,
      'focus': focus?.name,
      'hypothesis': hypothesis?.name,
      'expression': calculation.display,
      'skill': calculation is SkillCalculation
          ? (calculation as SkillCalculation).skillId
          : op.name,
      'typeKey': autoTrainingType(op, calculation),
      'response': value?.toString(),
      'answer': needsRemainder
          ? (calculation as ProductCalculation).answerLabel
          : calculation.answer.toString(),
      'outcome': raw == null
          ? 'unknown'
          : correct
              ? 'correct'
              : 'wrong',
      'commonMs': calculation.cutoffMs(targetGrade: 4),
      'targetMs': calculation.cutoffMs(targetGrade: grade),
      'targetGrade': grade,
      'cutoffVersion': op.cutoffVersion,
      'inputMs': inputMs,
      'inputMethod': inputMethod,
      'timeValid': timeValid && value != null && inputMs != null && inputMs > 0,
      'independent': fresh &&
          (intent == TrainingIntent.diagnose ||
              intent == TrainingIntent.review),
    });
  }
}

String _expression(
    ArithmeticOp op, int a, int b, int variant, TrainingFocus? focus) {
  final d = a + b;
  // Keep the first fraction comparison small, and vary both sign and order.
  final den = 2 + a % 5;
  final twice = den * 2;
  return switch (op) {
    ArithmeticOp.rationalAdd => focus == TrainingFocus.denominator
        ? '$b/$den + 1/$twice'
        : switch (variant) {
            0 => '(-$b/$den) + 1/$twice',
            1 => '$b/$den + (-1/$twice)',
            2 => '1/$twice + $b/$den',
            _ => '(-1/$twice) + (-$b/$den)',
          },
    ArithmeticOp.rationalSub => focus == TrainingFocus.denominator
        ? '$b/$den - 1/$twice'
        : switch (variant) {
            0 => '1/$twice - $b/$den',
            1 => '$b/$den - 1/$twice',
            2 => '1/$twice - (-$b/$den)',
            _ => '(-$b/$den) - (-1/$twice)',
          },
    ArithmeticOp.rationalMul =>
      variant.isEven ? '(-$a/$d) × $d/$b' : '$d/$b × $a/$d',
    ArithmeticOp.rationalDiv => focus == TrainingFocus.reciprocal
        ? '1/$a ÷ 1/$d'
        : variant.isEven
            ? '(-$a/$d) ÷ $b/$d'
            : '$b/$d ÷ $a/$d',
    ArithmeticOp.integerAdd => variant.isEven ? '(-$d) + $a' : '$d + (-$a)',
    ArithmeticOp.integerSub => variant.isEven ? '$a - $d' : '(-$a) - (-$d)',
    ArithmeticOp.integerMul => variant.isEven ? '(-$a) × $b' : '(-$a) × (-$b)',
    ArithmeticOp.integerDiv =>
      variant.isEven ? '(-${a * b}) ÷ $b' : '(-${a * b}) ÷ (-$b)',
    ArithmeticOp.add => '${10 + a} + ${10 + b}',
    ArithmeticOp.sub => '${20 + a} - ${10 + b}',
    ArithmeticOp.mul => '$a × $b',
    ArithmeticOp.div => '${a * b} ÷ $b',
  };
}

/// Stable worksheet family; keep sign, denominator shape, regrouping and digit widths.
String autoTrainingType(ArithmeticOp op, TrainingCalculation q) {
  if (q is RationalCalculation) return '${op.name}:${q.skillId}';
  final widths = q.operands
      .map((n) => n.toString().replaceFirst('-', '').length)
      .join('x');
  final skill = switch (q) {
    SkillCalculation item => item.skillId,
    ProductCalculation item => '${item.skillId}:${item.needsRemainder}',
    SubtractionCalculation item => item.skill.id,
    _ => 'addition',
  };
  return '${op.name}:$widths:$skill:${q.hasRegrouping}';
}

List<TrainingCalculation> autoTrainingVariants(
    ArithmeticOp op, TrainingCalculation source,
    {required int seed, required int count}) {
  final random = math.Random(seed);
  final type = autoTrainingType(op, source);
  final items = <String, TrainingCalculation>{source.display: source};
  final numerals = RegExp(r'\d+');
  final literalCount = numerals.allMatches(source.display).length;
  // The diagnostic generator uses small facts. Broaden the operand range for
  // paper practice but admit only expressions classified in the exact same family.
  for (var i = 0; i < 1800 && items.length < count; i++) {
    final bound = i < 400 ? 8 : 24;
    final chosen = literalCount == 0 ? 0 : random.nextInt(literalCount);
    var index = 0;
    final expression = i.isEven
        ? source.display.replaceAllMapped(numerals, (m) {
            final digits = m[0]!;
            if ((index++ != chosen && (i % 4 == 0 || random.nextBool())) ||
                digits.length > 12) {
              return digits;
            }
            final offset = random.nextInt(digits.length);
            return digits.replaceRange(offset, offset + 1,
                '${offset == 0 && digits.length > 1 ? 1 + random.nextInt(9) : random.nextInt(10)}');
          })
        : _expression(
            op,
            2 + random.nextInt(bound),
            2 + random.nextInt(bound),
            random.nextInt(4),
            [null, TrainingFocus.denominator, TrainingFocus.reciprocal][i % 3]);
    final calc = parseTrainingCalculation(op, expression);
    if (calc != null && autoTrainingType(op, calc) == type) {
      items[calc.display] = calc;
    }
  }
  final distinct = items.values.toList();
  return List.generate(count, (i) => distinct[i % distinct.length]);
}

List<Map<String, String>> arithmeticWorksheetBank(
        ArithmeticOp op, TrainingCalculation source, int seed) =>
    [
      for (final q in autoTrainingVariants(op, source, seed: seed, count: 25))
        {
          'expr': q.display,
          'answer':
              q is ProductCalculation ? q.answerLabel : q.answer.toString()
        }
    ];

ArithmeticOp _probeOp(ArithmeticOp root, TrainingFocus focus) {
  final i = _baskets.indexOf(root) % 4;
  return switch (focus) {
    TrainingFocus.sign => _baskets[4 + i],
    TrainingFocus.magnitude => _baskets[8 + i],
    _ => root,
  };
}

/// Pure selection, replayable from the server-issued seed and confirmed events.
AutoQuestion nextAutoQuestion(List<TrainingEvidence> history,
    {required int seed,
    required String day,
    required int step,
    int? remainingMs,
    bool supplemental = false}) {
  final last = history.lastOrNull;
  var intent = TrainingIntent.diagnose;
  TrainingFocus? focus;
  ArithmeticOp? root, op;
  if (last != null) {
    root = last.root;
    if (last.intent == TrainingIntent.probe) {
      intent = TrainingIntent.practice;
      focus = last.focus;
      op = last.op;
      if (!last.correct &&
          (focus == TrainingFocus.denominator ||
              focus == TrainingFocus.reciprocal)) {
        // Scaling denominators and undoing division both depend on products.
        // Test that separately, then return to the original rational family.
        focus = TrainingFocus.magnitude;
        op = ArithmeticOp.mul;
      }
    } else if (last.intent == TrainingIntent.practice ||
        last.intent == TrainingIntent.fluency) {
      intent = TrainingIntent.transfer;
      op = root;
    } else if (last.intent == TrainingIntent.diagnose ||
        last.intent == TrainingIntent.review) {
      if (!last.correct) {
        intent = TrainingIntent.probe;
        focus =
            TrainingFocus.values.byName(last.data['hypothesis'] ?? 'magnitude');
        op = _probeOp(root, focus);
      } else if (last.slow) {
        intent = TrainingIntent.fluency;
        focus = TrainingFocus.pace;
        op = root;
      }
    }
  }
  if (supplemental && op == null && last != null) {
    // Rehearse the most recently missed goal, then return to a fresh transfer item.
    final missed = history
            .where((e) =>
                e.day == day &&
                (e.slow || !e.correct || e.data['targetExceeded'] == true))
            .lastOrNull ??
        last;
    root = missed.root;
    focus = missed.correct
        ? TrainingFocus.pace
        : TrainingFocus.values.byName(missed.data['hypothesis'] ?? 'magnitude');
    intent = missed.correct ? TrainingIntent.fluency : TrainingIntent.practice;
    op = _probeOp(root, focus);
  }
  if (op == null) {
    final anchors = history.where((e) => e.independent).toList();
    final today = DateTime.parse(day);
    final due = <(ArithmeticOp, int)>[];
    for (final basket in _baskets) {
      final rows = anchors.where((e) => e.op == basket).toList();
      if (rows.isEmpty) continue;
      final latest = rows.last;
      final successfulDays = <String>{};
      for (final e in rows.reversed) {
        if (!e.correct || e.slow) break;
        successfulDays.add(e.day);
      }
      final interval =
          switch (successfulDays.length) { 0 => 1, 1 => 2, 2 => 7, _ => 14 };
      final elapsed = today.difference(DateTime.parse(latest.day)).inDays;
      if (elapsed >= interval) due.add((basket, elapsed - interval));
    }
    due.sort((a, b) => b.$2.compareTo(a.$2));
    final missing = _baskets.where((b) => !anchors.any((e) => e.op == b));
    if (due.isNotEmpty) {
      op = due.first.$1;
      intent = TrainingIntent.review;
    } else if (missing.isNotEmpty) {
      op = missing.first;
    } else {
      // Rehearse the least secure basket; practice cannot postpone a due review.
      double priority(ArithmeticOp b) {
        final rows = history.where((e) => e.root == b).toList();
        final anchorsForOp = rows.where((e) => e.independent);
        final weak = anchorsForOp.where((e) => !e.correct || e.slow).length /
            anchorsForOp.length;
        final age = history.length - history.lastIndexWhere((e) => e.root == b);
        return age + weak * 8;
      }

      op = _baskets.reduce((a, b) => priority(a) >= priority(b) ? a : b);
      intent = TrainingIntent.practice;
    }
    root = op;
  }
  final random = math.Random((seed + step * 104729) & 0x7fffffff);
  final seen =
      history.where((e) => e.op == op).map((e) => e.data['expression']).toSet();
  for (var i = 0;; i++) {
    final a = 2 + random.nextInt(8);
    final b =
        2 + random.nextInt(remainingMs != null && remainingMs < 10000 ? 3 : 8);
    final calc = parseTrainingCalculation(
        op, _expression(op, a, b, random.nextInt(4), focus))!;
    final fresh = !seen.contains(calc.display);
    if (fresh || i >= 80) {
      return AutoQuestion(op, root!, intent, focus, calc, fresh);
    }
  }
}

double _median(List<double> xs) {
  xs.sort();
  final mid = xs.length ~/ 2;
  return xs.length.isOdd ? xs[mid] : (xs[mid - 1] + xs[mid]) / 2;
}

double _speedCredit(double ratio) =>
    ratio <= 1 ? ratio : 1 + .25 * math.log(ratio) / math.ln2;

// Fixed examples from the training generator. Every grade uses the same four
// variants per operation, irrespective of what a particular student practised.
final _goalBenchmarks = {
  for (final op in _baskets)
    op: [
      for (final (variant, a, b) in const [
        (0, 2, 3),
        (1, 4, 6),
        (2, 7, 5),
        (3, 9, 8)
      ])
        parseTrainingCalculation(op, _expression(op, a, b, variant, null))!,
    ],
};

/// Training reference on the common score scale: full accuracy and answers at
/// the personal cutoffs. A missing grade uses the common training reference.
int autoTrainingGoalScore(int? grade) {
  var credit = 0.0;
  for (final examples in _goalBenchmarks.values) {
    final ratios = [
      for (final item in examples)
        item.cutoffMs(targetGrade: 4) / item.cutoffMs(targetGrade: grade),
    ];
    credit += _speedCredit(_median(ratios));
  }
  return 6000 + (4000 * credit / _goalBenchmarks.length).round();
}

/// Independent, distinct items from the same 28-day measurement window.
class AutoScoreSnapshot {
  AutoScoreSnapshot(Iterable<TrainingEvidence> history, String asOfDay,
      {String? inputMethod}) {
    final end = DateTime.parse(asOfDay);
    final keys = <String>{}, expressions = <String>{};
    for (final e in history) {
      final age = end.difference(DateTime.parse(e.day)).inDays;
      if (!e.independent ||
          e.data['domain'] != 'common' ||
          e.data['version'] != autoMeasurementVersion ||
          (inputMethod != null && e.data['inputMethod'] != inputMethod) ||
          age < 0 ||
          age >= 28 ||
          !keys.add(e.key) ||
          !expressions.add('${e.op.name}/${e.data['expression']}')) {
        continue;
      }
      _groups.putIfAbsent(e.op, () => []).add(e);
    }
  }

  final _groups = <ArithmeticOp, List<TrainingEvidence>>{};
  Iterable<TrainingEvidence> get evidence =>
      _groups.values.expand((rows) => rows);
  int get coverage => _groups.length;
  int get requiredCoverage => _baskets.length;

  /// A single operation has its own score on the same scale. A common score
  /// always gives each of the twelve operations its full, fixed weight.
  ({int accuracy, int? speed, bool confirmed})? score(
      {ArithmeticOp? operation}) {
    final scope = operation == null ? _baskets : [operation];
    var accuracy = 0.0, speed = 0.0;
    var timed = true, confirmed = true;
    for (final op in scope) {
      final rows = _groups[op];
      if (rows == null) return null;
      if (rows.map((e) => e.day).toSet().length < 2) confirmed = false;
      final correct = rows.where((e) => e.correct).toList();
      final p = correct.length / rows.length;
      accuracy += p;
      if (correct.isEmpty) continue;
      final ratios = <String, List<double>>{};
      for (final e in correct.where((e) => e.data['timeValid'] == true)) {
        final t = e.data['inputMs'];
        final standard = e.data['commonMs'];
        if (t is int && t > 0 && standard is int && standard > 0) {
          ratios.putIfAbsent(e.day, () => []).add(standard / t);
        }
      }
      if (ratios.length < 2) confirmed = false;
      if (ratios.isEmpty) {
        timed = false;
        continue;
      }
      final r = _median(ratios.values.map(_median).toList());
      speed += p * _speedCredit(r);
    }
    return (
      accuracy: (6000 * accuracy / scope.length).round(),
      speed: timed ? (4000 * speed / scope.length).round() : null,
      confirmed: confirmed
    );
  }
}

/// The established two-day pilot score used by existing callers.
({int accuracy, int speed})? commonAutoScore(
    List<TrainingEvidence> history, String asOfDay) {
  final value = AutoScoreSnapshot(history, asOfDay).score();
  if (value == null || !value.confirmed || value.speed == null) return null;
  return (accuracy: value.accuracy, speed: value.speed!);
}
