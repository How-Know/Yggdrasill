import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

import '../services/handwriting_candidates.dart';
import '../services/student_api.dart';
import '../services/textbook_api.dart';
import '../widgets/addition_combo_indicator.dart';
import '../widgets/math_latex_view.dart';
import '../widgets/pencil_input_pad.dart';
import '../widgets/student_back_button.dart';
import 'textbook_solve_screen.dart';

const additionAssessmentKind = AdditionAssessmentSettings.kind;

bool isAdditionAssessment(String? content) {
  return AdditionAssessmentSettings.tryRead(content) != null;
}

class AdditionAssessmentPage extends StatefulWidget {
  const AdditionAssessmentPage(
      {super.key, required this.group, this.targetGrade});

  final HomeworkGroup group;
  final int? targetGrade;

  @override
  State<AdditionAssessmentPage> createState() => _AdditionAssessmentPageState();
}

class _AdditionAssessmentPageState extends State<AdditionAssessmentPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Map<String, dynamic> _plan = _readPlan();
  late final _settings = AdditionAssessmentSettings.fromPlan(_plan);
  final _answer = StringBuffer();
  bool _rationalKeyboard = false;
  final _pencilKey = GlobalKey<PencilInputPadState>();
  int _inkStep = -1;
  bool _submitting = false;
  Timer? _ticker;
  Timer? _itemDeadline;
  final _presented = <String>{};
  int _position = 0;
  final _bySkill = <String, List<SkillObservation>>{};
  final _observedSkillLabels = <String, String>{};
  final _purposes = [0, 0, 0, 0];
  final _session = WidgetsBinding.instance.samplingClock.stopwatch();
  final _itemClock = WidgetsBinding.instance.samplingClock.stopwatch();
  late final AnimationController _countdown;
  int _cutoffMs = 2000;
  int _lives = 3;
  int _timeouts = 0;
  int _unreadable = 0;
  final _remainderKey = GlobalKey<PencilInputPadState>();
  final _remainderAnswer = StringBuffer();
  int? _firstInkMs, _remainderInkMs;
  bool get _needsRemainder =>
      _calculation is ProductCalculation &&
      (_calculation as ProductCalculation).needsRemainder;
  int? get _lastInkMs => !_needsRemainder
      ? _firstInkMs
      : _firstInkMs == null || _remainderInkMs == null
          ? null
          : math.max(_firstInkMs!, _remainderInkMs!);
  bool get _answerMissing =>
      _answer.isEmpty || (_needsRemainder && _remainderAnswer.isEmpty);
  bool _foreground = true;
  bool _itemVisible = false;
  final _reviewItems = <Map<String, Object>>[];
  final _itemOutcomes = <Map<String, Object>>[];
  late final String _runId = List.generate(
      4,
      (_) => math.Random.secure()
          .nextInt(1 << 30)
          .toRadixString(16)
          .padLeft(8, '0')).join();
  bool _saving = false;
  TrainingItem? _current;
  String _skill = '';
  int _correct = 0;
  int _graded = 0;
  int _skipped = 0;
  bool _comboChallenge = false;
  int _streak = 0;
  int _bestStreak = 0;
  String _comboFeedback = '3연속이면 GOOD';
  bool _done = false;
  String _status = 'completed';
  String _saveNote = '';

  Map<String, dynamic> _readPlan() {
    final decoded = jsonDecode(widget.group.content);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return <String, dynamic>{};
  }

  late final _operationDeck = NaturalAssessmentDeck(
      TrainingRequest(
        digits: _operandDigits,
        denominatorLimit: rationalDenominatorLimit(_planScope['denominatorLimit']),
        rationalFormat: RationalFormat.from(_planScope['rationalFormat']),
        rationalCourse: RationalCourse.fromPlan(_planScope['rationalCourse']),
        carry: _scope.carry,
        count: _questionLimit,
        allowZero: true,
        bands: _scope.bands,
        weights: List.filled(5, 1),
        seed: _seed,
      ),
      operation: _settings.operation);
  TrainingCalculation? _calculation;
  Map<String, SkillEstimate> get _estimates => {
        for (final entry in _bySkill.entries)
          entry.key: estimateSkill(SkillEstimateInput(
              skillId: entry.key,
              observations: entry.value,
              nowUtc: DateTime.now().toUtc())),
      };

  bool get _adaptive => _plan['mode'] != 'fixed';
  bool get _byTime => _settings.byTime;
  int get _timeLimitMs => _settings.timeLimitSec * 1000;
  int get _questionLimit => _settings.questionLimit;
  int get _seed => (_plan['seed'] as num?)?.toInt() ?? 1;

  Map get _planScope => _plan['scope'] is Map ? _plan['scope'] as Map : const {};

  AdaptiveScope get _scope {
    final raw = _plan['scope'];
    final scope =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final bands = scope['bands'];
    return AdaptiveScope(
      minArity: (scope['minArity'] as num?)?.toInt() ?? 2,
      maxArity: (scope['maxArity'] as num?)?.toInt() ?? 2,
      minDigits: (scope['minDigits'] as num?)?.toInt() ?? 1,
      maxDigits: (scope['maxDigits'] as num?)?.toInt() ?? 2,
      carry: CarryFilter.values.firstWhere(
        (value) => value.name == scope['carry'],
        orElse: () => CarryFilter.mixed,
      ),
      bands: bands is List
          ? [for (final value in bands) value == true]
          : const [true, true, true, true, true],
    );
  }

  List<TrainingItem> get _fixedItems {
    final raw = _plan['items'];
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map)
          TrainingItem(
            expr: '${row['expr']}',
            answer: '${row['answer']}',
            costMilli: (row['costMilli'] as num?)?.toInt() ?? 0,
            timeMs: (row['timeMs'] as num?)?.toInt() ?? 0,
            band: (row['band'] as num?)?.toInt() ?? 1,
            hasCarry: row[_settings.operation.filterKey] == true,
          ),
    ];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _countdown = AnimationController(
        vsync: this, animationBehavior: AnimationBehavior.preserve);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showNext();
      if (!_done) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdown.dispose();
    _ticker?.cancel();
    _itemDeadline?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _itemDeadline?.cancel();
      _countdown.stop();
      _itemClock.stop();
    } else if (!_done && _byTime && _stopNow) {
      unawaited(_submit(skip: false));
    } else {
      _startItemClock();
    }
  }

  void _startItemClock() {
    if (!_itemVisible ||
        !_foreground ||
        _done ||
        _submitting ||
        _itemClock.isRunning) {
      return;
    }
    _session.start();
    if (_byTime) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (_session.elapsedMilliseconds >= _timeLimitMs) {
          unawaited(_submit(skip: false));
        } else {
          setState(() {});
        }
      });
    }
    _itemClock.start();
    final elapsedMs = _itemClock.elapsedMilliseconds;
    _itemDeadline = Timer(Duration(milliseconds: _cutoffMs - elapsedMs), () {
      unawaited(_submit(skip: false, deadline: true));
    });
    _countdown.forward(from: (elapsedMs / _cutoffMs).clamp(0.0, 1.0));
  }

  bool get _stopNow {
    if (_byTime) return _session.elapsedMilliseconds >= _timeLimitMs;
    return _position >= _questionLimit;
  }

  void _showNext() {
    _itemDeadline?.cancel();
    if (_stopNow) {
      _finish(_byTime ? 'timed_out' : 'completed');
      return;
    }
    if (_settings.operation != ArithmeticOp.add && (_adaptive || _byTime)) {
      _current = _operationDeck.next(estimates: _adaptive ? _estimates : null);
      if (_current == null) {
        _finish('exhausted');
        return;
      }
      _skill = '';
    } else if (_byTime && !_adaptive) {
      final item = _nextBalancedItem();
      if (item == null) {
        _finish('exhausted');
        return;
      }
      _current = item;
      _skill = '';
    } else if (_adaptive) {
      final decision = chooseNextAdditionItem(AdaptiveCursor(
        scope: _scope,
        estimates: _estimates,
        presented: _presented,
        purposeCounts: _purposes,
        seed: _seed,
        step: _position + 1,
      ));
      final item = decision.item;
      if (item == null) {
        _finish('exhausted');
        return;
      }
      _current = item;
      _skill = decision.primarySkillId;
      final index = assessmentPurposes.indexOf(decision.purpose);
      if (index >= 0) _purposes[index] += 1;
    } else {
      final items = _fixedItems;
      if (_position >= items.length) {
        _finish('completed');
        return;
      }
      _current = items[_position];
      _skill = '';
    }
    _presented.add(_current!.expr);
    _position++;
    _answer.clear();
    _inkStep = -1;
    _pencilKey.currentState?.clearStrokes();
    _remainderKey.currentState?.clearStrokes();
    _remainderAnswer.clear();
    _firstInkMs = null;
    _remainderInkMs = null;
    final parsed =
        parseTrainingCalculation(_settings.operation, _current!.expr);
    _calculation = parsed;
    if (parsed == null) {
      _finish('invalid_item');
      return;
    }
    _cutoffMs = parsed.cutoffMs(targetGrade: widget.targetGrade);
    _itemClock
      ..stop()
      ..reset();
    _countdown
      ..duration = Duration(milliseconds: _cutoffMs)
      ..reset();
    _itemVisible = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _done) return;
      _itemVisible = true;
      _startItemClock();
    });
  }

  List<int> get _operandDigits {
    final raw = _plan['scope'];
    final scope =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final digits = scope['digits'];
    final arity = _scope.maxArity < 2 ? 2 : _scope.maxArity;
    if (digits is List && digits.length >= arity) {
      return [
        for (var i = 0; i < arity; i++)
          (digits[i] as num?)?.toInt() ?? _scope.maxDigits
      ];
    }
    return List<int>.filled(arity, _scope.maxDigits < 1 ? 1 : _scope.maxDigits);
  }

  TrainingItem? _nextBalancedItem() {
    for (var attempt = 0; attempt < 12; attempt++) {
      final result = generateAdditionSet(TrainingRequest(
        digits: _operandDigits,
        carry: _scope.carry,
        count: 1,
        bands: _scope.bands,
        weights: [for (final on in _scope.bands) on ? 1 : 0],
        seed: _seed + _presented.length * 17 + attempt,
      ));
      for (final item in result.items) {
        if (_presented.contains(item.expr)) continue;
        return item;
      }
    }
    return null;
  }

  void _record(bool? correct, String outcome, int elapsedMs) {
    final item = _current;
    if (item == null) return;
    _itemOutcomes.add({
      'expression': item.expr,
      if (_calculation case final SkillCalculation model) 'skillId': model.skillId,
      if (_calculation case final RationalCalculation model) ...{
        'steps': model.steps,
        'naturalSteps': model.naturalSteps.map((step) => step.toJson()).toList(),
        if (_answer.isNotEmpty && correct != null) 'submittedValue': _answer.toString(),
        if (outcome == 'wrong') 'possibleErrors': model.possibleErrors(_answer.toString()).map((e)=>e.name).toList(),
      },
      'outcome': outcome,
      'elapsedMs': elapsedMs,
      'cutoffMs': _cutoffMs,
    });
    if (outcome == 'timeout') {
      _lives--;
      _timeouts++;
    }
    if (outcome == 'unreadable') _unreadable++;
    if (outcome == 'timeout' || outcome == 'wrong' || outcome == 'skip') {
      _reviewItems.add({
        'position': _position,
        'expression': item.expr,
        'reason': outcome,
        'elapsedMs': elapsedMs,
        'cutoffMs': _cutoffMs,
        'inputState': _lastInkMs != null
            ? 'committed'
            : _inkStep == _position
                ? 'unfinished'
                : 'blank',
        if (correct != null) 'correct': correct,
      });
    }
    if (_comboChallenge) {
      _streak = correct == true ? _streak + 1 : 0;
      if (_streak > _bestStreak) _bestStreak = _streak;
      _comboFeedback = switch (correct) {
        true => '정답',
        false => '오답',
        null => outcome == 'timeout'
            ? '시간 초과'
            : outcome == 'unreadable'
                ? '인식 미확인'
                : '건너뜀',
      };
    }
    if (correct == null) {
      if (outcome == 'skip') _skipped += 1;
    } else {
      _graded += 1;
      if (correct) _correct += 1;
      if (_calculation case final SkillCalculation product) {
        _observedSkillLabels[product.skillId] = product.skillLabel;
      }
      final hits = switch (_calculation) {
        SkillCalculation item => [SkillHit(skillId: item.skillId, direct: true)],
        SubtractionCalculation item => [
            SkillHit(skillId: item.skill.id, direct: true)
          ],
        ProductCalculation item => [
            SkillHit(skillId: item.skillId, direct: true)
          ],
        CompositeAddition item =>
          matchAdditionSkills(item).where((hit) => hit.direct).toList(),
        _ => const <SkillHit>[],
      };
      final targets = hits.isEmpty && _skill.isNotEmpty
          ? [SkillHit(skillId: _skill, direct: true)]
          : hits;
      for (final hit in targets) {
        _bySkill.putIfAbsent(hit.skillId, () => []).add(SkillObservation(
              expression: item.expr,
              atUtc: DateTime.now().toUtc(),
              correct: correct,
              timeEligible: true,
              elapsedMs: elapsedMs,
              standardMs: _calculation is RationalCalculation ? _calculation!.timeMs : item.timeMs,
            ));
      }
    }
  }

  Future<void> _submit({required bool skip, bool deadline = false}) async {
    if (_done || _current == null || _submitting) return;
    if (!_itemVisible || !_foreground) return;
    final wallMs = _itemClock.elapsedMilliseconds;
    final expired = deadline || wallMs >= _cutoffMs;
    final inkMs = _lastInkMs;
    final timelyInk = inkMs != null && inkMs < _cutoffMs;
    if (_byTime && _stopNow && inkMs == null && !expired) {
      _finish('timed_out');
      return;
    }
    setState(() => _submitting = true);
    try {
      if (!skip && (!expired || inkMs != null)) {
        if (inkMs != null) {
          await Future.wait([
            if (_pencilKey.currentState case final pad?) pad.flushRecognition(),
            if (_needsRemainder && _remainderKey.currentState != null)
              _remainderKey.currentState!.flushRecognition(),
          ]).timeout(const Duration(seconds: 8), onTimeout: () => []);
          if (!mounted || _done) return;
        }
        if (_answerMissing &&
            !expired &&
            !(_byTime && _stopNow) &&
            _itemClock.elapsedMilliseconds < _cutoffMs &&
            !_countdown.isCompleted) {
          TopGlassSnackBar.show(
            context,
            message: _needsRemainder && inkMs == null
                ? '몫과 나머지를 모두 입력해 주세요.'
                : inkMs == null
                    ? '답을 입력해 주세요.'
                    : _rationalKeyboard ? '분수나 소수로 답을 완성해 주세요.' : '필기를 읽지 못했어요. 답을 다시 써 주세요.',
            icon: Icons.edit_outlined,
          );
          return;
        }
      }
      final late = !timelyInk &&
          (expired ||
              _countdown.isCompleted ||
              _itemClock.elapsedMilliseconds >= _cutoffMs);
      final correct = skip || _answerMissing
          ? null
          : _calculation is ProductCalculation
              ? (_calculation as ProductCalculation)
                  .accepts(_answer.toString(), _remainderAnswer.toString())
              : _calculation is RationalCalculation
                  ? (_calculation as RationalCalculation).accepts(_answer.toString())
              : _calculation is SignedCalculation
                  ? parseSignedAnswer(_answer.toString()) == _calculation!.answer
                  : _answer.toString() == _calculation!.answer.toString();
      final outcome = late
          ? 'timeout'
          : skip
              ? 'skip'
              : correct == null
                  ? 'unreadable'
                  : correct
                      ? 'correct'
                      : 'wrong';
      _record(correct, outcome, inkMs ?? (late ? _cutoffMs : wallMs));
      if (_lives == 0) {
        _finish('out_of_lives');
      } else {
        _showNext();
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
        _startItemClock();
      }
    }
  }

  void _finish(String status) {
    if (_done) return;
    _done = true;
    _status = status;
    _session.stop();
    _itemClock.stop();
    _countdown.stop();
    _itemDeadline?.cancel();
    _ticker?.cancel();
    setState(() {});
    unawaited(_persist());
  }

  Future<void> _persist() async {
    if (_saving) return;
    setState(() => _saving = true);
    final note = await _save();
    if (mounted) {
      setState(() {
        _saveNote = note;
        _saving = false;
      });
    }
  }

  Future<String> _save() async {
    final itemId =
        widget.group.children.isEmpty ? '' : widget.group.children.first.itemId;
    if (itemId.isEmpty) return '저장할 과제 번호를 찾지 못했습니다.';
    final result = {
      'status': _status,
      'answered': _graded,
      'correct': _correct,
      'skipped': _skipped,
      'activeMs': _session.elapsedMilliseconds,
      'mode': _adaptive ? 'adaptive' : 'fixed',
      'cutoffVersion': _settings.operation.cutoffVersion,
      if (_settings.operation.isRational) 'rationalCourse': RationalCourse.fromPlan(_planScope['rationalCourse']).name,
      'targetGrade': widget.targetGrade,
      'remainingLives': _lives,
      'timeouts': _timeouts,
      'unreadable': _unreadable,
      'reviewPoints': _reviewItems.length,
      'reviewItems': _reviewItems,
      'itemOutcomes': _itemOutcomes,
      if (_comboChallenge) 'bestCombo': _bestStreak,
      'strengths': _labels(['provisionally_strong', 'mastered_in_scope']),
      'practice': _labels(['weak_candidate']),
      'unmeasured': _labels(['unmeasured', 'insufficient', 'developing']),
    };
    try {
      await StudentApi.instance.saveAdditionResult(itemId, _runId, result,
          operation: _settings.operation);
      return '';
    } catch (_) {
      return '결과는 이 화면에만 남았습니다. 서버 저장은 되지 않았습니다.';
    }
  }

  List<String> _labels(List<String> statuses) {
    final labels = <String>[];
    final skills = _settings.operation == ArithmeticOp.integerAdd
        ? {for (final s in IntegerAdditionSkill.values) s.id: s.label}
        : _settings.operation == ArithmeticOp.integerSub
        ? {for (final s in IntegerSubtractionSkill.values) s.id: s.label}
        : _settings.operation.isSignedProduct || _settings.operation.isRational
        ? _observedSkillLabels
        : _settings.operation.isProduct
        ? productSkillLabels
        : _settings.isSubtraction
            ? {for (final s in SubtractionSkill.values) s.id: s.label}
            : {for (final s in additionSkills) s.id: s.studentLabel};
    for (final skill in skills.entries) {
      final rows = _bySkill[skill.key];
      if (rows == null || rows.isEmpty) continue;
      final estimate = estimateSkill(SkillEstimateInput(
          skillId: skill.key,
          observations: rows,
          nowUtc: DateTime.now().toUtc()));
      if (statuses.contains(estimate.status)) labels.add(skill.value);
    }
    return labels;
  }

  Widget _inkPad(int step, {bool remainder = false}) {
    final buffer = remainder ? _remainderAnswer : _answer;
    return LayoutBuilder(
      builder: (context, constraints) => AbsorbPointer(
          absorbing: _submitting,
          child: PencilInputPad(
            key: remainder ? _remainderKey : _pencilKey,
            height: constraints.maxHeight,
            showControls: false,
            showEmptyHint: false,
            showModelError: true,
            embedded: true,
            stylusOnly: true,
            candidateSelector: (candidates) =>
                pickPlausibleHandwritingCandidate(
              candidates,
              answerKind: _settings.operation.isRational ? 'rational' : _settings.operation.isSigned
                  ? 'integer' : 'subjective',
            ),
            remoteRecognizer: (png) =>
                TextbookApi.instance.recognizeHandwriting(
              imageBase64: base64Encode(png),
              answerKind: 'subjective',
            ),
            allowInkWhilePreparing: true,
            onStrokeStart: () {
              if (_position != step || _done) return;
              setState(() {
                _inkStep = step;
                if (remainder) {
                  _remainderInkMs = null;
                } else {
                  _firstInkMs = null;
                }
                buffer.clear();
              });
            },
            onInkCommitted: (hasInk) {
              if (_position != step || _done) return;
              setState(() {
                final stamp = hasInk && !(_byTime && _stopNow)
                    ? _itemClock.elapsedMilliseconds
                    : null;
                if (remainder) {
                  _remainderInkMs = stamp;
                } else {
                  _firstInkMs = stamp;
                }
                buffer.clear();
              });
            },
            onRecognized: (text, {sourceLatex}) {
              if (!mounted || _done || _position != step || _inkStep != step) {
                return;
              }
              final cleaned = text.replaceAll(RegExp(r'\s+'), '');
              setState(() {
                buffer
                  ..clear()
                  ..write(_settings.operation.isRational
                      ? (parseRationalAnswer(sourceLatex ?? '') ?? parseRationalAnswer(text))?.toString() ?? ''
                      : _settings.operation.isSigned
                      ? parseSignedAnswer(cleaned)?.toString() ?? '' : cleaned);
              });
            },
          )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_done) return _result(theme);
    final item = _current;
    final timeLeft = _byTime
        ? _clock(_timeLimitMs - _session.elapsedMilliseconds, roundUp: true)
        : null;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final step = _position;
    return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_done) _finish('stopped');
        },
        child: Scaffold(
          backgroundColor: Colors.white,
          body: item == null
              ? const Center(child: CircularProgressIndicator())
              : TwoFingerHorizontalSwipe(
                  onSwipe: (delta) {
                    if (delta <= 0 ||
                        _pencilKey.currentState?.isWriting == true ||
                        _remainderKey.currentState?.isWriting == true) {
                      return;
                    }
                    final blank =
                        _firstInkMs == null && _remainderInkMs == null;
                    unawaited(_submit(skip: blank));
                  },
                  child: Stack(
                    children: [
                      Positioned(
                        top: top + 76,
                        left: 24,
                        right: 24,
                        child: Column(children: [
                          Text('제 $step문제',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: const Color(0xFF17201F),
                                fontWeight: FontWeight.w700,
                              )),
                          const SizedBox(height: 12),
                          FractionallySizedBox(
                            widthFactor: .72,
                            child: Center(
                                child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 360),
                              child: AnimatedBuilder(
                                animation: _countdown,
                                builder: (context, _) =>
                                    LinearProgressIndicator(
                                  value: 1 - _countdown.value,
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(999),
                                  stopIndicatorRadius: 0,
                                  trackGap: 0,
                                  color: _countdown.value < .75
                                      ? YggGlassTokens.confirmActionColor
                                      : Colors.orange.shade700,
                                  backgroundColor: const Color(0xFFF0F3F2),
                                  semanticsLabel: '문항 남은 시간',
                                ),
                              ),
                            )),
                          ),
                          const SizedBox(height: 24),
                          MathLatexView(
                            latex: arithmeticLatex(item.expr),
                            fontSize: 40,
                          ),
                        ]),
                      ),
                      if (_needsRemainder)
                        Positioned.fill(
                            top: top + 206,
                            bottom: bottom + 76,
                            left: 24,
                            right: 24,
                            child: Row(children: [
                              for (final remainder in [false, true]) ...[
                                if (remainder)
                                  const VerticalDivider(
                                      width: 24, thickness: 1),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                      Text(remainder ? '나머지' : '몫',
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                  color:
                                                      const Color(0xFF60706D))),
                                      Expanded(
                                          child: _inkPad(step,
                                              remainder: remainder)),
                                    ])),
                              ],
                            ]))
                      else if (_settings.operation.isRational && _rationalKeyboard)
                        Positioned(
                          top: top + 220, left: 28, right: 28,
                          child: Center(child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: TextField(
                              key: ValueKey('rational-answer-$step'),
                              autofocus: true,
                              readOnly: _submitting,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.done,
                              decoration: const InputDecoration(labelText: '내 답', hintText: '예: -1/2, 0.5, 0.(3)'),
                              onChanged: (text) {
                                if (_done || _position != step || _submitting) return;
                                setState(() {
                                  final value = parseRationalAnswer(text);
                                  _inkStep = text.trim().isEmpty ? -1 : step;
                                  _firstInkMs = value == null || (_byTime && _stopNow) ? null : _itemClock.elapsedMilliseconds;
                                  _answer..clear()..write(value?.toString() ?? '');
                                });
                              },
                              onSubmitted: (_) => _submit(skip: false),
                            ),
                          )),
                        )
                      else
                        Positioned.fill(child: _inkPad(step)),
                      Positioned(
                        top: top + 8,
                        left: MediaQuery.paddingOf(context).left + 20,
                        right: MediaQuery.paddingOf(context).right + 20,
                        child: Row(
                          children: [
                            StudentBackButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                            ),
                            const Spacer(),
                            if (_byTime)
                              const Icon(Icons.timer_outlined,
                                  size: 16, color: Color(0xFF60706D)),
                            if (_byTime) const SizedBox(width: 4),
                            Text(timeLeft ?? '$step/$_questionLimit',
                                semanticsLabel: timeLeft == null
                                    ? null
                                    : '전체 남은 시간 $timeLeft',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                  color: const Color(0xFF17201F),
                                  fontWeight: FontWeight.w700,
                                )),
                          ],
                        ),
                      ),
                      Positioned(
                        top: top + 76,
                        right: MediaQuery.paddingOf(context).right + 20,
                        child: IgnorePointer(
                            child: Semantics(
                          label: '남은 생명력 $_lives / 3',
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            for (var i = 0; i < 3; i++) ...[
                              if (i > 0) const SizedBox(height: 2),
                              Icon(
                                  i < _lives
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 16,
                                  color: i < _lives
                                      ? YggGlassTokens.confirmActionColor
                                      : Colors.black26),
                            ],
                          ]),
                        )),
                      ),
                      Positioned(
                        left: MediaQuery.paddingOf(context).left + 8,
                        right: MediaQuery.paddingOf(context).right + 8,
                        bottom: bottom + 8,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (_settings.operation.isRational)
                              IconButton(
                                tooltip: _rationalKeyboard ? '필기로 답 쓰기' : '키보드로 답 입력',
                                icon: Icon(_rationalKeyboard ? Icons.edit_outlined : Icons.keyboard_outlined),
                                onPressed: _submitting ? null : () {
                                  FocusScope.of(context).unfocus();
                                  setState(() {
                                    _rationalKeyboard = !_rationalKeyboard;
                                    _inkStep = -1;
                                    _firstInkMs = null;
                                    _answer.clear();
                                  });
                                },
                              ),
                            if (_comboChallenge)
                              Flexible(
                                child: IgnorePointer(
                                  child: AdditionComboIndicator(
                                    streak: _streak,
                                    feedback: _comboFeedback,
                                  ),
                                ),
                              )
                            else if (step == 1)
                              Flexible(
                                child: TextButton.icon(
                                  onPressed: _submitting
                                      ? null
                                      : () => setState(
                                          () => _comboChallenge = true),
                                  icon: const Icon(
                                      Icons.stacked_line_chart_rounded,
                                      size: 18),
                                  label: const Text('콤보 도전'),
                                  style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF60706D)),
                                ),
                              ),
                            const SizedBox(width: 8),
                            TextbookSolveFabBar(
                              pendingCount: _lastInkMs == null ? 0 : 1,
                              grading: _submitting,
                              onGrade: () => unawaited(_submit(skip: false)),
                              gradeLabel: '제출',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ));
  }

  Widget _result(ThemeData theme) {
    final accuracy = _graded == 0
        ? '—'
        : '${(100 * _correct / _graded).toStringAsFixed(1)}%';
    final skills = {
      '잘하는 부분': _labels(['provisionally_strong', 'mastered_in_scope']),
      '추가 연습이 필요한 부분': _labels(['weak_candidate']),
      '더 확인할 부분': _labels(['insufficient', 'developing', 'unmeasured']),
    }..removeWhere((_, labels) => labels.isEmpty);
    const accent = YggGlassTokens.confirmActionColor;
    final text = theme.textTheme;
    return Scaffold(
      body: SafeArea(
          child: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Align(
                alignment: Alignment.centerLeft,
                child: StudentBackButton(
                    onPressed: () => Navigator.of(context).maybePop()))),
        Expanded(
            child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                children: [
              Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              const Icon(Icons.functions_rounded,
                                  size: 18, color: accent),
                              const SizedBox(width: 6),
                              Text('${_settings.operation.shortLabel} 테스트 결과',
                                  style: text.labelLarge?.copyWith(
                                      color: accent,
                                      fontWeight: FontWeight.w700)),
                            ]),
                            const SizedBox(height: 8),
                            Text(_statusLabel,
                                style: text.headlineMedium
                                    ?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 24),
                            YggGroupedCard(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Wrap(
                                          alignment: WrapAlignment.spaceBetween,
                                          spacing: 24,
                                          runSpacing: 16,
                                          children: [
                                            _resultMetric(
                                                theme, '정답률', accuracy,
                                                primary: true),
                                            _resultMetric(
                                                theme,
                                                '풀이 시간',
                                                _clock(_session
                                                    .elapsedMilliseconds)),
                                          ]),
                                      const SizedBox(height: 16),
                                      const Divider(height: 1),
                                      const SizedBox(height: 16),
                                      Text(
                                          '채점 $_graded문항  ·  정답 $_correct문항  ·  건너뜀 $_skipped문항',
                                          style: text.bodyMedium),
                                      if (_unreadable > 0)
                                        Text('필기 인식 미확인 $_unreadable문항',
                                            style: text.bodyMedium),
                                    ])),
                            if (_comboChallenge) ...[
                              const SizedBox(height: 16),
                              _comboResult(theme)
                            ],
                            const SizedBox(height: 24),
                            YggLabeledCardSection(
                                label: _reviewItems.isEmpty
                                    ? '재연습 기록'
                                    : '다시 풀어볼 문제',
                                centerLabel: false,
                                child: YggGroupedCard(
                                  padding: const EdgeInsets.all(20),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                            '재연습 ${_reviewItems.length}점 · 시간 초과 $_timeouts회',
                                            style: text.titleMedium?.copyWith(
                                                fontWeight: FontWeight.w700)),
                                        for (final row in _reviewItems) ...[
                                          const SizedBox(height: 12),
                                          Row(children: [
                                            Expanded(
                                                child: Text(
                                                    '${row['expression']}'
                                                        .replaceAll('+', ' + '),
                                                    style: text.titleMedium)),
                                            const SizedBox(width: 12),
                                            Text(
                                                switch (row['reason']) {
                                                  'timeout'
                                                      when row['correct'] ==
                                                          true =>
                                                    '정답 · 시간 초과',
                                                  'timeout'
                                                      when row['inputState'] ==
                                                          'blank' =>
                                                    '무응답 · 시간 초과',
                                                  'timeout' => '시간 초과',
                                                  'wrong' => '오답',
                                                  _ => '건너뜀',
                                                },
                                                style: text.bodyMedium),
                                          ]),
                                        ],
                                      ]),
                                )),
                            const SizedBox(height: 24),
                            YggLabeledCardSection(
                                label: '유형별 분석',
                                centerLabel: false,
                                child: YggGroupedCard(
                                  padding: const EdgeInsets.all(20),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (skills.isEmpty)
                                          Text(_graded == 0
                                              ? '채점된 답이 없어 이번에는 유형별 강약을 판단하기 어려워요.'
                                              : '유형별 강약을 판단하려면 풀이 기록이 더 필요해요.'),
                                        for (final entry in skills.entries)
                                          _block(entry.key, entry.value),
                                        if (_adaptive && skills.isNotEmpty)
                                          Text('이번에 푼 문항을 기준으로 분석했어요.',
                                              style: text.bodySmall),
                                      ]),
                                )),
                            if (_saveNote.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Text(_saveNote),
                              if (widget.group.children.isNotEmpty)
                                Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton(
                                        onPressed: _saving ? null : _persist,
                                        child: const Text('저장 다시 시도'))),
                            ],
                          ]))),
            ])),
      ])),
    );
  }

  Widget _resultMetric(ThemeData theme, String label, String value,
      {bool primary = false}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label,
          style: theme.textTheme.labelLarge?.copyWith(color: theme.hintColor)),
      const SizedBox(height: 4),
      Text(value,
          style: (primary
                  ? theme.textTheme.displaySmall
                  : theme.textTheme.headlineMedium)
              ?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()])),
    ]);
  }

  String get _statusLabel {
    return switch (_status) {
      'timed_out' => '시간이 끝났습니다',
      'exhausted' => '조건에 맞는 문항이 더 없습니다',
      'out_of_lives' => '생명력을 모두 사용했어요',
      'invalid_item' => '문항의 연산식을 확인할 수 없습니다',
      'stopped' => '시험을 중단했어요',
      _ => '테스트를 마쳤습니다',
    };
  }

  Widget _comboResult(ThemeData theme) {
    final tier = AdditionComboTier.reached(_bestStreak);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: YggGlassTokens.confirmActionColor.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('이번 판 최고 콤보', style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('$_bestStreak연속',
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              if (tier != null)
                Text(tier.label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    )),
            ],
          ),
          if (_graded + _skipped > 0)
            Text('마지막 제출 · $_comboFeedback', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _block(String title, List<String> lines) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(lines.isEmpty ? '해당 없음' : lines.join('\n')),
        ],
      ),
    );
  }

  String _clock(int ms, {bool roundUp = false}) {
    final total = ms <= 0 ? 0 : (ms + (roundUp ? 999 : 0)) ~/ 1000;
    final minutes = total ~/ 60;
    final seconds = total % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}
