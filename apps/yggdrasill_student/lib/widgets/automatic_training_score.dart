import 'package:flutter/material.dart';

import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

import '../services/addition_profile.dart';
import '../services/automatic_training_store.dart';
import 'training_report_section.dart';
import 'student_score_card_surface.dart';
import 'arithmetic_operation_board.dart';

class _SkillResult {
  _SkillResult(this.operation, this.label);
  final ArithmeticOp operation;
  final String label;
  int onTime = 0, slow = 0, untimedCorrect = 0, wrong = 0, skipped = 0;
  int measuredMs = 0, goalMs = 0;
  int get timed => onTime + slow;
  int get observed => onTime + slow + wrong + skipped;
  int get correct => onTime + slow + untimedCorrect;
  int get answered => correct + wrong;
  // Untimed correct answers have known accuracy but cannot decide pace.
  bool get strong => 2 * onTime > observed + untimedCorrect;
  bool get weak => 2 * (slow + wrong + skipped) >= observed + untimedCorrect;

  String get reason {
    if (skipped > 0 && skipped > wrong && skipped > slow) return '건너뛴 풀이 확인';
    if (wrong > 0 && measuredMs > goalMs) return '정확도·속도 부족';
    if (wrong > 0) return '정확도 부족';
    return measuredMs > goalMs ? '속도 부족' : '목표 시간 초과';
  }

  // Ratio of speeds over the same correct items = goal time / actual time.
  List<(String, String)> get deficits => [
        if (wrong > 0) ('정확도', '−${_gap(100 * wrong / answered)}%p'),
        if (measuredMs > goalMs)
          ('속도', '−${_gap(100 * (measuredMs - goalMs) / measuredMs)}%'),
      ];

  static String _gap(double value) {
    if (value < .1) return value.toStringAsPrecision(1);
    return value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  }

  List<String> get details => [
        if (answered > 0)
          '정답률 ${(100 * correct / answered).round()}% ($correct/$answered)',
        if (timed > 0) '측정한 정답 $timed개 중 시간 초과 $slow개',
        if (slow > 0)
          '내 평균 ${(measuredMs / timed / 1000).toStringAsFixed(1)}초 · 목표 평균 ${(goalMs / timed / 1000).toStringAsFixed(1)}초',
        if (untimedCorrect > 0) '시간 미측정 정답 $untimedCorrect개',
        if (skipped > 0) '건너뜀 $skipped개',
      ];
  // One observation can suggest a type. Repeated observations break close ties.
  double get strength => (onTime + 1) / (observed + 2);
  // If two types miss the time target equally often, distinguish a small delay
  // from a repeated error or a substantially slower correct response.
  double get shortfall {
    if (answered == 0) return 0;
    final pace = measuredMs > goalMs ? goalMs / measuredMs : 1.0;
    return 1 - correct / answered * pace;
  }

  String get evidence => [
        if (onTime > 0) '시간 내 정답 $onTime',
        if (slow > 0) '늦은 정답 $slow',
        if (untimedCorrect > 0) '시간 미측정 정답 $untimedCorrect',
        if (wrong > 0) '오답 $wrong',
        if (skipped > 0) '건너뜀 $skipped',
      ].join(' · ');
}

List<_SkillResult> _skills(AutoScoreSnapshot snapshot, int? grade) {
  final groups = <String, _SkillResult>{};
  for (final e in snapshot.evidence) {
    final expression = e.data['expression'];
    if (expression is! String) continue;
    final item = parseTrainingCalculation(e.op, expression);
    if (item == null) continue;
    final duration = e.data['inputMs'];
    final savedGoal = grade == null ? e.data['commonMs'] : e.data['targetMs'];
    final standard = (grade == null || grade == e.data['targetGrade']) &&
            savedGoal is int &&
            savedGoal > 0
        ? savedGoal
        : item.cutoffMs(targetGrade: grade);

    final carry = e.op == ArithmeticOp.add
        ? (item.hasRegrouping ? ' · 받아올림 있음' : ' · 받아올림 없음')
        : '';
    final key = '${e.op.name}/${additionProfileType(item)}$carry';
    final group = groups.putIfAbsent(key,
        () => _SkillResult(e.op, '${additionProfileTypeLabel(item)}$carry'));
    if (e.data['outcome'] == 'unknown') {
      group.skipped++;
    } else if (!e.correct) {
      group.wrong++;
    } else if (e.data['timeValid'] != true ||
        duration is! int ||
        duration <= 0) {
      group.untimedCorrect++;
    } else {
      group.measuredMs += duration;
      group.goalMs += standard;
      if (duration <= standard) {
        group.onTime++;
      } else {
        group.slow++;
      }
    }
  }
  return groups.values.where((group) => group.observed > 0).toList();
}

class AutomaticTrainingScorePanel extends StatelessWidget {
  const AutomaticTrainingScorePanel({super.key, required this.run});
  final AutoTrainingRun run;

  @override
  Widget build(BuildContext context) {
    final all = [...run.previous, ...run.events];
    final method =
        all.lastOrNull?.data['inputMethod'] as String? ?? 'handwriting';
    final now = AutoScoreSnapshot(all, run.day, inputMethod: method);
    final currentKeys = run.events.map((e) => e.key).toSet();
    final measured = <ArithmeticOp>{},
        previous = <ArithmeticOp>{},
        beforeToday = <ArithmeticOp>{};
    for (final e in now.evidence) {
      if (e.data['outcome'] != 'correct' && e.data['outcome'] != 'wrong') {
        continue;
      }
      measured.add(e.op);
      if (!currentKeys.contains(e.key)) previous.add(e.op);
      if (e.day != run.day) beforeToday.add(e.op);
    }
    final score = measured.length == now.requiredCoverage ? now.score() : null;
    final board = ArithmeticOperationBoard(
      key: ValueKey(run.id),
      measured: measured,
      previous: previous,
      total: now.requiredCoverage,
      compact: score != null,
    );
    if (score == null) return board;

    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final caption = text.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final before = beforeToday.length == now.requiredCoverage
        ? AutoScoreSnapshot(all.where((e) => e.day != run.day), run.day,
                inputMethod: method)
            .score()
        : null;
    final speed = score.speed, oldSpeed = before?.speed;
    final total = speed == null ? null : score.accuracy + speed;
    final delta = total == null || before == null || oldSpeed == null
        ? null
        : total - (before.accuracy + oldSpeed);
    final format = MaterialLocalizations.of(context).formatDecimal;
    String pointsChange(int value) =>
        value == 0 ? '±0' : '${value > 0 ? '+' : '−'}${format(value.abs())}';
    String component(String name, int? current, int? prior) {
      if (current == null) return '$name 측정 중';
      final change = prior == null ? '' : ' (${pointsChange(current - prior)})';
      return '$name ${format(current)}점$change';
    }

    final movement = delta == null
        ? (total == null ? '속도 측정 중' : '첫 기준점')
        : delta == 0
            ? '오늘 변동 없음'
            : '오늘 ${delta > 0 ? '+' : '−'}${format(delta.abs())}점';

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            board,
            Text('종합 연산력',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (!score.confirmed && total != null)
              Text('잠정 점수', style: caption),
          ]),
      const SizedBox(height: 8),
      SizedBox(
          width: double.infinity,
          child: Column(children: [
            if (total != null)
              Text('${format(total)}점',
                  key: const ValueKey('score-headline'),
                  style:
                      text.headlineLarge?.copyWith(fontWeight: FontWeight.w700),
                  textAlign: TextAlign.center),
            const SizedBox(height: 4),
            Text(
                [
                  component('정확도', score.accuracy, before?.accuracy),
                  component('속도', speed, oldSpeed)
                ].join('   ·   '),
                textAlign: TextAlign.center,
                style: text.bodyMedium),
            const SizedBox(height: 4),
            Text(movement,
                textAlign: TextAlign.center,
                style: text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: delta != null && delta > 0
                        ? YggGlassTokens.confirmActionColor
                        : colors.onSurfaceVariant)),
          ])),
      const SizedBox(height: 16),
      _GoalIndicator(current: total, grade: run.grade),
      const SizedBox(height: 20),
      _TrainingSkillSections(
          key: ValueKey(run.id),
          grade: run.grade,
          ranked: _skills(now, run.grade)),
    ]);
  }
}

class _TrainingSkillSections extends StatelessWidget {
  const _TrainingSkillSections(
      {super.key, required this.grade, required this.ranked});
  final int? grade;
  final List<_SkillResult> ranked;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    List<_SkillResult> select(bool strong) {
      final list = ranked.where((s) => strong ? s.strong : s.weak).toList();
      list.sort((a, b) {
        final byRate = strong
            ? b.strength.compareTo(a.strength)
            : a.strength.compareTo(b.strength);
        if (byRate != 0) return byRate;
        final byCount = b.observed.compareTo(a.observed);
        if (byCount != 0) return byCount;
        if (!strong) {
          final byGap = b.shortfall.compareTo(a.shortfall);
          if (byGap != 0) return byGap;
        }
        final byOp = a.operation.index.compareTo(b.operation.index);
        return byOp != 0 ? byOp : a.label.compareTo(b.label);
      });
      return list.take(3).toList();
    }

    Widget section(String title, {required bool strong}) {
      final types = select(strong);
      return TrainingReportSection(
          title: title,
          summary: '${types.length}개',
          builder: (context) =>
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (types.isEmpty)
                  Text('아직 확인된 유형이 없어요.',
                      style: text.bodySmall?.copyWith(color: muted)),
                for (final (index, type) in types.indexed) ...[
                  if (index > 0)
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Divider(height: 1)),
                  _SkillRow(type: type, strong: strong),
                ],
                if (types.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                      grade == null
                          ? '최근 28일 독립 풀이 · 공통 훈련 기준'
                          : '최근 28일 독립 풀이 · $grade등급 훈련 기준',
                      style: text.labelSmall?.copyWith(color: muted)),
                ]
              ]));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      section('강한 유형', strong: true),
      section('약한 유형', strong: false),
    ]);
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow({required this.type, required this.strong});
  final _SkillResult type;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final caption =
        text.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final metric = strong
        ? Text(type.evidence,
            style: text.labelMedium?.copyWith(fontWeight: FontWeight.w600))
        : Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
                Text(type.reason,
                    style: text.labelMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                for (final (name, gap) in type.deficits)
                  Text.rich(
                      TextSpan(children: [
                        if (!type.reason.startsWith('$name 부족'))
                          TextSpan(text: '$name '),
                        TextSpan(
                            text: gap,
                            style: TextStyle(
                                color: theme.colorScheme.error,
                                fontWeight: FontWeight.w700)),
                      ]),
                      style: text.labelMedium),
              ]);
    final identity =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(type.operation.naturalLabel,
          style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 3),
      Text(type.label, style: text.bodyMedium),
    ]);
    return LayoutBuilder(builder: (context, c) {
      final wide =
          c.maxWidth >= 480 && MediaQuery.textScalerOf(context).scale(14) <= 20;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: identity),
            const SizedBox(width: 16),
            Flexible(fit: FlexFit.loose, child: metric),
          ])
        else ...[identity, const SizedBox(height: 4), metric],
        if (!strong) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 14, runSpacing: 3, children: [
            for (final detail in type.details) Text(detail, style: caption),
          ])
        ],
      ]);
    });
  }
}

class _GoalIndicator extends StatelessWidget {
  const _GoalIndicator({required this.current, required this.grade});
  final int? current, grade;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final format = MaterialLocalizations.of(context).formatDecimal;
    final hasGrade = grade != null && grade! >= 1 && grade! <= 9;
    final target = autoTrainingGoalScore(hasGrade ? grade : null);
    final score = current;
    final largest = score != null && score > target ? score : target;
    // Round the visible axis up rather than clipping students who pass a goal.
    final upper = (largest ~/ 1000 + 1) * 1000;
    final name = hasGrade ? '$grade등급 훈련 목표' : '공통 훈련 기준';
    final goalLabel = '$name ${format(target)}점';
    final currentLabel = score == null ? '내 점수 측정 중' : '내 점수 ${format(score)}점';
    final basis = hasGrade ? '목표' : '공통 기준';
    final String gap;
    if (score == null) {
      gap = '속도 측정 후 내 위치를 표시해요';
    } else if (score == target) {
      gap = '$basis 도달';
    } else if (score < target) {
      gap = '$basis까지 ${format(target - score)}점';
    } else {
      gap = '$basis보다 ${format(score - target)}점 높아요';
    }
    const accent = YggGlassTokens.confirmActionColor;
    final caption = text.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final reference = !hasGrade
        ? '희망 등급이 확인되면 개인 목표를 표시해요.'
        : grade! > 4
            ? '4~9등급은 같은 공통 훈련 시간을 사용해요.'
            : '기준 문항을 희망 등급의 목표 시간에 모두 맞혔을 때의 점수예요.';
    return Semantics(
        container: true,
        label: '$currentLabel. $goalLabel. $gap. $reference',
        child: ExcludeSemantics(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7),
              child: Align(
                  alignment: Alignment(2 * target / upper - 1, 0),
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: colors.onSurface,
                          borderRadius: BorderRadius.circular(8)),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.flag_rounded,
                                size: 16, color: colors.surface),
                            const SizedBox(width: 6),
                            Flexible(
                                child: Text(goalLabel,
                                    style: text.titleSmall?.copyWith(
                                        color: colors.surface,
                                        fontWeight: FontWeight.w700))),
                          ]))))),
          LayoutBuilder(builder: (context, c) {
            const inset = 7.0;
            final span = (c.maxWidth - 2 * inset).clamp(0.0, double.infinity);
            final targetX = inset + span * target / upper;
            final currentX =
                score == null ? null : inset + span * score / upper;
            final rounded = BorderRadius.circular(99);
            return SizedBox(
                height: 24,
                child: Stack(children: [
                  Positioned(
                      left: inset,
                      right: inset,
                      top: 9,
                      height: 6,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: StudentScoreCardSurface.trackColor(
                                  Theme.of(context)),
                              borderRadius: rounded))),
                  if (currentX != null)
                    Positioned(
                        left: inset,
                        top: 9,
                        width: currentX - inset,
                        height: 6,
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: accent, borderRadius: rounded))),
                  Positioned(
                      key: const ValueKey('training-goal-marker'),
                      left: targetX - 1.5,
                      top: 1,
                      width: 3,
                      height: 22,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              color: colors.onSurface, borderRadius: rounded))),
                  if (currentX != null)
                    Positioned(
                        key: const ValueKey('training-score-marker'),
                        left: currentX - 7,
                        top: 5,
                        width: 14,
                        height: 14,
                        child: DecoratedBox(
                            decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    width: 2, color: colors.surface)))),
                ]));
          }),
          Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.circle, size: 9, color: accent),
                  const SizedBox(width: 6),
                  Flexible(
                      child: Text(currentLabel,
                          style: text.labelLarge
                              ?.copyWith(fontWeight: FontWeight.w600))),
                ]),
                Text(gap,
                    style:
                        text.labelLarge?.copyWith(fontWeight: FontWeight.w600)),
              ]),
          const SizedBox(height: 4),
          Text(reference, style: caption),
        ])));
  }
}
