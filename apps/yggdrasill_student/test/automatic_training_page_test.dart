import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:yggdrasill_student/widgets/pencil_input_pad.dart';
import 'package:yggdrasill_student/widgets/automatic_training_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasill_student/screens/automatic_training_page.dart';
import 'package:yggdrasill_student/services/automatic_training_store.dart';

class TestStore implements AutoTrainingStore {
  final raw = <String, dynamic>{
    'id': '00000014-0000-4000-8000-000000000001',
    'training_day': '2026-12-05',
    'target_grade': 2,
    'revision': 0,
    'budget_ms': 300000,
    'active_ms': 0,
    'item_ms': 0,
    'done': false,
    'events': <Map>[],
    'history': <Map>[],
  };
  bool loseAck = false;
  int papersOnWrong = 0;
  Map? last;
  @override
  Future<AutoTrainingRun> open(String itemId, int? grade) async =>
      AutoTrainingRun.fromMap(raw);
  @override
  Future<Map?> checkpoint(
      String run, int revision, Map<String, dynamic> change) async {
    if (revision != raw['revision']) {
      return last == change ? {'total': raw['total'] ?? 0} : null;
    }
    last = change;
    raw['active_ms'] = change['activeMs'];
    raw['item_ms'] = change['itemMs'];
    if (change['event'] != null) {
      raw['events'].add(change['event']);
      if (change['event']['outcome'] == 'wrong') {
        raw['total'] = (raw['total'] ?? 0) + papersOnWrong;
      }
      raw['item_ms'] = 0;
    }
    raw['revision']++;
    raw['done'] = raw['active_ms'] == raw['budget_ms'];
    if (loseAck) {
      loseAck = false;
      throw StateError('ack lost');
    }
    return {'total': raw['total'] ?? 0};
  }
}

class TestWatch extends Stopwatch {
  int ms = 0;
  bool running = false;
  bool tickOnRead = false;
  @override
  int get elapsedMilliseconds => tickOnRead && running ? ms++ : ms;
  @override
  void start() => running = true;
  @override
  void stop() => running = false;
  @override
  void reset() {
    ms = 0;
  }
}

void main() {
  test('only repair the outstanding heartbeat of the same run and revision',
      () async {
    final store = TestStore();
    final run = await store.open('a', 4);
    final packet = {
      'run': run.id,
      'revision': 0,
      'change': {'activeMs': 5010, 'itemMs': 5011}
    };
    expect(run.repairHeartbeat(packet)?['change']['itemMs'], 5010);
    expect(run.repairHeartbeat({...packet, 'revision': 1}), isNull);
    expect(run.repairHeartbeat({...packet, 'run': 'another'}), isNull);
    expect(
        run.repairHeartbeat({
          ...packet,
          'change': {'event': {}, 'activeMs': 5010}
        }),
        isNull);
  });
  testWidgets(
      'wrong answer shows a centered verdict and the confirmed paper increase',
      (tester) async {
    final store = TestStore()..papersOnWrong = 3;
    final watch = TestWatch();
    await tester.pumpWidget(MaterialApp(
        home: AutomaticTrainingPage(
            itemId: 'a', store: store, makeStopwatch: () => watch)));
    await tester.pump();
    expect(find.text('모르겠어요'), findsNothing);
    final pad = tester.widget<PencilInputPad>(find.byType(PencilInputPad));
    watch.ms = 500;
    pad.onStrokeStart!();
    pad.onInkCommitted!(true);
    pad.onRecognized('99999');
    await tester.pump();
    await tester.tap(find.text('제출'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('오답'), findsOneWidget);
    expect(find.text('숙제 3문항'), findsOneWidget);
    expect(find.text('+3'), findsOneWidget);
    expect((store.last!['bank'] as List).length, 25);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('오답'), findsNothing);
    expect(find.text('+3'), findsNothing);
    expect(find.text('숙제 3문항'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('an active heartbeat samples total and item time together',
      (tester) async {
    final store = TestStore(), watch = TestWatch()..tickOnRead = true;
    await tester.pumpWidget(MaterialApp(
        home: AutomaticTrainingPage(
            itemId: 'a', store: store, makeStopwatch: () => watch)));
    await tester.pump();
    watch.ms = 5010;
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(store.raw['revision'], 1);
    expect(store.raw['item_ms'], store.raw['active_ms']);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'pen answer, late corrects, durable retry, activity budget, then next day',
      (tester) async {
    final store = TestStore(), watch = TestWatch();
    Future<void> mount() async {
      await tester.pumpWidget(MaterialApp(
          home: AutomaticTrainingPage(
              itemId: 'student-a',
              targetGrade: 2,
              store: store,
              makeStopwatch: () => watch)));
      await tester.pump();
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(
          tester
              .widget<PencilInputPad>(find.byType(PencilInputPad))
              .allowDesktopPointer,
          isFalse);
    }

    await mount();
    for (var i = 0; i < 3; i++) {
      final question = (await store.open('student-a', 2)).next();
      watch.ms = question.calculation.cutoffMs(targetGrade: 2) + 150;
      final pad = tester.widget<PencilInputPad>(find.byType(PencilInputPad));
      pad.onStrokeStart!();
      pad.onInkCommitted!(true);
      pad.onRecognized(question.calculation.answer.toString());
      await tester.pump();
      final inputTime = watch.ms;
      watch.ms += 1200;
      if (i == 1) store.loseAck = true;
      if (i == 0) {
        final first = await tester.startGesture(const Offset(420, 350));
        final second = await tester.startGesture(const Offset(420, 390));
        await first.moveBy(const Offset(-110, 0));
        await second.moveBy(const Offset(-110, 0));
        await first.up();
        await second.up();
      } else {
        await tester.tap(find.text('제출'));
      }
      await tester.pump();
      await tester.pump();
      if (i == 1) {
        expect(find.text('다시 저장'), findsOneWidget);
        await tester.tap(find.text('다시 저장'));
        await tester.pump();
      }
      final saved = store.raw['events'][i];
      expect(saved['outcome'], 'correct');
      expect(saved['inputMs'], inputTime);
      expect(saved['timeValid'], true);
      expect(saved['targetExceeded'], true);
      expect(saved['inputMethod'], 'handwriting');
      expect(store.raw['events'].length, i + 1);
    }
    expect(find.text('제 4문제'), findsOneWidget);
    expect(find.textContaining('보충 연습'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(watch.running, false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(watch.running, true);
    watch.ms = 300000;
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();
    expect(find.byType(AutomaticTrainingReport), findsOneWidget);
    expect(find.text('3 / 3'), findsOneWidget);
    expect(find.textContaining('5분 훈련'), findsOneWidget);
    expect(store.raw['events'].length, 3);
    await tester.pumpWidget(const SizedBox.shrink());
    store.raw['history'] = store.raw['events'];
    store.raw.addAll({
      'id': '00000015-0000-4000-8000-000000000002',
      'training_day': '2026-12-06',
      'active_ms': 0,
      'item_ms': 0,
      'revision': 0,
      'done': false,
      'events': <Map>[]
    });
    await mount();
    expect(find.text('05:00'), findsOneWidget);
    final restored = await store.open('student-a', 2);
    expect(restored.previous.length, 3);
    expect(restored.next().calculation.display,
        isNot(restored.previous.last.data['expression']));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('only a stylus writes into the automatic training pad',
      (tester) async {
    final commits = <bool>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PencilInputPad(
      stylusOnly: true,
      allowDesktopPointer: false,
      showControls: false,
      allowInkWhilePreparing: true,
      remoteRecognizer: (_) async => '2',
      onRecognized: (_, {sourceLatex}) {},
      onInkCommitted: commits.add,
    ))));
    for (final kind in [
      PointerDeviceKind.touch,
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus
    ]) {
      final g = await tester.startGesture(const Offset(80, 80), kind: kind);
      await g.moveBy(const Offset(24, 18));
      await g.up();
      await tester.pump();
      expect(commits.where((v) => v).length,
          kind == PointerDeviceKind.stylus ? 1 : 0);
    }
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('report uses independent days for the featured operation',
      (tester) async {
    final store = TestStore();
    final run = await store.open('a', 2);
    final question = run.next();
    Map row(String day, String key, {int ms = 500}) => question
        .answer(
            key: key,
            day: day,
            raw: question.calculation.answer.toString(),
            inputMs: ms,
            inputMethod: 'handwriting',
            grade: 2)
        .data;
    Future<void> show(
        List<Map> history, List<Map> current, String expected) async {
      final sample = AutoTrainingRun.fromMap({
        ...store.raw,
        'history': history,
        'events': current,
        'done': true,
        'active_ms': 300000
      });
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AutomaticTrainingReport(run: sample, onClose: () {}))));
      expect(find.textContaining(expected), findsOneWidget);
    }

    final today = row(run.day, 'today');
    await show([], [], '출발점을 살펴보고 있어요');
    await show([], [today], '출발점을 살펴보고 있어요');
    await show([], [
      today,
      {...today, 'intent': 'fluency', 'independent': false}
    ], '정확한 풀이에 속도를 더해요');
    await show(
        [row('2026-12-04', 'y', ms: 99999)], [today], '날짜를 바꿔 다시 풀고 있어요');
    await show([row('2026-12-04', 'y')], [today], '익숙해진 풀이를 지켜가요');
    await show([
      {...row('2026-12-04', 'y'), 'targetGrade': 1}
    ], [
      today
    ], '출발점을 살펴보고 있어요');
  });
}
