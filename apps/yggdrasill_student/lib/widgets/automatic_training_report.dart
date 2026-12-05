import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

import '../services/automatic_training_store.dart';
import 'student_back_button.dart';
import 'student_score_card_surface.dart';
import 'automatic_training_score.dart';
import 'training_report_section.dart';

enum _Stage {
  diagnosis('첫 진단', '출발점을 살펴보고 있어요'),
  focus('약점 좁히기', '어느 단계에서 막히는지 살펴봐요'),
  growth('성장', '날짜를 바꿔 다시 풀고 있어요'),
  maintenance('유지', '익숙해진 풀이를 지켜가요');

  const _Stage(this.label, this.title);
  final String label, title;
}

class _Reading {
  _Reading(this.run);
  final AutoTrainingRun run;
  late final history = [...run.previous, ...run.events];
  late final today = history.where((e) => e.day == run.day).toList();
  late final answered =
      today.where((e) => e.data['outcome'] != 'unknown').length;
  late final correct = today.where((e) => e.correct).length;
  late final timed =
      today.where((e) => e.correct && e.data['timeValid'] == true).toList();
  late final onTime = timed.where((e) => !e.slow).length;
  // A session may cover several operations. Interpret only the operation named in the report.
  late final ArithmeticOp? root = () {
    final counts = <ArithmeticOp, int>{};
    for (final e in run.events) {
      counts[e.root] = (counts[e.root] ?? 0) + 1;
    }
    if (counts.isEmpty) return null;
    final largest = counts.values.reduce((a, b) => a > b ? a : b);
    return run.events.lastWhere((e) => counts[e.root] == largest).root;
  }();
  late final topic = run.events.where((e) => e.root == root).toList();
  late final anchors = history
      .where((e) =>
          e.independent &&
          e.op == root &&
          e.data['inputMethod'] == topic.lastOrNull?.data['inputMethod'] &&
          e.data['targetGrade'] == run.grade &&
          e.data['version'] == autoMeasurementVersion)
      .toList();
  late final days = <String, List<TrainingEvidence>>{
    for (final day in anchors.map((e) => e.day).toSet())
      day: anchors.where((e) => e.day == day).toList(),
  };
  late final stage = () {
    if (days.length >= 2) {
      final recent = days.values.toList().reversed.take(2);
      if (recent.every((day) => day.every(
              (e) => e.correct && e.data['timeValid'] == true && !e.slow)) &&
          topic.every((e) => e.correct && !e.slow)) {
        return _Stage.maintenance;
      }
      if (anchors.last.correct) return _Stage.growth;
    }
    if (topic.any((e) =>
        e.intent == TrainingIntent.probe ||
        e.intent == TrainingIntent.fluency ||
        e.intent == TrainingIntent.practice ||
        e.intent == TrainingIntent.transfer)) {
      return _Stage.focus;
    }
    return _Stage.diagnosis;
  }();

  bool get paceOnly =>
      stage == _Stage.focus &&
      topic.any((e) => e.intent == TrainingIntent.fluency) &&
      topic.every((e) => e.correct);
  String get title => paceOnly ? '정확한 풀이에 속도를 더해요' : stage.title;
  String get focusReading {
    if (paceOnly) {
      return '답을 정확하게 구했어요. 속도 연습에서는 익숙한 풀이 순서를 그대로 쓰면서 목표 시간에 가까워지는지 살펴봐요.';
    }
    final focus =
        topic.where((e) => e.intent == TrainingIntent.probe).lastOrNull?.focus;
    return switch (focus) {
      TrainingFocus.sign =>
        '답의 부호를 다시 살펴보는 문제를 풀었어요. 다음 식에서는 먼저 부호를 정한 뒤 수의 크기를 계산해 봐요.',
      TrainingFocus.denominator =>
        '분모를 같게 만드는 단계를 따로 연습했어요. 분모가 달라지면 분자도 같은 비율로 바뀌는지 살펴봐요.',
      TrainingFocus.reciprocal =>
        '나누는 수의 역수를 쓰는 단계를 따로 연습했어요. 새 식에서도 어느 수를 뒤집어야 하는지 먼저 짚어 봐요.',
      TrainingFocus.magnitude =>
        '수의 크기를 계산하는 단계를 따로 풀었어요. 이어지는 식에서도 같은 순서로 계산해 봐요.',
      _ =>
        '${root!.naturalLabel}에서 수를 바꾸거나 계산 단계를 나누어 풀었어요. 새 식에서도 같은 방법을 쓸 수 있는지 확인해 봐요.',
    };
  }

  String get interpretation {
    if (root == null) {
      return '이번에는 제출한 풀이가 없어요. 다음 훈련에서 첫 답을 쓰면 정확도와 풀이 시간을 함께 살펴볼 수 있어요.';
    }
    final name = root!.naturalLabel;
    return switch (stage) {
      _Stage.diagnosis =>
        '$name에서 어떤 식을 혼자 풀 수 있는지 확인하고 있어요. 오늘의 첫 기록은 다음 풀이와 비교할 출발점이에요.',
      _Stage.focus => focusReading,
      _Stage.growth =>
        '$name 기준 문제를 서로 다른 ${days.length}일에 풀었어요. 이제 새 식에서도 정답과 목표 시간을 함께 지키는지 확인하고 있어요.',
      _Stage.maintenance =>
        '$name 기준 문제를 최근 두 번의 확인일에 모두 목표 시간 안에 맞혔어요. 다음에는 간격을 두고 같은 풀이를 떠올려 봐요.',
    };
  }

  String get observation {
    if (stage == _Stage.growth || stage == _Stage.maintenance) {
      final recent = days.entries.toList().reversed.take(2).toList().reversed;
      return recent
          .map((d) =>
              '${d.key.substring(5).replaceAll('-', '.')} 기준 문제 ${d.value.length}개 중 ${d.value.where((e) => e.correct).length}개 정답')
          .join('  ·  ');
    }
    final transfer =
        topic.where((e) => e.intent == TrainingIntent.transfer).toList();
    if (transfer.isNotEmpty) {
      return '보충 연습 뒤 새 식 ${transfer.length}개 중 ${transfer.where((e) => e.correct).length}개를 맞혔어요.';
    }
    final probes =
        topic.where((e) => e.intent == TrainingIntent.probe).toList();
    if (probes.isNotEmpty) {
      return '단계를 나눈 확인 문제 ${probes.length}개 중 ${probes.where((e) => e.correct).length}개를 맞혔어요.';
    }
    final fluent = topic.where((e) => e.intent == TrainingIntent.fluency);
    if (fluent.isNotEmpty) {
      return '속도 연습 ${fluent.length}문제 중 ${fluent.where((e) => e.correct).length}문제를 정확하게 풀었어요.';
    }
    final n = today.map((e) => e.op).toSet().length;
    return n == 0 ? '아직 풀이 기록을 모으는 중이에요.' : '오늘은 연산 $n종류를 풀어 봤어요.';
  }

  String get nextStep {
    final nextDay = DateTime.parse(run.day)
        .add(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
    final q = nextAutoQuestion(history, seed: 0, day: nextDay, step: 0);
    final action = switch (q.intent) {
      TrainingIntent.review => '시간을 두고 다시 풀어 봐요.',
      TrainingIntent.transfer => '연습한 방법을 새로운 식에 적용해 봐요.',
      TrainingIntent.fluency => '맞힌 방법을 떠올리며 목표 시간에 한 걸음 가까워져 봐요.',
      TrainingIntent.diagnose => '새 식을 혼자 풀면서 출발점을 확인해요.',
      _ => switch (q.focus) {
          TrainingFocus.sign => '계산하기 전에 답의 부호부터 정해 봐요.',
          TrainingFocus.denominator => '분모를 같게 만든 다음 분자를 계산해 봐요.',
          TrainingFocus.reciprocal => '나누는 수의 역수를 먼저 써 봐요.',
          _ => '계산을 한 단계씩 나눠서 다시 풀어 봐요.',
        },
    };
    return '${q.op.naturalLabel} · $action';
  }
}

class AutomaticTrainingReport extends StatelessWidget {
  const AutomaticTrainingReport(
      {super.key, required this.run, required this.onClose});
  final AutoTrainingRun run;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final r = _Reading(run);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final track = StudentScoreCardSurface.trackColor(theme);
    const accent = YggGlassTokens.confirmActionColor;
    final totalSec = run.activeMs ~/ 1000;
    final duration =
        '${totalSec ~/ 60}분${totalSec % 60 == 0 ? '' : ' ${totalSec % 60}초'}';
    final label = text.labelLarge?.copyWith(color: colors.onSurfaceVariant);
    Widget section(String title, String body) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body, style: text.bodyMedium?.copyWith(height: 1.55)),
        ]);
    Widget metric(String name, int number, int total) => Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style: label),
          const SizedBox(height: 4),
          Text(total == 0 ? '기록 없음' : '$number / $total',
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          LinearProgressIndicator(
              value: total == 0 ? 0 : number / total,
              color: accent,
              backgroundColor: track,
              minHeight: 5,
              borderRadius: BorderRadius.circular(8),
              stopIndicatorRadius: 0),
        ]));
    return SafeArea(
        child: Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Row(children: [
            StudentBackButton(onPressed: onClose),
            const SizedBox(width: 16),
            Text('훈련 결과', style: text.titleMedium),
          ])),
      Expanded(
          child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
              children: [
            Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: StudentScoreCardSurface(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '${run.day.replaceAll('-', '.')}   ·   $duration 훈련',
                                  style: label),
                              const SizedBox(height: 20),
                              Text(
                                  [
                                    if (r.root != null) r.root!.naturalLabel,
                                    r.stage.label
                                  ].join('  ·  '),
                                  style: text.labelLarge?.copyWith(
                                      color: accent,
                                      fontWeight: FontWeight.w700)),
                              const SizedBox(height: 12),
                              Text(r.title,
                                  style: text.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 10),
                              Text(r.interpretation,
                                  style:
                                      text.bodyLarge?.copyWith(height: 1.55)),
                              const SizedBox(height: 20),
                              Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final stage in _Stage.values)
                                      Expanded(
                                          child: Padding(
                                              padding: const EdgeInsets.only(
                                                  right: 4),
                                              child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Container(
                                                        height: 4,
                                                        decoration: BoxDecoration(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        8),
                                                            color:
                                                                stage == r.stage
                                                                    ? accent
                                                                    : track)),
                                                    const SizedBox(height: 6),
                                                    Text(stage.label,
                                                        style: text.labelSmall?.copyWith(
                                                            color: stage ==
                                                                    r.stage
                                                                ? colors
                                                                    .onSurface
                                                                : colors
                                                                    .onSurfaceVariant,
                                                            fontWeight:
                                                                stage == r.stage
                                                                    ? FontWeight
                                                                        .w700
                                                                    : FontWeight
                                                                        .w400))
                                                  ]))),
                                  ]),
                              const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Divider(height: 1)),
                              AutomaticTrainingScorePanel(run: run),
                              const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Divider(height: 1)),
                              Text('오늘의 풀이',
                                  style: text.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: 16),
                              Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    metric('정답 / 답한 문제', r.correct, r.answered),
                                    const SizedBox(width: 24),
                                    metric('목표 시간 내 / 측정된 정답', r.onTime,
                                        r.timed.length),
                                  ]),
                              if (r.today.length > r.answered) ...[
                                const SizedBox(height: 8),
                                Text(
                                    '답하지 않은 문제 ${r.today.length - r.answered}개',
                                    style: label)
                              ],
                              const SizedBox(height: 16),
                              Text(r.observation, style: text.bodyMedium),
                              const SizedBox(height: 12),
                              TrainingReportSection(
                                  key: ValueKey('attempts-${run.id}'),
                                  title: '상세내역',
                                  summary: '${r.today.length}문제',
                                  builder: (_) =>
                                      _TodaysAttempts(attempts: r.today)),
                              const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Divider(height: 1)),
                              section('다음 날의 연습', r.nextStep),
                            ]))))
          ]))
    ]));
  }
}

class _TodaysAttempts extends StatelessWidget {
  const _TodaysAttempts({required this.attempts});
  final List<TrainingEvidence> attempts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final caption = text.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    if (attempts.isEmpty) return Text('오늘 기록된 풀이가 없어요.', style: caption);
    Widget cell(String value, TextStyle? style, {bool right = false}) =>
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 3),
            child: Text(value,
                style: style,
                textAlign: right ? TextAlign.right : TextAlign.left));
    final numberStyle = text.bodyMedium
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    TableRow attempt(int index, TrainingEvidence e) {
      final outcome = e.data['outcome'];
      final label = switch (outcome) {
        'correct' => '정답',
        'wrong' => '오답',
        'unknown' => e.data['reason'] == 'item_timeout' ? '미응답' : '건너뜀',
        _ => '미확인'
      };
      final inkMs = e.data['inputMs'];
      final measured = e.data['timeValid'] == true && inkMs is int && inkMs > 0;
      final time = measured
          ? (inkMs < 50 ? '0.1초 미만' : '${(inkMs / 1000).toStringAsFixed(1)}초')
          : '미측정';
      final color = switch (outcome) {
        'correct' => YggGlassTokens.confirmActionColor,
        'wrong' => colors.error,
        _ => colors.onSurfaceVariant
      };
      return TableRow(children: [
        cell('${index + 1}', caption),
        cell(e.data['expression'] as String? ?? '식 미확인', text.bodyLarge),
        cell(
            label,
            text.labelMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w700)),
        cell(time, measured ? numberStyle : caption, right: true),
      ]);
    }

    return Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: const {
          0: IntrinsicColumnWidth(),
          1: FlexColumnWidth(),
          2: IntrinsicColumnWidth(),
          3: IntrinsicColumnWidth()
        },
        border: TableBorder(
            horizontalInside: BorderSide(color: theme.dividerColor)),
        children: [
          TableRow(children: [
            cell('번호', caption),
            cell('문제', caption),
            cell('결과', caption),
            cell('풀이 시간', caption, right: true)
          ]),
          for (final (index, e) in attempts.indexed) attempt(index, e),
        ]);
  }
}
