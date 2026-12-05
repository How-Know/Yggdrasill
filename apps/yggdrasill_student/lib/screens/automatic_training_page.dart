import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

import '../services/automatic_training_store.dart';
import '../services/handwriting_candidates.dart';
import '../services/textbook_api.dart';
import '../widgets/arithmetic_test_header.dart';
import '../widgets/arithmetic_verdict.dart';
import '../widgets/automatic_training_report.dart';
import '../widgets/student_back_button.dart';
import 'textbook_solve_screen.dart'
    show TwoFingerHorizontalSwipe, TextbookSolveFabBar;
import '../widgets/pencil_input_pad.dart';

class AutomaticTrainingPage extends StatefulWidget {
  const AutomaticTrainingPage(
      {super.key,
      required this.itemId,
      this.targetGrade,
      this.store = const ServerAutoTrainingStore(),
      this.makeStopwatch = Stopwatch.new});
  final String itemId;
  final int? targetGrade;
  final AutoTrainingStore store;
  final Stopwatch Function() makeStopwatch;
  @override
  State<AutomaticTrainingPage> createState() => _AutomaticTrainingPageState();
}

class _AutomaticTrainingPageState extends State<AutomaticTrainingPage>
    with WidgetsBindingObserver {
  AutoTrainingRun? _run;
  AutoQuestion? _question;
  late final _clock = widget.makeStopwatch();
  var _pad = GlobalKey<PencilInputPadState>();
  late final Timer _ticker;
  var _foreground = true, _busy = false, _validClock = true, _allowPop = false;
  var _hasInk = false;
  var _recognizing = false;
  String _ink = '', _note = '';
  int? _lastInput;
  int _ackedActive = 0;
  Future<bool>? _writing;
  Map<String, dynamic>? _retry;
  bool _leaveAfterSave = false;
  String? _verdict;
  int _verdictStep = 0;
  int _paperDelta = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.cancel();
    _clock.stop();
    super.dispose();
  }

  int get _active =>
      math.min(_run!.budgetMs, _run!.activeMs + _clock.elapsedMilliseconds);
  int get _item => _run!.itemMs + _active - _run!.activeMs;

  void _resumeClock() {
    if (_foreground &&
        !_recognizing &&
        !_busy &&
        _retry == null &&
        _run?.done == false) {
      _clock.start();
    }
  }

  Future<void> _load() async {
    _clock.stop();
    setState(() {
      _busy = true;
      _run = null;
      _question = null;
      _note = '';
    });
    try {
      final r = await widget.store.open(widget.itemId, widget.targetGrade);
      if (!mounted) return;
      setState(() {
        _run = r;
        _ackedActive = r.activeMs;
        _clock.reset();
        _busy = false;
        _question = r.done ? null : r.next();
        _resetAnswer();
        _validClock = r.itemMs == 0;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resumeClock();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = '훈련 기록을 불러오지 못했어요.';
        });
      }
    }
  }

  void _resetAnswer() {
    _ink = '';
    _lastInput = null;
    _hasInk = false;
    _recognizing = false;
    _pad = GlobalKey<PencilInputPadState>();
    _validClock = true;
  }

  String _guidance(AutoQuestion q) => switch (q.intent) {
        TrainingIntent.diagnose => '출발점 확인',
        TrainingIntent.review => '시간을 두고 다시 확인',
        TrainingIntent.transfer => '새로운 식에 적용',
        TrainingIntent.fluency => '속도 연습',
        _ => '유형 연습',
      };

  void _tick() {
    if (!mounted ||
        _run?.done != false ||
        _busy ||
        !_foreground ||
        _retry != null) {
      return;
    }
    if (_active >= _run!.budgetMs) {
      unawaited(_submit(expired: true));
    } else if (_item >=
            math.max(
                30000,
                3 *
                    _question!.calculation
                        .cutoffMs(targetGrade: _run!.grade)) &&
        !_hasInk &&
        _pad.currentState?.isWriting != true) {
      unawaited(_submit(unknown: true));
    } else {
      setState(() {});
      if (_active - _ackedActive >= 5000 && _writing == null) {
        unawaited(_heartbeat());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _resumeClock();
      return;
    }
    _clock.stop();
    _validClock = false;
    if (_run?.done == false && !_busy && _retry == null && _writing == null) {
      unawaited(_heartbeat());
    }
  }

  // The server compares revisions. An unknown network outcome is retried with
  // the exact payload, even when it included the final answer before expiry.
  Future<bool> _send(Map<String, dynamic> change) async {
    final r = _run!;
    try {
      final ok = await widget.store.checkpoint(r.id, r.revision, change);
      if (!mounted) return false;
      if (ok == null) {
        _retry = null;
        _leaveAfterSave = false;
        await _load();
        if (mounted) setState(() => _note = '다른 기기에서 저장한 위치로 이어졌어요.');
        return false;
      }
      if (ok['total'] case final int total) {
        if (change['event'] != null) {
          _paperDelta = math.max(0, total - r.assigned);
        }
        r.assigned = total;
      }
      if (ok['reviews'] case final List due) r.reviews = due.cast<Map>();
      r.revision++;
      _ackedActive = change['activeMs'];
      return true;
    } catch (_) {
      _clock.stop();
      if (mounted) {
        setState(() {
          _retry = change;
          _note = '기록을 보내지 못했어요. 연결 후 다시 저장해 주세요.';
        });
      }
      return false;
    }
  }

  Map<String, dynamic> _change([TrainingEvidence? event]) {
    final run = _run!;
    final active = _active;
    return {
      'activeMs': active,
      'itemMs': run.itemMs + active - run.activeMs,
      if (event != null) 'event': event.data,
    };
  }

  Future<void> _heartbeat() async {
    final future = _send(_change());
    _writing = future;
    try {
      await future;
    } finally {
      _writing = null;
    }
  }

  void _accept(Map<String, dynamic> change) {
    final r = _run!;
    final event = change['event'];
    if (event is Map) {
      _verdictStep++;
      _verdict = switch (event['outcome']) {
        'correct' => '정답',
        'wrong' => '오답',
        _ => '미응답'
      };
      r.events.add(TrainingEvidence(event));
      r.activeMs = change['activeMs'];
      r.itemMs = 0;
      _clock.reset();
      _resetAnswer();
    }
    r.done = change['activeMs'] >= r.budgetMs;
    if (r.done) {
      r.activeMs = change['activeMs'];
      _clock.stop();
      _clock.reset();
    }
    if (event != null && !r.done) _question = r.next();
    _retry = null;
    _note = '';
    _busy = false;
    setState(() {});
    if (_leaveAfterSave) {
      _pop();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resumeClock();
    });
  }

  Future<void> _retrySave() async {
    if (_busy || _retry == null) return;
    final change = _retry!;
    setState(() => _busy = true);
    if (await _send(change) && mounted) _accept(change);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _submit(
      {bool unknown = false, bool expired = false, bool leave = false}) async {
    if (_busy || _retry != null || _run?.done != false) return;
    _clock.stop();
    final run = _run!, current = _question!, key = run.nextKey;
    final change = _change();
    expired = expired || change['activeMs'] == run.budgetMs;
    setState(() {
      _busy = true;
      _note = '';
    });
    final writing = _writing;
    if (writing != null && !await writing) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (!mounted || _run != run) return;
    _leaveAfterSave = leave;
    if (!leave) {
      if (_hasInk && !unknown) {
        await _pad.currentState?.flushRecognition();
      }
      if (!mounted) return;
      final text = _ink;
      final value = current.readAnswer(text);
      if (value == null && !unknown && !expired) {
        setState(() {
          _note = current.needsRemainder ? '몫과 나머지를 쉼표로 구분해 주세요.' : '답을 확인해 주세요. 분수는 1/2처럼 입력할 수 있어요.';
          _busy = false;
        });
        _resumeClock();
        return;
      }
      if (unknown || (value != null && (_lastInput != null || !expired))) {
        final evidence = current
            .answer(
                key: key,
                day: run.day,
                raw: unknown ? null : value.toString(),
                inputMs: unknown ? null : _lastInput,
                grade: run.grade,
                inputMethod: 'handwriting',
                timeValid: _validClock)
            .data;
        evidence['targetExceeded'] = _overTarget(current, unknown: unknown);
        if (unknown) evidence['reason'] = 'item_timeout';
        if (run.dueReview case final Map due) {
          evidence['reviewId'] = due['id'];
          evidence['reviewStage'] = due['stage'];
        }
        if (evidence['outcome'] != 'correct' ||
            (evidence['timeValid'] == true &&
                evidence['targetExceeded'] == true)) {
          change['bank'] = arithmeticWorksheetBank(current.op,
              current.calculation, run.events.length + run.revision);
        }
        change['event'] = evidence;
      } else if (expired) {
        change['closingItem'] = {
          'expression': current.calculation.display,
          'op': current.op.name,
          'reason':
              _hasInk || text.isNotEmpty ? 'unconfirmed_input' : 'budget_end'
        };
      }
    }
    if (await _send(change) && mounted) _accept(change);
    if (mounted) setState(() => _busy = false);
  }

  void _pop() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  void _exit() {
    if (_run == null || _run!.done || _retry != null) {
      _pop();
      return;
    }
    if (!_busy && _retry == null) unawaited(_submit(leave: true));
  }

  bool _overTarget(AutoQuestion q, {bool unknown = false}) {
    final cutoff = q.calculation.cutoffMs(targetGrade: _run!.grade);
    return (unknown ? _item : _lastInput ?? _item) > cutoff;
  }

  Widget _sheet(AutoTrainingRun r, AutoQuestion q) {
    final inputPad = _pad;
    final goal = q.calculation.cutoffMs(targetGrade: r.grade);
    final seconds = ((r.budgetMs - _active) / 1000).ceil();
    final remaining =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
    final progress = ((_lastInput ?? _item) / goal).clamp(0.0, 1.0);
    final lives = math.max(0, 3 - r.spentLives - (_overTarget(q) ? 1 : 0));
    final locked = _busy || _retry != null;

    return TwoFingerHorizontalSwipe(
        onSwipe: (delta) {
          if (delta > 0 &&
              !locked &&
              _hasInk &&
              _pad.currentState?.isWriting != true) {
            unawaited(_submit());
          }
        },
        child: Stack(children: [
          Positioned.fill(
              child: LayoutBuilder(
                  builder: (context, c) => AbsorbPointer(
                      absorbing: locked,
                      child: PencilInputPad(
                        key: _pad,
                        height: c.maxHeight,
                        embedded: true,
                        stylusOnly: true,
                        allowDesktopPointer: false,
                        showControls: false,
                        allowInkWhilePreparing: true,
                        showEmptyHint: false,
                        candidateSelector: (xs) => q.needsRemainder
                            ? xs
                                .where((s) => q.readAnswer(s) != null)
                                .firstOrNull
                            : pickPlausibleHandwritingCandidate(xs,
                                answerKind: 'rational'),
                        remoteRecognizer: (png) => TextbookApi.instance
                            .recognizeHandwriting(
                                imageBase64: base64Encode(png),
                                answerKind: 'subjective'),
                        onStrokeStart: () {
                          if (inputPad != _pad) return;
                          _recognizing = false;
                          _resumeClock();
                          _ink = '';
                          _lastInput = null;
                        },
                        onInkCommitted: (hasInk) {
                          if (inputPad != _pad) return;
                          setState(() => _hasInk = hasInk);
                          _lastInput =
                              hasInk && _active < r.budgetMs ? _item : null;
                        },
                        onRecognizingChanged: (active) {
                          if (!mounted || inputPad != _pad) return;
                          _recognizing = active;
                          if (active) {
                            _clock.stop();
                          } else {
                            _resumeClock();
                          }
                        },
                        onRecognized: (s, {sourceLatex}) {
                          if (!mounted || inputPad != _pad) return;
                          _ink = q.readAnswer(sourceLatex ?? '') ??
                              q.readAnswer(s) ??
                              '';
                        },
                      )))),
          Positioned.fill(
              child: ArithmeticTestHeader(
                  step: r.events.length + 1,
                  expression: q.calculation.display,
                  elapsed: AlwaysStoppedAnimation(progress),
                  lives: lives,
                  timeLeft: remaining,
                  onBack: _exit,
                  caption: [
                    if (r.spentLives >= 3) '보충 연습',
                    _guidance(q),
                    if (q.needsRemainder) '몫, 나머지 순서로 입력'
                  ].join(' · '))),
          Positioned(
              left: 8,
              right: 8,
              bottom: MediaQuery.paddingOf(context).bottom + 8,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (_note.isNotEmpty)
                  Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      child: Text(_note, textAlign: TextAlign.center)),
                Row(children: [
                  const Spacer(),
                  const SizedBox(width: 8),
                  if (_retry != null)
                    OutlinedButton(
                        onPressed: _busy ? null : _retrySave,
                        child: const Text('다시 저장'))
                  else
                    TextbookSolveFabBar(
                        pendingCount: _hasInk ? 1 : 0,
                        grading: _busy,
                        onGrade: () => _submit(),
                        gradeLabel: '제출'),
                ])
              ])),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final r = _run;
    return PopScope(
        canPop: _allowPop,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _exit();
        },
        child: Scaffold(
          backgroundColor: r != null && !r.done ? Colors.white : context.yggSurfaceBase,
          body: r == null
              ? SafeArea(
                  child: Stack(children: [
                  Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: StudentBackButton(onPressed: _exit))),
                  Center(
                      child: _busy
                          ? const CircularProgressIndicator()
                          : TextButton(
                              onPressed: _load, child: Text('$_note 다시 열기')))
                ]))
              : Stack(fit: StackFit.expand, children: [
                  r.done
                      ? AutomaticTrainingReport(run: r, onClose: _pop)
                      : _sheet(r, _question!),
                  ArithmeticVerdict(
                      step: _verdictStep,
                      label: _verdict,
                      total: r.assigned,
                      delta: _paperDelta,
                      finished: r.done),
                ]),
        ));
  }
}
