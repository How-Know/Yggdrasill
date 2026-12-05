import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as mlkit;

import '../services/apple_pencil_undo.dart';
import '../services/handwriting_ink_png.dart';
import '../services/latex_linear.dart';
import '../services/myscript_math.dart';
import 'pencil_ink_history.dart';

/// ML Kit 모델과 인식기를 앱 전체에서 한 번만 준비해 재사용한다.
///
/// 문항을 바꿀 때마다 새 인식기를 만들면 iOS에서 모델 다운로드가 중복되거나
/// 메모리 매핑이 실패할 수 있다.
class _DigitalInkService {
  _DigitalInkService._();

  static final instance = _DigitalInkService._();
  static const model = 'en-US';
  static const _channel = MethodChannel(
    'google_mlkit_digital_ink_recognizer',
  );

  mlkit.DigitalInkRecognizer? _recognizer;
  Future<mlkit.DigitalInkRecognizer>? _initializing;

  Future<mlkit.DigitalInkRecognizer> prepare({
    required VoidCallback onDownloading,
  }) {
    final ready = _recognizer;
    if (ready != null) return Future.value(ready);
    final running = _initializing;
    if (running != null) return running;

    final future = _prepare(onDownloading);
    _initializing = future;
    future.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {
        _initializing = null;
      },
    );
    return future;
  }

  Future<mlkit.DigitalInkRecognizer> _prepare(
    VoidCallback onDownloading,
  ) async {
    final manager = mlkit.DigitalInkRecognizerModelManager();
    var downloaded = await manager
        .isModelDownloaded(model)
        .timeout(const Duration(seconds: 10));
    if (!downloaded) {
      onDownloading();
      final ok = await manager
          .downloadModel(model, isWifiRequired: false)
          .timeout(const Duration(seconds: 75));
      if (!ok) throw StateError('모델 다운로드가 완료되지 않았습니다.');
      downloaded = await manager
          .isModelDownloaded(model)
          .timeout(const Duration(seconds: 10));
    }
    if (!downloaded) throw StateError('다운로드된 필기 모델을 찾지 못했습니다.');

    final recognizer = mlkit.DigitalInkRecognizer(languageCode: model);
    _recognizer = recognizer;
    return recognizer;
  }

  /// 플러그인 0.15.0은 iOS가 정수 score를 반환하면 이를 double로 직접
  /// 캐스팅하다 예외를 낸다. 수정 버전이 배포될 때까지 동일 네이티브 채널을
  /// 호출하되 num 타입을 허용해 정상 인식 결과를 보존한다.
  Future<List<String>> recognize(
    mlkit.DigitalInkRecognizer recognizer,
    mlkit.Ink ink,
    mlkit.DigitalInkRecognitionContext context,
  ) async {
    final result = await _channel.invokeMethod<List<dynamic>>(
          'vision#startDigitalInkRecognizer',
          <String, dynamic>{
            'id': recognizer.id,
            'ink': ink.toJson(),
            'context': context.toJson(),
            'model': model,
          },
        ) ??
        const <dynamic>[];

    return result
        .whereType<Map<dynamic, dynamic>>()
        .map((candidate) => candidate['text'])
        .whereType<String>()
        .toList(growable: false);
  }
}

/// 벤치마크·디버그용 — 저장된 필기 스냅샷의 획을 ML Kit 로 직접 인식한다.
/// 스냅샷 payload 의 strokes({x:[],y:[],t:[]}) 형식을 그대로 받는다.
Future<List<String>> debugRecognizeStrokesWithMlKit({
  required List<Map<String, dynamic>> strokes,
  required double canvasWidth,
  required double canvasHeight,
}) async {
  final recognizer =
      await _DigitalInkService.instance.prepare(onDownloading: () {});
  final ink = mlkit.Ink();
  for (final s in strokes) {
    final xs = (s['x'] as List?) ?? const [];
    final ys = (s['y'] as List?) ?? const [];
    final ts = (s['t'] as List?) ?? const [];
    final stroke = mlkit.Stroke();
    final n = math.min(xs.length, ys.length);
    for (var i = 0; i < n; i++) {
      stroke.points.add(mlkit.StrokePoint(
        x: (xs[i] as num).toDouble(),
        y: (ys[i] as num).toDouble(),
        t: i < ts.length ? (ts[i] as num).toInt() : 0,
      ));
    }
    if (stroke.points.isNotEmpty) ink.strokes.add(stroke);
  }
  final context = mlkit.DigitalInkRecognitionContext(
    writingArea: mlkit.WritingArea(width: canvasWidth, height: canvasHeight),
  );
  return _DigitalInkService.instance.recognize(recognizer, ink, context);
}

/// 애플펜슬(터치) 필기 → ML Kit 온디바이스 인식.
///
/// 이미 써 둔 글씨 위를 펜을 떼지 않고 좌우로 문지르면 문지른 획과 겹친 글자 묶음을
/// 함께 지운다. iOS에서는 끝난 획과 문지르기 삭제를 모두 시스템 실행 취소에 올려
/// 펜슬 프로를 쥐면 나오는 슬라이더나 하단 지우기 버튼으로 한 번에 되돌릴 수 있다.
///
/// 획이 멈추면 잠시 후 자동으로 인식해 [onRecognized]로 전달한다.
/// 인식 결과는 화면에 즉시 표시되므로 학생이 틀린 인식을 바로 고칠 수 있다.
typedef HandwritingRecognizedCallback = void Function(
  String text, {
  String? sourceLatex,
});

class PencilInputPad extends StatefulWidget {
  const PencilInputPad({
    super.key,
    required this.onRecognized,
    this.candidateSelector,
    this.remoteRecognizer,
    this.onSnapshot,
    this.onRecognizingChanged,
    this.onStrokeStart,
    this.onInkCommitted,
    this.allowInkWhilePreparing = false,
    this.height = 220,
    this.showControls = true,
    this.showEmptyHint = true,
    this.showModelError = true,
    this.embedded = false,
    this.stylusOnly = false,
    this.allowDesktopPointer = true,
  });

  /// [text]는 채점·저장용 선형 표기, [sourceLatex]는 MyScript가 반환한
  /// 구조 보존 원문이다. ML Kit/VLM 결과에는 sourceLatex가 없다.
  final HandwritingRecognizedCallback onRecognized;

  /// 인식 후보 목록에서 답으로 쓸 후보를 고른다.
  /// null 반환 = "답 형태 후보 없음" → [remoteRecognizer] 폴백을 시도한다.
  /// 콜백 자체가 null이면 첫 번째 후보를 쓴다.
  final String? Function(List<String> candidates)? candidateSelector;

  /// VLM 2차 인식 폴백. 온디바이스 후보가 전부 답 형태가 아니거나
  /// 인식이 실패했을 때, 필기 렌더 PNG 를 넘기면 인식 텍스트를 돌려준다.
  final Future<String?> Function(Uint8List png)? remoteRecognizer;

  /// 인식을 시도할 때마다(실패 포함) 필기 스냅샷을 전달한다.
  /// 호출부가 문항별로 보관해 두면 패드가 언마운트된 뒤에도
  /// 신고(필기 인식 불량)에 첨부할 수 있다.
  final ValueChanged<Map<String, dynamic>>? onSnapshot;

  /// 인식 시작·종료를 알린다. 호출부가 문항 카드에 "인식 중"을 띄울 때 쓴다.
  /// 패드가 사라진 뒤 끝나는 인식도 알려야 하므로 언마운트 후에도 호출된다.
  final ValueChanged<bool>? onRecognizingChanged;

  /// 이 패드에서 새 필기 획이 시작될 때 호출된다.
  /// 한 화면에 여러 문항 패드가 놓일 때 활성 문항을 맞추는 용도다.
  final VoidCallback? onStrokeStart;
  final ValueChanged<bool>? onInkCommitted;
  /// 원격 인식 경로가 있는 시간제 문항은 로컬 모델 준비 중에도 필기를 받는다.
  final bool allowInkWhilePreparing;

  final double height;
  final bool showControls;
  final bool showEmptyHint;
  final bool showModelError;
  final bool embedded;

  /// true 면 애플펜슬(스타일러스)만 필기로 받고 손가락 터치는 스크롤에 넘긴다.
  final bool stylusOnly;
  final bool allowDesktopPointer;

  static bool get supported =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  @override
  State<PencilInputPad> createState() => PencilInputPadState();
}

class PencilInputPadState extends State<PencilInputPad> {
  /// 획이 끝난 뒤 이 시간 동안 새 입력이 없어야 인식을 시작한다.
  /// 여러 획으로 된 글자(예: 4, 분수)를 쓰는 도중 잘려 인식되는 것을 막는다.
  static const Duration recognitionDelay = Duration(seconds: 2);

  final PencilInkHistory _ink = PencilInkHistory();
  final ApplePencilUndoLedger _pencilUndo = ApplePencilUndoLedger();

  List<List<Offset>> get _strokes => _ink.strokes;
  List<List<int>> get _strokeTimes => _ink.times;
  List<List<double>> get _strokePressures => _ink.pressures;
  int? _activePointer;

  /// 현재 획을 그리는 포인터가 스타일러스(애플펜슬)인지.
  bool _activeIsStylus = false;

  /// 동시에 내려온 손가락(터치) 포인터 수. 스타일러스 세션이 아닐 때
  /// 2개 이상이면 필기를 막고(두 손가락 스와이프용) 진행 중 획을 취소한다.
  int _touchPointerCount = 0;

  /// 앱 세션에서 스타일러스가 한 번이라도 감지되면 true (팜 리젝션).
  /// 이후 손가락·손바닥 터치는 필기로 받지 않는다. 펜슬이 없는 기기는
  /// 스타일러스가 감지되지 않으므로 손가락 필기가 그대로 동작한다.
  static bool _stylusSeen = false;

  mlkit.DigitalInkRecognizer? _recognizer;

  /// MyScript iink 수식 인식 사용 가능 여부 (인증서 있을 때만 true).
  /// true 면 온디바이스 1차 인식을 ML Kit 대신 MyScript 가 맡는다.
  bool _myscriptReady = false;
  bool _modelReady = false;
  bool get _canWrite => _modelReady ||
      (widget.allowInkWhilePreparing && widget.remoteRecognizer != null);
  bool _modelDownloading = false;
  String? _modelError;
  String? _recognitionError;
  bool _recognizing = false;
  Completer<void>? _recognitionDone;

  /// 인식 중에 이어 쓴 획이 있어 끝난 뒤 한 번 더 돌려야 하는지.
  bool _rerunRequested = false;

  /// 획이 바뀔 때마다 올라간다. 같은 획을 두 번 인식하지 않기 위한 기준.
  int _strokeRevision = 0;

  /// 마지막으로 인식을 시작한 시점의 [_strokeRevision].
  int _recognizedRevision = -1;
  Timer? _debounce;
  Size _canvasSize = Size.zero;

  /// 인식 도중 문항을 옮기면 패드가 폐기되므로, 결과를 넘길 콜백은
  /// 인식 시작 시점에 붙잡아 둔다 (폐기 뒤에도 답이 전달되도록).
  HandwritingRecognizedCallback? _activeOnRecognized;
  ValueChanged<Map<String, dynamic>>? _activeOnSnapshot;
  ValueChanged<bool>? _activeOnRecognizingChanged;

  /// 마지막 인식 시점의 필기 스냅샷 — 신고(필기 인식 불량) 첨부용.
  Map<String, dynamic>? _lastRecognitionSnapshot;

  /// 마지막 인식 이후 획이 바뀌었는지. 스냅샷의 획·후보 정합성 판단용.
  bool _strokesDirty = false;

  @override
  void initState() {
    super.initState();
    ApplePencilUndo.bind(
      owner: this,
      onUndo: _applyPencilUndo,
      onRedo: _applyPencilRedo,
    );
    _prepareModel();
  }

  Future<void> _prepareModel() async {
    if (!PencilInputPad.supported) {
      setState(() => _modelError = '이 기기에서는 필기 인식을 지원하지 않아요.');
      return;
    }
    setState(() {
      _modelReady = false;
      _modelDownloading = false;
      _modelError = null;
    });
    // MyScript(iink) 가용성 확인 — 인증서가 있으면 즉시 필기 가능 상태가 된다.
    // ML Kit 준비(모델 다운로드 포함)는 그대로 병행한다 (폴백·벤치마크용).
    unawaited(
      MyScriptMath.instance.available().then((ok) {
        if (!ok || !mounted) return;
        setState(() {
          _myscriptReady = true;
          _modelReady = true;
          _modelError = null;
        });
      }),
    );
    try {
      final recognizer = await _DigitalInkService.instance.prepare(
        onDownloading: () {
          if (mounted) setState(() => _modelDownloading = true);
        },
      );
      if (!mounted) return;
      setState(() {
        _recognizer = recognizer;
        _modelReady = true;
        _modelDownloading = false;
      });
    } catch (e, stack) {
      debugPrint('Digital ink model preparation failed: $e\n$stack');
      if (!mounted) return;
      setState(() {
        _modelDownloading = false;
        // MyScript 가 준비됐으면 ML Kit 실패는 치명적이지 않다.
        if (!_myscriptReady) {
          _modelError = e is TimeoutException
              ? '필기 모델 다운로드가 지연되고 있어요.'
              : '필기 모델을 준비하지 못했어요.';
        }
      });
    }
  }

  @override
  void dispose() {
    ApplePencilUndo.unbind(this);
    _debounce?.cancel();
    // 대기 중인 획을 그냥 버리면 학생이 쓴 답이 사라진다. 폐기 직전에
    // 인식을 걸어 두면 결과는 붙잡아 둔 콜백으로 전달된다.
    unawaited(flushRecognition());
    // 인식기는 앱 전체에서 재사용하므로 여기서 닫지 않는다.
    super.dispose();
  }

  /// 2초 대기를 건너뛰고 지금 즉시 인식한다. 문항을 옮기거나 채점하기 직전에
  /// 호출하면 마지막 획까지 답에 반영된다. 인식할 새 획이 없으면 아무것도
  /// 하지 않고, 이미 인식 중이면 끝난 뒤 한 번 더 돌린다.
  Future<void> flushRecognition() {
    _debounce?.cancel();
    if (_recognitionDone case final pending?) {
      if (_recognizedRevision != _strokeRevision) _rerunRequested = true;
      return pending.future;
    }
    if (_strokes.isEmpty || _recognizedRevision == _strokeRevision) {
      return Future<void>.value();
    }
    // setState 콜백이나 dispose 안에서 불릴 수 있어 한 틱 미뤄 시작한다.
    return Future<void>.microtask(_recognize);
  }

  bool get isWriting => _activePointer != null;

  /// 기기가 실제 압력을 주는 경우 0~1로 정규화, 아니면 -1(정보 없음).
  double _normalizedPressure(PointerEvent event) {
    final range = event.pressureMax - event.pressureMin;
    if (range <= 0) return -1;
    final value = (event.pressure - event.pressureMin) / range;
    if (!value.isFinite) return -1;
    return value.clamp(0.0, 1.0).toDouble();
  }

  void _startStroke(Offset position, int timestamp, double pressure) {
    ApplePencilUndo.bind(
      owner: this,
      onUndo: _applyPencilUndo,
      onRedo: _applyPencilRedo,
    );
    widget.onStrokeStart?.call();
    _debounce?.cancel();
    _strokesDirty = true;
    _strokeRevision++;
    setState(() {
      _ink.beginStroke(position, timestamp, pressure);
    });
  }

  void _extendStroke(Offset position, int timestamp, double pressure) {
    if (_strokes.isEmpty) return;
    if (!_ink.extendStroke(position, timestamp, pressure)) return;
    setState(() {});
  }

  /// 펜을 떼 획이 확정되면 좌우 문지르기 지우개인지 먼저 판정하고,
  /// 일반 획이거나 지워진 글자 묶음을 애플 펜슬 실행 취소 스택에 올린다.
  void _commitFinishedStroke() {
    if (_strokes.isEmpty) return;
    final outcome = _ink.commitOpenStroke();
    if (outcome == PencilCommitOutcome.none) return;
    if (outcome == PencilCommitOutcome.erased) {
      _strokesDirty = true;
      _strokeRevision++;
      _recognitionError = null;
      setState(() {});
    }
    if (!ApplePencilUndo.enabled) return;
    _pencilUndo.beginPush();
    final epoch = _pencilUndo.epoch;
    unawaited(() async {
      final registered = await ApplePencilUndo.push();
      if (!mounted) return;
      final popNow = _pencilUndo.finishPush(
        registered: registered,
        epoch: epoch,
      );
      if (!popNow) return;
      final handled = await ApplePencilUndo.noteLocalUndo();
      if (mounted && !handled) _pencilUndo.levels++;
    }());
  }

  void _endStroke() {
    _debounce?.cancel();
    widget.onInkCommitted?.call(_strokes.isNotEmpty);
    if (_strokes.isEmpty) {
      _recognizedRevision = _strokeRevision;
      _recognitionError = null;
      widget.onRecognized('');
      return;
    }
    _debounce = Timer(recognitionDelay, _recognize);
  }

  /// 두 손가락 제스처가 시작되면 방금 시작한 획을 버린다.
  void _cancelActiveStroke() {
    _debounce?.cancel();
    _activePointer = null;
    if (_strokes.isEmpty) return;
    _ink.cancelOpenStroke();
    _strokeRevision++;
    setState(() {});
  }

  /// up/cancel 공통 처리 — 터치 카운트를 줄이고 진행 중 획을 마감한다.
  void _handlePointerEnd(PointerEvent event) {
    final isStylus = event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (!isStylus) {
      _touchPointerCount = (_touchPointerCount - 1).clamp(0, 10).toInt();
    }
    if (_activePointer != event.pointer) return;
    _activePointer = null;
    _commitFinishedStroke();
    _endStroke();
  }

  /// MyScript 네이티브 브리지에 넘길 획 페이로드.
  List<Map<String, dynamic>> _myscriptStrokesPayload() =>
      <Map<String, dynamic>>[
        for (var i = 0; i < _strokes.length; i++)
          <String, dynamic>{
            'x': <double>[for (final p in _strokes[i]) p.dx],
            'y': <double>[for (final p in _strokes[i]) p.dy],
            't': List<int>.of(_strokeTimes[i]),
          },
      ];

  Future<void> _recognize() async {
    if (_strokes.isEmpty) return;
    if (!_canWrite) return;
    // 이 획으로 이미 인식했거나 인식하고 있으면 다시 돌릴 이유가 없다.
    if (_recognizedRevision == _strokeRevision) return;
    if (_recognizing) {
      // 인식 중에 이어 쓴 획 — 지금 끼어들지 말고 끝난 뒤 다시 돌린다.
      _rerunRequested = true;
      return;
    }
    _activeOnRecognized = widget.onRecognized;
    _activeOnSnapshot = widget.onSnapshot;
    _activeOnRecognizingChanged = widget.onRecognizingChanged;
    _recognizing = true;
    _recognitionDone = Completer<void>();
    _recognitionError = null;
    if (mounted) setState(() {});
    _activeOnRecognizingChanged?.call(true);
    try {
      do {
        _rerunRequested = false;
        if (mounted) {
          _activeOnRecognized = widget.onRecognized;
          _activeOnSnapshot = widget.onSnapshot;
        }
        _recognizedRevision = _strokeRevision;
        await _recognizeOnce();
      } while (_rerunRequested && _strokes.isNotEmpty);
    } finally {
      _recognizing = false;
      _recognitionDone?.complete();
      _recognitionDone = null;
      _rerunRequested = false;
      if (mounted) setState(() {});
      _activeOnRecognizingChanged?.call(false);
    }
  }

  Future<void> _recognizeOnce() async {
    final startRevision = _strokeRevision;
    final recognizer = _recognizer;
    final onRecognized = _activeOnRecognized ?? widget.onRecognized;
    try {
      var candidates = const <String>[];
      var engine = 'mlkit';
      String? myscriptLatex;

      // 1차: MyScript iink 수식 인식 (인증서가 있을 때만).
      if (_myscriptReady) {
        final latex = await MyScriptMath.instance
            .recognizeLatex(_myscriptStrokesPayload());
        final linear = latex == null ? '' : latexToLinear(latex);
        if (linear.isNotEmpty) {
          candidates = <String>[linear];
          engine = 'myscript';
          myscriptLatex = latex;
        }
      }

      // MyScript 미사용·실패 시 기존 ML Kit 경로.
      if (candidates.isEmpty && recognizer != null) {
        engine = 'mlkit';
        final ink = mlkit.Ink();
        for (var i = 0; i < _strokes.length; i++) {
          final stroke = mlkit.Stroke();
          for (var j = 0; j < _strokes[i].length; j++) {
            stroke.points.add(mlkit.StrokePoint(
              x: _strokes[i][j].dx,
              y: _strokes[i][j].dy,
              t: _strokeTimes[i][j],
            ));
          }
          ink.strokes.add(stroke);
        }
        final context = mlkit.DigitalInkRecognitionContext(
          writingArea: mlkit.WritingArea(
            width: _canvasSize.width,
            height: _canvasSize.height,
          ),
        );
        candidates = await _DigitalInkService.instance.recognize(
          recognizer,
          ink,
          context,
        );
      }
      String selected = '';
      var needFallback = candidates.isEmpty;
      if (candidates.isNotEmpty) {
        if (widget.candidateSelector != null) {
          final picked = widget.candidateSelector!(candidates)?.trim();
          if (picked == null || picked.isEmpty) {
            // 온디바이스 후보 전부가 답 형태가 아님 → VLM 폴백 시도.
            selected = candidates.first.trim();
            needFallback = true;
          } else {
            selected = picked;
          }
        } else {
          selected = candidates.first.trim();
        }
      }
      var usedRemote = false;
      if (needFallback) {
        final remote = await _tryRemoteRecognize();
        if (remote != null) {
          selected = remote;
          usedRemote = true;
        }
      }
      if (_strokeRevision != startRevision) {
        if (_strokes.isNotEmpty) _rerunRequested = true;
        return;
      }
      _publishSnapshot(
        candidates,
        recognizedText: selected,
        usedRemoteFallback: usedRemote,
        engine: engine,
        myscriptLatex: myscriptLatex,
      );
      if (selected.isEmpty) return;
      onRecognized(
        selected,
        sourceLatex: usedRemote ? null : myscriptLatex,
      );
    } catch (e, stack) {
      debugPrint('Digital ink recognition failed: $e\n$stack');
      // 온디바이스 인식 자체가 실패해도 VLM 폴백은 시도한다.
      final remote = await _tryRemoteRecognize();
      if (_strokeRevision != startRevision) {
        if (_strokes.isNotEmpty) _rerunRequested = true;
        return;
      }
      if (remote != null) {
        _publishSnapshot(
          const <String>[],
          recognizedText: remote,
          usedRemoteFallback: true,
        );
        onRecognized(remote);
      } else {
        // 인식 실패도 신고 대상이므로 획 스냅샷은 남긴다.
        _publishSnapshot(const <String>[]);
        if (mounted) {
          setState(() => _recognitionError = '인식하지 못했어요. 다시 써 주세요.');
        }
      }
    }
  }

  void _clear() {
    _debounce?.cancel();
    _strokeRevision++;
    _pencilUndo.reset();
    unawaited(ApplePencilUndo.reset());
    setState(() {
      _ink.clear();
    });
  }

  void _applyPencilUndo() {
    if (!mounted) return;
    _pencilUndo.notePopped();
    _undo(fromPlatform: true);
  }

  void _applyPencilRedo() {
    if (!mounted) return;
    _pencilUndo.noteRedone();
    if (!_ink.redo(strokeOpen: _activePointer != null)) return;
    _strokesDirty = true;
    _strokeRevision++;
    setState(() {});
    _endStroke();
  }

  void _undo({bool fromPlatform = false}) {
    if (!_ink.undo(strokeOpen: _activePointer != null)) return;
    _strokesDirty = true;
    _strokeRevision++;
    setState(() {});
    _endStroke();
    if (fromPlatform) return;
    if (_pencilUndo.levels > 0) {
      unawaited(() async {
        final handled = await ApplePencilUndo.noteLocalUndo();
        if (!mounted || !handled) return;
        _pencilUndo.notePopped();
      }());
      return;
    }
    _pencilUndo.buttonUndoWhilePushPending();
  }

  bool undoStroke() {
    _undo();
    return _strokes.isNotEmpty;
  }

  void clearStrokes() => _clear();

  /// VLM 2차 인식 폴백. 현재 획을 PNG 로 렌더해 [widget.remoteRecognizer]에
  /// 넘긴다. 실패·타임아웃·빈 결과는 모두 null (호출부가 기존 동작 유지).
  Future<String?> _tryRemoteRecognize() async {
    final recognizer = widget.remoteRecognizer;
    if (recognizer == null || _strokes.isEmpty) return null;
    try {
      // await 중 학생이 이어 쓸 수 있으므로 획을 복사해 렌더한다.
      final png = await renderHandwritingPng(
        strokes: <List<Offset>>[for (final s in _strokes) List.of(s)],
        canvasSize: _canvasSize,
      );
      if (png == null) return null;
      final text = await recognizer(png).timeout(const Duration(seconds: 12));
      final trimmed = text?.trim() ?? '';
      return trimmed.isEmpty ? null : trimmed;
    } catch (e) {
      debugPrint('Remote handwriting fallback failed: $e');
      return null;
    }
  }

  /// 인식 시도 직후 스냅샷을 갱신하고 호출부에 전달한다.
  void _publishSnapshot(
    List<String> candidates, {
    String recognizedText = '',
    bool usedRemoteFallback = false,
    String engine = 'mlkit',
    String? myscriptLatex,
  }) {
    final snapshot = _buildSnapshot(
      candidates,
      recognizedText: recognizedText,
      usedRemoteFallback: usedRemoteFallback,
      engine: engine,
      myscriptLatex: myscriptLatex,
    );
    _lastRecognitionSnapshot = snapshot;
    _strokesDirty = false;
    (_activeOnSnapshot ?? widget.onSnapshot)?.call(snapshot);
  }

  Map<String, dynamic> _buildSnapshot(
    List<String> candidates, {
    String recognizedText = '',
    bool usedRemoteFallback = false,
    String engine = 'mlkit',
    String? myscriptLatex,
  }) {
    return <String, dynamic>{
      'canvas_width': _canvasSize.width,
      'canvas_height': _canvasSize.height,
      'engine': engine,
      'model':
          engine == 'myscript' ? 'myscript-math2' : _DigitalInkService.model,
      if (myscriptLatex != null) 'myscript_latex': myscriptLatex,
      'recognized_candidates': candidates,
      'recognized_text': recognizedText,
      if (usedRemoteFallback) 'used_remote_fallback': true,
      'captured_at': DateTime.now().toUtc().toIso8601String(),
      'strokes': <Map<String, dynamic>>[
        for (var i = 0; i < _strokes.length; i++)
          <String, dynamic>{
            'x': [for (final p in _strokes[i]) _round2(p.dx)],
            'y': [for (final p in _strokes[i]) _round2(p.dy)],
            't': _strokeTimes[i],
            'p': [for (final v in _strokePressures[i]) _round2(v)],
          },
      ],
    };
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;

  /// 신고(필기 인식 불량) 첨부용 필기 데이터.
  ///
  /// 마지막 인식 이후 획이 그대로면 그 스냅샷을(획·후보 정합), 인식 전에
  /// 획이 바뀌었으면 현재 획을 후보 없이 돌려준다. 획을 모두 지웠으면
  /// 마지막 인식 스냅샷. 필기 이력이 전혀 없으면 null.
  Map<String, dynamic>? get handwritingReportPayload {
    if (_strokes.isEmpty) return _lastRecognitionSnapshot;
    if (!_strokesDirty && _lastRecognitionSnapshot != null) {
      return _lastRecognitionSnapshot;
    }
    return _buildSnapshot(const <String>[]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (_modelError != null && !_canWrite) {
      if (!widget.showModelError) {
        return SizedBox(height: widget.height);
      }
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$_modelError\nWi-Fi 연결을 확인한 뒤 다시 시도해 주세요.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.hintColor),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _prepareModel,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('다시 준비하기'),
              ),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: widget.height,
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _canWrite
                      ? (event) {
                          final isStylus = event.kind ==
                                  PointerDeviceKind.stylus ||
                              event.kind == PointerDeviceKind.invertedStylus;
                          if (isStylus) {
                            _stylusSeen = true;
                            // 손가락 획이 그려지던 중이면 버리고 펜슬로 전환.
                            if (_activePointer != null && !_activeIsStylus) {
                              _cancelActiveStroke();
                            }
                            if (_activePointer != null) return;
                            _activePointer = event.pointer;
                            _activeIsStylus = true;
                            _startStroke(
                              event.localPosition,
                              event.timeStamp.inMilliseconds,
                              _normalizedPressure(event),
                            );
                            return;
                          }
                          _touchPointerCount += 1;
                          // 문항 카드 위 오버레이나 펜슬 세션에서는 손가락 터치를
                          // 필기로 받지 않는다 (스크롤·팜 리젝션). 마우스는 데스크톱
                          // 디버그 입력을 위해 허용한다.
                          final isTouch =
                              event.kind == PointerDeviceKind.touch;
                          if ((widget.stylusOnly && (isTouch || !widget.allowDesktopPointer)) || _stylusSeen) {
                            return;
                          }
                          // 두 손가락 이상: 필기 대신 상위 스와이프에 맡긴다.
                          if (_touchPointerCount >= 2) {
                            _cancelActiveStroke();
                            return;
                          }
                          if (_activePointer != null) return;
                          _activePointer = event.pointer;
                          _activeIsStylus = false;
                          _startStroke(
                            event.localPosition,
                            event.timeStamp.inMilliseconds,
                            _normalizedPressure(event),
                          );
                        }
                      : null,
                  onPointerMove: _canWrite
                      ? (event) {
                          if (_activePointer != event.pointer) return;
                          if (!_activeIsStylus && _touchPointerCount >= 2) {
                            return;
                          }
                          _extendStroke(
                            event.localPosition,
                            event.timeStamp.inMilliseconds,
                            _normalizedPressure(event),
                          );
                        }
                      : null,
                  onPointerUp: _canWrite ? _handlePointerEnd : null,
                  onPointerCancel: _canWrite ? _handlePointerEnd : null,
                  child: Container(
                    decoration: BoxDecoration(
                      color: widget.embedded
                          ? Colors.transparent
                          : (isDark
                              ? Colors.white.withValues(alpha: 0.04)
                              : Colors.black.withValues(alpha: 0.03)),
                      borderRadius:
                          BorderRadius.circular(widget.embedded ? 0 : 14),
                      border: widget.embedded
                          ? null
                          : Border.all(
                              color: theme.dividerColor.withValues(alpha: 0.4),
                            ),
                    ),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _StrokePainter(
                          strokes: _strokes,
                          times: _strokeTimes,
                          pressures: _strokePressures,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (!_canWrite)
            Positioned.fill(
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _modelDownloading ? '필기 모델을 처음 다운로드하는 중…' : '필기 인식 준비 중…',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.hintColor),
                    ),
                  ],
                ),
              ),
            ),
          if (_strokes.isEmpty && _canWrite && widget.showEmptyHint)
            Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: Text(
                    '여기에 정답을 써 주세요',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.hintColor),
                  ),
                ),
              ),
            ),
          if (_recognitionError != null)
            Positioned(
              left: 12,
              bottom: 10,
              child: Text(
                _recognitionError!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.error),
              ),
            ),
          if (widget.showControls)
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                children: [
                  if (_recognizing)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  IconButton(
                    tooltip: '되돌리기',
                    onPressed: !_ink.canUndo(strokeOpen: _activePointer != null)
                        ? null
                        : _undo,
                    icon: const Icon(Icons.undo_rounded, size: 20),
                  ),
                  IconButton(
                    tooltip: '모두 지우기',
                    onPressed: _strokes.isEmpty ? null : _clear,
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 연필 느낌의 가변 두께 획 렌더러 — 리본 필 방식.
///
/// 노트앱들이 쓰는 방식과 동일하게, 획의 중심선을 이동평균으로 매끈하게
/// 다듬고 포인트별 반지름(애플펜슬 압력 또는 획 속도 기반)으로 좌우
/// 외곽선을 만든 뒤 **하나의 닫힌 면으로 채운다**. 세그먼트를 이어 붙이는
/// 방식과 달리 두께가 변해도 마디·울퉁불퉁함이 생기지 않는다.
class _StrokePainter extends CustomPainter {
  const _StrokePainter({
    required this.strokes,
    required this.times,
    required this.pressures,
    required this.color,
  });

  final List<List<Offset>> strokes;
  final List<List<int>> times;
  final List<List<double>> pressures;
  final Color color;

  static const double _baseWidth = 3.0;
  static const double _minWidth = 2.1;
  static const double _maxWidth = 4.1;

  double _targetWidth(
    List<Offset> stroke,
    List<int> time,
    List<double> pressure,
    int index,
  ) {
    final p = index < pressure.length ? pressure[index] : -1.0;
    if (p >= 0) {
      // 실제 압력: 살짝 눌러도 최소 두께는 유지.
      return _baseWidth * (0.72 + 0.62 * p);
    }
    if (index == 0 || index >= time.length) return _baseWidth;
    // 속도 폴백 (px/ms): 빠른 획일수록 가늘게.
    final dt = (time[index] - time[index - 1]).abs().clamp(1, 1000);
    final velocity = (stroke[index] - stroke[index - 1]).distance / dt;
    final t = (velocity / 1.6).clamp(0.0, 1.0);
    return _baseWidth * (1.18 - 0.5 * t);
  }

  /// 중심선 위치를 창 크기 5의 이동평균으로 다듬는다.
  /// 시작·끝점은 그대로 두어 획 끝이 뭉개지지 않게 한다.
  List<Offset> _smoothedCenters(List<Offset> stroke) {
    final n = stroke.length;
    if (n < 5) return stroke;
    final out = List<Offset>.of(stroke, growable: false);
    for (var i = 1; i < n - 1; i++) {
      final lo = math.max(0, i - 2);
      final hi = math.min(n - 1, i + 2);
      var sum = Offset.zero;
      for (var j = lo; j <= hi; j++) {
        sum += stroke[j];
      }
      out[i] = sum / (hi - lo + 1).toDouble();
    }
    return out;
  }

  /// 포인트별 반지름 — 목표 두께를 구한 뒤 같은 이동평균으로 다듬는다.
  List<double> _smoothedRadii(
    List<Offset> stroke,
    List<int> time,
    List<double> pressure,
  ) {
    final n = stroke.length;
    final raw = List<double>.generate(
      n,
      (i) => _targetWidth(stroke, time, pressure, i)
          .clamp(_minWidth, _maxWidth)
          .toDouble(),
      growable: false,
    );
    final out = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final lo = math.max(0, i - 2);
      final hi = math.min(n - 1, i + 2);
      var sum = 0.0;
      for (var j = lo; j <= hi; j++) {
        sum += raw[j];
      }
      out[i] = sum / (hi - lo + 1) / 2; // 두께 → 반지름
    }
    return out;
  }

  /// 중심선 좌우로 반지름만큼 벌린 외곽선을 하나의 닫힌 Path로 만든다.
  /// 양 끝은 원(cap)을 같은 Path에 합쳐 이음매 없이 채운다.
  Path _ribbonPath(List<Offset> centers, List<double> radii) {
    final n = centers.length;
    final left = List<Offset>.filled(n, Offset.zero);
    final right = List<Offset>.filled(n, Offset.zero);
    var lastDir = const Offset(1, 0);
    for (var i = 0; i < n; i++) {
      final prev = centers[math.max(0, i - 1)];
      final next = centers[math.min(n - 1, i + 1)];
      var dir = next - prev;
      final len = dir.distance;
      dir = len < 1e-6 ? lastDir : dir / len;
      lastDir = dir;
      final normal = Offset(-dir.dy, dir.dx);
      left[i] = centers[i] + normal * radii[i];
      right[i] = centers[i] - normal * radii[i];
    }

    final path = Path()..moveTo(left[0].dx, left[0].dy);
    for (var i = 1; i < n - 1; i++) {
      final mid = (left[i] + left[i + 1]) / 2;
      path.quadraticBezierTo(left[i].dx, left[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(left[n - 1].dx, left[n - 1].dy);
    path.lineTo(right[n - 1].dx, right[n - 1].dy);
    for (var i = n - 2; i >= 1; i--) {
      final mid = (right[i] + right[i - 1]) / 2;
      path.quadraticBezierTo(right[i].dx, right[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(right[0].dx, right[0].dy);
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    for (var s = 0; s < strokes.length; s++) {
      final stroke = strokes[s];
      final time = s < times.length ? times[s] : const <int>[];
      final pressure = s < pressures.length ? pressures[s] : const <double>[];

      if (stroke.length < 2) {
        if (stroke.isNotEmpty) {
          canvas.drawCircle(stroke.first, _baseWidth * 0.62, paint);
        }
        continue;
      }

      final centers = _smoothedCenters(stroke);
      final radii = _smoothedRadii(centers, time, pressure);
      canvas.drawPath(_ribbonPath(centers, radii), paint);
      // 양 끝 라운드 캡. 리본 Path 에 oval 을 합치면 winding 방향이 반대일 때
      // nonZero 채우기가 상쇄되어 시작점에 흰 구멍이 생기므로 따로 그린다.
      canvas.drawCircle(centers.first, radii.first, paint);
      canvas.drawCircle(centers.last, radii.last, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StrokePainter oldDelegate) => true;
}

class _MultiTargetInkSlot {
  final PencilInkHistory ink = PencilInkHistory();
  int strokeRevision = 0;
  int recognizedRevision = -1;
  Timer? debounce;
  bool recognizing = false;
  bool rerunRequested = false;
  bool strokesDirty = false;
  Map<String, dynamic>? lastSnapshot;
}

/// 한 페이지(원본 보기) 위에서 여러 문항에 걸친 필기를 좌표로 자동 분리해 인식한다.
class MultiTargetPencilOverlay extends StatefulWidget {
  const MultiTargetPencilOverlay({
    super.key,
    required this.resolveTarget,
    required this.canWriteTarget,
    required this.onRecognizedFor,
    this.onTargetFocused,
    this.candidateSelectorFor,
    this.remoteRecognizerFor,
    this.onSnapshotFor,
    this.onRecognizingChangedFor,
    this.stylusOnly = true,
  });

  final String? Function(Offset localPos, Size canvasSize) resolveTarget;
  final bool Function(String targetId) canWriteTarget;
  final ValueChanged<String>? onTargetFocused;
  final String? Function(String targetId, List<String> candidates)?
      candidateSelectorFor;
  final Future<String?> Function(String targetId, Uint8List png)?
      remoteRecognizerFor;
  final void Function(String targetId, Map<String, dynamic> payload)?
      onSnapshotFor;
  final void Function(String targetId, bool busy)? onRecognizingChangedFor;
  final void Function(String targetId, String text, {String? sourceLatex})
      onRecognizedFor;
  final bool stylusOnly;

  @override
  State<MultiTargetPencilOverlay> createState() =>
      MultiTargetPencilOverlayState();
}

class MultiTargetPencilOverlayState extends State<MultiTargetPencilOverlay> {
  final Map<String, _MultiTargetInkSlot> _slots =
      <String, _MultiTargetInkSlot>{};
  final List<String> _undoTargets = <String>[];
  final List<String> _redoTargets = <String>[];
  final ApplePencilUndoLedger _pencilUndo = ApplePencilUndoLedger();

  int? _activePointer;
  String? _activeTargetId;
  bool _activeIsStylus = false;
  int _touchPointerCount = 0;
  Size _canvasSize = Size.zero;

  mlkit.DigitalInkRecognizer? _recognizer;
  bool _myscriptReady = false;
  bool _modelReady = false;

  @override
  void initState() {
    super.initState();
    ApplePencilUndo.bind(
      owner: this,
      onUndo: _applyPencilUndo,
      onRedo: _applyPencilRedo,
    );
    _prepareModel();
  }

  Future<void> _prepareModel() async {
    if (!PencilInputPad.supported) return;
    unawaited(
      MyScriptMath.instance.available().then((ok) {
        if (!ok || !mounted) return;
        setState(() {
          _myscriptReady = true;
          _modelReady = true;
        });
      }),
    );
    try {
      final recognizer =
          await _DigitalInkService.instance.prepare(onDownloading: () {});
      if (!mounted) return;
      setState(() {
        _recognizer = recognizer;
        _modelReady = true;
      });
    } catch (e, stack) {
      debugPrint('MultiTarget digital ink preparation failed: $e\n$stack');
    }
  }

  @override
  void dispose() {
    ApplePencilUndo.unbind(this);
    for (final slot in _slots.values) {
      slot.debounce?.cancel();
    }
    unawaited(flushRecognition());
    super.dispose();
  }

  _MultiTargetInkSlot _slotFor(String id) =>
      _slots.putIfAbsent(id, _MultiTargetInkSlot.new);

  Future<void> flushRecognition() {
    final tasks = <Future<void>>[];
    for (final entry in _slots.entries) {
      final id = entry.key;
      final slot = entry.value;
      slot.debounce?.cancel();
      if (slot.ink.strokes.isNotEmpty &&
          slot.recognizedRevision != slot.strokeRevision) {
        tasks.add(Future.microtask(() => _recognizeTarget(id)));
      }
    }
    if (tasks.isEmpty) return Future<void>.value();
    return Future.wait(tasks);
  }

  Map<String, dynamic>? handwritingReportPayloadFor(String targetId) {
    final slot = _slots[targetId];
    if (slot == null) return null;
    if (slot.ink.strokes.isEmpty) return slot.lastSnapshot;
    if (!slot.strokesDirty && slot.lastSnapshot != null) {
      return slot.lastSnapshot;
    }
    return _buildSnapshot(slot, const <String>[]);
  }

  double _normalizedPressure(PointerEvent event) {
    final range = event.pressureMax - event.pressureMin;
    if (range <= 0) return -1;
    final value = (event.pressure - event.pressureMin) / range;
    if (!value.isFinite) return -1;
    return value.clamp(0.0, 1.0).toDouble();
  }

  void _startStroke(
    String targetId,
    Offset position,
    int timestamp,
    double pressure,
  ) {
    ApplePencilUndo.bind(
      owner: this,
      onUndo: _applyPencilUndo,
      onRedo: _applyPencilRedo,
    );
    widget.onTargetFocused?.call(targetId);
    final slot = _slotFor(targetId);
    slot.debounce?.cancel();
    slot.strokesDirty = true;
    slot.strokeRevision++;
    setState(() {
      slot.ink.beginStroke(position, timestamp, pressure);
    });
  }

  void _extendStroke(
    String targetId,
    Offset position,
    int timestamp,
    double pressure,
  ) {
    final slot = _slots[targetId];
    if (slot == null || slot.ink.strokes.isEmpty) return;
    if (!slot.ink.extendStroke(position, timestamp, pressure)) return;
    setState(() {});
  }

  void _commitFinishedStroke(String targetId) {
    final slot = _slots[targetId];
    if (slot == null || slot.ink.strokes.isEmpty) return;
    final outcome = slot.ink.commitOpenStroke();
    if (outcome == PencilCommitOutcome.none) return;
    _undoTargets.add(targetId);
    _redoTargets.clear();
    if (outcome == PencilCommitOutcome.erased) {
      slot.strokesDirty = true;
      slot.strokeRevision++;
      setState(() {});
    }
    if (!ApplePencilUndo.enabled) return;
    _pencilUndo.beginPush();
    final epoch = _pencilUndo.epoch;
    unawaited(() async {
      final registered = await ApplePencilUndo.push();
      if (!mounted) return;
      final popNow = _pencilUndo.finishPush(
        registered: registered,
        epoch: epoch,
      );
      if (!popNow) return;
      final handled = await ApplePencilUndo.noteLocalUndo();
      if (mounted && !handled) _pencilUndo.levels++;
    }());
  }

  void _endStroke(String targetId) {
    final slot = _slots[targetId];
    if (slot == null) return;
    slot.debounce?.cancel();
    if (slot.ink.strokes.isEmpty) {
      slot.recognizedRevision = slot.strokeRevision;
      widget.onRecognizedFor(targetId, '');
      return;
    }
    slot.debounce = Timer(
      PencilInputPadState.recognitionDelay,
      () => _recognizeTarget(targetId),
    );
  }

  void _cancelActiveStroke() {
    final targetId = _activeTargetId;
    _activePointer = null;
    _activeTargetId = null;
    if (targetId == null) return;
    final slot = _slots[targetId];
    if (slot == null) return;
    slot.debounce?.cancel();
    if (slot.ink.strokes.isEmpty) return;
    slot.ink.cancelOpenStroke();
    slot.strokeRevision++;
    setState(() {});
  }

  void _handlePointerEnd(PointerEvent event) {
    final isStylus = event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (!isStylus) {
      _touchPointerCount = (_touchPointerCount - 1).clamp(0, 10).toInt();
    }
    if (_activePointer != event.pointer) return;
    final targetId = _activeTargetId;
    _activePointer = null;
    _activeTargetId = null;
    if (targetId == null) return;
    _commitFinishedStroke(targetId);
    _endStroke(targetId);
  }

  void _applyPencilUndo() {
    if (!mounted) return;
    _pencilUndo.notePopped();
    _undoInternal(fromPlatform: true);
  }

  void _applyPencilRedo() {
    if (!mounted) return;
    _pencilUndo.noteRedone();
    if (_redoTargets.isEmpty) return;
    final targetId = _redoTargets.removeLast();
    final slot = _slots[targetId];
    if (slot == null ||
        !slot.ink.redo(strokeOpen: _activePointer != null && _activeTargetId == targetId)) {
      return;
    }
    _undoTargets.add(targetId);
    slot.strokesDirty = true;
    slot.strokeRevision++;
    setState(() {});
    _endStroke(targetId);
  }

  bool undoTarget(String? preferredTargetId) {
    return _undoInternal(
      fromPlatform: false,
      preferredTargetId: preferredTargetId,
    );
  }

  bool _undoInternal({
    required bool fromPlatform,
    String? preferredTargetId,
  }) {
    String? targetId;
    if (preferredTargetId != null) {
      final slot = _slots[preferredTargetId];
      if (slot != null &&
          slot.ink.canUndo(
            strokeOpen:
                _activePointer != null && _activeTargetId == preferredTargetId,
          )) {
        targetId = preferredTargetId;
        final idx = _undoTargets.lastIndexOf(preferredTargetId);
        if (idx >= 0) _undoTargets.removeAt(idx);
      }
    }
    while (targetId == null && _undoTargets.isNotEmpty) {
      final candidate = _undoTargets.removeLast();
      final slot = _slots[candidate];
      if (slot != null &&
          slot.ink.canUndo(
            strokeOpen: _activePointer != null && _activeTargetId == candidate,
          )) {
        targetId = candidate;
      }
    }
    if (targetId == null) return false;
    final slot = _slots[targetId]!;
    if (!slot.ink.undo(
      strokeOpen: _activePointer != null && _activeTargetId == targetId,
    )) {
      return false;
    }
    _redoTargets.add(targetId);
    slot.strokesDirty = true;
    slot.strokeRevision++;
    setState(() {});
    _endStroke(targetId);
    if (!fromPlatform) {
      if (_pencilUndo.levels > 0) {
        unawaited(() async {
          final handled = await ApplePencilUndo.noteLocalUndo();
          if (!mounted || !handled) return;
          _pencilUndo.notePopped();
        }());
      } else {
        _pencilUndo.buttonUndoWhilePushPending();
      }
    }
    return slot.ink.strokes.isNotEmpty;
  }

  ({List<List<Offset>> strokes, Size size}) _normalizedLocalStrokes(
    List<List<Offset>> rawStrokes,
  ) {
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final s in rawStrokes) {
      for (final p in s) {
        if (p.dx < minX) minX = p.dx;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
    }
    if (!minX.isFinite || !minY.isFinite) {
      return (strokes: const <List<Offset>>[], size: const Size(120, 80));
    }
    const pad = 24.0;
    final origin = Offset(minX - pad, minY - pad);
    final shifted = <List<Offset>>[
      for (final s in rawStrokes)
        <Offset>[for (final p in s) p - origin],
    ];
    final w = math.max(120.0, (maxX - minX) + pad * 2);
    final h = math.max(80.0, (maxY - minY) + pad * 2);
    return (strokes: shifted, size: Size(w, h));
  }

  Future<void> _recognizeTarget(String targetId) async {
    final slot = _slots[targetId];
    if (slot == null || slot.ink.strokes.isEmpty) return;
    if (_recognizer == null && !_myscriptReady) return;
    if (slot.recognizedRevision == slot.strokeRevision) return;
    if (slot.recognizing) {
      slot.rerunRequested = true;
      return;
    }
    slot.recognizing = true;
    widget.onRecognizingChangedFor?.call(targetId, true);
    try {
      do {
        slot.rerunRequested = false;
        slot.recognizedRevision = slot.strokeRevision;
        await _recognizeTargetOnce(targetId, slot);
      } while (slot.rerunRequested && slot.ink.strokes.isNotEmpty);
    } finally {
      slot.recognizing = false;
      slot.rerunRequested = false;
      widget.onRecognizingChangedFor?.call(targetId, false);
    }
  }

  Future<void> _recognizeTargetOnce(
    String targetId,
    _MultiTargetInkSlot slot,
  ) async {
    final startRevision = slot.strokeRevision;
    final recognizer = _recognizer;
    final local = _normalizedLocalStrokes(slot.ink.strokes);
    if (local.strokes.isEmpty) return;
    try {
      var candidates = const <String>[];
      var engine = 'mlkit';
      String? myscriptLatex;

      if (_myscriptReady) {
        final payload = <Map<String, dynamic>>[
          for (var i = 0; i < local.strokes.length; i++)
            <String, dynamic>{
              'x': <double>[for (final p in local.strokes[i]) p.dx],
              'y': <double>[for (final p in local.strokes[i]) p.dy],
              't': List<int>.of(slot.ink.times[i]),
            },
        ];
        final latex = await MyScriptMath.instance.recognizeLatex(payload);
        final linear = latex == null ? '' : latexToLinear(latex);
        if (linear.isNotEmpty) {
          candidates = <String>[linear];
          engine = 'myscript';
          myscriptLatex = latex;
        }
      }

      if (candidates.isEmpty && recognizer != null) {
        engine = 'mlkit';
        final ink = mlkit.Ink();
        for (var i = 0; i < local.strokes.length; i++) {
          final stroke = mlkit.Stroke();
          final pts = local.strokes[i];
          final ts = slot.ink.times[i];
          for (var j = 0; j < pts.length; j++) {
            stroke.points.add(mlkit.StrokePoint(
              x: pts[j].dx,
              y: pts[j].dy,
              t: ts[j],
            ));
          }
          ink.strokes.add(stroke);
        }
        final context = mlkit.DigitalInkRecognitionContext(
          writingArea: mlkit.WritingArea(
            width: local.size.width,
            height: local.size.height,
          ),
        );
        candidates = await _DigitalInkService.instance.recognize(
          recognizer,
          ink,
          context,
        );
      }

      String selected = '';
      var needFallback = candidates.isEmpty;
      if (candidates.isNotEmpty) {
        if (widget.candidateSelectorFor != null) {
          final picked = widget.candidateSelectorFor!(targetId, candidates)
              ?.trim();
          if (picked == null || picked.isEmpty) {
            selected = candidates.first.trim();
            needFallback = true;
          } else {
            selected = picked;
          }
        } else {
          selected = candidates.first.trim();
        }
      }
      var usedRemote = false;
      if (needFallback && widget.remoteRecognizerFor != null) {
        final png = await renderHandwritingPng(
          strokes: local.strokes,
          canvasSize: local.size,
        );
        if (png != null) {
          try {
            final text = await widget
                .remoteRecognizerFor!(targetId, png)
                .timeout(const Duration(seconds: 12));
            final trimmed = text?.trim() ?? '';
            if (trimmed.isNotEmpty) {
              selected = trimmed;
              usedRemote = true;
            }
          } catch (_) {}
        }
      }
      if (slot.strokeRevision != startRevision) {
        if (slot.ink.strokes.isNotEmpty) slot.rerunRequested = true;
        return;
      }
      final snap = _buildSnapshot(
        slot,
        candidates,
        recognizedText: selected,
        usedRemoteFallback: usedRemote,
        engine: engine,
        myscriptLatex: myscriptLatex,
      );
      slot.lastSnapshot = snap;
      slot.strokesDirty = false;
      widget.onSnapshotFor?.call(targetId, snap);
      if (selected.isEmpty) return;
      widget.onRecognizedFor(
        targetId,
        selected,
        sourceLatex: usedRemote ? null : myscriptLatex,
      );
    } catch (e, stack) {
      debugPrint('MultiTarget ink recognition failed: $e\n$stack');
      String? remote;
      if (widget.remoteRecognizerFor != null) {
        final png = await renderHandwritingPng(
          strokes: local.strokes,
          canvasSize: local.size,
        );
        if (png != null) {
          try {
            final text = await widget
                .remoteRecognizerFor!(targetId, png)
                .timeout(const Duration(seconds: 12));
            final trimmed = text?.trim() ?? '';
            if (trimmed.isNotEmpty) remote = trimmed;
          } catch (_) {}
        }
      }
      if (slot.strokeRevision != startRevision) {
        if (slot.ink.strokes.isNotEmpty) slot.rerunRequested = true;
        return;
      }
      if (remote != null) {
        final snap = _buildSnapshot(
          slot,
          const <String>[],
          recognizedText: remote,
          usedRemoteFallback: true,
        );
        slot.lastSnapshot = snap;
        slot.strokesDirty = false;
        widget.onSnapshotFor?.call(targetId, snap);
        widget.onRecognizedFor(targetId, remote);
      } else {
        final snap = _buildSnapshot(slot, const <String>[]);
        slot.lastSnapshot = snap;
        slot.strokesDirty = false;
        widget.onSnapshotFor?.call(targetId, snap);
      }
    }
  }

  Map<String, dynamic> _buildSnapshot(
    _MultiTargetInkSlot slot,
    List<String> candidates, {
    String recognizedText = '',
    bool usedRemoteFallback = false,
    String engine = 'mlkit',
    String? myscriptLatex,
  }) {
    final local = _normalizedLocalStrokes(slot.ink.strokes);
    return <String, dynamic>{
      'canvas_width': local.size.width,
      'canvas_height': local.size.height,
      'engine': engine,
      'model':
          engine == 'myscript' ? 'myscript-math2' : _DigitalInkService.model,
      if (myscriptLatex != null) 'myscript_latex': myscriptLatex,
      'recognized_candidates': candidates,
      'recognized_text': recognizedText,
      if (usedRemoteFallback) 'used_remote_fallback': true,
      'captured_at': DateTime.now().toUtc().toIso8601String(),
      'strokes': <Map<String, dynamic>>[
        for (var i = 0; i < local.strokes.length; i++)
          <String, dynamic>{
            'x': [
              for (final p in local.strokes[i])
                PencilInputPadState._round2(p.dx),
            ],
            'y': [
              for (final p in local.strokes[i])
                PencilInputPadState._round2(p.dy),
            ],
            't': slot.ink.times[i],
            'p': [
              for (final v in slot.ink.pressures[i])
                PencilInputPadState._round2(v),
            ],
          },
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final allStrokes = <List<Offset>>[];
    final allTimes = <List<int>>[];
    final allPressures = <List<double>>[];
    for (final slot in _slots.values) {
      allStrokes.addAll(slot.ink.strokes);
      allTimes.addAll(slot.ink.times);
      allPressures.addAll(slot.ink.pressures);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        _canvasSize = Size(constraints.maxWidth, constraints.maxHeight);
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _modelReady
              ? (event) {
                  final isStylus = event.kind == PointerDeviceKind.stylus ||
                      event.kind == PointerDeviceKind.invertedStylus;
                  if (isStylus) {
                    PencilInputPadState._stylusSeen = true;
                    if (_activePointer != null && !_activeIsStylus) {
                      _cancelActiveStroke();
                    }
                    if (_activePointer != null) return;
                    final targetId = widget.resolveTarget(
                      event.localPosition,
                      _canvasSize,
                    );
                    if (targetId == null || !widget.canWriteTarget(targetId)) {
                      return;
                    }
                    _activePointer = event.pointer;
                    _activeTargetId = targetId;
                    _activeIsStylus = true;
                    _startStroke(
                      targetId,
                      event.localPosition,
                      event.timeStamp.inMilliseconds,
                      _normalizedPressure(event),
                    );
                    return;
                  }
                  _touchPointerCount += 1;
                  final isTouch = event.kind == PointerDeviceKind.touch;
                  if ((widget.stylusOnly && isTouch) ||
                      PencilInputPadState._stylusSeen) {
                    return;
                  }
                  if (_touchPointerCount >= 2) {
                    _cancelActiveStroke();
                    return;
                  }
                  if (_activePointer != null) return;
                  final targetId = widget.resolveTarget(
                    event.localPosition,
                    _canvasSize,
                  );
                  if (targetId == null || !widget.canWriteTarget(targetId)) {
                    return;
                  }
                  _activePointer = event.pointer;
                  _activeTargetId = targetId;
                  _activeIsStylus = false;
                  _startStroke(
                    targetId,
                    event.localPosition,
                    event.timeStamp.inMilliseconds,
                    _normalizedPressure(event),
                  );
                }
              : null,
          onPointerMove: _modelReady
              ? (event) {
                  if (_activePointer != event.pointer) return;
                  final targetId = _activeTargetId;
                  if (targetId == null) return;
                  if (!_activeIsStylus && _touchPointerCount >= 2) return;
                  _extendStroke(
                    targetId,
                    event.localPosition,
                    event.timeStamp.inMilliseconds,
                    _normalizedPressure(event),
                  );
                }
              : null,
          onPointerUp: _modelReady ? _handlePointerEnd : null,
          onPointerCancel: _modelReady ? _handlePointerEnd : null,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _StrokePainter(
                strokes: allStrokes,
                times: allTimes,
                pressures: allPressures,
                color: Colors.black87,
              ),
              size: Size.infinite,
            ),
          ),
        );
      },
    );
  }
}
