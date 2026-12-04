import 'package:ygg_arithmetic/ygg_arithmetic.dart';

/// A timed success is recorded only when the final outcome is 'correct'.
/// A timeout can still have a recognized (and mathematically correct) answer.
typedef AdditionTally = ({int correct, int total});

class AdditionProfileRun {
  AdditionProfileRun.fromRow(Map<String, dynamic> row,
      {ArithmeticOp? operation})
      : date = DateTime.parse(row['finished_at'] as String).toLocal() {
    final result = row['result'] as Map;
    version = result['cutoffVersion'] as String?;
    rationalCourse = RationalCourse.fromPlan(result['rationalCourse']);
    this.operation = operation ??
        ArithmeticOp.values.firstWhere((op) => op.cutoffVersion == version ||
            op.isRational && version == op.cutoffVersion.replaceFirst('-v0.2', '-v0.1'),
            orElse: () => ArithmeticOp.add);
    grade = (result['targetGrade'] as num?)?.toInt() ?? 4;
    for (final (key, status) in [
      ('strengths', '안정적'),
      ('practice', '연습 중'),
      ('unmeasured', '기록 수집 중'),
    ]) {
      for (final label
          in (result[key] as List? ?? const []).whereType<String>()) {
        skills[label] = status;
      }
    }
    final reviews =
        (result['reviewItems'] as List? ?? const []).whereType<Map>().toList();
    final observations = result['itemOutcomes'];
    if (observations is List) {
      for (final item in observations.whereType<Map>()) {
        _observe(item['expression'], item['outcome']);
      }
      return;
    }
    // In older runs successful expressions were omitted, while late answers
    // could be counted in both 'answered' and 'timeouts'.
    final late = reviews.where((item) => item['reason'] == 'timeout');
    final total = _count(result['answered']) +
        _count(result['skipped']) +
        _count(result['timeouts']) -
        late.where((item) => item['correct'] is bool).length;
    final timely = _count(result['correct']) -
        late.where((item) => item['correct'] == true).length;
    for (final item in reviews) {
      _observe(item['expression'], item['reason']);
    }
    if (total != overall.total || timely != overall.correct) {
      // The complete denominator is known only for the entire run.
      byType.clear();
      overall = (
        correct: timely.clamp(0, total < 0 ? 0 : total),
        total: total < 0 ? 0 : total
      );
    }
  }

  final DateTime date;
  late final String? version;
  late final ArithmeticOp operation;
  late final RationalCourse rationalCourse;
  late final int grade;
  AdditionTally overall = (correct: 0, total: 0);
  final byType = <String, AdditionTally>{};
  final skills = <String, String>{};
  final examples = <String, TrainingCalculation>{};
  static int _count(Object? value) =>
      value is num && value > 0 ? value.toInt() : 0;

  void _observe(Object? expression, Object? outcome) {
    if (!const {'correct', 'wrong', 'timeout', 'skip'}.contains(outcome)) {
      return;
    }
    final success = outcome == 'correct' ? 1 : 0;
    overall = (correct: overall.correct + success, total: overall.total + 1);
    if (expression is! String) return;
    final item = parseTrainingCalculation(operation, expression);
    if (item == null) return;
    final type = additionProfileType(item);
    final prior = byType[type] ?? (correct: 0, total: 0);
    byType[type] = (correct: prior.correct + success, total: prior.total + 1);
    if (!examples.containsKey(type) || success == 0) examples[type] = item;
  }
}

String additionProfileType(TrainingCalculation item) {
  if (item is RationalCalculation) return item.skillId;
  if (item is SignedCalculation) {
    return '${item.operands.map((n) => digitCount(n.abs())).join('x')}:${item.skillId}';
  }
  final shape = item.operands.map((n) => n.toString().length);
  if (item is ProductCalculation) {
    return '${shape.join('x')}:${item.skillId}:${item.needsRemainder}';
  }
  return item is SubtractionCalculation
      ? '${shape.join('-')}:${item.skill.id}'
      : shape.join('+');
}

String additionProfileTypeLabel(TrainingCalculation item) {
  if (item is SkillCalculation) return item.skillLabel;
  if (item is ProductCalculation) return item.skillLabel;
  if (item is SubtractionCalculation) return item.skill.label;
  final digits = item.operands.map((n) => n.toString().length).toSet();
  const names = {1: '한', 2: '두', 3: '세', 4: '네'};
  final arity = item.operands.length;
  final count = names[arity] ?? '$arity';
  if (digits.length == 1) {
    return '${names[digits.first] ?? digits.first} 자리 수 $count 개 더하기';
  }
  return '$count 수의 덧셈';
}

class AdditionProfile {
  AdditionProfile(this.runs,
      {bool subtraction = false, ArithmeticOp? operation})
      : operation =
            operation ?? (subtraction ? ArithmeticOp.sub : ArithmeticOp.add) {
    if (runs.isEmpty) return;
    final latest = runs.first;
    // Prefer a frequently missed shape. On ties, use the more observed shape.
    for (final entry in latest.byType.entries) {
      final best = latest.byType[focusType];
      final misses = entry.value.total - entry.value.correct;
      if (best == null ||
          misses > best.total - best.correct ||
          (misses == best.total - best.correct &&
              entry.value.total > best.total)) {
        focusType = entry.key;
      }
    }
    example = latest.examples[focusType] ?? latest.examples.values.firstOrNull;
    for (final run in runs) {
      if (run.version != latest.version || run.grade != latest.grade ||
          run.rationalCourse != latest.rationalCourse) {
        continue;
      }
      for (final entry in run.skills.entries) {
        skills.putIfAbsent(entry.key, () => entry.value);
      }
      // Older runs sometimes have only an overall denominator. Keep their
      // summary without inferring progress across different question mixes.
      if (focusType == null && !identical(run, latest)) continue;
      final tally = focusType == null ? run.overall : run.byType[focusType];
      if (tally != null && tally.total > 0 && history.length < 4) {
        history.add((date: run.date, tally: tally));
      }
    }
  }
  final List<AdditionProfileRun> runs;
  String? focusType;
  final ArithmeticOp operation;
  TrainingCalculation? example;
  String get operationLabel => operation.naturalLabel;
  final history = <({DateTime date, AdditionTally tally})>[];
  final skills = <String, String>{};
  String get historyLabel => focusType != null && example != null
      ? additionProfileTypeLabel(example!)
      : operationLabel;
  String get summaryLabel {
    if (focusType == null) return operationLabel;
    if (operation != ArithmeticOp.add) return historyLabel;
    return switch (example?.operands.length) {
      2 => '두 수 덧셈',
      3 => '세 수 덧셈',
      4 => '네 수 덧셈',
      _ => historyLabel,
    };
  }

  AdditionTally? get latest => runs.isEmpty
      ? null
      : focusType == null
          ? runs.first.overall
          : runs.first.byType[focusType];
}
