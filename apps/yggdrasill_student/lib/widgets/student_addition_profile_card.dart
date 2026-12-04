import 'dart:math' as math;
import 'package:ygg_arithmetic/ygg_arithmetic.dart'
    show ArithmeticOp, TrainingOperation, arithmeticLatex;

import 'package:flutter/material.dart';

import '../screens/addition_profile_practice.dart';
import '../services/addition_profile.dart';
import 'addition_training_cover.dart';
import 'math_latex_view.dart';
import 'student_attendance_score_card.dart';

class StudentAdditionProfileCard extends StatefulWidget {
  const StudentAdditionProfileCard(
      {super.key,
      required this.profile,
      required this.failed,
      required this.onRetry,
      this.targetGrade,
      this.operation = ArithmeticOp.add,
      this.onSelectOperation});
  final AdditionProfile? profile;
  final ArithmeticOp operation;
  final ValueChanged<ArithmeticOp>? onSelectOperation;
  final bool failed;
  final VoidCallback onRetry;
  final int? targetGrade;
  @override
  State<StudentAdditionProfileCard> createState() =>
      _StudentAdditionProfileCardState();
}

class _StudentAdditionProfileCardState
    extends State<StudentAdditionProfileCard> {
  bool _expanded = false;
  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final tally = profile?.latest;
    final hasScore = tally != null && tally.total > 0;
    final percent = hasScore ? 100 * tally.correct / tally.total : null;
    final subtitle = widget.failed
        ? '연산 기록을 불러오지 못했어요.'
        : profile == null
            ? '연산 기록을 불러오는 중…'
            : profile.runs.isEmpty
                ? '첫 연산 테스트를 마치면 기록이 쌓여요.'
                : hasScore
                    ? '${profile.summaryLabel} · ${tally.total}문제 중 ${tally.correct}문제 시간 내 정답'
                    : '이번 응시에는 판정할 수 있는 문항이 없어요.';
    return StudentAttendanceScoreCard(
      title: '나의 연산',
      unit: '%',
      score100: percent,
      valueLabel: percent?.round().toString(),
      subtitle: subtitle,
      expanded: _expanded,
      onTap: () => setState(() => _expanded = !_expanded),
      detail: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 16, 16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Divider(height: 1, thickness: 0.5),
            if (widget.onSelectOperation != null)
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Wrap(spacing: 8, children: [
                    for (final op in ArithmeticOp.values)
                      ChoiceChip(
                          label: Text(op.shortLabel),
                          selected: widget.operation == op,
                          onSelected: (_) => widget.onSelectOperation!(op)),
                  ])),
            if (widget.failed)
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                      onPressed: widget.onRetry, child: const Text('다시 불러오기'))),
            if (profile != null && profile.runs.isNotEmpty)
              _AdditionReport(profile: profile, targetGrade: widget.targetGrade)
            else if (!widget.failed)
              Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(profile == null
                      ? '잠시만 기다려 주세요.'
                      : '테스트 후 이곳에서 최근 기록과 다음 연습을 확인할 수 있어요.')),
          ])),
    );
  }
}

class _AdditionReport extends StatelessWidget {
  const _AdditionReport({required this.profile, required this.targetGrade});
  final AdditionProfile profile;
  final int? targetGrade;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final secondary = ink.withValues(alpha: 0.65);
    final heading = theme.textTheme.titleMedium?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        height: 1.35,
        letterSpacing: -0.35);
    final label = theme.textTheme.bodySmall
        ?.copyWith(fontSize: 13, color: secondary, height: 1.4);
    final performance = profile.latest;
    final strong =
        profile.skills.entries.where((e) => e.value == '안정적').firstOrNull?.key;
    final title = strong != null
        ? '$strong 유형은 안정적이에요.'
        : performance == null || performance.total == 0
            ? '기록을 모으고 있어요.'
            : performance.correct == 0
                ? '시간 제한 없이 먼저 풀어봐요.'
                : performance.correct == performance.total
                    ? '모두 시간 안에 맞혔어요.'
                    : '시간 안에 맞힌 문제를 확인해 보세요.';
    final trend = _trend();
    final example = profile.example;
    final history =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${profile.historyLabel} · 최근 ${profile.history.length}회',
          style: label),
      const SizedBox(height: 4),
      Text('시간 안에 맞힌 문제', style: heading),
      const SizedBox(height: 8),
      for (final row in profile.history.reversed)
        _HistoryRow(date: row.date, tally: row.tally),
    ]);
    final practice = example == null
        ? null
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('다음 연습', style: label),
            const SizedBox(height: 4),
            Text(additionProfileTypeLabel(example), style: heading),
            const SizedBox(height: 8),
            SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: MathLatexView(
                    latex: arithmeticLatex(example.display),
                    fontSize: 26,
                    color: ink)),
            const SizedBox(height: 4),
            Text(
                '이 식의 목표 시간 ${_seconds(example.cutoffMs(targetGrade: targetGrade))}초',
                style: label),
            const SizedBox(height: 4),
            TextButton(
                style: TextButton.styleFrom(
                    foregroundColor: theme.brightness == Brightness.dark
                        ? const Color(0xFF78B7FF)
                        : const Color(0xFF006BCC),
                    padding:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                    minimumSize: const Size(0, 44),
                    alignment: Alignment.centerLeft),
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => AdditionProfilePractice(
                            operation: profile.operation,
                            course: profile.runs.first.rationalCourse,
                            expression: example.display))),
                child: const Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 5,
                    children: [
                      Text('이 유형 3문제 연습'),
                      Icon(Icons.chevron_right_rounded, size: 18)
                    ])),
          ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  letterSpacing: -0.5)),
          const SizedBox(height: 4),
          Text(trend,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: secondary, height: 1.45)),
        ])),
        const SizedBox(width: 16),
        ExcludeSemantics(
            child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(
                    dimension: 46,
                    child:
                        AdditionTrainingCover(operation: profile.operation)))),
      ]),
      if (profile.history.isNotEmpty || practice != null) ...[
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, box) {
          if (practice == null) return history;
          if (profile.history.isEmpty) return practice;
          if (box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 505) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [history, const SizedBox(height: 16), practice]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: history),
            const SizedBox(width: 24),
            ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .44),
                child: practice),
          ]);
        }),
      ],
      const SizedBox(height: 12),
      const Divider(height: 1, thickness: 0.5),
      const SizedBox(height: 12),
      Text('유형별 현황', style: heading),
      const SizedBox(height: 4),
      if (profile.skills.isEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('채점된 답이 더 쌓이면 유형별 강점과 연습할 부분이 보여요.', style: label)),
      for (final entry in profile.skills.entries)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(child: Text(entry.key)),
              const SizedBox(width: 16),
              Text(entry.value, style: label)
            ])),
    ]);
  }

  String _trend() {
    final history = profile.history;
    if (profile.latest?.total == 0) return '다음 테스트에서 다시 확인할 수 있어요.';
    if (profile.focusType == null) {
      return '이번 응시의 전체 기록이에요. 유형별 변화는 새 테스트부터 확인할 수 있어요.';
    }
    if (history.length < 2) return '같은 조건의 기록이 쌓이면 지난번과 비교할 수 있어요.';
    final a = history[0].tally, b = history[1].tally;
    if (a.total == b.total && a.correct > b.correct) {
      return '지난번보다 ${a.correct - b.correct}문제 더 시간 안에 맞혔어요.';
    }
    final delta =
        (100 * a.correct / a.total - 100 * b.correct / b.total).round();
    if (delta > 0) return '지난번보다 시간 내 정답 비율이 $delta%p 올랐어요.';
    return '지난번에는 ${b.total}문제 중 ${b.correct}문제를 시간 안에 맞혔어요.';
  }

  static String _seconds(int ms) =>
      (ms / 1000).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.date, required this.tally});
  final DateTime date;
  final AdditionTally tally;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), fg = theme.colorScheme.onSurface;
    final muted = fg.withValues(alpha: .64);
    final style = theme.textTheme.bodySmall?.copyWith(
        fontSize: 13,
        color: muted,
        fontFeatures: const [FontFeature.tabularFigures()]);
    return Semantics(
        label:
            '${date.month}월 ${date.day}일, ${tally.total}문제 중 ${tally.correct}문제 시간 내 정답',
        child: ExcludeSemantics(
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Text(
                      '${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}',
                      style: style),
                  const SizedBox(width: 9),
                  Expanded(child: LayoutBuilder(builder: (context, box) {
                    final track = theme.brightness == Brightness.dark
                        ? Colors.white12
                        : const Color(0xFFE5E5EA);
                    final fill = theme.brightness == Brightness.dark
                        ? Colors.white70
                        : const Color(0xFF3A3A3C);
                    if (tally.total > math.min(14, box.maxWidth ~/ 7)) {
                      return ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                              minHeight: 8,
                              value: tally.correct / tally.total,
                              backgroundColor: track,
                              color: fill));
                    }
                    return Row(children: [
                      for (var i = 0; i < tally.total; i++) ...[
                        if (i > 0) const SizedBox(width: 3),
                        Expanded(
                            child: Container(
                                height: 8,
                                decoration: BoxDecoration(
                                    color: i < tally.correct ? fill : track,
                                    borderRadius: BorderRadius.circular(2)))),
                      ]
                    ]);
                  })),
                  const SizedBox(width: 8),
                  Text('${tally.correct}/${tally.total}', style: style),
                ]))));
  }
}
