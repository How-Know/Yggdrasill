import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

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
      this.targetGrade});
  final AdditionProfile? profile;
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
                    ? '${profile.summaryLabel} · 시간 내 정답 ${tally.correct}/${tally.total}'
                    : '이번 응시에는 판정할 수 있는 문항이 없어요.';
    return StudentAttendanceScoreCard(
      title: '나의 연산',
      unit: '%',
      score100: percent,
      subtitle: subtitle,
      expanded: _expanded,
      onTap: () => setState(() => _expanded = !_expanded),
      detail: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Divider(height: 1, thickness: 0.5),
            if (widget.failed)
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                      onPressed: widget.onRetry, child: const Text('다시 불러오기'))),
            if (profile != null && profile.runs.isNotEmpty)
              _AdditionReport(profile: profile, targetGrade: widget.targetGrade)
            else if (!widget.failed)
              Padding(
                  padding: const EdgeInsets.only(top: 20),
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
    final secondary = ink.withValues(alpha: .64);
    final label = theme.textTheme.bodySmall!
        .copyWith(fontSize: 14, height: 1.35, color: secondary);
    final heading = theme.textTheme.titleMedium!.copyWith(
        fontSize: 18,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: -.3);
    final history = profile.history;
    final example = profile.example;
    final strong =
        profile.skills.entries.where((e) => e.value == '안정적').firstOrNull;
    final compactHistory = history.length <= 2;
    final showHistory = history.isNotEmpty;
    final practice = example == null
        ? null
        : _PracticeRecommendation(example: example, targetGrade: targetGrade);
    final records =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('최근 ${history.length}회 · ${profile.summaryLabel}', style: label),
      const SizedBox(height: 4),
      Text('시간 안에 맞힌 문제', style: heading),
      const SizedBox(height: 10),
      for (final row in history.reversed)
        _HistoryRow(date: row.date, tally: row.tally),
      if (history.length >= 2 &&
          history[0].tally.total == history[1].tally.total &&
          history[0].tally.correct > history[1].tally.correct)
        Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
                '지난번보다 ${history[0].tally.correct - history[1].tally.correct}문제 더 맞혔어요.',
                style: label)),
    ]);
    final skills = profile.skills.isEmpty
        ? null
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('유형별 현황', style: heading),
            const SizedBox(height: 6),
            for (final status in ['안정적', '연습 중', '기록 수집 중'])
              if (profile.skills.containsValue(status))
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                              width: MediaQuery.textScalerOf(context).scale(84),
                              child: Text(status, style: label)),
                          Expanded(
                              child: Text(
                                  profile.skills.entries
                                      .where((e) => e.value == status)
                                      .map((e) => e.key)
                                      .join(' · '),
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(height: 1.4))),
                        ])),
          ]);
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
      final panels = <Widget>[];
      if (!compactHistory && practice != null && width >= 690) {
        final threeColumns = skills != null && width >= 960;
        panels.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 11, child: records),
          const SizedBox(width: 28),
          Expanded(flex: 10, child: practice),
          if (threeColumns) ...[
            const SizedBox(width: 28),
            Expanded(flex: 9, child: skills)
          ],
        ]));
        if (skills != null && !threeColumns) panels.add(skills);
      } else {
        if (!compactHistory) panels.add(records);
        if (practice != null) panels.add(practice);
        if (compactHistory && showHistory) {
          panels.add(_RecentCounts(profile: profile));
        }
        if (skills != null) panels.add(skills);
      }
      if (panels.isEmpty) {
        panels.add(Text('채점할 수 있는 답이 쌓이면 최근 기록과 다음 연습을 보여드려요.', style: label));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 16),
        if (strong != null) ...[
          Text('${strong.key} 유형은 안정적이에요.', style: heading),
          const SizedBox(height: 16)
        ],
        for (var i = 0; i < panels.length; i++) ...[
          if (i > 0) ...[
            const SizedBox(height: 14),
            const Divider(height: 1, thickness: .5),
            const SizedBox(height: 12)
          ],
          panels[i],
        ],
      ]);
    });
  }
}

/// One or two observations read more clearly as dates and counts than as bars.
class _RecentCounts extends StatelessWidget {
  const _RecentCounts({required this.profile});
  final AdditionProfile profile;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.textTheme.bodyMedium!
        .copyWith(color: theme.colorScheme.onSurface.withValues(alpha: .62));
    final value = theme.textTheme.bodyMedium!.copyWith(
        fontWeight: FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()]);
    return Wrap(
        spacing: 20,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('최근 시간 내 정답', style: label),
          for (final row in profile.history.reversed)
            Semantics(
                label:
                    '${row.date.month}월 ${row.date.day}일, ${row.tally.total}문제 중 ${row.tally.correct}문제 시간 내 정답',
                child: ExcludeSemantics(
                    child: Text.rich(TextSpan(style: label, children: [
                  TextSpan(text: '${_date(row.date)}  '),
                  TextSpan(
                      text: '${row.tally.correct}/${row.tally.total}',
                      style: value),
                ])))),
        ]);
  }
}

String _date(DateTime date) =>
    '${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}';

class _PracticeRecommendation extends StatelessWidget {
  const _PracticeRecommendation(
      {required this.example, required this.targetGrade});
  final CompositeAddition example;
  final int? targetGrade;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final label = theme.textTheme.bodySmall!.copyWith(
        fontSize: 14, height: 1.35, color: ink.withValues(alpha: .64));
    final seconds = (additionCutoffMs(example, targetGrade: targetGrade) / 1000)
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    final description = Row(children: [
      ExcludeSemantics(
          child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: const SizedBox.square(
                  dimension: 44, child: AdditionTrainingCover()))),
      const SizedBox(width: 12),
      Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('다음 연습', style: label),
        const SizedBox(height: 3),
        Text(additionProfileTypeLabel(example),
            style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 18,
                height: 1.3,
                fontWeight: FontWeight.w600,
                letterSpacing: -.3)),
      ])),
    ]);
    final equation =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child:
              MathLatexView(latex: example.display, fontSize: 24, color: ink)),
      const SizedBox(height: 3),
      Text('목표 시간 $seconds초', style: label),
    ]);
    final action = TextButton(
      style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          foregroundColor: theme.brightness == Brightness.dark
              ? const Color(0xFF78B7FF)
              : const Color(0xFF006BCC)),
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              AdditionProfilePractice(expression: example.display))),
      child: const Wrap(
          spacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('3문제 연습'),
            Icon(Icons.chevron_right_rounded, size: 18)
          ]),
    );
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
      if (width >= 565) {
        return Row(children: [
          Expanded(flex: 5, child: description),
          const SizedBox(width: 16),
          Expanded(flex: 4, child: equation),
          const SizedBox(width: 12),
          action,
        ]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        description,
        const SizedBox(height: 10),
        if (width >= 270)
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: equation),
            const SizedBox(width: 8),
            action,
          ])
        else ...[equation, action],
      ]);
    });
  }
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
                  Text(_date(date), style: style),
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
                    return Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                            width: math.min(box.maxWidth, tally.total * 25.0),
                            child: Row(children: [
                              for (var i = 0; i < tally.total; i++) ...[
                                if (i > 0) const SizedBox(width: 3),
                                Expanded(
                                    child: Container(
                                        height: 8,
                                        decoration: BoxDecoration(
                                            color: i < tally.correct
                                                ? fill
                                                : track,
                                            borderRadius:
                                                BorderRadius.circular(2)))),
                              ]
                            ])));
                  })),
                  const SizedBox(width: 8),
                  Text('${tally.correct}/${tally.total}', style: style),
                ]))));
  }
}
