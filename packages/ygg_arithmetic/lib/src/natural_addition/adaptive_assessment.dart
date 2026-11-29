import 'dart:math' as math;

import '../scoring.dart';
import 'addition_training.dart';
import 'skill_catalog.dart';

/// 적응형 평가의 운영 가설. 화면 상수가 아니라 이 값이 기준이다.
class AssessmentPolicy {
  const AssessmentPolicy({
    this.purposeWeights = const [50, 20, 20, 10],
    this.priorityWeakness = 0.45,
    this.priorityUncertainty = 0.25,
    this.priorityReview = 0.20,
    this.priorityCoverage = 0.10,
    this.halfLifeDays = 60,
    this.windowDays = 180,
    this.windowCount = 100,
    this.reviewDevelopingDays = 14,
    this.reviewMasteredDays = 30,
    this.minAttempts = 10,
    this.minUnique = 8,
    this.minTimedCorrect = 5,
    this.weakAccuracy = 90,
    this.weakSpeed = 75,
    this.masteryAccuracy = 98,
    this.masterySpeed = 90,
    this.masteryAttempts = 100,
    this.masteryDays = 3,
    this.masteryUnique = 30,
    this.extraRate = 0.20,
    this.fluencyWeight = 1,
    this.candidateTries = 24,
  });

  final List<int> purposeWeights;
  final double priorityWeakness;
  final double priorityUncertainty;
  final double priorityReview;
  final double priorityCoverage;
  final int halfLifeDays;
  final int windowDays;
  final int windowCount;
  final int reviewDevelopingDays;
  final int reviewMasteredDays;
  final int minAttempts;
  final int minUnique;
  final int minTimedCorrect;
  final double weakAccuracy;
  final double weakSpeed;
  final double masteryAccuracy;
  final double masterySpeed;
  final int masteryAttempts;
  final int masteryDays;
  final int masteryUnique;
  final double extraRate;
  final double fluencyWeight;
  final int candidateTries;

  static const initial = AssessmentPolicy();
}

const assessmentPurposes = ['WEAK', 'REVIEW', 'EXPLORE', 'CONFIRM'];

class SkillObservation {
  const SkillObservation({
    required this.expression,
    required this.atUtc,
    required this.correct,
    required this.timeEligible,
    this.elapsedMs,
    this.standardMs,
  });

  final String expression;
  final DateTime atUtc;
  final bool correct;
  final bool timeEligible;
  final int? elapsedMs;
  final int? standardMs;
}

class SkillEstimate {
  const SkillEstimate({
    required this.skillId,
    required this.accuracy,
    required this.efficiency,
    required this.speed,
    required this.fluency,
    required this.status,
    required this.reviewDue,
    required this.directCount,
    required this.uniqueExpressions,
    required this.timedCorrect,
    required this.distinctDays,
    required this.internalProbability,
    required this.note,
    required this.lastAtUtc,
  });

  final String skillId;
  final double? accuracy;
  final double? efficiency;
  final double? speed;
  final double? fluency;
  final String status;
  final bool reviewDue;
  final int directCount;
  final int uniqueExpressions;
  final int timedCorrect;
  final int distinctDays;
  final double? internalProbability;
  final String note;
  final DateTime? lastAtUtc;
}

class SkillEstimateInput {
  const SkillEstimateInput({
    required this.skillId,
    required this.observations,
    required this.nowUtc,
    this.policy = AssessmentPolicy.initial,
  });

  final String skillId;
  final List<SkillObservation> observations;
  final DateTime nowUtc;
  final AssessmentPolicy policy;
}

SkillEstimate estimateSkill(SkillEstimateInput input) {
  final policy = input.policy;
  final kept = _estimateRows(input.observations, input.nowUtc, policy);
  if (kept.isEmpty) {
    return SkillEstimate(
      skillId: input.skillId,
      accuracy: null,
      efficiency: null,
      speed: null,
      fluency: null,
      status: 'unmeasured',
      reviewDue: false,
      directCount: 0,
      uniqueExpressions: 0,
      timedCorrect: 0,
      distinctDays: 0,
      internalProbability: null,
      note: '직접 관측이 없습니다.',
      lastAtUtc: null,
    );
  }
  var weightSum = 0.0;
  var correctWeight = 0.0;
  final ratios = <(double, double)>[];
  final days = <DateTime>{};
  final expressions = <String>{};
  var timed = 0;
  DateTime? last;
  for (final row in kept) {
    final age = input.nowUtc.difference(row.atUtc).inMinutes / (60 * 24);
    final weight = math.pow(2, -age / policy.halfLifeDays).toDouble();
    weightSum += weight;
    if (row.correct) correctWeight += weight;
    days.add(seoulDay(row.atUtc));
    expressions.add(_estimateKey(row.expression));
    if (last == null || row.atUtc.isAfter(last)) last = row.atUtc;
    final elapsed = row.elapsedMs;
    final standard = row.standardMs;
    if (row.correct && row.timeEligible && elapsed != null && standard != null && elapsed > 0 && standard > 0) {
      timed += 1;
      ratios.add((standard / elapsed, weight));
    }
  }
  final accuracy = weightSum == 0 ? null : 100 * correctWeight / weightSum;
  final efficiency = ratios.isEmpty ? null : 100 * _weightedMedian(ratios);
  final speed = cappedSpeed(efficiency);
  final fluency = fluencyScore(
    speed: speed,
    accuracy: accuracy,
    accuracyEligibleCount: kept.length,
    wSpeed: 1,
    wAccuracy: policy.fluencyWeight,
  );
  final internal = weightSum == 0 ? null : (1 + correctWeight) / (2 + weightSum);
  final enoughAccuracy = kept.length >= policy.minAttempts && expressions.length >= policy.minUnique;
  final speedReady = timed >= policy.minTimedCorrect;
  final mastered = enoughAccuracy &&
      speedReady &&
      accuracy != null &&
      speed != null &&
      accuracy >= policy.masteryAccuracy &&
      speed >= policy.masterySpeed &&
      kept.length >= policy.masteryAttempts &&
      days.length >= policy.masteryDays &&
      expressions.length >= policy.masteryUnique;
  final strong = enoughAccuracy && speedReady && accuracy != null && speed != null && accuracy >= policy.masteryAccuracy && speed >= policy.masterySpeed;
  final weakNumbers = enoughAccuracy && accuracy != null && (accuracy < policy.weakAccuracy || (speed != null && speed < policy.weakSpeed));
  final weakConfirmed = weakNumbers && days.length >= 2;
  final status = !enoughAccuracy
      ? 'insufficient'
      : mastered
          ? 'mastered_in_scope'
          : strong
              ? 'provisionally_strong'
              : weakConfirmed
                  ? 'weak_candidate'
                  : 'developing';
  final note = !enoughAccuracy
      ? '표본이 적어 잠정입니다.'
      : !speedReady
          ? '정확도는 표시할 수 있고, 속도는 아직 확정하지 않습니다.'
          : weakNumbers && !weakConfirmed
              ? '추가 확인이 필요합니다.'
              : '';
  final gap = last == null ? 0 : input.nowUtc.difference(last).inDays;
  final reviewDays = status == 'mastered_in_scope' || status == 'provisionally_strong' ? policy.reviewMasteredDays : policy.reviewDevelopingDays;
  return SkillEstimate(
    skillId: input.skillId,
    accuracy: accuracy,
    efficiency: efficiency,
    speed: speed,
    fluency: fluency,
    status: status,
    reviewDue: status != 'unmeasured' && gap >= reviewDays,
    directCount: kept.length,
    uniqueExpressions: expressions.length,
    timedCorrect: timed,
    distinctDays: days.length,
    internalProbability: internal,
    note: note,
    lastAtUtc: last,
  );
}

List<SkillObservation> _estimateRows(List<SkillObservation> rows, DateTime now, AssessmentPolicy policy) {
  final start = now.subtract(Duration(days: policy.windowDays));
  final recent = rows.where((row) => !row.atUtc.isBefore(start)).toList()..sort((a, b) => a.atUtc.compareTo(b.atUtc));
  final byDay = <String, SkillObservation>{};
  for (final row in recent) {
    final day = seoulDay(row.atUtc).toIso8601String();
    byDay['${_estimateKey(row.expression)}|$day'] = row;
  }
  final deduped = byDay.values.toList()..sort((a, b) => a.atUtc.compareTo(b.atUtc));
  if (deduped.length <= policy.windowCount) return deduped;
  return deduped.sublist(deduped.length - policy.windowCount);
}

String _estimateKey(String expression) {
  final parts = expression.split('+');
  if (parts.length != 2) return expression;
  final left = BigInt.tryParse(parts[0]);
  final right = BigInt.tryParse(parts[1]);
  if (left == null || right == null) return expression;
  return left <= right ? '$left+$right' : '$right+$left';
}

double _weightedMedian(List<(double, double)> rows) {
  final sorted = [...rows]..sort((a, b) => a.$1.compareTo(b.$1));
  final total = sorted.fold<double>(0, (sum, row) => sum + row.$2);
  var cursor = 0.0;
  for (final row in sorted) {
    cursor += row.$2;
    if (cursor >= total / 2) return row.$1;
  }
  return sorted.last.$1;
}

class AdaptiveScope {
  const AdaptiveScope({
    required this.minArity,
    required this.maxArity,
    required this.minDigits,
    required this.maxDigits,
    required this.carry,
    required this.bands,
    this.allowExtra = false,
    this.extraRate = 0.2,
  });

  final int minArity;
  final int maxArity;
  final int minDigits;
  final int maxDigits;
  final CarryFilter carry;
  final List<bool> bands;
  final bool allowExtra;
  final double extraRate;
}

class NextItemDecision {
  const NextItemDecision({
    required this.item,
    required this.primarySkillId,
    required this.purpose,
    required this.scope,
    required this.reason,
  });

  final TrainingItem? item;
  final String primarySkillId;
  final String purpose;
  final String scope;
  final String reason;
}

class AdaptiveCursor {
  const AdaptiveCursor({
    required this.scope,
    required this.estimates,
    required this.presented,
    required this.purposeCounts,
    required this.seed,
    required this.step,
    this.policy = AssessmentPolicy.initial,
  });

  final AdaptiveScope scope;
  final Map<String, SkillEstimate> estimates;
  final Set<String> presented;
  final List<int> purposeCounts;
  final int seed;
  final int step;
  final AssessmentPolicy policy;
}

NextItemDecision chooseNextAdditionItem(AdaptiveCursor cursor) {
  final presented = cursor.presented.length;
  final extraCap = cursor.scope.allowExtra ? (cursor.scope.extraRate * (presented + 1)).floor() : 0;
  final extraSoFar = 0;
  final scopeName = 'main';
  if (!cursor.scope.allowExtra && extraCap != 0) {
    return const NextItemDecision(item: null, primarySkillId: '', purpose: '', scope: 'main', reason: '범위 밖 출제는 꺼져 있습니다.');
  }
  final purpose = _purpose(cursor, extraSoFar, extraCap);
  final skill = _skill(cursor, purpose);
  if (skill == null) {
    return NextItemDecision(item: null, primarySkillId: '', purpose: purpose, scope: scopeName, reason: '이 범위에서 고를 수 있는 능력이 없습니다.');
  }
  final digits = _digitsFor(skill, cursor.scope, cursor.seed + cursor.step);
  if (digits == null) {
    return NextItemDecision(item: null, primarySkillId: skill, purpose: purpose, scope: scopeName, reason: '교사 범위 안에 이 능력의 자릿수가 없습니다.');
  }
  final carry = _carryFor(skill, cursor.scope);
  if (carry == null) {
    return NextItemDecision(item: null, primarySkillId: skill, purpose: purpose, scope: scopeName, reason: '교사 범위의 받아올림 조건과 맞지 않습니다.');
  }
  for (var band = 0; band < 5; band++) {
    if (!cursor.scope.bands[band]) continue;
    final bands = [for (var i = 0; i < 5; i++) i == band];
    for (var attempt = 0; attempt < cursor.policy.candidateTries; attempt++) {
      final generated = generateAdditionSet(TrainingRequest(
        digits: digits,
        carry: carry,
        count: 1,
        bands: bands,
        weights: const [1, 1, 1, 1, 1],
        seed: cursor.seed + cursor.step * 100 + band * 17 + attempt,
      ));
      for (final item in generated.items) {
        if (cursor.presented.contains(item.expr) || cursor.presented.contains(_estimateKey(item.expr))) continue;
        final parsed = parseAdditionList(item.expr);
        if (parsed == null) continue;
        final direct = matchAdditionSkills(parsed).where((hit) => hit.direct).map((hit) => hit.skillId).toSet();
        if (!direct.contains(skill)) continue;
        return NextItemDecision(
          item: item,
          primarySkillId: skill,
          purpose: purpose,
          scope: scopeName,
          reason: '$purpose 목적의 $skill 능력을 범위 안에서 확인합니다.',
        );
      }
    }
  }
  return NextItemDecision(item: null, primarySkillId: skill, purpose: purpose, scope: scopeName, reason: '조건에 맞는 새 식을 찾지 못했습니다.');
}

String _purpose(AdaptiveCursor cursor, int extraSoFar, int extraCap) {
  final weights = cursor.policy.purposeWeights;
  final active = <int>[];
  var sum = 0;
  for (var i = 0; i < weights.length; i++) {
    if (weights[i] > 0 && _skillsForPurpose(cursor, assessmentPurposes[i]).isNotEmpty) {
      active.add(i);
      sum += weights[i];
    }
  }
  if (active.isEmpty || sum == 0) return 'EXPLORE';
  final presented = cursor.presented.length;
  var best = active.first;
  var bestDeficit = -1e9;
  for (final index in active) {
    final deficit = weights[index] / sum * (presented + 1) - cursor.purposeCounts[index];
    if (deficit > bestDeficit) {
      bestDeficit = deficit;
      best = index;
    }
  }
  if (extraSoFar > extraCap) return assessmentPurposes[best];
  return assessmentPurposes[best];
}

List<String> _skillsForPurpose(AdaptiveCursor cursor, String purpose) {
  final feasible = additionSkills.map((skill) => skill.id).where((id) => _digitsFor(id, cursor.scope, 1) != null && _carryFor(id, cursor.scope) != null);
  return [
    for (final id in feasible)
      // The assessment generator uses positive operands.
      if (id != 'addition.zero_operand' && _purposeOf(cursor.estimates[id], purpose)) id,
  ];
}

bool _purposeOf(SkillEstimate? estimate, String purpose) {
  final status = estimate?.status ?? 'unmeasured';
  return switch (purpose) {
    'WEAK' => status == 'weak_candidate',
    'REVIEW' => estimate?.reviewDue == true,
    'CONFIRM' => status == 'provisionally_strong' || status == 'mastered_in_scope',
    _ => status == 'unmeasured' || status == 'insufficient' || status == 'developing',
  };
}

String? _skill(AdaptiveCursor cursor, String purpose) {
  final ids = _skillsForPurpose(cursor, purpose);
  if (ids.isEmpty) {
    final fallback = _skillsForPurpose(cursor, 'EXPLORE');
    if (fallback.isEmpty) return null;
    return fallback[(cursor.seed + cursor.step) % fallback.length];
  }
  ids.sort((a, b) => _priority(cursor, b).compareTo(_priority(cursor, a)));
  final top = _priority(cursor, ids.first);
  final tied = ids.where((id) => (_priority(cursor, id) - top).abs() < 0.0001).toList();
  return tied[(cursor.seed + cursor.step) % tied.length];
}

double _priority(AdaptiveCursor cursor, String skillId) {
  final estimate = cursor.estimates[skillId];
  final policy = cursor.policy;
  final weakness = estimate == null || estimate.fluency == null || estimate.status == 'unmeasured' || estimate.status == 'insufficient' ? 0.5 : 1 - estimate.fluency! / 100;
  final unique = estimate?.uniqueExpressions ?? 0;
  final uncertainty = math.max(0, 1 - math.min(unique / 20, 1)).toDouble();
  final review = estimate?.reviewDue == true ? 1.0 : 0.0;
  final coverage = 1.0;
  return policy.priorityWeakness * weakness + policy.priorityUncertainty * uncertainty + policy.priorityReview * review + policy.priorityCoverage * coverage;
}

List<int>? _digitsFor(String skillId, AdaptiveScope scope, int seed) {
  if (skillId == 'addition.multi_operand') {
    if (scope.maxArity < 3 || scope.minArity > 5) return null;
    final arity = scope.minArity < 3 ? 3 : scope.minArity;
    if (arity > scope.maxArity) return null;
    final digit = _pickDigit(scope, seed, const [1, 2, 3]);
    if (digit == null) return null;
    return List<int>.filled(arity, digit);
  }
  if (scope.minArity > 2 || scope.maxArity < 2) return null;
  final options = switch (skillId) {
    'addition.basic.no_carry' || 'addition.basic.carry' || 'addition.zero_operand' => const [
        [1, 1],
      ],
    'addition.place.two.no_carry' || 'addition.carry.single' || 'addition.pattern.tie' => const [
        [2, 2],
        [2, 1],
      ],
    'addition.place.multi.no_carry' || 'addition.carry.chain' || 'addition.carry.multiple_independent' || 'addition.pattern.near_round' || 'addition.pattern.complement' => const [
        [3, 3],
        [3, 2],
        [3, 1],
      ],
    _ => const [
        [1, 1],
      ],
  };
  final allowed = [
    for (final pair in options)
      if (pair.every((digit) => digit >= scope.minDigits && digit <= scope.maxDigits)) pair,
  ];
  if (allowed.isEmpty) return null;
  return allowed[seed.abs() % allowed.length];
}

int? _pickDigit(AdaptiveScope scope, int seed, List<int> options) {
  final allowed = options.where((digit) => digit >= scope.minDigits && digit <= scope.maxDigits).toList();
  if (allowed.isEmpty) return null;
  return allowed[seed.abs() % allowed.length];
}

CarryFilter? _carryFor(String skillId, AdaptiveScope scope) {
  final wants = switch (skillId) {
    'addition.basic.no_carry' || 'addition.place.two.no_carry' || 'addition.place.multi.no_carry' || 'addition.zero_operand' => CarryFilter.none,
    'addition.basic.carry' || 'addition.carry.single' || 'addition.carry.chain' || 'addition.carry.multiple_independent' => CarryFilter.some,
    _ => CarryFilter.mixed,
  };
  if (scope.carry == CarryFilter.mixed || scope.carry == wants) return wants;
  if (wants == CarryFilter.mixed) return scope.carry;
  return null;
}
