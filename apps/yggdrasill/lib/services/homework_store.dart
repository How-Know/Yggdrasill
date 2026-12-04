import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart' show AdditionAssessmentSettings;
import '../models/homework_learning_track.dart';
import '../models/student_flow.dart';
import 'data_manager.dart';
import 'tenant_service.dart';
import 'homework_assignment_store.dart';
import 'homework_answer_prebake_service.dart';
import 'learning_problem_bank_service.dart';
import 'season_roadmap_service.dart';
import 'attendance_service.dart';
import 'realtime_reconciler.dart';
import 'homework_snapshot_cache.dart';

enum HomeworkStatus { inProgress, completed, homework }

class HomeworkItem {
  final String id;
  String? assignmentCode;
  String learningTrackCode;
  String title;
  String body;
  Color color;
  String? flowId;
  String? testOriginFlowId;
  String? type;
  String? page;
  int? count;
  int? timeLimitMinutes;

  /// 권장 소요시간(분). 출제 시 확정값 (자동 제안을 사람이 수정했을 수 있음).
  int? recommendedMinutes;

  /// 출제 시점 자동 계산 권장시간(분). [recommendedMinutes] 와의 차이 = 사람의 교정.
  int? recommendedMinutesAuto;
  String? pbPresetId;
  String? memo;
  String? content;
  String? bookId;
  String? gradeLabel;
  String? sourceUnitLevel;
  String? sourceUnitPath;
  List<Map<String, dynamic>>? unitMappings;
  int defaultSplitParts;
  int checkCount;
  int orderIndex;
  DateTime? createdAt;
  DateTime? updatedAt;
  HomeworkStatus status;
  int phase; // 0: 종료, 1: 대기, 2: 수행, 3: 제출, 4: 확인
  int accumulatedMs; // 누적 시간(ms)
  int? _cycleBaseAccumulatedMs; // hot-reload/legacy 안전용 nullable backing
  int get cycleBaseAccumulatedMs => _cycleBaseAccumulatedMs ?? 0;
  set cycleBaseAccumulatedMs(int? value) {
    _cycleBaseAccumulatedMs = value ?? 0;
  }

  DateTime? runStart; // 진행 중이면 시작 시각
  DateTime? completedAt;
  DateTime? firstStartedAt; // 처음 시작한 시간
  DateTime? submittedAt;
  DateTime? confirmedAt;
  DateTime? waitingAt;
  // 자의로 미리 해온 숙제(추가검사)의 임시 진행률. assignment 생성 시 소비된다.
  int? preDoneProgress;
  DateTime? preDoneAt;
  String? preDoneIssueType;
  String? preDoneIssueNote;
  int version; // OCC 버전
  HomeworkItem({
    required this.id,
    this.assignmentCode,
    String? learningTrackCode,
    required this.title,
    required this.body,
    this.color = const Color(0xFF1976D2),
    this.flowId,
    this.testOriginFlowId,
    this.type,
    this.page,
    this.count,
    this.timeLimitMinutes,
    this.recommendedMinutes,
    this.recommendedMinutesAuto,
    this.pbPresetId,
    this.memo,
    this.content,
    this.bookId,
    this.gradeLabel,
    this.sourceUnitLevel,
    this.sourceUnitPath,
    this.unitMappings,
    this.defaultSplitParts = 1,
    this.checkCount = 0,
    this.orderIndex = 0,
    this.createdAt,
    this.updatedAt,
    this.status = HomeworkStatus.inProgress,
    this.phase = 1,
    this.accumulatedMs = 0,
    int? cycleBaseAccumulatedMs = 0,
    this.runStart,
    this.completedAt,
    this.firstStartedAt,
    this.submittedAt,
    this.confirmedAt,
    this.waitingAt,
    this.preDoneProgress,
    this.preDoneAt,
    this.preDoneIssueType,
    this.preDoneIssueNote,
    this.version = 1,
  })  : learningTrackCode =
            HomeworkLearningTrack.normalizeCode(learningTrackCode),
        _cycleBaseAccumulatedMs = (cycleBaseAccumulatedMs ?? 0);
}

class HomeworkGroup {
  final String id;
  final String studentId;
  String title;
  String? flowId;
  String learningTrackCode;
  int orderIndex;
  String status;
  String? sourceHomeworkItemId;
  DateTime? cycleStartedAt; // 현재 사이클에서 처음 수행 진입한 시각
  int runtimePhase; // 0: runtime 없음, 1~4: 그룹 runtime phase
  int runtimeAccumulatedMs;
  DateTime? runtimeRunStart;
  DateTime? runtimeFirstStartedAt;
  int runtimeCheckCount;
  DateTime? runtimeUpdatedAt;
  DateTime? createdAt;
  DateTime? updatedAt;
  int version;
  HomeworkGroup({
    required this.id,
    required this.studentId,
    required this.title,
    this.flowId,
    String? learningTrackCode,
    this.orderIndex = 0,
    this.status = 'active',
    this.sourceHomeworkItemId,
    this.cycleStartedAt,
    this.runtimePhase = 0,
    this.runtimeAccumulatedMs = 0,
    this.runtimeRunStart,
    this.runtimeFirstStartedAt,
    this.runtimeCheckCount = 0,
    this.runtimeUpdatedAt,
    this.createdAt,
    this.updatedAt,
    this.version = 1,
  }) : learningTrackCode =
            HomeworkLearningTrack.normalizeCode(learningTrackCode);
}

class HomeworkGroupItem {
  final String id;
  final String groupId;
  final String studentId;
  final String homeworkItemId;
  int itemOrderIndex;
  DateTime? createdAt;
  DateTime? updatedAt;
  int version;
  HomeworkGroupItem({
    required this.id,
    required this.groupId,
    required this.studentId,
    required this.homeworkItemId,
    this.itemOrderIndex = 0,
    this.createdAt,
    this.updatedAt,
    this.version = 1,
  });
}

class HomeworkSplitPartInput {
  final String title;
  final String page;
  final int? count;
  final String? type;
  final String? memo;
  final String? content;
  const HomeworkSplitPartInput({
    required this.title,
    required this.page,
    this.count,
    this.type,
    this.memo,
    this.content,
  });

  Map<String, dynamic> toJson() => {
        'title': title.trim(),
        'page': page.trim(),
        if (count != null) 'count': count,
        if (type != null && type!.trim().isNotEmpty) 'type': type!.trim(),
        if (memo != null && memo!.trim().isNotEmpty) 'memo': memo!.trim(),
        if (content != null && content!.trim().isNotEmpty)
          'content': content!.trim(),
      };
}

class HomeworkRecentTemplatePart {
  final String sourceItemId;
  final String? assignmentCode;
  final String learningTrackCode;
  final String title;
  final String body;
  final Color color;
  final String? flowId;
  final String? preferredFlowName;
  final String? testOriginFlowId;
  final String? type;
  final String? page;
  final int? count;
  final int? timeLimitMinutes;
  final String? pbPresetId;
  final String? memo;
  final String? content;
  final String? bookId;
  final String? gradeLabel;
  final String? sourceUnitLevel;
  final String? sourceUnitPath;
  final List<Map<String, dynamic>>? unitMappings;
  final int defaultSplitParts;
  final DateTime createdAt;

  const HomeworkRecentTemplatePart({
    required this.sourceItemId,
    this.assignmentCode,
    this.learningTrackCode = 'EL',
    required this.title,
    required this.body,
    required this.color,
    this.flowId,
    this.preferredFlowName,
    this.testOriginFlowId,
    this.type,
    this.page,
    this.count,
    this.timeLimitMinutes,
    this.pbPresetId,
    this.memo,
    this.content,
    this.bookId,
    this.gradeLabel,
    this.sourceUnitLevel,
    this.sourceUnitPath,
    this.unitMappings,
    this.defaultSplitParts = 1,
    required this.createdAt,
  });
}

class HomeworkRecentTemplate {
  final String templateId;
  final bool isGroup;
  final String sourceStudentId;
  final String? sourceGroupId;
  final String title;
  final String? flowId;
  final String? preferredFlowName;
  final List<HomeworkRecentTemplatePart> parts;
  final DateTime createdAt;

  const HomeworkRecentTemplate({
    required this.templateId,
    required this.isGroup,
    required this.sourceStudentId,
    required this.sourceGroupId,
    required this.title,
    required this.flowId,
    this.preferredFlowName,
    required this.parts,
    required this.createdAt,
  });

  int get partCount => parts.length;

  String get primaryBookId {
    for (final part in parts) {
      final value = (part.bookId ?? '').trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String get primaryGradeLabel {
    for (final part in parts) {
      final value = (part.gradeLabel ?? '').trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String get primaryPreferredFlowName {
    final own = StudentFlow.normalizeName((preferredFlowName ?? '').trim());
    if (own.isNotEmpty) return own;
    for (final part in parts) {
      final value = StudentFlow.normalizeName((part.preferredFlowName ?? '').trim());
      if (value.isNotEmpty) return value;
    }
    return '';
  }
}

class HomeworkStore {
  HomeworkStore._internal() {
    TenantService.instance.addActiveAcademyChangedListener(
      (academyId) => resetForSession(nextAcademyId: academyId),
    );
  }
  static final HomeworkStore instance = HomeworkStore._internal();
  static const bool startupFullLoadFallback = bool.fromEnvironment(
    'HOMEWORK_STARTUP_FULL_LOAD_FALLBACK',
    defaultValue: false,
  );
  static const String _homeworkItemSelectWithSplit =
      'id,student_id,title,body,color,flow_id,type,page,count,memo,content,book_id,grade_label,source_unit_level,source_unit_path,default_split_parts,order_index,check_count,status,phase,accumulated_ms,cycle_base_accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkItemSelectLegacy =
      'id,student_id,title,body,color,flow_id,type,page,count,memo,content,book_id,grade_label,source_unit_level,source_unit_path,order_index,check_count,status,phase,accumulated_ms,cycle_base_accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkItemSelectWithSplitNoMemo =
      'id,student_id,title,body,color,flow_id,type,page,count,content,book_id,grade_label,source_unit_level,source_unit_path,default_split_parts,order_index,check_count,status,phase,accumulated_ms,cycle_base_accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkItemSelectLegacyNoMemo =
      'id,student_id,title,body,color,flow_id,type,page,count,content,book_id,grade_label,source_unit_level,source_unit_path,order_index,check_count,status,phase,accumulated_ms,cycle_base_accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkItemSelectWithSplitNoCycleBase =
      'id,student_id,title,body,color,flow_id,type,page,count,memo,content,book_id,grade_label,source_unit_level,source_unit_path,default_split_parts,order_index,check_count,status,phase,accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkItemSelectLegacyNoCycleBase =
      'id,student_id,title,body,color,flow_id,type,page,count,memo,content,book_id,grade_label,source_unit_level,source_unit_path,order_index,check_count,status,phase,accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkItemSelectWithSplitNoMemoNoCycleBase =
      'id,student_id,title,body,color,flow_id,type,page,count,content,book_id,grade_label,source_unit_level,source_unit_path,default_split_parts,order_index,check_count,status,phase,accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkItemSelectLegacyNoMemoNoCycleBase =
      'id,student_id,title,body,color,flow_id,type,page,count,content,book_id,grade_label,source_unit_level,source_unit_path,order_index,check_count,status,phase,accumulated_ms,run_start,completed_at,first_started_at,submitted_at,confirmed_at,waiting_at,created_at,updated_at,version';
  static const String _homeworkGroupSelect =
      'id,student_id,title,flow_id,learning_track_code,order_index,status,source_homework_item_id,cycle_started_at,created_at,updated_at,version';
  static const String _homeworkGroupSelectNoCycleStarted =
      'id,student_id,title,flow_id,learning_track_code,order_index,status,source_homework_item_id,created_at,updated_at,version';
  static const String _homeworkGroupSelectNoLearningTrack =
      'id,student_id,title,flow_id,order_index,status,source_homework_item_id,cycle_started_at,created_at,updated_at,version';
  static const String _homeworkGroupSelectLegacy =
      'id,student_id,title,flow_id,order_index,status,source_homework_item_id,created_at,updated_at,version';
  static const String _homeworkGroupRuntimeSelect =
      'group_id,student_id,phase,accumulated_ms,run_start,first_started_at,check_count,updated_at';
  static const String _homeworkGroupItemSelect =
      'id,group_id,student_id,homework_item_id,item_order_index,created_at,updated_at,version';

  final Map<String, List<HomeworkItem>> _byStudentId = {};

  /// 과제 현황·완료 횟수처럼 화면을 열 때 읽는 완료 이력. 홈 작업 집합과 분리한다.
  final Map<String, List<HomeworkItem>> _historyByStudentId = {};
  final Map<String, List<HomeworkGroup>> _groupsByStudentId = {};
  final Map<String, List<HomeworkGroupItem>> _groupItemsByGroupId = {};
  final Map<String, String> _groupIdByItemId = {};
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  // 확인 단계 이후, 다음 '대기' 진입 시 자동 완료 처리할 항목 ID들
  final Set<String> _autoCompleteOnNextWaiting = <String>{};
  // 완료 예정 카드를 더블클릭한 직후 서버 왕복 동안 UI에서 즉시 숨긴다.
  final Set<String> _optimisticallyCompletingItemIds = <String>{};
  final Map<String, int> _reloadGenerationByStudentId = <String, int>{};
  final Map<String, Future<void>> _studentLoadInFlight =
      <String, Future<void>>{};
  final Set<String> _loadedStudentIds = <String>{};
  final LearningProblemBankService _problemBankService =
      LearningProblemBankService();
  final HomeworkSnapshotCache _snapshotCache = HomeworkSnapshotCache();
  final math.Random _assignmentCodeRandom = math.Random();
  final Set<String> _assignmentCodeSyncInFlightItemIds = <String>{};
  bool _supportsAssignmentCodeGroupReconcileRpc = true;
  bool _supportsGroupBundleRpc = true;
  bool _supportsAssignmentCodeColumn = true;
  bool _supportsLearningTrackColumn = true;
  bool _supportsPbPresetIdColumn = true;
  bool _supportsTestOriginFlowIdColumn = true;
  bool _supportsPreDoneColumns = true;
  bool _supportsRecommendedMinutesColumns = true;
  // 세션 메모리 + cold-start용 마지막 성공 디스크 스냅샷.
  bool _loaded = false;
  bool _fullServerSnapshotLoaded = false;
  int _sessionGeneration = 0;
  String? _loadedAcademyId;
  String? _snapshotRestoreAttemptedAcademyId;
  Timer? _snapshotPersistDebounce;
  Timer? _fullReconcileTimer;
  Future<void>? _loadAllInFlight;
  bool _loadAllInFlightIsForceRefresh = false;
  RealtimeChannel? _rt;
  String? _rtAcademyId;
  final Map<String, Timer> _rtReloadDebounce = {};
  final Set<String> _rtReloadInFlightStudentIds = <String>{};
  final Set<String> _rtReloadPendingStudentIds = <String>{};
  // 이 기기의 쓰기가 끝나기 전에 실시간 재조회를 돌리면 저장이 반쯤 된 서버
  // 상태로 카드 목록이 교체되어 깜빡인다. 쓰기가 모두 끝난 뒤 한 번만 읽는다.
  final Map<String, int> _localWriteDepthByStudentId = <String, int>{};
  final Map<String, DateTime> _localWriteStartedAtByStudentId =
      <String, DateTime>{};
  static const Duration _localWriteSettle = Duration(milliseconds: 700);
  static const Duration _localWriteMaxDefer = Duration(seconds: 20);

  /// 서버 저장이 끝나기 전의 새 하위과제/그룹. 그 사이 끝난 재조회가 서버
  /// 목록(아직 저장 전)으로 덮어써도 카드가 사라지지 않게 다시 붙인다.
  /// 저장이 끝난 뒤에 시작된 재조회가 오면 그 결과를 사실로 보고 놓아준다.
  final Map<String, Map<String, _PendingItemCreate>>
      _pendingItemCreatesByStudentId = {};
  final Map<String, Map<String, _PendingGroupCreate>>
      _pendingGroupCreatesByStudentId = {};
  static const Duration _pendingCreateMaxAge = Duration(minutes: 5);

  /// 이 기기가 바꾸고 아직 서버 확인을 받지 못한 하위과제. 저장 전에 시작된
  /// 재조회가 예전 단계로 되돌리지 못하게 로컬 값을 유지한다. 저장이 끝난 뒤
  /// 시작된 재조회, 저장 실패, 만료 중 하나면 서버를 따른다. 서버 version은 RPC
  /// 내부 update마다 올라가 이 기기의 쓰기와 다른 기기의 쓰기를 구분하지 못한다.
  final Map<String, Map<String, _LocalItemEdit>> _localItemEditsByStudentId =
      {};
  static const Duration _localItemEditMaxAge = Duration(seconds: 20);
  static const List<Duration> _createRetryDelays = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 8),
  ];
  static const Duration _createRetryBudget = Duration(seconds: 45);
  Timer? _rtFallbackPollTimer;
  DateTime? _rtPollCursorUtc;
  String? _rtPollAcademyId;
  bool _rtPollInFlight = false;
  bool _rtHealthy = false;
  int _rtPollGeneration = 0;
  static const Duration _rtHealthyPollInterval = Duration(seconds: 15);
  static const Duration _rtDegradedPollInterval = Duration(milliseconds: 1200);

  bool isStudentHomeworkLoaded(String studentId) =>
      _loadedStudentIds.contains(studentId.trim());

  bool get hasFullServerSnapshot => _fullServerSnapshotLoaded;

  Future<void> resetForSession({String? nextAcademyId}) async {
    _sessionGeneration++;
    final previousChannel = _rt;
    _rt = null;
    _rtAcademyId = null;
    _rtHealthy = false;
    _rtFallbackPollTimer?.cancel();
    _rtFallbackPollTimer = null;
    _snapshotPersistDebounce?.cancel();
    _snapshotPersistDebounce = null;
    _fullReconcileTimer?.cancel();
    _fullReconcileTimer = null;
    for (final timer in _rtReloadDebounce.values) {
      timer.cancel();
    }
    _rtReloadDebounce.clear();
    _rtReloadInFlightStudentIds.clear();
    _rtReloadPendingStudentIds.clear();
    _localWriteDepthByStudentId.clear();
    _localWriteStartedAtByStudentId.clear();
    _pendingItemCreatesByStudentId.clear();
    _pendingGroupCreatesByStudentId.clear();
    _localItemEditsByStudentId.clear();
    _rtPollCursorUtc = null;
    _rtPollAcademyId = null;
    _rtPollInFlight = false;
    _rtPollGeneration++;
    _byStudentId.clear();
    _historyByStudentId.clear();
    _groupsByStudentId.clear();
    _groupItemsByGroupId.clear();
    _groupIdByItemId.clear();
    _loadedStudentIds.clear();
    _reloadGenerationByStudentId.clear();
    _studentLoadInFlight.clear();
    _optimisticallyCompletingItemIds.clear();
    _autoCompleteOnNextWaiting.clear();
    _loaded = false;
    _fullServerSnapshotLoaded = false;
    final next = (nextAcademyId ?? '').trim();
    _loadedAcademyId = next.isEmpty ? null : next;
    _snapshotRestoreAttemptedAcademyId = null;
    if (previousChannel != null) {
      try {
        await previousChannel.unsubscribe();
      } catch (_) {}
    }
    _bump();
  }

  Future<void> _ensureAcademyBoundary(String academyId) async {
    final target = academyId.trim();
    if (target.isEmpty || _loadedAcademyId == target) return;
    await resetForSession(nextAcademyId: target);
  }

  /// Restores the last successful state for first paint without blocking on
  /// an academy-wide network request.
  Future<void> restoreSnapshotAndStartRealtime() async {
    final academyId = (await TenantService.instance.getActiveAcademyId()) ??
        await TenantService.instance.ensureActiveAcademy();
    await _ensureAcademyBoundary(academyId);
    final generation = _sessionGeneration;
    if (_snapshotRestoreAttemptedAcademyId != academyId) {
      _snapshotRestoreAttemptedAcademyId = academyId;
      final stopwatch = Stopwatch()..start();
      final snapshot = await _snapshotCache.read(academyId);
      if (generation != _sessionGeneration || _loadedAcademyId != academyId) {
        return;
      }
      if (snapshot != null && !_loaded) {
        _restoreSnapshot(snapshot);
        _loaded = true;
        _bump();
      }
      debugPrint(
        '[HW][snapshot][restore] academy=$academyId '
        'hit=${snapshot != null} students=${_byStudentId.length} '
        'elapsedMs=${stopwatch.elapsedMilliseconds}',
      );
    }
    _subscribeRealtime(academyId);
    _startRealtimeFallbackPoll(academyId);
    _scheduleFullReconcile(academyId);
  }

  Future<void> ensureStudentHomeworkLoaded(
    String studentId, {
    bool forceRefresh = false,
    bool persistSnapshot = true,
  }) async {
    final id = studentId.trim();
    if (id.isEmpty) return;
    if (!forceRefresh && _loadedStudentIds.contains(id)) return;
    final running = _studentLoadInFlight[id];
    if (running != null) {
      await running;
      return;
    }
    final future = _reloadStudent(
      id,
      reconcileServerState: false,
      persistSnapshot: persistSnapshot,
    );
    _studentLoadInFlight[id] = future;
    try {
      await future;
    } finally {
      if (identical(_studentLoadInFlight[id], future)) {
        _studentLoadInFlight.remove(id);
      }
    }
  }

  Future<void> ensureFullSnapshotLoaded() => loadAll();

  void _scheduleFullReconcile(String academyId) {
    _fullReconcileTimer?.cancel();
    _fullReconcileTimer = Timer(const Duration(minutes: 15), () async {
      if (_loadedAcademyId != academyId) return;
      await loadAll(forceRefresh: true);
      if (_loadedAcademyId == academyId) {
        _fullReconcileTimer = Timer(
          const Duration(hours: 6),
          () => _scheduleFullReconcile(academyId),
        );
      }
    });
  }

  static final RegExp _uuidTextPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  String? _uuidOrNull(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return null;
    return _uuidTextPattern.hasMatch(value) ? value : null;
  }

  bool _isMissingDefaultSplitPartsError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('default_split_parts') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingMemoColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('memo') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingCycleBaseColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('cycle_base_accumulated_ms') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingTimeLimitColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('time_limit_minutes') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingRecommendedMinutesColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('recommended_minutes') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingPbPresetIdColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('pb_preset_id') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingSourceStageColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('source_stage') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  /// 과제 다이얼로그의 "단계" 선택 → `homework_item_problems.source_stage`.
  static String _normalizeProblemStage(dynamic value) {
    const allowed = <String>{'original', 'variant1', 'variant2', 'variant3'};
    final raw = (value is String ? value : '').trim();
    return allowed.contains(raw) ? raw : 'original';
  }

  /// `homework_item_units.source_scope`의 DB CHECK 제약에 맞춘다.
  ///
  /// 문항/페이지 선택 방식은 mapping의 `selectionMode` 등에 별도로 보존되므로
  /// `problem_regions`, `migrated_concept_pages` 같은 UI 분류를 단원 범위 출처
  /// 컬럼에 그대로 저장하지 않는다.
  static String _normalizeUnitSourceScope(dynamic value) {
    const allowed = <String>{
      'direct_small',
      'expanded_from_mid',
      'expanded_from_big',
    };
    final raw = (value is String ? value : '').trim();
    return allowed.contains(raw) ? raw : 'direct_small';
  }

  bool _isMissingAssignmentCodeColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('assignment_code') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingPreDoneColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('pre_done_') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingLearningTrackColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('learning_track_code') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isAssignmentCodeConflictError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('assignment_code') &&
        (message.contains('duplicate key') ||
            message.contains('unique') ||
            message.contains('23505'));
  }

  bool _isHomeworkItemPrimaryKeyConflictError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('homework_items_pkey') &&
        (message.contains('duplicate key') ||
            message.contains('unique') ||
            message.contains('23505'));
  }

  bool _isMissingTestOriginFlowIdColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('test_origin_flow_id') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingGroupCycleStartedColumnError(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('cycle_started_at') &&
        (message.contains('does not exist') || message.contains('42703'));
  }

  bool _isMissingGroupTableError(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('42p01') || message.contains('does not exist')) {
      return message.contains('homework_groups') ||
          message.contains('homework_group_items');
    }
    return false;
  }

  bool _isMissingGroupRuntimeTableError(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('42p01') || message.contains('does not exist')) {
      return message.contains('homework_group_runtime');
    }
    return false;
  }

  /// PostgREST 는 기본 1000행에서 응답을 잘라낸다. 학원 단위 전체 조회는
  /// 이 한도를 넘기므로 항상 range 페이지네이션으로 모든 행을 받아온다.
  static const int _selectPageSize = 1000;

  Future<List<Map<String, dynamic>>> _selectAllPaged(
    dynamic Function() buildQuery,
  ) async {
    final all = <Map<String, dynamic>>[];
    var from = 0;
    while (true) {
      final raw = await buildQuery().range(from, from + _selectPageSize - 1);
      final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
      all.addAll(rows);
      if (rows.length < _selectPageSize) break;
      from += _selectPageSize;
    }
    return all;
  }

  Future<List<Map<String, dynamic>>> _fetchHomeworkRows({
    required SupabaseClient supa,
    required String academyId,
    String? studentId,
    bool workingSetOnly = false,
    bool completedOnly = false,
    DateTime? completedFrom,
    DateTime? completedTo,
    String? bookId,
    String? gradeLabel,
    String? sourceUnitLevel,
    List<String>? itemIds,
  }) async {
    dynamic buildQuery(String selectColumns) {
      dynamic query = supa
          .from('homework_items')
          .select(selectColumns)
          .eq('academy_id', academyId);
      if (studentId != null && studentId.trim().isNotEmpty) {
        query = query.eq('student_id', studentId.trim());
      }
      final book = (bookId ?? '').trim();
      if (book.isNotEmpty) {
        query = query.eq('book_id', book);
      }
      final grade = (gradeLabel ?? '').trim();
      if (grade.isNotEmpty) {
        query = query.eq('grade_label', grade);
      }
      final level = (sourceUnitLevel ?? '').trim();
      if (level.isNotEmpty) {
        query = query.eq('source_unit_level', level);
      }
      final ids = itemIds
              ?.map((id) => id.trim())
              .where((id) => id.isNotEmpty)
              .toList(growable: false) ??
          const <String>[];
      if (ids.isNotEmpty) {
        query = query.inFilter('id', ids);
      }
      if (workingSetOnly) {
        final now = DateTime.now();
        final start = DateTime(now.year, now.month, now.day)
            .toUtc()
            .toIso8601String();
        // status 1 = completed. 확인(phase 4)은 완료가 아니므로 포함된다.
        query = query.or('status.neq.1,completed_at.gte."$start"');
      } else if (completedOnly ||
          completedFrom != null ||
          completedTo != null) {
        query = query.eq('status', 1);
        if (completedFrom != null) {
          query = query.gte(
            'completed_at',
            completedFrom.toUtc().toIso8601String(),
          );
        }
        if (completedTo != null) {
          query = query.lt(
            'completed_at',
            completedTo.toUtc().toIso8601String(),
          );
        }
      }
      return query
          .order('order_index', ascending: true)
          .order('updated_at', ascending: false)
          .order('id', ascending: true);
    }

    Future<List<Map<String, dynamic>>> runSelect(String columns) async {
      return _selectAllPaged(() => buildQuery(columns));
    }

    Future<List<Map<String, dynamic>>> runSelectWithCycleFallback({
      required String withCycleBase,
      required String withoutCycleBase,
    }) async {
      try {
        return await runSelect(withCycleBase);
      } catch (e) {
        if (_isMissingCycleBaseColumnError(e)) {
          return await runSelect(withoutCycleBase);
        }
        rethrow;
      }
    }

    Future<List<Map<String, dynamic>>> attachAssignmentCodes(
      List<Map<String, dynamic>> baseRows,
    ) async {
      if (baseRows.isEmpty) return baseRows;
      if (!_supportsAssignmentCodeColumn) return baseRows;
      try {
        final ids = <String>[];
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        if (ids.isEmpty) return baseRows;
        final byId = <String, String?>{};
        const batchSize = 300;
        for (int offset = 0; offset < ids.length; offset += batchSize) {
          final batch = ids.sublist(
            offset,
            offset + batchSize > ids.length ? ids.length : offset + batchSize,
          );
          final raw = await supa
              .from('homework_items')
              .select('id,assignment_code')
              .inFilter('id', batch);
          final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
          for (final row in rows) {
            final id = (row['id'] as String?)?.trim();
            if (id == null || id.isEmpty) continue;
            byId[id] = _normalizeAssignmentCode(
              row['assignment_code'] as String?,
            );
          }
        }
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id == null || id.isEmpty) continue;
          if (byId.containsKey(id)) {
            row['assignment_code'] = byId[id];
          }
        }
      } catch (e) {
        if (_isMissingAssignmentCodeColumnError(e)) {
          _supportsAssignmentCodeColumn = false;
          return baseRows;
        }
        rethrow;
      }
      return baseRows;
    }

    Future<List<Map<String, dynamic>>> attachLearningTrackCodes(
      List<Map<String, dynamic>> baseRows,
    ) async {
      if (baseRows.isEmpty) return baseRows;
      if (!_supportsLearningTrackColumn) return baseRows;
      try {
        final ids = <String>[];
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        if (ids.isEmpty) return baseRows;
        final byId = <String, String>{};
        const batchSize = 300;
        for (int offset = 0; offset < ids.length; offset += batchSize) {
          final batch = ids.sublist(
            offset,
            offset + batchSize > ids.length ? ids.length : offset + batchSize,
          );
          final raw = await supa
              .from('homework_items')
              .select('id,learning_track_code')
              .inFilter('id', batch);
          final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
          for (final row in rows) {
            final id = (row['id'] as String?)?.trim();
            if (id == null || id.isEmpty) continue;
            byId[id] = _normalizeLearningTrackCode(
              row['learning_track_code'] as String?,
            );
          }
        }
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id == null || id.isEmpty) continue;
          if (byId.containsKey(id)) {
            row['learning_track_code'] = byId[id];
          }
        }
      } catch (e) {
        if (_isMissingLearningTrackColumnError(e)) {
          _supportsLearningTrackColumn = false;
          return baseRows;
        }
        rethrow;
      }
      return baseRows;
    }

    Future<List<Map<String, dynamic>>> attachTimeLimitMinutes(
      List<Map<String, dynamic>> baseRows,
    ) async {
      if (baseRows.isEmpty) return baseRows;
      try {
        final ids = <String>[];
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        if (ids.isEmpty) return baseRows;
        final byId = <String, int?>{};
        const batchSize = 300;
        for (int offset = 0; offset < ids.length; offset += batchSize) {
          final batch = ids.sublist(
            offset,
            offset + batchSize > ids.length ? ids.length : offset + batchSize,
          );
          final raw = await supa
              .from('homework_items')
              .select('id,time_limit_minutes')
              .inFilter('id', batch);
          final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
          for (final row in rows) {
            final id = (row['id'] as String?)?.trim();
            if (id == null || id.isEmpty) continue;
            byId[id] =
                _normalizePositiveInt(_parseIntOpt(row['time_limit_minutes']));
          }
        }
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id == null || id.isEmpty) continue;
          if (byId.containsKey(id)) {
            row['time_limit_minutes'] = byId[id];
          }
        }
      } catch (e) {
        if (!_isMissingTimeLimitColumnError(e)) {
          rethrow;
        }
      }
      return baseRows;
    }

    Future<List<Map<String, dynamic>>> attachPbPresetIds(
      List<Map<String, dynamic>> baseRows,
    ) async {
      if (baseRows.isEmpty) return baseRows;
      try {
        final ids = <String>[];
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        if (ids.isEmpty) return baseRows;
        final byId = <String, String?>{};
        const batchSize = 300;
        for (int offset = 0; offset < ids.length; offset += batchSize) {
          final batch = ids.sublist(
            offset,
            offset + batchSize > ids.length ? ids.length : offset + batchSize,
          );
          final raw = await supa
              .from('homework_items')
              .select('id,pb_preset_id')
              .inFilter('id', batch);
          final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
          for (final row in rows) {
            final id = (row['id'] as String?)?.trim();
            if (id == null || id.isEmpty) continue;
            final presetId = (row['pb_preset_id'] as String?)?.trim();
            byId[id] = (presetId == null || presetId.isEmpty) ? null : presetId;
          }
        }
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id == null || id.isEmpty) continue;
          if (byId.containsKey(id)) {
            row['pb_preset_id'] = byId[id];
          }
        }
      } catch (e) {
        if (!_isMissingPbPresetIdColumnError(e)) {
          rethrow;
        }
      }
      return baseRows;
    }

    Future<List<Map<String, dynamic>>> attachTestOriginFlowIds(
      List<Map<String, dynamic>> baseRows,
    ) async {
      if (baseRows.isEmpty) return baseRows;
      try {
        final ids = <String>[];
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        if (ids.isEmpty) return baseRows;
        final byId = <String, String?>{};
        const batchSize = 300;
        for (int offset = 0; offset < ids.length; offset += batchSize) {
          final batch = ids.sublist(
            offset,
            offset + batchSize > ids.length ? ids.length : offset + batchSize,
          );
          final raw = await supa
              .from('homework_items')
              .select('id,test_origin_flow_id')
              .inFilter('id', batch);
          final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
          for (final row in rows) {
            final id = (row['id'] as String?)?.trim();
            if (id == null || id.isEmpty) continue;
            byId[id] = _parseTrimmedTextOpt(row['test_origin_flow_id']);
          }
        }
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id == null || id.isEmpty) continue;
          if (byId.containsKey(id)) {
            row['test_origin_flow_id'] = byId[id];
          }
        }
      } catch (e) {
        if (!_isMissingTestOriginFlowIdColumnError(e)) {
          rethrow;
        }
      }
      return baseRows;
    }

    Future<List<Map<String, dynamic>>> attachPreDoneColumns(
      List<Map<String, dynamic>> baseRows,
    ) async {
      if (baseRows.isEmpty) return baseRows;
      if (!_supportsPreDoneColumns) return baseRows;
      try {
        final ids = <String>[];
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        if (ids.isEmpty) return baseRows;
        final byId = <String, Map<String, dynamic>>{};
        const batchSize = 300;
        for (int offset = 0; offset < ids.length; offset += batchSize) {
          final batch = ids.sublist(
            offset,
            offset + batchSize > ids.length ? ids.length : offset + batchSize,
          );
          final raw = await supa
              .from('homework_items')
              .select(
                'id,pre_done_progress,pre_done_at,pre_done_issue_type,pre_done_issue_note',
              )
              .inFilter('id', batch);
          final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
          for (final row in rows) {
            final id = (row['id'] as String?)?.trim();
            if (id == null || id.isEmpty) continue;
            byId[id] = row;
          }
        }
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id == null || id.isEmpty) continue;
          final src = byId[id];
          if (src == null) continue;
          row['pre_done_progress'] = src['pre_done_progress'];
          row['pre_done_at'] = src['pre_done_at'];
          row['pre_done_issue_type'] = src['pre_done_issue_type'];
          row['pre_done_issue_note'] = src['pre_done_issue_note'];
        }
      } catch (e) {
        if (_isMissingPreDoneColumnError(e)) {
          _supportsPreDoneColumns = false;
          return baseRows;
        }
        rethrow;
      }
      return baseRows;
    }

    Future<List<Map<String, dynamic>>> attachRecommendedMinutes(
      List<Map<String, dynamic>> baseRows,
    ) async {
      if (baseRows.isEmpty) return baseRows;
      if (!_supportsRecommendedMinutesColumns) return baseRows;
      try {
        final ids = <String>[];
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id != null && id.isNotEmpty) ids.add(id);
        }
        if (ids.isEmpty) return baseRows;
        final byId = <String, Map<String, dynamic>>{};
        const batchSize = 300;
        for (int offset = 0; offset < ids.length; offset += batchSize) {
          final batch = ids.sublist(
            offset,
            offset + batchSize > ids.length ? ids.length : offset + batchSize,
          );
          final raw = await supa
              .from('homework_items')
              .select('id,recommended_minutes,recommended_minutes_auto')
              .inFilter('id', batch);
          final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
          for (final row in rows) {
            final id = (row['id'] as String?)?.trim();
            if (id == null || id.isEmpty) continue;
            byId[id] = row;
          }
        }
        for (final row in baseRows) {
          final id = (row['id'] as String?)?.trim();
          if (id == null || id.isEmpty) continue;
          final src = byId[id];
          if (src == null) continue;
          row['recommended_minutes'] = src['recommended_minutes'];
          row['recommended_minutes_auto'] = src['recommended_minutes_auto'];
        }
      } catch (e) {
        if (_isMissingRecommendedMinutesColumnError(e)) {
          _supportsRecommendedMinutesColumns = false;
          return baseRows;
        }
        rethrow;
      }
      return baseRows;
    }

    Future<List<Map<String, dynamic>>> attachOptionalColumns(
      List<Map<String, dynamic>> baseRows,
    ) async {
      var rows = baseRows;
      try {
        rows = await attachAssignmentCodes(rows);
      } catch (e) {
        debugPrint('[HW] attachAssignmentCodes skipped: $e');
      }
      try {
        rows = await attachLearningTrackCodes(rows);
      } catch (e) {
        debugPrint('[HW] attachLearningTrackCodes skipped: $e');
      }
      try {
        rows = await attachTimeLimitMinutes(rows);
      } catch (e) {
        debugPrint('[HW] attachTimeLimitMinutes skipped: $e');
      }
      try {
        rows = await attachPbPresetIds(rows);
      } catch (e) {
        debugPrint('[HW] attachPbPresetIds skipped: $e');
      }
      try {
        rows = await attachTestOriginFlowIds(rows);
      } catch (e) {
        debugPrint('[HW] attachTestOriginFlowIds skipped: $e');
      }
      try {
        rows = await attachPreDoneColumns(rows);
      } catch (e) {
        debugPrint('[HW] attachPreDoneColumns skipped: $e');
      }
      try {
        rows = await attachRecommendedMinutes(rows);
      } catch (e) {
        debugPrint('[HW] attachRecommendedMinutes skipped: $e');
      }
      return rows;
    }

    List<Map<String, dynamic>> rows;
    try {
      rows = await runSelectWithCycleFallback(
        withCycleBase: _homeworkItemSelectWithSplit,
        withoutCycleBase: _homeworkItemSelectWithSplitNoCycleBase,
      );
    } catch (e) {
      if (_isMissingDefaultSplitPartsError(e)) {
        try {
          rows = await runSelectWithCycleFallback(
            withCycleBase: _homeworkItemSelectLegacy,
            withoutCycleBase: _homeworkItemSelectLegacyNoCycleBase,
          );
          return attachOptionalColumns(rows);
        } catch (legacyError) {
          if (_isMissingMemoColumnError(legacyError)) {
            rows = await runSelectWithCycleFallback(
              withCycleBase: _homeworkItemSelectLegacyNoMemo,
              withoutCycleBase: _homeworkItemSelectLegacyNoMemoNoCycleBase,
            );
            return attachOptionalColumns(rows);
          }
          rethrow;
        }
      }
      if (_isMissingMemoColumnError(e)) {
        try {
          rows = await runSelectWithCycleFallback(
            withCycleBase: _homeworkItemSelectWithSplitNoMemo,
            withoutCycleBase: _homeworkItemSelectWithSplitNoMemoNoCycleBase,
          );
          return attachOptionalColumns(rows);
        } catch (memoFallbackError) {
          if (_isMissingDefaultSplitPartsError(memoFallbackError)) {
            rows = await runSelectWithCycleFallback(
              withCycleBase: _homeworkItemSelectLegacyNoMemo,
              withoutCycleBase: _homeworkItemSelectLegacyNoMemoNoCycleBase,
            );
            return attachOptionalColumns(rows);
          }
          rethrow;
        }
      }
      rethrow;
    }
    return attachOptionalColumns(rows);
  }

  DateTime? _parseTsOpt(dynamic v) {
    if (v == null) return null;
    final s = (v is String) ? v : '$v';
    if (s.trim().isEmpty) return null;
    return DateTime.tryParse(s)?.toLocal();
  }

  int? _parseIntOpt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return int.tryParse('$v');
  }

  String? _parseTrimmedTextOpt(dynamic v) {
    if (v == null) return null;
    final s = '$v'.trim();
    return s.isEmpty ? null : s;
  }

  int _parseInt(dynamic v, {int fallback = 0}) {
    return _parseIntOpt(v) ?? fallback;
  }

  int? _normalizePositiveInt(int? value) {
    if (value == null || value <= 0) return null;
    return value;
  }

  String? _normalizeAssignmentCode(String? raw) {
    return HomeworkLearningTrack.normalizeAssignmentCode(raw);
  }

  String _normalizeLearningTrackCode(String? raw) =>
      HomeworkLearningTrack.normalizeCode(raw);

  String _issueAssignmentCode([String? learningTrackCode]) {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const digits = '0123456789';
    final trackCode = _normalizeLearningTrackCode(learningTrackCode);
    String nextCode() {
      final sb = StringBuffer();
      sb.write(trackCode);
      for (int i = 0; i < 2; i++) {
        sb.write(letters[_assignmentCodeRandom.nextInt(letters.length)]);
      }
      for (int i = 0; i < 4; i++) {
        sb.write(digits[_assignmentCodeRandom.nextInt(digits.length)]);
      }
      return sb.toString();
    }

    for (int i = 0; i < 128; i++) {
      final candidate = nextCode();
      var conflict = false;
      for (final items in _byStudentId.values) {
        for (final item in items) {
          if (_normalizeAssignmentCode(item.assignmentCode) == candidate) {
            conflict = true;
            break;
          }
        }
        if (conflict) break;
      }
      if (!conflict) return candidate;
    }
    return nextCode();
  }

  String _ensureAssignmentCodeForTrack(String? raw, String learningTrackCode) {
    final normalized = _normalizeAssignmentCode(raw);
    if (normalized != null &&
        HomeworkLearningTrack.assignmentCodeMatchesTrack(
          normalized,
          learningTrackCode,
        )) {
      return normalized;
    }
    return _issueAssignmentCode(learningTrackCode);
  }

  String? _groupLearningTrackCode(String studentId, String groupId) {
    final group = groupById(studentId, groupId);
    final groupCode = group?.learningTrackCode.trim();
    if (HomeworkLearningTrack.isValidCode(groupCode)) {
      return _normalizeLearningTrackCode(groupCode);
    }
    for (final item
        in itemsInGroup(studentId, groupId, includeCompleted: true)) {
      final code = item.learningTrackCode.trim();
      if (HomeworkLearningTrack.isValidCode(code)) {
        return _normalizeLearningTrackCode(code);
      }
    }
    return null;
  }

  bool _groupAllowsLearningTrack({
    required String studentId,
    required String groupId,
    required String learningTrackCode,
  }) {
    final existing = _groupLearningTrackCode(studentId, groupId);
    if (existing == null) return true;
    return existing == _normalizeLearningTrackCode(learningTrackCode);
  }

  String _inferLearningTrackCode({
    required String studentId,
    required String? explicitCode,
    required String? courseLabel,
    required DateTime referenceDate,
  }) {
    if (HomeworkLearningTrack.isValidCode(explicitCode)) {
      return _normalizeLearningTrackCode(explicitCode);
    }
    final label = (courseLabel ?? '').trim();
    if (label.isEmpty) return HomeworkLearningTrack.extra.code;
    final students = DataManager.instance.students;
    var matchedIndex = -1;
    for (var i = 0; i < students.length; i++) {
      if (students[i].student.id == studentId) {
        matchedIndex = i;
        break;
      }
    }
    if (matchedIndex < 0) return HomeworkLearningTrack.extra.code;
    final student = students[matchedIndex].student;
    return SeasonRoadmapService.classifyDefaultLearningTrack(
      referenceDate: referenceDate,
      educationLevel: student.educationLevel,
      grade: student.grade,
      courseLabel: label,
    ).code;
  }

  Future<String?> _persistAssignmentCodeToServer({
    required String itemId,
    required String preferredCode,
  }) async {
    if (!_supportsAssignmentCodeColumn) return null;
    final normalizedItemId = itemId.trim();
    if (normalizedItemId.isEmpty) return null;
    final supa = Supabase.instance.client;
    var candidate =
        _normalizeAssignmentCode(preferredCode) ?? _issueAssignmentCode();
    final trackCode = HomeworkLearningTrack.codeFromAssignmentCode(candidate) ??
        HomeworkLearningTrack.extra.code;
    for (int attempt = 0; attempt < 6; attempt++) {
      try {
        final raw = await supa
            .from('homework_items')
            .update(<String, dynamic>{'assignment_code': candidate})
            .eq('id', normalizedItemId)
            .select('assignment_code');
        final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
        if (rows.isEmpty) {
          debugPrint(
            '[HW][assignmentCode][persist] no rows updated for $normalizedItemId',
          );
          return null;
        }
        final stored = _normalizeAssignmentCode(
                rows.first['assignment_code'] as String?) ??
            candidate;
        return stored;
      } catch (e, st) {
        if (_isMissingAssignmentCodeColumnError(e)) {
          _supportsAssignmentCodeColumn = false;
          debugPrint(
            '[HW][assignmentCode][persist] disabled assignment_code support: $e',
          );
          return null;
        }
        if (_isAssignmentCodeConflictError(e)) {
          candidate = _issueAssignmentCode(trackCode);
          continue;
        }
        debugPrint(
          '[HW][assignmentCode][persist][ERROR] item=$normalizedItemId $e\n$st',
        );
        return null;
      }
    }
    return null;
  }

  void _syncRecoveredAssignmentCodesToServer({
    required String studentId,
    required Map<String, String> recoveredCodesByItemId,
  }) {
    if (!_supportsAssignmentCodeColumn || recoveredCodesByItemId.isEmpty)
      return;
    for (final entry in recoveredCodesByItemId.entries) {
      final itemId = entry.key.trim();
      final preferredCode = _normalizeAssignmentCode(entry.value);
      if (itemId.isEmpty || preferredCode == null) continue;
      if (!_assignmentCodeSyncInFlightItemIds.add(itemId)) continue;
      unawaited(() async {
        try {
          final stored = await _persistAssignmentCodeToServer(
            itemId: itemId,
            preferredCode: preferredCode,
          );
          if (stored == null) return;
          final item = getById(studentId, itemId);
          if (item == null) return;
          if (_normalizeAssignmentCode(item.assignmentCode) == stored) return;
          item.assignmentCode = stored;
          _bump();
        } finally {
          _assignmentCodeSyncInFlightItemIds.remove(itemId);
        }
      }());
    }
  }

  HomeworkItem _parseHomeworkItemRow(Map<String, dynamic> r) {
    return HomeworkItem(
      id: (r['id'] as String?) ?? const Uuid().v4(),
      assignmentCode: _normalizeAssignmentCode(r['assignment_code'] as String?),
      learningTrackCode:
          _normalizeLearningTrackCode(r['learning_track_code'] as String?),
      title: (r['title'] as String?) ?? '',
      body: (r['body'] as String?) ?? '',
      color: Color(_parseInt(r['color'], fallback: 0xFF1976D2)),
      flowId: r['flow_id'] as String?,
      testOriginFlowId: _parseTrimmedTextOpt(r['test_origin_flow_id']),
      type: (r['type'] as String?)?.trim(),
      page: (r['page'] as String?)?.trim(),
      count: _parseIntOpt(r['count']),
      timeLimitMinutes:
          _normalizePositiveInt(_parseIntOpt(r['time_limit_minutes'])),
      recommendedMinutes:
          _normalizePositiveInt(_parseIntOpt(r['recommended_minutes'])),
      recommendedMinutesAuto:
          _normalizePositiveInt(_parseIntOpt(r['recommended_minutes_auto'])),
      pbPresetId: _parseTrimmedTextOpt(r['pb_preset_id']),
      memo: (r['memo'] as String?)?.trim(),
      content: (r['content'] as String?)?.trim(),
      bookId: (r['book_id'] as String?)?.trim(),
      gradeLabel: (r['grade_label'] as String?)?.trim(),
      sourceUnitLevel: (r['source_unit_level'] as String?)?.trim(),
      sourceUnitPath: (r['source_unit_path'] as String?)?.trim(),
      defaultSplitParts:
          (_parseIntOpt(r['default_split_parts']) ?? 1).clamp(1, 4).toInt(),
      orderIndex: _parseInt(r['order_index']),
      checkCount: _parseInt(r['check_count']),
      createdAt: _parseTsOpt(r['created_at']),
      updatedAt: _parseTsOpt(r['updated_at']),
      status: HomeworkStatus.values[
          (_parseInt(r['status'])).clamp(0, HomeworkStatus.values.length - 1)],
      phase: (_parseInt(r['phase'], fallback: 1)).clamp(0, 4),
      accumulatedMs: _parseInt(r['accumulated_ms']),
      cycleBaseAccumulatedMs: _parseInt(r['cycle_base_accumulated_ms']),
      runStart: _parseTsOpt(r['run_start']),
      completedAt: _parseTsOpt(r['completed_at']),
      firstStartedAt: _parseTsOpt(r['first_started_at']),
      submittedAt: _parseTsOpt(r['submitted_at']),
      confirmedAt: _parseTsOpt(r['confirmed_at']),
      waitingAt: _parseTsOpt(r['waiting_at']),
      preDoneProgress: _parseIntOpt(r['pre_done_progress']),
      preDoneAt: _parseTsOpt(r['pre_done_at']),
      preDoneIssueType: _parseTrimmedTextOpt(r['pre_done_issue_type']),
      preDoneIssueNote: _parseTrimmedTextOpt(r['pre_done_issue_note']),
      version: _parseInt(r['version'], fallback: 1),
    );
  }

  HomeworkGroup _parseHomeworkGroupRow(Map<String, dynamic> r) {
    return HomeworkGroup(
      id: (r['id'] as String?) ?? const Uuid().v4(),
      studentId: (r['student_id'] as String?) ?? '',
      title: ((r['title'] as String?) ?? '').trim(),
      flowId: (r['flow_id'] as String?)?.trim(),
      learningTrackCode:
          _normalizeLearningTrackCode(r['learning_track_code'] as String?),
      orderIndex: _parseInt(r['order_index']),
      status: ((r['status'] as String?) ?? 'active').trim(),
      sourceHomeworkItemId: (r['source_homework_item_id'] as String?)?.trim(),
      cycleStartedAt: _parseTsOpt(r['cycle_started_at']),
      createdAt: _parseTsOpt(r['created_at']),
      updatedAt: _parseTsOpt(r['updated_at']),
      version: _parseInt(r['version'], fallback: 1),
    );
  }

  HomeworkGroupItem _parseHomeworkGroupItemRow(Map<String, dynamic> r) {
    return HomeworkGroupItem(
      id: (r['id'] as String?) ?? const Uuid().v4(),
      groupId: (r['group_id'] as String?) ?? '',
      studentId: (r['student_id'] as String?) ?? '',
      homeworkItemId: (r['homework_item_id'] as String?) ?? '',
      itemOrderIndex: _parseInt(r['item_order_index']),
      createdAt: _parseTsOpt(r['created_at']),
      updatedAt: _parseTsOpt(r['updated_at']),
      version: _parseInt(r['version'], fallback: 1),
    );
  }

  int _compareGroupByOrder(HomeworkGroup a, HomeworkGroup b) {
    final orderCmp = a.orderIndex.compareTo(b.orderIndex);
    if (orderCmp != 0) return orderCmp;
    final aCreated = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bCreated = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final createdCmp = aCreated.compareTo(bCreated);
    if (createdCmp != 0) return createdCmp;
    return a.id.compareTo(b.id);
  }

  int _compareGroupItemByOrder(HomeworkGroupItem a, HomeworkGroupItem b) {
    final orderCmp = a.itemOrderIndex.compareTo(b.itemOrderIndex);
    if (orderCmp != 0) return orderCmp;
    final aCreated = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bCreated = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final createdCmp = aCreated.compareTo(bCreated);
    if (createdCmp != 0) return createdCmp;
    return a.id.compareTo(b.id);
  }

  bool _isLegacyGroupId(String id) => id.startsWith('legacy_');

  void _clearGroupCacheForStudent(String studentId) {
    final existingGroups = _groupsByStudentId.remove(studentId) ?? const [];
    final groupIds = existingGroups.map((g) => g.id).toSet();
    for (final gid in groupIds) {
      _groupItemsByGroupId.remove(gid);
    }
    _groupIdByItemId.removeWhere((_, gid) => groupIds.contains(gid));
  }

  void _applyFallbackGroupsForStudent(String studentId) {
    final list = _byStudentId[studentId] ?? const <HomeworkItem>[];
    if (list.isEmpty) return;
    final groups = _groupsByStudentId.putIfAbsent(studentId, () => []);

    final removedGroupIds = groups
        .where((g) => _isLegacyGroupId(g.id))
        .map((g) => g.id)
        .toList(growable: false);
    groups.removeWhere((g) => removedGroupIds.contains(g.id));
    for (final gid in removedGroupIds) {
      _groupItemsByGroupId.remove(gid);
    }
    _groupIdByItemId.removeWhere(
        (itemId, gid) => _isLegacyGroupId(gid) || !_containsItemId(itemId));

    // 그룹 연결 전 임시 카드는 서버 그룹이 붙을 자리(활성 그룹 꼬리)에 둔다.
    // 아이템 순번은 그룹 순번보다 작아서 그대로 쓰면 맨 위에 떴다가 내려간다.
    final legacyOrderBase = _nextGroupOrderIndex(studentId);
    for (final item in list) {
      if (item.status == HomeworkStatus.completed) continue;
      if (_groupIdByItemId.containsKey(item.id)) continue;
      final gid = 'legacy_${item.id}';
      groups.add(
        HomeworkGroup(
          id: gid,
          studentId: studentId,
          title: item.title,
          flowId: item.flowId,
          learningTrackCode: item.learningTrackCode,
          orderIndex: legacyOrderBase + item.orderIndex,
          sourceHomeworkItemId: item.id,
          status: 'active',
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
        ),
      );
      _groupItemsByGroupId[gid] = [
        HomeworkGroupItem(
          id: 'legacy_link_${item.id}',
          groupId: gid,
          studentId: studentId,
          homeworkItemId: item.id,
          itemOrderIndex: 0,
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
        ),
      ];
      _groupIdByItemId[item.id] = gid;
    }
    groups.sort(_compareGroupByOrder);
  }

  bool _containsItemId(String itemId) {
    for (final list in _byStudentId.values) {
      if (list.any((e) => e.id == itemId)) return true;
    }
    return false;
  }

  int _ensureLocalGroupLink({
    required String studentId,
    required String groupId,
    required String itemId,
    int? itemOrderIndex,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final cleanedStudentId = studentId.trim();
    final cleanedGroupId = groupId.trim();
    final cleanedItemId = itemId.trim();
    if (cleanedStudentId.isEmpty ||
        cleanedGroupId.isEmpty ||
        cleanedItemId.isEmpty) {
      return itemOrderIndex ?? 0;
    }
    final targetGroups = _groupsByStudentId[cleanedStudentId];
    final hasTargetGroup =
        targetGroups != null && targetGroups.any((g) => g.id == cleanedGroupId);
    if (!hasTargetGroup) {
      return itemOrderIndex ?? 0;
    }

    int resolveNextOrder(List<HomeworkGroupItem> links) {
      var maxOrder = -1;
      for (final link in links) {
        if (link.itemOrderIndex > maxOrder) {
          maxOrder = link.itemOrderIndex;
        }
      }
      return maxOrder + 1;
    }

    final previousGroupId = _groupIdByItemId[cleanedItemId];
    if (previousGroupId != null && previousGroupId != cleanedGroupId) {
      final previousLinks = _groupItemsByGroupId[previousGroupId];
      if (previousLinks != null) {
        previousLinks.removeWhere((e) => e.homeworkItemId == cleanedItemId);
        if (previousLinks.isEmpty) {
          _groupItemsByGroupId.remove(previousGroupId);
        }
      }
      if (_isLegacyGroupId(previousGroupId)) {
        _groupsByStudentId[cleanedStudentId]
            ?.removeWhere((g) => g.id == previousGroupId);
      }
    }

    final links = _groupItemsByGroupId.putIfAbsent(
        cleanedGroupId, () => <HomeworkGroupItem>[]);
    final existingIdx =
        links.indexWhere((e) => e.homeworkItemId == cleanedItemId);
    final resolvedOrder = itemOrderIndex ??
        (existingIdx >= 0
            ? links[existingIdx].itemOrderIndex
            : resolveNextOrder(links));
    final now = DateTime.now();
    if (existingIdx >= 0) {
      links[existingIdx].itemOrderIndex = resolvedOrder;
      links[existingIdx].updatedAt = updatedAt ?? now;
    } else {
      links.add(
        HomeworkGroupItem(
          id: 'local_link_${cleanedGroupId}_$cleanedItemId',
          groupId: cleanedGroupId,
          studentId: cleanedStudentId,
          homeworkItemId: cleanedItemId,
          itemOrderIndex: resolvedOrder,
          createdAt: createdAt ?? now,
          updatedAt: updatedAt ?? now,
        ),
      );
    }
    links.sort(_compareGroupItemByOrder);
    _groupIdByItemId[cleanedItemId] = cleanedGroupId;
    return resolvedOrder;
  }

  bool _hasPendingCreates(String studentId) =>
      (_pendingItemCreatesByStudentId[studentId]?.isNotEmpty ?? false) ||
      (_pendingGroupCreatesByStudentId[studentId]?.isNotEmpty ?? false);

  /// [reloadStartedAt]에 시작한 조회가 이 생성 결과를 아직 반영하지 못했을 수
  /// 있는지. 저장이 끝나기 전에 시작한 조회는 오래된 서버 상태다.
  bool _pendingCreateUnconfirmed(
    DateTime registeredAt,
    DateTime? settledAt,
    DateTime reloadStartedAt,
  ) {
    if (DateTime.now().difference(registeredAt) > _pendingCreateMaxAge) {
      return false;
    }
    if (settledAt == null) return true;
    return reloadStartedAt.isBefore(settledAt);
  }

  void _registerPendingItemCreate({
    required String studentId,
    required String groupId,
    required HomeworkItem item,
  }) {
    HomeworkGroupItem? link;
    for (final candidate
        in _groupItemsByGroupId[groupId] ?? const <HomeworkGroupItem>[]) {
      if (candidate.homeworkItemId == item.id) {
        link = candidate;
        break;
      }
    }
    _pendingItemCreatesByStudentId.putIfAbsent(
      studentId,
      () => <String, _PendingItemCreate>{},
    )[item.id] = _PendingItemCreate(
      item: item,
      link: link,
      registeredAt: DateTime.now(),
    );
  }

  void _registerPendingGroupCreate(HomeworkGroup group) {
    _pendingGroupCreatesByStudentId.putIfAbsent(
      group.studentId,
      () => <String, _PendingGroupCreate>{},
    )[group.id] = _PendingGroupCreate(
      group: group,
      registeredAt: DateTime.now(),
    );
  }

  void _settlePendingItemCreate(String studentId, String itemId) {
    _pendingItemCreatesByStudentId[studentId]?[itemId]?.settledAt =
        DateTime.now();
  }

  void _settlePendingGroupCreate(String studentId, String groupId) {
    _pendingGroupCreatesByStudentId[studentId]?[groupId]?.settledAt =
        DateTime.now();
  }

  void _forgetPendingItemCreates(String studentId, Iterable<String> itemIds) {
    final pending = _pendingItemCreatesByStudentId[studentId];
    if (pending == null) return;
    for (final id in itemIds) {
      pending.remove(id);
    }
    if (pending.isEmpty) _pendingItemCreatesByStudentId.remove(studentId);
  }

  /// 서버에 저장되지 않은 것으로 확인된 새 하위과제를 로컬에서만 지운다.
  void _dropLocalCreatedItem(String studentId, String itemId) {
    _byStudentId[studentId]?.removeWhere((e) => e.id == itemId);
    final gid = _groupIdByItemId.remove(itemId);
    if (gid != null) {
      _groupItemsByGroupId[gid]?.removeWhere((l) => l.homeworkItemId == itemId);
    }
    _forgetPendingItemCreates(studentId, <String>[itemId]);
  }

  /// 서버에 저장되지 않은 것으로 확인된 새 그룹과 그 하위과제를 로컬에서 지운다.
  void _dropLocalCreatedGroup(
    String studentId,
    String groupId,
    Iterable<String> itemIds,
  ) {
    for (final id in itemIds) {
      _dropLocalCreatedItem(studentId, id);
    }
    _groupsByStudentId[studentId]?.removeWhere((g) => g.id == groupId);
    _groupItemsByGroupId.remove(groupId);
    final pending = _pendingGroupCreatesByStudentId[studentId];
    pending?.remove(groupId);
    if (pending != null && pending.isEmpty) {
      _pendingGroupCreatesByStudentId.remove(studentId);
    }
  }

  /// 재조회가 덮어쓴 학생 목록에 아직 확인되지 않은 새 하위과제를 다시 붙인다.
  void _restorePendingItemCreates(String studentId, DateTime reloadStartedAt) {
    final pending = _pendingItemCreatesByStudentId[studentId];
    if (pending == null || pending.isEmpty) return;
    final list = _byStudentId.putIfAbsent(studentId, () => <HomeworkItem>[]);
    var added = false;
    pending.removeWhere((id, entry) {
      if (!_pendingCreateUnconfirmed(
        entry.registeredAt,
        entry.settledAt,
        reloadStartedAt,
      )) {
        return true;
      }
      if (!list.any((e) => e.id == id)) {
        list.add(entry.item);
        added = true;
      }
      return false;
    });
    if (pending.isEmpty) _pendingItemCreatesByStudentId.remove(studentId);
    if (added) _sortStudentList(list);
  }

  /// 로컬에서 바꾼 하위과제의 서버 저장을 시작할 때 부른다. 같은 과제의 연속
  /// 저장(순서 변경 후 제출 등)은 하나로 묶인다.
  void _beginLocalItemEdits(String studentId, Iterable<HomeworkItem> items) {
    final now = DateTime.now();
    final edits = _localItemEditsByStudentId.putIfAbsent(
      studentId,
      () => <String, _LocalItemEdit>{},
    );
    for (final item in items) {
      final edit = edits.putIfAbsent(
        item.id,
        () => _LocalItemEdit(item: item, touchedAt: now),
      );
      edit
        ..item = item
        ..inFlight += 1
        ..touchedAt = now
        ..settledAt = null;
    }
  }

  /// 저장이 끝나면 부른다. 실패하면 보호를 바로 풀어 다음 재조회가 서버 값으로
  /// 되돌리게 한다. 성공하면 저장 뒤 시작되는 재조회를 하나 예약해 실시간
  /// 이벤트가 오지 않아도 서버 값으로 수렴하게 한다.
  void _endLocalItemEdits(
    String studentId,
    Iterable<String> itemIds, {
    bool failed = false,
  }) {
    final edits = _localItemEditsByStudentId[studentId];
    if (edits != null) {
      final now = DateTime.now();
      for (final id in itemIds) {
        final edit = edits[id];
        if (edit == null) continue;
        if (failed) {
          edits.remove(id);
          continue;
        }
        edit.inFlight = math.max(0, edit.inFlight - 1);
        if (edit.inFlight == 0) edit.settledAt = now;
      }
      if (edits.isEmpty) _localItemEditsByStudentId.remove(studentId);
    }
    if (!failed) _scheduleRealtimeReload(studentId);
  }

  /// 이미 서버에 반영된 변경을 로컬에 먼저 그릴 때 부른다.
  void _markLocalItemEditsSaved(
    String studentId,
    Iterable<HomeworkItem> items,
  ) {
    final list = items.toList(growable: false);
    if (list.isEmpty) return;
    _beginLocalItemEdits(studentId, list);
    _endLocalItemEdits(studentId, list.map((e) => e.id));
  }

  bool _localItemEditUnconfirmed(
    _LocalItemEdit edit,
    DateTime reloadStartedAt,
  ) {
    if (DateTime.now().difference(edit.touchedAt) > _localItemEditMaxAge) {
      return false;
    }
    if (edit.inFlight > 0) return true;
    final settledAt = edit.settledAt;
    return settledAt != null && reloadStartedAt.isBefore(settledAt);
  }

  /// 아직 서버 확인을 받지 못한 로컬 변경이 있는지. 그룹 요약 카드가 서버
  /// runtime 대신 하위과제 단계를 기준으로 그리도록 할 때 쓴다.
  bool hasUnconfirmedLocalEdit(String studentId, String itemId) {
    final edit = _localItemEditsByStudentId[studentId]?[itemId];
    if (edit == null) return false;
    return DateTime.now().difference(edit.touchedAt) <= _localItemEditMaxAge;
  }

  /// 재조회 결과에서 이 기기가 아직 저장 중인 하위과제를 로컬 값으로 되돌린다.
  void _restoreLocalItemEdits(String studentId, DateTime reloadStartedAt) {
    final edits = _localItemEditsByStudentId[studentId];
    if (edits == null || edits.isEmpty) return;
    final list = _byStudentId[studentId];
    var replaced = false;
    edits.removeWhere((id, edit) {
      if (!_localItemEditUnconfirmed(edit, reloadStartedAt)) return true;
      if (list == null) return false;
      final idx = list.indexWhere((e) => e.id == id);
      if (idx < 0) return false;
      if (!identical(list[idx], edit.item)) {
        list[idx] = edit.item;
        replaced = true;
      }
      return false;
    });
    if (edits.isEmpty) _localItemEditsByStudentId.remove(studentId);
    if (replaced && list != null) _sortStudentList(list);
  }

  /// 그룹 캐시를 서버 기준으로 다시 만든 뒤, 아직 확인되지 않은 새 그룹과
  /// 하위과제 연결을 다시 붙인다. 임시(legacy) 그룹이 생기기 전에 불러야 한다.
  void _restorePendingGroupCreates(String studentId, DateTime reloadStartedAt) {
    final pendingGroups = _pendingGroupCreatesByStudentId[studentId];
    if (pendingGroups != null && pendingGroups.isNotEmpty) {
      final groups = _groupsByStudentId.putIfAbsent(
        studentId,
        () => <HomeworkGroup>[],
      );
      var added = false;
      pendingGroups.removeWhere((id, entry) {
        if (!_pendingCreateUnconfirmed(
          entry.registeredAt,
          entry.settledAt,
          reloadStartedAt,
        )) {
          return true;
        }
        if (!groups.any((g) => g.id == id)) {
          groups.add(entry.group);
          added = true;
        }
        return false;
      });
      if (pendingGroups.isEmpty) {
        _pendingGroupCreatesByStudentId.remove(studentId);
      }
      if (added) groups.sort(_compareGroupByOrder);
    }
    final pendingItems = _pendingItemCreatesByStudentId[studentId];
    if (pendingItems == null || pendingItems.isEmpty) return;
    final groups = _groupsByStudentId[studentId] ?? const <HomeworkGroup>[];
    for (final entry in pendingItems.values) {
      final link = entry.link;
      if (link == null) continue;
      if (!_pendingCreateUnconfirmed(
        entry.registeredAt,
        entry.settledAt,
        reloadStartedAt,
      )) {
        continue;
      }
      if (_groupIdByItemId.containsKey(link.homeworkItemId)) continue;
      if (!groups.any((g) => g.id == link.groupId)) continue;
      final links = _groupItemsByGroupId.putIfAbsent(
        link.groupId,
        () => <HomeworkGroupItem>[],
      );
      if (!links.any((l) => l.homeworkItemId == link.homeworkItemId)) {
        links.add(link);
        links.sort(_compareGroupItemByOrder);
      }
      _groupIdByItemId[link.homeworkItemId] = link.groupId;
    }
  }

  Set<String> get _studentIdsWithPendingCreates => <String>{
        ..._pendingItemCreatesByStudentId.keys,
        ..._pendingGroupCreatesByStudentId.keys,
      };

  /// 응답을 받지 못한 쓰기만 재시도한다. 권한·제약 위반 같은 DB 오류는
  /// 다시 보내도 같은 결과라 바로 실패로 본다.
  bool _isTransientWriteError(Object error) {
    if (error is PostgrestException) {
      final code = (error.code ?? '').trim();
      return code.length == 3 && code.startsWith('5');
    }
    if (error is AuthException) return false;
    return true;
  }

  /// 저장 결과를 모를 때 서버에 하위과제와 그룹 연결이 있는지 확인한다.
  /// 연결 없이 하위과제만 남았다면 지운다. 확인 자체가 실패하면 null.
  Future<bool?> _checkCreatedItemOnServer({
    required String itemId,
  }) async {
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      final itemRows = await supa
          .from('homework_items')
          .select('id')
          .eq('academy_id', academyId)
          .eq('id', itemId)
          .limit(1);
      if ((itemRows as List).isEmpty) return false;
      final linkRows = await supa
          .from('homework_group_items')
          .select('group_id')
          .eq('academy_id', academyId)
          .eq('homework_item_id', itemId)
          .limit(1);
      if ((linkRows as List).isNotEmpty) return true;
      await supa
          .from('homework_items')
          .delete()
          .eq('academy_id', academyId)
          .eq('id', itemId);
      return false;
    } catch (e) {
      debugPrint('[HW][create][verify] item=$itemId failed: $e');
      return null;
    }
  }

  Future<void> _reloadGroups({
    required String academyId,
    String? studentId,
    bool bump = true,
    int? expectedSessionGeneration,
  }) async {
    final reloadStartedAt = DateTime.now();
    final sid = studentId?.trim() ?? '';
    final targetStudent = sid.isEmpty ? null : sid;
    final supa = Supabase.instance.client;
    try {
      Future<List<Map<String, dynamic>>> runGroupQuery(
        String selectColumns,
      ) async {
        dynamic buildGroupQuery() {
        dynamic query = supa
            .from('homework_groups')
            .select(selectColumns)
            .eq('academy_id', academyId);
        if (targetStudent != null) {
          query = query.eq('student_id', targetStudent);
        }
          return query
            .order('order_index', ascending: true)
              .order('updated_at', ascending: false)
              .order('id', ascending: true);
        }

        return _selectAllPaged(buildGroupQuery);
      }

      Future<List<Map<String, dynamic>>>
          runGroupQueryWithoutLearningTrack() async {
        try {
          return await runGroupQuery(_homeworkGroupSelectNoLearningTrack);
        } catch (e) {
          if (_isMissingGroupCycleStartedColumnError(e)) {
            return await runGroupQuery(_homeworkGroupSelectLegacy);
          }
          rethrow;
        }
      }

      Future<List<Map<String, dynamic>>> runGroupQueryWithFallback() async {
        if (!_supportsLearningTrackColumn) {
          return await runGroupQueryWithoutLearningTrack();
        }
        try {
          return await runGroupQuery(_homeworkGroupSelect);
        } catch (e) {
          if (_isMissingGroupCycleStartedColumnError(e)) {
            try {
              return await runGroupQuery(_homeworkGroupSelectNoCycleStarted);
            } catch (noCycleError) {
              if (_isMissingLearningTrackColumnError(noCycleError)) {
                _supportsLearningTrackColumn = false;
                return await runGroupQueryWithoutLearningTrack();
              }
              rethrow;
            }
          }
          if (_isMissingLearningTrackColumnError(e)) {
            _supportsLearningTrackColumn = false;
            return await runGroupQueryWithoutLearningTrack();
          }
          rethrow;
        }
      }

      dynamic buildGroupItemQuery() {
        dynamic query = supa
          .from('homework_group_items')
          .select(_homeworkGroupItemSelect)
          .eq('academy_id', academyId);
      if (targetStudent != null) {
          query = query.eq('student_id', targetStudent);
      }
        return query
          .order('item_order_index', ascending: true)
            .order('updated_at', ascending: false)
            .order('id', ascending: true);
      }

      final groupRows = await runGroupQueryWithFallback();
      final groupItemRows = await _selectAllPaged(buildGroupItemQuery);
      List<Map<String, dynamic>> runtimeRows = const [];
      try {
        runtimeRows = await _selectAllPaged(() {
          dynamic query = supa
            .from('homework_group_runtime')
            .select(_homeworkGroupRuntimeSelect)
            .eq('academy_id', academyId);
        if (targetStudent != null) {
            query = query.eq('student_id', targetStudent);
        }
          return query.order('group_id', ascending: true);
        });
      } catch (e) {
        if (!_isMissingGroupRuntimeTableError(e)) rethrow;
      }
      if ((expectedSessionGeneration != null &&
              expectedSessionGeneration != _sessionGeneration) ||
          _loadedAcademyId != academyId) {
        return;
      }
      final runtimeByGroupId = <String, Map<String, dynamic>>{};
      for (final row in runtimeRows) {
        final gid = (row['group_id'] as String?)?.trim() ?? '';
        if (gid.isEmpty) continue;
        runtimeByGroupId[gid] = row;
      }

      if (targetStudent != null) {
        _clearGroupCacheForStudent(targetStudent);
      } else {
        _groupsByStudentId.clear();
        _groupItemsByGroupId.clear();
        _groupIdByItemId.clear();
      }

      final groupIds = <String>{};
      for (final row in groupRows) {
        final g = _parseHomeworkGroupRow(row);
        if (g.studentId.isEmpty) continue;
        final runtime = runtimeByGroupId[g.id];
        if (runtime != null) {
          g.runtimePhase =
              (_parseInt(runtime['phase'], fallback: 0)).clamp(0, 4).toInt();
          g.runtimeAccumulatedMs = _parseInt(runtime['accumulated_ms']);
          g.runtimeRunStart = _parseTsOpt(runtime['run_start']);
          g.runtimeFirstStartedAt = _parseTsOpt(runtime['first_started_at']);
          g.runtimeCheckCount = _parseInt(runtime['check_count']);
          g.runtimeUpdatedAt = _parseTsOpt(runtime['updated_at']);
        }
        _groupsByStudentId.putIfAbsent(g.studentId, () => []).add(g);
        groupIds.add(g.id);
      }
      for (final groups in _groupsByStudentId.values) {
        groups.sort(_compareGroupByOrder);
      }

      for (final row in groupItemRows) {
        final gi = _parseHomeworkGroupItemRow(row);
        if (gi.groupId.isEmpty ||
            gi.studentId.isEmpty ||
            gi.homeworkItemId.isEmpty ||
            !groupIds.contains(gi.groupId)) {
          continue;
        }
        _groupItemsByGroupId.putIfAbsent(gi.groupId, () => []).add(gi);
        _groupIdByItemId[gi.homeworkItemId] = gi.groupId;
      }
      for (final links in _groupItemsByGroupId.values) {
        links.sort(_compareGroupItemByOrder);
      }

      if (targetStudent != null) {
        _restorePendingGroupCreates(targetStudent, reloadStartedAt);
        _applyFallbackGroupsForStudent(targetStudent);
      } else {
        for (final sid in _studentIdsWithPendingCreates) {
          _restorePendingGroupCreates(sid, reloadStartedAt);
        }
        for (final sid in _byStudentId.keys) {
          _applyFallbackGroupsForStudent(sid);
        }
      }
      if (bump) _bump();
    } catch (e, st) {
      if (!_isMissingGroupTableError(e)) {
        // ignore: avoid_print
        print('[HW][groups][ERROR] $e\n$st');
      }
      // 조회가 실패해 서버 상태를 모르므로 보류 중인 생성은 모두 유지한다.
      final noServerState = DateTime.fromMillisecondsSinceEpoch(0);
      if (targetStudent != null) {
        _clearGroupCacheForStudent(targetStudent);
        _restorePendingGroupCreates(targetStudent, noServerState);
        _applyFallbackGroupsForStudent(targetStudent);
      } else {
        _groupsByStudentId.clear();
        _groupItemsByGroupId.clear();
        _groupIdByItemId.clear();
        for (final sid in _studentIdsWithPendingCreates) {
          _restorePendingGroupCreates(sid, noServerState);
        }
        for (final sid in _byStudentId.keys) {
          _applyFallbackGroupsForStudent(sid);
        }
      }
      if (bump) _bump();
    }
  }

  Future<void> _reloadGroupsForStudentByAcademy({
    required String academyId,
    required String studentId,
  }) async {
    if (studentId.trim().isEmpty) return;
    await _reloadGroups(
      academyId: academyId,
      studentId: studentId,
    );
  }

  int _compareByOrder(HomeworkItem a, HomeworkItem b) {
    final orderCmp = a.orderIndex.compareTo(b.orderIndex);
    if (orderCmp != 0) return orderCmp;
    final aCreated = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final bCreated = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final createdCmp = aCreated.compareTo(bCreated);
    if (createdCmp != 0) return createdCmp;
    return a.id.compareTo(b.id);
  }

  void _sortStudentList(List<HomeworkItem> list) {
    list.sort(_compareByOrder);
  }

  int _nextActiveOrderIndex(String studentId) {
    final list = _byStudentId[studentId] ?? const <HomeworkItem>[];
    var maxOrder = -1;
    for (final item in list) {
      if (item.status == HomeworkStatus.completed) continue;
      if (item.orderIndex > maxOrder) {
        maxOrder = item.orderIndex;
      }
    }
    return maxOrder + 1;
  }

  int _nextActiveOrderIndexExcluding(String studentId, {String? excludeId}) {
    final list = _byStudentId[studentId] ?? const <HomeworkItem>[];
    var maxOrder = -1;
    for (final item in list) {
      if (item.status == HomeworkStatus.completed) continue;
      if (excludeId != null && item.id == excludeId) continue;
      if (item.orderIndex > maxOrder) {
        maxOrder = item.orderIndex;
      }
    }
    return maxOrder + 1;
  }

  int _nextGroupOrderIndex(String studentId) {
    final list = _groupsByStudentId[studentId] ?? const <HomeworkGroup>[];
    var maxOrder = -1;
    for (final group in list) {
      if (group.status == 'archived') continue;
      if (group.orderIndex > maxOrder) {
        maxOrder = group.orderIndex;
      }
    }
    return maxOrder + 1;
  }

  List<HomeworkItem> items(String studentId) {
    final list = _byStudentId[studentId] ?? const <HomeworkItem>[];
    final copied = List<HomeworkItem>.from(list);
    copied.sort(_compareByOrder);
    return copied;
  }

  /// 작업 집합과, 화면을 열 때 읽어 둔 완료 이력을 합친다.
  List<HomeworkItem> itemsWithHistory(String studentId) {
    final live = items(studentId);
    final history = _historyByStudentId[studentId] ?? const <HomeworkItem>[];
    if (history.isEmpty) return live;
    final seen = <String>{for (final item in live) item.id};
    final merged = List<HomeworkItem>.from(live);
    for (final item in history) {
      if (seen.add(item.id)) merged.add(item);
    }
    merged.sort(_compareByOrder);
    return merged;
  }

  Future<void> loadCompletedHistory({
    required String studentId,
    DateTime? completedFrom,
    DateTime? completedTo,
    String? bookId,
    String? gradeLabel,
    String? sourceUnitLevel,
    bool hydrate = false,
  }) async {
    final id = studentId.trim();
    if (id.isEmpty) return;
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final rows = await _fetchHomeworkRows(
        supa: Supabase.instance.client,
        academyId: academyId,
        studentId: id,
        completedOnly: true,
        completedFrom: completedFrom,
        completedTo: completedTo,
        bookId: bookId,
        gradeLabel: gradeLabel,
        sourceUnitLevel: sourceUnitLevel,
      );
      final parsed = <HomeworkItem>[
        for (final row in rows) _parseHomeworkItemRow(row),
      ];
      if (hydrate && parsed.isNotEmpty) {
        await _hydratePageMappingsFromServer(
          academyId: academyId,
          items: parsed,
        );
        await _hydrateUnitAndProblemMappingsFromServer(
          academyId: academyId,
          items: parsed,
        );
      }
      _mergeHistory(id, parsed);
      _bump();
    } catch (e, st) {
      debugPrint('[HW][history][ERROR] student=$id $e\n$st');
    }
  }

  Future<void> ensureHistoryItems(
    String studentId,
    Iterable<String> itemIds, {
    bool hydrate = true,
  }) async {
    final id = studentId.trim();
    if (id.isEmpty) return;
    final missing = <String>[];
    for (final raw in itemIds) {
      final itemId = raw.trim();
      if (itemId.isEmpty) continue;
      if (getById(id, itemId) != null) continue;
      missing.add(itemId);
    }
    if (missing.isEmpty) return;
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final rows = await _fetchHomeworkRows(
        supa: Supabase.instance.client,
        academyId: academyId,
        studentId: id,
        itemIds: missing,
      );
      final parsed = <HomeworkItem>[
        for (final row in rows) _parseHomeworkItemRow(row),
      ];
      if (hydrate && parsed.isNotEmpty) {
        await _hydratePageMappingsFromServer(
          academyId: academyId,
          items: parsed,
        );
        await _hydrateUnitAndProblemMappingsFromServer(
          academyId: academyId,
          items: parsed,
        );
      }
      final live = _byStudentId.putIfAbsent(id, () => <HomeworkItem>[]);
      final history = <HomeworkItem>[];
      for (final item in parsed) {
        if (item.status == HomeworkStatus.completed) {
          history.add(item);
        } else if (!live.any((existing) => existing.id == item.id)) {
          live.add(item);
        }
      }
      if (history.isNotEmpty) _mergeHistory(id, history);
      _bump();
    } catch (e, st) {
      debugPrint('[HW][history][items][ERROR] student=$id $e\n$st');
    }
  }

  void _mergeHistory(String studentId, List<HomeworkItem> incoming) {
    final liveIds = <String>{
      for (final item in _byStudentId[studentId] ?? const <HomeworkItem>[])
        item.id,
    };
    final byId = <String, HomeworkItem>{
      for (final item in _historyByStudentId[studentId] ?? const <HomeworkItem>[])
        item.id: item,
    };
    for (final item in incoming) {
      if (liveIds.contains(item.id)) {
        byId.remove(item.id);
        continue;
      }
      byId[item.id] = item;
    }
    if (byId.isEmpty) {
      _historyByStudentId.remove(studentId);
    } else {
      _historyByStudentId[studentId] = byId.values.toList();
    }
  }

  List<HomeworkGroup> groups(
    String studentId, {
    bool includeArchived = false,
  }) {
    final groups = _groupsByStudentId[studentId] ?? const <HomeworkGroup>[];
    final copied = List<HomeworkGroup>.from(groups);
    copied.sort(_compareGroupByOrder);
    if (includeArchived) return copied;
    return copied.where((g) => g.status != 'archived').toList();
  }

  HomeworkGroup? groupById(String studentId, String groupId) {
    final groups = _groupsByStudentId[studentId];
    if (groups == null || groups.isEmpty) return null;
    for (final g in groups) {
      if (g.id == groupId) return g;
    }
    return null;
  }

  String? groupIdOfItem(String itemId) => _groupIdByItemId[itemId];

  List<HomeworkGroupItem> groupLinks(String groupId) {
    final links = _groupItemsByGroupId[groupId] ?? const <HomeworkGroupItem>[];
    final copied = List<HomeworkGroupItem>.from(links);
    copied.sort(_compareGroupItemByOrder);
    return copied;
  }

  List<HomeworkItem> itemsInGroup(
    String studentId,
    String groupId, {
    bool includeCompleted = false,
  }) {
    final list = _byStudentId[studentId] ?? const <HomeworkItem>[];
    final byId = <String, HomeworkItem>{for (final item in list) item.id: item};
    if (includeCompleted) {
      for (final item
          in _historyByStudentId[studentId] ?? const <HomeworkItem>[]) {
        byId.putIfAbsent(item.id, () => item);
      }
    }
    if (byId.isEmpty) return const [];
    final links = groupLinks(groupId);
    final out = <HomeworkItem>[];
    for (final link in links) {
      final item = byId[link.homeworkItemId];
      if (item == null) continue;
      if (!includeCompleted && item.status == HomeworkStatus.completed)
        continue;
      out.add(item);
    }
    if (out.isNotEmpty) return out;
    // fallback: group 매핑이 없는 레거시/이행 중 상태에서도 최소 1개 보장
    final group = groupById(studentId, groupId);
    final sourceItemId = group?.sourceHomeworkItemId?.trim() ?? '';
    if (sourceItemId.isNotEmpty) {
      final item = byId[sourceItemId];
      if (item != null &&
          (includeCompleted || item.status != HomeworkStatus.completed)) {
        return [item];
      }
    }
    return const [];
  }

  Future<List<HomeworkItem>> itemsForStats(
    String studentId, {
    bool excludeAssigned = false,
  }) async {
    final list = items(studentId);
    if (!excludeAssigned) return list;
    final assignedIds =
        await HomeworkAssignmentStore.instance.loadAssignedItemIds(studentId);
    if (assignedIds.isEmpty) return list;
    return list.where((e) => !assignedIds.contains(e.id)).toList();
  }

  HomeworkRecentTemplatePart _toRecentTemplatePart(HomeworkItem item) {
    return HomeworkRecentTemplatePart(
      sourceItemId: item.id,
      assignmentCode: _normalizeAssignmentCode(item.assignmentCode),
      learningTrackCode: _normalizeLearningTrackCode(item.learningTrackCode),
      title: item.title.trim().isEmpty ? '(제목 없음)' : item.title.trim(),
      body: item.body,
      color: item.color,
      flowId: item.flowId,
      testOriginFlowId: (item.testOriginFlowId ?? '').trim().isEmpty
          ? null
          : item.testOriginFlowId!.trim(),
      type: item.type,
      page: item.page,
      count: item.count,
      timeLimitMinutes: _normalizePositiveInt(item.timeLimitMinutes),
      pbPresetId: (item.pbPresetId ?? '').trim().isEmpty
          ? null
          : item.pbPresetId!.trim(),
      memo: item.memo,
      content: item.content,
      bookId: item.bookId,
      gradeLabel: item.gradeLabel,
      sourceUnitLevel: item.sourceUnitLevel,
      sourceUnitPath: item.sourceUnitPath,
      unitMappings: item.unitMappings == null
          ? null
          : List<Map<String, dynamic>>.from(
              item.unitMappings!.map((e) => Map<String, dynamic>.from(e)),
            ),
      defaultSplitParts: item.defaultSplitParts.clamp(1, 4).toInt(),
      createdAt: item.createdAt ??
          item.updatedAt ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  int? _timeLimitMinutesFromPreset(LearningProblemDocumentExportPreset preset) {
    final raw = preset.timeLimitText.replaceAll(RegExp(r'\s+'), '');
    if (raw.isEmpty) return null;
    final match = RegExp(r'(\d+)').firstMatch(raw);
    if (match == null) return null;
    return _normalizePositiveInt(int.tryParse(match.group(1) ?? ''));
  }

  int _safeIntFromDynamic(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('$raw') ?? 0;
  }

  int? _questionPageCountFromPreset(
    LearningProblemDocumentExportPreset preset,
  ) {
    final renderConfig = preset.renderConfig;
    final rawPageRows = renderConfig['pageColumnQuestionCounts'];
    if (rawPageRows is List) {
      var maxPageIndex = 0;
      for (final row in rawPageRows) {
        if (row is! Map) continue;
        final map = Map<String, dynamic>.from(row);
        final pageIndex = _safeIntFromDynamic(
          map['pageIndex'] ?? map['page'] ?? map['pageNo'] ?? map['pageNumber'],
        );
        final left = _safeIntFromDynamic(
          map['left'] ?? map['leftCount'] ?? map['col1'],
        );
        final right = _safeIntFromDynamic(
          map['right'] ?? map['rightCount'] ?? map['col2'],
        );
        if (pageIndex <= 0 || left + right <= 0) continue;
        if (pageIndex > maxPageIndex) maxPageIndex = pageIndex;
      }
      if (maxPageIndex > 0) return maxPageIndex;
    }

    final questionCount = preset.selectedQuestionCount > 0
        ? preset.selectedQuestionCount
        : preset.selectedQuestionUids.length;
    if (questionCount <= 0) return null;
    final layoutColumns = _safeIntFromDynamic(renderConfig['layoutColumns']);
    final defaultPerPage = layoutColumns == 2 ? 8 : 4;
    final maxQuestionsPerPage =
        _safeIntFromDynamic(renderConfig['maxQuestionsPerPage']);
    final perPage =
        maxQuestionsPerPage > 0 ? maxQuestionsPerPage : defaultPerPage;
    if (perPage <= 0) return null;
    return ((questionCount + perPage - 1) / perPage).floor();
  }

  String _pageRangeFromPageCount(int? pageCount) {
    if (pageCount == null || pageCount <= 0) return '';
    if (pageCount == 1) return '1';
    return '1-$pageCount';
  }

  HomeworkRecentTemplate templateFromGeneratedAssignmentPreset(
    LearningProblemDocumentExportPreset preset,
  ) {
    final createdAt =
        (preset.createdAt ?? preset.updatedAt)?.toLocal() ?? DateTime.now();
    final title = preset.displayName.trim().isEmpty
        ? '(제목 없음)'
        : preset.displayName.trim();
    final bookLabel = preset.assignmentBookLabel.trim().isNotEmpty
        ? preset.assignmentBookLabel.trim()
        : (preset.sourceDocumentName.trim().isNotEmpty
            ? preset.sourceDocumentName.trim()
            : '문제은행');
    final gradeLabel = preset.assignmentGradeLabel.trim();
    final courseLabel = preset.assignmentCourseLabel.trim();
    final bookId =
        '${preset.renderConfig['assignmentBookId'] ?? preset.renderConfig['bookId'] ?? ''}'
            .trim();
    final bookGradeLabel =
        '${preset.renderConfig['assignmentBookGradeLabel'] ?? ''}'.trim();
    final preferredFlowId =
        '${preset.renderConfig['assignmentFlowId'] ?? preset.renderConfig['flowId'] ?? ''}'
            .trim();
    final preferredFlowName = StudentFlow.normalizeName(
      '${preset.renderConfig['assignmentFlowName'] ?? preset.renderConfig['flowName'] ?? preset.renderConfig['preferredFlowName'] ?? preset.renderConfig['assignmentFlow'] ?? ''}'
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
    );
    final libraryItems = preset.renderConfig['libraryItems'];
    if (libraryItems is List && libraryItems.isNotEmpty) {
      final parts = <HomeworkRecentTemplatePart>[];
      for (final raw in libraryItems) {
        if (raw is! Map) continue;
        final row = Map<String, dynamic>.from(raw);
        final partTitle = '${row['title'] ?? title}'.trim();
        final minutes = row['timeLimitMinutes'];
        final count = row['count'];
        parts.add(HomeworkRecentTemplatePart(
          sourceItemId: 'pb-preset:${preset.id}:${parts.length}',
          title: partTitle.isEmpty ? title : partTitle,
          body: '${row['body'] ?? partTitle}',
          color: row['color'] is Color ? row['color'] as Color : const Color(0xFF33A373),
          type: '${row['type'] ?? ''}'.trim().isEmpty ? null : '${row['type']}',
          flowId: preferredFlowId.isEmpty ? null : preferredFlowId,
          preferredFlowName: preferredFlowName.isEmpty ? null : preferredFlowName,
          page: '${row['page'] ?? ''}'.trim().isEmpty ? null : '${row['page']}',
          count: count is num ? count.toInt() : int.tryParse('$count'),
          timeLimitMinutes: minutes is num ? minutes.toInt() : int.tryParse('$minutes'),
          pbPresetId: preset.id,
          content: '${row['content'] ?? ''}',
          bookId: _uuidOrNull('${row['bookId'] ?? ''}'),
          gradeLabel: '${row['gradeLabel'] ?? ''}'.trim().isEmpty ? null : '${row['gradeLabel']}',
          sourceUnitLevel: 'problem_bank_assignment',
          sourceUnitPath: '${row['sourceUnitPath'] ?? ''}'.trim().isEmpty ? null : '${row['sourceUnitPath']}',
          createdAt: createdAt,
        ));
      }
      if (parts.isNotEmpty) {
        return HomeworkRecentTemplate(
          templateId: 'pb-preset:${preset.id}',
          // 학생앱은 연산 응시를 과제 그룹 단위로 시작한다.
          isGroup: parts.length > 1 ||
              (parts.first.type == '앱' &&
                  AdditionAssessmentSettings.tryRead(parts.first.content) != null),
          sourceStudentId: '',
          sourceGroupId: null,
          title: title,
          flowId: preferredFlowId.isEmpty ? null : preferredFlowId,
          preferredFlowName: preferredFlowName.isEmpty ? null : preferredFlowName,
          parts: parts,
          createdAt: createdAt,
        );
      }
    }
    final explicitPageRange =
        '${preset.renderConfig['assignmentPageRange'] ?? ''}'.trim();
    final pageRange = explicitPageRange.isNotEmpty
        ? explicitPageRange
        : _pageRangeFromPageCount(
            _questionPageCountFromPreset(preset),
          );
    final metaParts = <String>[
      if (bookLabel.isNotEmpty) bookLabel,
      if (gradeLabel.isNotEmpty) gradeLabel,
      if (courseLabel.isNotEmpty) courseLabel,
      if (pageRange.isNotEmpty) 'p.$pageRange',
      if (preset.selectedQuestionCount > 0) '${preset.selectedQuestionCount}문항',
    ];
    final body = metaParts.isEmpty ? title : metaParts.join(' · ');
    final content = <String>[
      if (courseLabel.isNotEmpty) '과정: $courseLabel',
      if (body.isNotEmpty) body,
    ].join('\n');
    final libraryContent = '${preset.renderConfig['libraryContent'] ?? ''}'.trim();
    final libraryType = '${preset.renderConfig['libraryType'] ?? ''}'.trim();
    final libraryBody = '${preset.renderConfig['libraryBody'] ?? ''}'.trim();
    final part = HomeworkRecentTemplatePart(
      sourceItemId: 'pb-preset:${preset.id}',
      learningTrackCode: 'PB',
      title: title,
      body: libraryBody.isNotEmpty ? libraryBody : body,
      color: const Color(0xFF33A373),
      type: libraryType.isNotEmpty ? libraryType : '문제은행 과제',
      flowId: preferredFlowId.isEmpty ? null : preferredFlowId,
      preferredFlowName: preferredFlowName.isEmpty ? null : preferredFlowName,
      page: pageRange.isEmpty ? null : pageRange,
      count: preset.selectedQuestionCount > 0
          ? preset.selectedQuestionCount
          : null,
      timeLimitMinutes: _timeLimitMinutesFromPreset(preset),
      pbPresetId: preset.id,
      memo: preset.titlePageTopText,
      content: libraryContent.isNotEmpty ? libraryContent : content,
      bookId: _uuidOrNull(bookId),
      gradeLabel: bookGradeLabel.isNotEmpty
          ? bookGradeLabel
          : (gradeLabel.isNotEmpty
              ? gradeLabel
              : (courseLabel.isNotEmpty ? courseLabel : null)),
      sourceUnitLevel: 'problem_bank_assignment',
      sourceUnitPath: bookLabel,
      createdAt: createdAt,
    );
    return HomeworkRecentTemplate(
      templateId: 'pb-preset:${preset.id}',
      isGroup: false,
      sourceStudentId: '',
      sourceGroupId: null,
      title: title,
      flowId: preferredFlowId.isEmpty ? null : preferredFlowId,
      preferredFlowName: preferredFlowName.isEmpty ? null : preferredFlowName,
      parts: <HomeworkRecentTemplatePart>[part],
      createdAt: createdAt,
    );
  }

  DateTime _latestDate(DateTime? a, DateTime? b) {
    if (a == null) return b ?? DateTime.fromMillisecondsSinceEpoch(0);
    if (b == null) return a;
    return b.isAfter(a) ? b : a;
  }

  String? _snapshotDate(DateTime? value) => value?.toUtc().toIso8601String();

  Map<String, dynamic> _snapshotItem(
    String studentId,
    HomeworkItem item,
  ) =>
      <String, dynamic>{
        'id': item.id,
        'student_id': studentId,
        'assignment_code': item.assignmentCode,
        'learning_track_code': item.learningTrackCode,
        'title': item.title,
        'body': item.body,
        'color': item.color.toARGB32(),
        'flow_id': item.flowId,
        'test_origin_flow_id': item.testOriginFlowId,
        'type': item.type,
        'page': item.page,
        'count': item.count,
        'time_limit_minutes': item.timeLimitMinutes,
        'recommended_minutes': item.recommendedMinutes,
        'recommended_minutes_auto': item.recommendedMinutesAuto,
        'pb_preset_id': item.pbPresetId,
        'memo': item.memo,
        'content': item.content,
        'book_id': item.bookId,
        'grade_label': item.gradeLabel,
        'source_unit_level': item.sourceUnitLevel,
        'source_unit_path': item.sourceUnitPath,
        'unit_mappings': item.unitMappings,
        'default_split_parts': item.defaultSplitParts,
        'order_index': item.orderIndex,
        'check_count': item.checkCount,
        'status': item.status.index,
        'phase': item.phase,
        'accumulated_ms': item.accumulatedMs,
        'cycle_base_accumulated_ms': item.cycleBaseAccumulatedMs,
        'run_start': _snapshotDate(item.runStart),
        'completed_at': _snapshotDate(item.completedAt),
        'first_started_at': _snapshotDate(item.firstStartedAt),
        'submitted_at': _snapshotDate(item.submittedAt),
        'confirmed_at': _snapshotDate(item.confirmedAt),
        'waiting_at': _snapshotDate(item.waitingAt),
        'pre_done_progress': item.preDoneProgress,
        'pre_done_at': _snapshotDate(item.preDoneAt),
        'pre_done_issue_type': item.preDoneIssueType,
        'pre_done_issue_note': item.preDoneIssueNote,
        'created_at': _snapshotDate(item.createdAt),
        'updated_at': _snapshotDate(item.updatedAt),
        'version': item.version,
      };

  Map<String, dynamic> _snapshotGroup(HomeworkGroup group) => <String, dynamic>{
        'id': group.id,
        'student_id': group.studentId,
        'title': group.title,
        'flow_id': group.flowId,
        'learning_track_code': group.learningTrackCode,
        'order_index': group.orderIndex,
        'status': group.status,
        'source_homework_item_id': group.sourceHomeworkItemId,
        'cycle_started_at': _snapshotDate(group.cycleStartedAt),
        'runtime_phase': group.runtimePhase,
        'runtime_accumulated_ms': group.runtimeAccumulatedMs,
        'runtime_run_start': _snapshotDate(group.runtimeRunStart),
        'runtime_first_started_at': _snapshotDate(group.runtimeFirstStartedAt),
        'runtime_check_count': group.runtimeCheckCount,
        'runtime_updated_at': _snapshotDate(group.runtimeUpdatedAt),
        'created_at': _snapshotDate(group.createdAt),
        'updated_at': _snapshotDate(group.updatedAt),
        'version': group.version,
      };

  Map<String, dynamic> _snapshotGroupItem(HomeworkGroupItem item) =>
      <String, dynamic>{
        'id': item.id,
        'group_id': item.groupId,
        'student_id': item.studentId,
        'homework_item_id': item.homeworkItemId,
        'item_order_index': item.itemOrderIndex,
        'created_at': _snapshotDate(item.createdAt),
        'updated_at': _snapshotDate(item.updatedAt),
        'version': item.version,
      };

  Map<String, dynamic> _buildSnapshot() => <String, dynamic>{
        'items': <Map<String, dynamic>>[
          for (final entry in _byStudentId.entries)
            for (final item in entry.value) _snapshotItem(entry.key, item),
        ],
        'groups': <Map<String, dynamic>>[
          for (final groups in _groupsByStudentId.values)
            for (final group in groups) _snapshotGroup(group),
        ],
        'groupItems': <Map<String, dynamic>>[
          for (final links in _groupItemsByGroupId.values)
            for (final link in links) _snapshotGroupItem(link),
        ],
      };

  void _restoreSnapshot(Map<String, dynamic> snapshot) {
    _byStudentId.clear();
    _historyByStudentId.clear();
    _groupsByStudentId.clear();
    _groupItemsByGroupId.clear();
    _groupIdByItemId.clear();
    _loadedStudentIds.clear();
    for (final raw in (snapshot['items'] as List<dynamic>)) {
      if (raw is! Map) continue;
      final row = Map<String, dynamic>.from(raw);
      final studentId = '${row['student_id'] ?? ''}'.trim();
      if (studentId.isEmpty) continue;
      final item = _parseHomeworkItemRow(row);
      final mappings = row['unit_mappings'];
      if (mappings is List) {
        item.unitMappings = mappings
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(growable: false);
      }
      _byStudentId.putIfAbsent(studentId, () => <HomeworkItem>[]).add(item);
    }
    for (final list in _byStudentId.values) {
      _sortStudentList(list);
    }
    for (final raw in (snapshot['groups'] as List<dynamic>)) {
      if (raw is! Map) continue;
      final row = Map<String, dynamic>.from(raw);
      final group = _parseHomeworkGroupRow(row);
      if (group.studentId.isEmpty) continue;
      group.runtimePhase = _parseInt(row['runtime_phase']).clamp(0, 4);
      group.runtimeAccumulatedMs = _parseInt(row['runtime_accumulated_ms']);
      group.runtimeRunStart = _parseTsOpt(row['runtime_run_start']);
      group.runtimeFirstStartedAt =
          _parseTsOpt(row['runtime_first_started_at']);
      group.runtimeCheckCount = _parseInt(row['runtime_check_count']);
      group.runtimeUpdatedAt = _parseTsOpt(row['runtime_updated_at']);
      _groupsByStudentId
          .putIfAbsent(group.studentId, () => <HomeworkGroup>[])
          .add(group);
    }
    for (final groups in _groupsByStudentId.values) {
      groups.sort(_compareGroupByOrder);
    }
    for (final raw in (snapshot['groupItems'] as List<dynamic>)) {
      if (raw is! Map) continue;
      final link = _parseHomeworkGroupItemRow(
        Map<String, dynamic>.from(raw),
      );
      if (link.groupId.isEmpty || link.homeworkItemId.isEmpty) continue;
      _groupItemsByGroupId
          .putIfAbsent(link.groupId, () => <HomeworkGroupItem>[])
          .add(link);
      _groupIdByItemId[link.homeworkItemId] = link.groupId;
    }
    for (final links in _groupItemsByGroupId.values) {
      links.sort(_compareGroupItemByOrder);
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (final list in _byStudentId.values) {
      list.removeWhere(
        (item) =>
            item.status == HomeworkStatus.completed &&
            (item.completedAt == null || item.completedAt!.isBefore(today)),
      );
    }
  }

  Future<void> _persistSnapshotNow(String academyId) async {
    if (academyId.trim().isEmpty || _loadedAcademyId != academyId) return;
    final stopwatch = Stopwatch()..start();
    try {
      await _snapshotCache.write(academyId, _buildSnapshot());
      debugPrint(
        '[HW][snapshot][write] academy=$academyId '
        'students=${_byStudentId.length} elapsedMs=${stopwatch.elapsedMilliseconds}',
      );
    } catch (e, st) {
      debugPrint('[HW][snapshot][write][ERROR] $e\n$st');
    }
  }

  void _scheduleSnapshotPersist(String academyId) {
    _snapshotPersistDebounce?.cancel();
    _snapshotPersistDebounce = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_persistSnapshotNow(academyId)),
    );
  }

  Future<List<HomeworkRecentTemplate>> loadRecentTemplates({
    int limit = 60,
  }) async {
    await ensureFullSnapshotLoaded();
    final missingByStudent = <String, Set<String>>{};
    for (final entry in _groupsByStudentId.entries) {
      for (final group in entry.value) {
        if (group.status == 'archived') continue;
        for (final link in groupLinks(group.id)) {
          if (getById(entry.key, link.homeworkItemId) != null) continue;
          missingByStudent
              .putIfAbsent(entry.key, () => <String>{})
              .add(link.homeworkItemId);
        }
      }
    }
    for (final entry in missingByStudent.entries) {
      await ensureHistoryItems(entry.key, entry.value);
    }

    final templates = <HomeworkRecentTemplate>[];
    final groupedItemIds = <String>{};

    for (final entry in _groupsByStudentId.entries) {
      final studentId = entry.key;
      final groups = entry.value;
      for (final group in groups) {
        if (group.status == 'archived') continue;
        final children = itemsInGroup(
          studentId,
          group.id,
          includeCompleted: true,
        );
        if (children.isEmpty) continue;
        groupedItemIds.addAll(children.map((e) => e.id));
        final parts =
            children.map(_toRecentTemplatePart).toList(growable: false);
        DateTime sortTime =
            group.createdAt ?? group.updatedAt ?? parts.first.createdAt;
        for (final part in parts) {
          sortTime = _latestDate(sortTime, part.createdAt);
        }
        final firstFlowId = (children.first.flowId ?? '').trim();
        final groupFlowId = (group.flowId ?? '').trim();
        templates.add(
          HomeworkRecentTemplate(
            templateId: 'group:${group.id}',
            isGroup: true,
            sourceStudentId: studentId,
            sourceGroupId: group.id,
            title: group.title.trim().isEmpty ? '그룹 과제' : group.title.trim(),
            flowId: groupFlowId.isNotEmpty ? groupFlowId : firstFlowId,
            parts: parts,
            createdAt: sortTime,
          ),
        );
      }
    }

    for (final entry in _byStudentId.entries) {
      final studentId = entry.key;
      final items = entry.value;
      for (final item in items) {
        if (groupedItemIds.contains(item.id)) continue;
        final part = _toRecentTemplatePart(item);
        templates.add(
          HomeworkRecentTemplate(
            templateId: 'item:${item.id}',
            isGroup: false,
            sourceStudentId: studentId,
            sourceGroupId: null,
            title: part.title,
            flowId: (item.flowId ?? '').trim(),
            parts: <HomeworkRecentTemplatePart>[part],
            createdAt: part.createdAt,
          ),
        );
      }
    }

    templates.sort((a, b) {
      final dateCmp = b.createdAt.compareTo(a.createdAt);
      if (dateCmp != 0) return dateCmp;
      return a.templateId.compareTo(b.templateId);
    });
    if (limit > 0 && templates.length > limit) {
      return templates.sublist(0, limit);
    }
    return templates;
  }

  Future<void> loadAll({bool forceRefresh = false}) async {
    final inFlight = _loadAllInFlight;
    if (inFlight != null) {
      final needsFollowUpRefresh =
          forceRefresh && !_loadAllInFlightIsForceRefresh;
      await inFlight;
      if (needsFollowUpRefresh) {
        await loadAll(forceRefresh: true);
      }
      return;
    }
    late final String academyId;
    try {
      academyId = (await TenantService.instance.getActiveAcademyId()) ??
                await TenantService.instance.ensureActiveAcademy();
      await _ensureAcademyBoundary(academyId);
    } catch (e, st) {
      debugPrint('[HW][loadAll][tenant][ERROR] $e\n$st');
      return;
    }
    final sessionGeneration = _sessionGeneration;
    final completer = Completer<void>();
    final loadFuture = completer.future;
    _loadAllInFlight = loadFuture;
    _loadAllInFlightIsForceRefresh = forceRefresh;
    final previousItems = _loaded
        ? _byStudentId.map(
            (key, value) => MapEntry(key, List<HomeworkItem>.from(value)),
          )
        : null;
    final previousGroups = _loaded
        ? _groupsByStudentId.map(
            (key, value) => MapEntry(key, List<HomeworkGroup>.from(value)),
          )
        : null;
    final previousGroupItems = _loaded
        ? _groupItemsByGroupId.map(
            (key, value) => MapEntry(
              key,
              List<HomeworkGroupItem>.from(value),
            ),
          )
        : null;
    final previousGroupIdByItem =
        _loaded ? Map<String, String>.from(_groupIdByItemId) : null;
    final previousLoadedStudentIds =
        _loaded ? Set<String>.from(_loadedStudentIds) : null;
    try {
      if (_fullServerSnapshotLoaded && !forceRefresh) {
        _subscribeRealtime(academyId);
        _startRealtimeFallbackPoll(academyId);
      return;
    }
      final stopwatch = Stopwatch()..start();
      final loadStartedAt = DateTime.now();
      final supa = Supabase.instance.client;
      final fetchWatch = Stopwatch()..start();
      final data = await _fetchHomeworkRows(
        supa: supa,
        academyId: academyId,
        workingSetOnly: true,
      );
      if (sessionGeneration != _sessionGeneration ||
          _loadedAcademyId != academyId) {
        return;
      }
      debugPrint(
        '[HW][loadAll][items] rows=${data.length} '
        'elapsedMs=${fetchWatch.elapsedMilliseconds}',
      );
      _byStudentId.clear();
      for (final r in data) {
        final sid = (r['student_id'] as String?) ?? '';
        if (sid.isEmpty) continue;
        final item = _parseHomeworkItemRow(r);
        _byStudentId.putIfAbsent(sid, () => <HomeworkItem>[]).add(item);
      }
      for (final entry in _byStudentId.values) {
        _sortStudentList(entry);
      }
      for (final sid in _pendingItemCreatesByStudentId.keys.toList()) {
        _restorePendingItemCreates(sid, loadStartedAt);
      }
      for (final sid in _localItemEditsByStudentId.keys.toList()) {
        _restoreLocalItemEdits(sid, loadStartedAt);
      }
      _loadedStudentIds
        ..clear()
        ..addAll(_byStudentId.keys);
      final allItems =
          _byStudentId.values.expand((e) => e).toList(growable: false);
      final hydrateWatch = Stopwatch()..start();
      await _hydratePageMappingsFromServer(
        academyId: academyId,
        items: allItems,
      );
      await _hydrateUnitAndProblemMappingsFromServer(
        academyId: academyId,
        items: allItems,
      );
      if (sessionGeneration != _sessionGeneration ||
          _loadedAcademyId != academyId) {
        return;
      }
      debugPrint(
        '[HW][loadAll][hydrate] items=${allItems.length} '
        'elapsedMs=${hydrateWatch.elapsedMilliseconds}',
      );
      final groupsWatch = Stopwatch()..start();
      await _reloadGroups(
        academyId: academyId,
        bump: false,
        expectedSessionGeneration: sessionGeneration,
      );
      if (sessionGeneration != _sessionGeneration ||
          _loadedAcademyId != academyId) {
        return;
      }
      debugPrint(
        '[HW][loadAll][groups] elapsedMs=${groupsWatch.elapsedMilliseconds}',
      );
      // 시작 시 1회 수행하는 정합성 보정은 서버 쓰기를 포함할 수 있으므로,
      // 포커스/재연결 스냅샷에서는 반복하지 않는다.
      if (!forceRefresh) {
        final reconcileWatch = Stopwatch()..start();
        for (final sid in _byStudentId.keys.toList(growable: false)) {
          await _unifyGroupAssignmentCodes(
            academyId: academyId,
            studentId: sid,
          );
        }
        debugPrint(
          '[HW][loadAll][reconcile] students=${_byStudentId.length} '
          'elapsedMs=${reconcileWatch.elapsedMilliseconds}',
        );
      }
      _loaded = true;
      _fullServerSnapshotLoaded = true;
      _bump();
      _subscribeRealtime(academyId);
      // 방금 성공한 전체 스냅샷이 단절 구간의 추가·수정·삭제를 모두 포함한다.
      // 이때만 poll cursor를 현재 시각 근처로 옮겨도 안전하다.
      _startRealtimeFallbackPoll(academyId, resetCursor: true);
      await _persistSnapshotNow(academyId);
      debugPrint(
        '[HW][loadAll][done] students=${_byStudentId.length} '
        'items=${allItems.length} elapsedMs=${stopwatch.elapsedMilliseconds}',
      );
    } catch (e, st) {
      // 전체 refresh 도중 후속 hydration/group 조회가 실패해도 마지막 성공
      // 스냅샷을 잃지 않는다.
      if (previousItems != null &&
          previousGroups != null &&
          previousGroupItems != null &&
          previousGroupIdByItem != null) {
        _byStudentId
          ..clear()
          ..addAll(previousItems);
        _groupsByStudentId
          ..clear()
          ..addAll(previousGroups);
        _groupItemsByGroupId
          ..clear()
          ..addAll(previousGroupItems);
        _groupIdByItemId
          ..clear()
          ..addAll(previousGroupIdByItem);
        _loadedStudentIds
          ..clear()
          ..addAll(previousLoadedStudentIds ?? const <String>{});
      }
      // ignore: avoid_print
      print('[HW][loadAll][ERROR] $e\n$st');
    } finally {
      if (!completer.isCompleted) completer.complete();
      if (identical(_loadAllInFlight, loadFuture)) {
        _loadAllInFlight = null;
        _loadAllInFlightIsForceRefresh = false;
      }
    }
  }

  DateTime _nowUtc() => DateTime.now().toUtc();

  DateTime? _parseUtcOpt(dynamic v) {
    if (v == null) return null;
    final s = (v is String) ? v : '$v';
    final parsed = DateTime.tryParse(s);
    return parsed?.toUtc();
  }

  void _startRealtimeFallbackPoll(
    String academyId, {
    bool resetCursor = false,
  }) {
    final targetAcademyId = academyId.trim();
    if (targetAcademyId.isEmpty) return;
    // 단순 재구독/복귀에서는 기존 high-water mark를 유지해야 단절 중 변경을
    // 놓치지 않는다. 전체 스냅샷을 성공한 경우나 학원 전환 때만 초기화한다.
    if (resetCursor ||
        _rtPollCursorUtc == null ||
        _rtPollAcademyId != targetAcademyId) {
    _rtPollCursorUtc = _nowUtc().subtract(const Duration(seconds: 2));
      _rtPollAcademyId = targetAcademyId;
    }
    _scheduleNextRealtimeFallbackPoll(targetAcademyId, immediate: true);
  }

  void _scheduleNextRealtimeFallbackPoll(
    String academyId, {
    bool immediate = false,
  }) {
    _rtFallbackPollTimer?.cancel();
    final generation = ++_rtPollGeneration;
    final delay = immediate
        ? Duration.zero
        : (_rtHealthy ? _rtHealthyPollInterval : _rtDegradedPollInterval);
    _rtFallbackPollTimer = Timer(delay, () async {
      await _pollRecentHomeworkUpdates(academyId);
      if (generation != _rtPollGeneration) return;
      _scheduleNextRealtimeFallbackPoll(academyId);
    });
  }

  void _setHomeworkRealtimeHealthy(String academyId, bool healthy) {
    if (_rtHealthy == healthy) return;
    _rtHealthy = healthy;
    debugPrint('[HW][rt] health=${healthy ? 'healthy' : 'degraded'}');
    _scheduleNextRealtimeFallbackPoll(
      academyId,
      immediate: !healthy,
    );
  }

  Future<void> _pollRecentHomeworkUpdates(String academyId) async {
    if (_rtPollInFlight) return;
    _rtPollInFlight = true;
    try {
      final since =
          _rtPollCursorUtc ?? _nowUtc().subtract(const Duration(seconds: 2));
      Future<List<Map<String, dynamic>>> recentRows(String table) async {
        final raw = await Supabase.instance.client
            .from(table)
            .select('student_id,updated_at')
          .eq('academy_id', academyId)
          .gt('updated_at', since.toIso8601String())
          .order('updated_at', ascending: true)
          .limit(300);
        return (raw as List<dynamic>).cast<Map<String, dynamic>>();
      }

      final batches = await Future.wait([
        recentRows('homework_items'),
        recentRows('homework_groups'),
        recentRows('homework_group_runtime'),
      ]);
      final rows = batches.expand((batch) => batch);

      final changedStudentIds = <String>{};
      DateTime maxUpdated = since;
      for (final row in rows) {
        final sid = _strOpt(row['student_id']);
        if (sid.isNotEmpty) changedStudentIds.add(sid);
        final ts = _parseUtcOpt(row['updated_at']);
        if (ts != null && ts.isAfter(maxUpdated)) {
          maxUpdated = ts;
        }
      }
      if (changedStudentIds.isNotEmpty) {
      _rtPollCursorUtc = maxUpdated.add(const Duration(milliseconds: 1));
      }
      for (final sid in changedStudentIds) {
        _scheduleRealtimeReload(sid);
      }
      if (changedStudentIds.isNotEmpty) {
        debugPrint(
          '[HW][poll] changed students=${changedStudentIds.length} since=${since.toIso8601String()}',
        );
      }
    } catch (e, st) {
      debugPrint('[HW][poll] error: $e\n$st');
    } finally {
      _rtPollInFlight = false;
    }
  }

  Map<String, dynamic> _safePayloadRecord(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((k, v) => MapEntry('$k', v));
    }
    return const <String, dynamic>{};
  }

  String _strOpt(dynamic v) {
    if (v == null) return '';
    if (v is String) return v.trim();
    final s = '$v'.trim();
    if (s.toLowerCase() == 'null') return '';
    return s;
  }

  bool _payloadMatchesAcademy(dynamic payload, String academyId) {
    final target = academyId.trim();
    if (target.isEmpty) return true;
    final newRec = _safePayloadRecord(payload.newRecord);
    final oldRec = _safePayloadRecord(payload.oldRecord);
    final newAcademy = _strOpt(newRec['academy_id']);
    final oldAcademy = _strOpt(oldRec['academy_id']);
    if (newAcademy.isEmpty && oldAcademy.isEmpty) return true;
    return newAcademy == target || oldAcademy == target;
  }

  String _resolveStudentIdFromPayload(dynamic payload) {
    final newRec = _safePayloadRecord(payload.newRecord);
    final oldRec = _safePayloadRecord(payload.oldRecord);
    var sid = _strOpt(newRec['student_id']);
    if (sid.isEmpty) sid = _strOpt(oldRec['student_id']);
    if (sid.isNotEmpty) return sid;

    final itemId = _strOpt(newRec['id']).isNotEmpty
        ? _strOpt(newRec['id'])
        : _strOpt(oldRec['id']);
    if (itemId.isEmpty) return '';
    for (final entry in _byStudentId.entries) {
      if (entry.value.any((e) => e.id == itemId)) {
        return entry.key;
      }
    }
    return '';
  }

  void _scheduleRealtimeReload(String studentId) {
    final sid = studentId.trim();
    if (sid.isEmpty) return;
    if (_isRealtimeReloadDeferred(sid)) {
      _rtReloadPendingStudentIds.add(sid);
      return;
    }
    _rtReloadDebounce[sid]?.cancel();
    _rtReloadDebounce[sid] = Timer(const Duration(milliseconds: 120), () {
      _rtReloadDebounce.remove(sid);
      unawaited(_runRealtimeReload(sid));
    });
  }

  bool _isRealtimeReloadDeferred(String studentId) {
    if ((_localWriteDepthByStudentId[studentId] ?? 0) <= 0) return false;
    final startedAt = _localWriteStartedAtByStudentId[studentId];
    if (startedAt == null) return false;
    // 응답이 끊긴 쓰기 때문에 다른 기기의 변경까지 계속 막지 않는다.
    return DateTime.now().difference(startedAt) < _localWriteMaxDefer;
  }

  void _beginLocalWrite(String studentId) {
    final sid = studentId.trim();
    if (sid.isEmpty) return;
    final depth = _localWriteDepthByStudentId[sid] ?? 0;
    if (depth <= 0) {
      _localWriteStartedAtByStudentId[sid] = DateTime.now();
    }
    _localWriteDepthByStudentId[sid] = depth + 1;
    final scheduled = _rtReloadDebounce.remove(sid);
    if (scheduled != null) {
      scheduled.cancel();
      _rtReloadPendingStudentIds.add(sid);
    }
  }

  /// realtime 이벤트는 응답보다 늦게 도착할 수 있어 짧게 더 기다린 뒤 푼다.
  /// 그 사이 이어지는 쓰기는 같은 구간으로 묶이고, 마지막에 한 번만 다시 읽는다.
  void _endLocalWrite(String studentId) {
    final sid = studentId.trim();
    if (sid.isEmpty) return;
    final generation = _sessionGeneration;
    Timer(_localWriteSettle, () {
      if (generation != _sessionGeneration) return;
      final depth = (_localWriteDepthByStudentId[sid] ?? 0) - 1;
      if (depth > 0) {
        _localWriteDepthByStudentId[sid] = depth;
        return;
      }
      _localWriteDepthByStudentId.remove(sid);
      _localWriteStartedAtByStudentId.remove(sid);
      if (_rtReloadPendingStudentIds.remove(sid)) {
        _scheduleRealtimeReload(sid);
      }
    });
  }

  Future<void> _runRealtimeReload(String studentId) async {
    if (!_rtReloadInFlightStudentIds.add(studentId)) {
      _rtReloadPendingStudentIds.add(studentId);
      return;
    }
    try {
      await _reloadStudent(studentId);
    } finally {
      _rtReloadInFlightStudentIds.remove(studentId);
      if (_rtReloadPendingStudentIds.remove(studentId)) {
        _scheduleRealtimeReload(studentId);
      }
    }
  }

  void _subscribeRealtime(String academyId) {
    try {
      final targetAcademyId = academyId.trim();
      if (targetAcademyId.isEmpty) return;
      if (_rt != null && _rtAcademyId == targetAcademyId) return;
      if (_rt != null) {
        final prev = _rt!;
        _rt = null;
        _rtAcademyId = null;
        _rtHealthy = false;
        unawaited(prev.unsubscribe());
      }
      final channelName =
          'public:homework_items:$targetAcademyId:${DateTime.now().millisecondsSinceEpoch}';
      _rt = Supabase.instance.client.channel(channelName)
        ..onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'homework_items',
          callback: (payload) {
            try {
              if (!_payloadMatchesAcademy(payload, targetAcademyId)) return;
              final sid = _resolveStudentIdFromPayload(payload);
              if (sid.isEmpty) {
                debugPrint('[HW][rt][INSERT] skip: student_id empty');
                return;
              }
              _scheduleRealtimeReload(sid);
              debugPrint('[HW][rt][INSERT] student=$sid');
            } catch (e, st) {
              debugPrint('[HW][rt][INSERT] error: $e\n$st');
            }
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'homework_items',
          callback: (payload) {
            try {
              if (!_payloadMatchesAcademy(payload, targetAcademyId)) return;
              final sid = _resolveStudentIdFromPayload(payload);
              if (sid.isEmpty) {
                final keys =
                    _safePayloadRecord(payload.newRecord).keys.toList();
                debugPrint(
                    '[HW][rt][UPDATE] skip: student_id empty, keys=$keys');
                return;
              }
              _scheduleRealtimeReload(sid);
            } catch (e, st) {
              debugPrint('[HW][rt][UPDATE] error: $e\n$st');
            }
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.delete,
          schema: 'public',
          table: 'homework_items',
          callback: (payload) {
            if (!_payloadMatchesAcademy(payload, targetAcademyId)) return;
            final sid = _resolveStudentIdFromPayload(payload);
            if (sid.isEmpty) return;
            _scheduleRealtimeReload(sid);
            debugPrint('[HW][rt][DELETE] student=$sid');
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'homework_groups',
          callback: (payload) {
            if (!_payloadMatchesAcademy(payload, targetAcademyId)) return;
            String sid = (payload.newRecord['student_id'] as String?) ?? '';
            if (sid.isEmpty) {
              sid = (payload.oldRecord['student_id'] as String?) ?? '';
            }
            if (sid.isEmpty) return;
            // item/group/link 이벤트를 모두 같은 debounce 경로로 합쳐야
            // 서로 다른 시점의 부분 스냅샷이 그룹 캐시를 덮어쓰지 않는다.
            _scheduleRealtimeReload(sid);
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'homework_group_items',
          callback: (payload) {
            if (!_payloadMatchesAcademy(payload, targetAcademyId)) return;
            String sid = (payload.newRecord['student_id'] as String?) ?? '';
            if (sid.isEmpty) {
              sid = (payload.oldRecord['student_id'] as String?) ?? '';
            }
            if (sid.isEmpty) return;
            _scheduleRealtimeReload(sid);
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'homework_group_runtime',
          callback: (payload) {
            if (!_payloadMatchesAcademy(payload, targetAcademyId)) return;
            String sid = (payload.newRecord['student_id'] as String?) ?? '';
            if (sid.isEmpty) {
              sid = (payload.oldRecord['student_id'] as String?) ?? '';
            }
            if (sid.isEmpty) return;
            _scheduleRealtimeReload(sid);
          },
        );
      RealtimeReconciler.instance.attachResubscribe(
        _rt!,
        key: 'homework_items:$targetAcademyId',
        onResync: () async {
          try {
            // 재연결 직후 전체 학원 스냅샷을 읽으면 Windows UI가 장시간
            // 멈출 수 있다. 유지한 cursor로 놓친 변경만 먼저 보충하고,
            // 홈 coordinator가 현재 등원 학생을 좁혀 다시 읽는다.
            await _pollRecentHomeworkUpdates(targetAcademyId);
          } catch (_) {}
        },
        onStatus: (status, error) {
          _setHomeworkRealtimeHealthy(
            targetAcademyId,
            status == RealtimeSubscribeStatus.subscribed && error == null,
          );
        },
      );
      _rtAcademyId = targetAcademyId;
      debugPrint('[HW][rt] subscribed: $channelName');
    } catch (e, st) {
      debugPrint('[HW][rt] subscribe failed: $e\n$st');
    }
  }

  Future<int> _resolveNextGroupOrderIndex({
    required String academyId,
    required String studentId,
  }) async {
    final localNext = _nextGroupOrderIndex(studentId);
    try {
      final raw = await Supabase.instance.client
          .from('homework_groups')
          .select('order_index')
          .eq('academy_id', academyId)
          .eq('student_id', studentId)
          .eq('status', 'active')
          .order('order_index', ascending: false)
          .limit(1);
      final rows = (raw as List<dynamic>).cast<Map<String, dynamic>>();
      if (rows.isEmpty) return localNext;
      final remoteNext = _parseInt(rows.first['order_index']) + 1;
      return math.max(localNext, remoteNext);
    } catch (_) {
      return localNext;
    }
  }

  Future<void> _ensureGroupForItem({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
  }) async {
    if (item.status == HomeworkStatus.completed) return;
    final existingGroupId = _groupIdByItemId[item.id];
    if (existingGroupId != null && !_isLegacyGroupId(existingGroupId)) return;
    try {
      final supa = Supabase.instance.client;
      final existingRows = await supa
          .from('homework_groups')
          .select('id')
          .eq('academy_id', academyId)
          .eq('source_homework_item_id', item.id)
          .limit(1);
      final typedExistingRows =
          (existingRows as List<dynamic>).cast<Map<String, dynamic>>();
      var groupId = typedExistingRows.isNotEmpty
          ? (typedExistingRows.first['id'] as String? ?? '').trim()
          : '';
      if (groupId.isEmpty) {
        // 로컬 연결만 아직 안 들어온 경우다. 여기서 그룹을 새로 만들면
        // 하위과제 하나가 빈 카드로 따로 떨어져 보인다.
        final linkRows = await supa
            .from('homework_group_items')
            .select('group_id')
            .eq('academy_id', academyId)
            .eq('homework_item_id', item.id)
            .limit(1);
        if ((linkRows as List).isNotEmpty) return;
        // 화면 순서는 group.order_index 기준이다. 아이템 활성 순번을 그대로
        // 복사하면 유령 active 그룹이 많은 학생에서 새 카드가 맨 위로 간다.
        final nextGroupOrder = await _resolveNextGroupOrderIndex(
          academyId: academyId,
          studentId: studentId,
        );
        final insertRows = await supa.from('homework_groups').insert({
          'id': const Uuid().v4(),
          'academy_id': academyId,
          'student_id': studentId,
          'title': item.title.trim().isEmpty ? '과제 그룹' : item.title.trim(),
          'flow_id': _uuidOrNull(item.flowId),
          if (_supportsLearningTrackColumn)
            'learning_track_code':
                _normalizeLearningTrackCode(item.learningTrackCode),
          'order_index': nextGroupOrder,
          'status': 'active',
          'source_homework_item_id': item.id,
        }).select('id');
        final typedInsertRows =
            (insertRows as List<dynamic>).cast<Map<String, dynamic>>();
        groupId = typedInsertRows.isNotEmpty
            ? (typedInsertRows.first['id'] as String? ?? '').trim()
            : '';
      }
      if (groupId.isEmpty) return;

      await supa.from('homework_group_items').upsert({
        'academy_id': academyId,
        'group_id': groupId,
        'student_id': studentId,
        'homework_item_id': item.id,
        'item_order_index': 0,
      }, onConflict: 'academy_id,homework_item_id');

      await _reloadGroups(
        academyId: academyId,
        studentId: studentId,
        bump: false,
      );
    } catch (e) {
      if (_supportsLearningTrackColumn &&
          _isMissingLearningTrackColumnError(e)) {
        _supportsLearningTrackColumn = false;
        await _ensureGroupForItem(
          academyId: academyId,
          studentId: studentId,
          item: item,
        );
        return;
      }
      if (_isMissingGroupTableError(e)) {
        _applyFallbackGroupsForStudent(studentId);
      }
    }
  }

  Future<void> _upsertItem(
    String studentId,
    HomeworkItem it, {
    bool syncMappings = false,
  }) async {
    _beginLocalWrite(studentId);
    try {
      await _upsertItemUnguarded(studentId, it, syncMappings: syncMappings);
    } finally {
      _endLocalWrite(studentId);
    }
  }

  Future<void> _upsertItemUnguarded(
    String studentId,
    HomeworkItem it, {
    bool syncMappings = false,
  }) async {
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      it.learningTrackCode = _inferLearningTrackCode(
        studentId: studentId,
        explicitCode: it.learningTrackCode,
        courseLabel: it.gradeLabel,
        referenceDate: it.waitingAt ?? it.createdAt ?? DateTime.now(),
      );
      it.assignmentCode = _ensureAssignmentCodeForTrack(
          it.assignmentCode, it.learningTrackCode);
      final base = {
        'student_id': studentId,
        'title': it.title,
        'body': it.body,
        'color': it.color.value,
        'flow_id': _uuidOrNull(it.flowId),
        if (_supportsTestOriginFlowIdColumn)
          'test_origin_flow_id': _uuidOrNull(it.testOriginFlowId),
        if (_supportsAssignmentCodeColumn)
          'assignment_code': _normalizeAssignmentCode(it.assignmentCode),
        if (_supportsLearningTrackColumn)
          'learning_track_code':
              _normalizeLearningTrackCode(it.learningTrackCode),
        'type': it.type,
        'page': it.page,
        'count': it.count,
        'time_limit_minutes': _normalizePositiveInt(it.timeLimitMinutes),
        if (_supportsRecommendedMinutesColumns) ...<String, dynamic>{
          // null 로 덮어쓰지 않는다. 단계 갱신 중 로컬 유실이 서버 값을 지우면
          // 진행 중 권장시간이 사라진다.
          if (_normalizePositiveInt(it.recommendedMinutes) != null)
            'recommended_minutes': _normalizePositiveInt(it.recommendedMinutes),
          if (_normalizePositiveInt(it.recommendedMinutesAuto) != null)
            'recommended_minutes_auto':
                _normalizePositiveInt(it.recommendedMinutesAuto),
        },
        if (_supportsPbPresetIdColumn)
          'pb_preset_id': _uuidOrNull(it.pbPresetId),
        if (it.memo != null) 'memo': it.memo,
        'content': it.content,
        'book_id': _uuidOrNull(it.bookId),
        'grade_label': it.gradeLabel,
        'source_unit_level': it.sourceUnitLevel,
        'source_unit_path': it.sourceUnitPath,
        'default_split_parts': it.defaultSplitParts.clamp(1, 4).toInt(),
        'order_index': it.orderIndex,
        'check_count': it.checkCount,
        'status': it.status.index,
        'phase': it.phase,
        'accumulated_ms': it.accumulatedMs,
        'run_start': it.runStart?.toUtc().toIso8601String(),
        'completed_at': it.completedAt?.toUtc().toIso8601String(),
        'first_started_at': it.firstStartedAt?.toUtc().toIso8601String(),
        'submitted_at': it.submittedAt?.toUtc().toIso8601String(),
        'confirmed_at': it.confirmedAt?.toUtc().toIso8601String(),
        'waiting_at': it.waitingAt?.toUtc().toIso8601String(),
      };
      // OCC update: 0행이면 예외 없이 빈 배열을 받도록 select() (list)로 처리
      final selectColumns = [
        'version',
        if (_supportsAssignmentCodeColumn) 'assignment_code',
        if (_supportsLearningTrackColumn) 'learning_track_code',
      ].join(',');
      final updatedRows = await supa
          .from('homework_items')
          .update(base)
          .eq('id', it.id)
          .eq('version', it.version)
          .select(selectColumns);
      final typedUpdatedRows =
          (updatedRows as List<dynamic>).cast<Map<String, dynamic>>();
      if (typedUpdatedRows.isNotEmpty) {
        final row = typedUpdatedRows.first;
        it.version = (row['version'] as num?)?.toInt() ?? (it.version + 1);
        if (_supportsAssignmentCodeColumn) {
          it.assignmentCode =
              _normalizeAssignmentCode(row['assignment_code'] as String?) ??
                  _normalizeAssignmentCode(it.assignmentCode) ??
                  _issueAssignmentCode(it.learningTrackCode);
        }
        if (_supportsLearningTrackColumn) {
          it.learningTrackCode = _normalizeLearningTrackCode(
            row['learning_track_code'] as String?,
          );
        }
        if (syncMappings) {
        await _syncUnitMappings(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
        await _syncPageMappings(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
        }
        await _ensureGroupForItem(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
        return;
      }
      // UPDATE 0행은 "행 없음"뿐 아니라 OCC 버전 불일치일 수도 있다.
      // 이미 존재하는 id를 다시 INSERT하면 연속 저장 중 PK 충돌이 발생하므로
      // 존재 여부를 먼저 확인하고 서버 상태로 동기화한다.
      final existingRow = await supa
          .from('homework_items')
          .select('id')
          .eq('academy_id', academyId)
          .eq('id', it.id)
          .maybeSingle();
      if (existingRow != null) {
        await _reloadStudent(studentId);
        return;
      }

      // 실제로 존재하지 않을 때만 새 행을 만든다.
      final insertRow = {
        'id': it.id,
        'academy_id': academyId,
        ...base,
        'version': it.version,
      };
      final insRows =
          await supa.from('homework_items').insert(insertRow).select(
                selectColumns,
              );
      final typedInsertRows =
          (insRows as List<dynamic>).cast<Map<String, dynamic>>();
      if (typedInsertRows.isNotEmpty) {
        final row = typedInsertRows.first;
        it.version = (row['version'] as num?)?.toInt() ?? 1;
        if (_supportsAssignmentCodeColumn) {
          it.assignmentCode =
              _normalizeAssignmentCode(row['assignment_code'] as String?) ??
                  _normalizeAssignmentCode(it.assignmentCode) ??
                  _issueAssignmentCode(it.learningTrackCode);
        }
        if (_supportsLearningTrackColumn) {
          it.learningTrackCode = _normalizeLearningTrackCode(
            row['learning_track_code'] as String?,
          );
        }
        if (syncMappings) {
        await _syncUnitMappings(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
        await _syncPageMappings(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
        }
        await _ensureGroupForItem(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
        return;
      }
      // Conflict fallback
      await _reloadStudent(studentId);
      throw StateError('CONFLICT_HOMEWORK_VERSION');
    } catch (e, st) {
      if (_supportsRecommendedMinutesColumns &&
          _isMissingRecommendedMinutesColumnError(e)) {
        _supportsRecommendedMinutesColumns = false;
        await _upsertItem(studentId, it, syncMappings: syncMappings);
        return;
      }
      if (_supportsPbPresetIdColumn && _isMissingPbPresetIdColumnError(e)) {
        _supportsPbPresetIdColumn = false;
        await _upsertItem(studentId, it, syncMappings: syncMappings);
        return;
      }
      if (_supportsAssignmentCodeColumn &&
          _isMissingAssignmentCodeColumnError(e)) {
        _supportsAssignmentCodeColumn = false;
        await _upsertItem(studentId, it, syncMappings: syncMappings);
        return;
      }
      if (_supportsTestOriginFlowIdColumn &&
          _isMissingTestOriginFlowIdColumnError(e)) {
        _supportsTestOriginFlowIdColumn = false;
        await _upsertItem(studentId, it, syncMappings: syncMappings);
        return;
      }
      if (_supportsAssignmentCodeColumn && _isAssignmentCodeConflictError(e)) {
        it.assignmentCode = _issueAssignmentCode(it.learningTrackCode);
        await _upsertItem(studentId, it, syncMappings: syncMappings);
        return;
      }
      if (_supportsLearningTrackColumn &&
          _isMissingLearningTrackColumnError(e)) {
        _supportsLearningTrackColumn = false;
        await _upsertItem(studentId, it, syncMappings: syncMappings);
        return;
      }
      // 존재 확인 직후 다른 요청이 같은 행을 만든 경우도 성공으로 간주한다.
      // 서버 행을 다시 읽어 로컬 상태만 맞춘다.
      if (_isHomeworkItemPrimaryKeyConflictError(e)) {
        await _reloadStudent(studentId);
        return;
      }
      // ignore: avoid_print
      print('[HW][upsert][ERROR] ' + e.toString() + '\n' + st.toString());
    }
  }

  Future<void> _syncUnitMappings({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
  }) async {
    final rows = _buildUnitMappingRows(
      academyId: academyId,
      studentId: studentId,
      item: item,
    );
    if (rows == null) return;
    final supa = Supabase.instance.client;
    try {
      await supa.from('homework_item_units').delete().match({
        'academy_id': academyId,
        'homework_item_id': item.id,
      });
      if (rows.isNotEmpty) {
        await supa.from('homework_item_units').insert(rows);
      }
    } catch (e, st) {
      print('[HW][unitMappings][ERROR] $e\n$st');
    }
  }

  /// null이면 단원 매핑을 건드리지 않는다. 빈 목록이면 기존 매핑만 지운다.
  List<Map<String, dynamic>>? _buildUnitMappingRows({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
  }) {
    final mappings = item.unitMappings;
    if (mappings == null) return null;
      final bookId = _uuidOrNull(item.bookId) ?? '';
      final gradeLabel = (item.gradeLabel ?? '').trim();
    if (bookId.isEmpty || gradeLabel.isEmpty || mappings.isEmpty) {
      return const <Map<String, dynamic>>[];
    }

      int? asIntOpt(dynamic v) {
        if (v == null) return null;
        if (v is int) return v;
        if (v is num) return v.toInt();
        if (v is String) return int.tryParse(v);
        return null;
      }

      double asDouble(dynamic v, {required double fallback}) {
        if (v == null) return fallback;
        if (v is num) return v.toDouble();
        if (v is String) return double.tryParse(v) ?? fallback;
        return fallback;
      }

      String asString(dynamic v, {required String fallback}) {
        final s = (v == null) ? '' : v.toString().trim();
        return s.isEmpty ? fallback : s;
      }

      final rows = <Map<String, dynamic>>[];
      final seenKeys = <String>{};
      for (final raw in mappings) {
        final m = Map<String, dynamic>.from(raw);
        final bigOrder = asIntOpt(m['bigOrder']);
        final midOrder = asIntOpt(m['midOrder']);
        final smallOrder = asIntOpt(m['smallOrder']);
      if (bigOrder == null || midOrder == null || smallOrder == null) continue;
        final startPage = asIntOpt(m['startPage']);
        final endPage = asIntOpt(m['endPage']);
        final pageCount = asIntOpt(m['pageCount']);
        final key = '$bigOrder|$midOrder|$smallOrder';
        if (!seenKeys.add(key)) continue;
        rows.add({
          'academy_id': academyId,
          'homework_item_id': item.id,
          'student_id': studentId,
          'book_id': bookId,
          'grade_label': gradeLabel,
          'big_order': bigOrder,
          'mid_order': midOrder,
          'small_order': smallOrder,
          'big_name': asString(m['bigName'], fallback: '대단원'),
          'mid_name': asString(m['midName'], fallback: '중단원'),
          'small_name': asString(m['smallName'], fallback: '소단원'),
          'start_page': startPage,
          'end_page': endPage,
          'page_count': pageCount,
          'weight': asDouble(m['weight'], fallback: 1),
        'source_scope': _normalizeUnitSourceScope(m['sourceScope']),
      });
    }
    return rows;
  }

  List<int> _parsePagesFromRawPageText(String rawPageText) {
    final raw = rawPageText.trim();
    if (raw.isEmpty) return const <int>[];
    var normalized = raw
        .replaceAll(RegExp(r'p\.', caseSensitive: false), '')
        .replaceAll('페이지', '')
        .replaceAll('쪽', '')
        .replaceAll('~', '-')
        .replaceAll('–', '-')
        .replaceAll('—', '-');
    normalized = normalized.replaceAll(RegExp(r'[^0-9,\-]+'), ',');
    normalized = normalized.replaceAll(RegExp(r',+'), ',');
    normalized = normalized.replaceAll(RegExp(r'^,+|,+$'), '');
    if (normalized.isEmpty) return const <int>[];
    final pages = <int>{};
    final tokens = normalized.split(',');
    for (final token in tokens) {
      final t = token.trim();
      if (t.isEmpty) continue;
      if (t.contains('-')) {
        final parts = t.split('-');
        if (parts.length != 2) continue;
        final start = int.tryParse(parts[0]);
        final end = int.tryParse(parts[1]);
        if (start == null || end == null) continue;
        var a = start;
        var b = end;
        if (a > b) {
          final temp = a;
          a = b;
          b = temp;
        }
        for (int p = a; p <= b; p++) {
          if (p > 0) pages.add(p);
        }
        continue;
      }
      final page = int.tryParse(t);
      if (page == null || page <= 0) continue;
      pages.add(page);
    }
    final out = pages.toList()..sort();
    return out;
  }

  List<Map<String, dynamic>> _buildManualPageRows({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
    required String bookId,
    required String gradeLabel,
  }) {
    final pages = _parsePagesFromRawPageText(item.page ?? '');
    if (pages.isEmpty) return const <Map<String, dynamic>>[];
    final int totalCount = item.count ?? 0;
    final int n = pages.length;
    final rows = <Map<String, dynamic>>[];
    if (totalCount > 0 && totalCount >= n) {
      final base = totalCount ~/ n;
      final rem = totalCount % n;
      for (int i = 0; i < n; i++) {
        rows.add({
          'academy_id': academyId,
          'homework_item_id': item.id,
          'student_id': studentId,
          'book_id': bookId,
          'grade_label': gradeLabel,
          'page_number': pages[i],
          'problem_count': base + (i < rem ? 1 : 0),
        });
      }
      return rows;
    }
    for (final page in pages) {
      rows.add({
        'academy_id': academyId,
        'homework_item_id': item.id,
        'student_id': studentId,
        'book_id': bookId,
        'grade_label': gradeLabel,
        'page_number': page,
        'problem_count': 1,
      });
    }
    return rows;
  }

  Future<void> _syncPageMappings({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
  }) async {
    final pageRows = _buildPageMappingRows(
      academyId: academyId,
      studentId: studentId,
      item: item,
    );
    if (pageRows == null) return;
    final supa = Supabase.instance.client;
    try {
      await supa.from('homework_item_pages').delete().match({
        'academy_id': academyId,
        'homework_item_id': item.id,
      });
      if (pageRows.isNotEmpty) {
        await supa.from('homework_item_pages').insert(pageRows);
      }
      await _syncProblemMappings(
        academyId: academyId,
        studentId: studentId,
        item: item,
      );
    } catch (e, st) {
      print('[HW][pageMappings][ERROR] $e\n$st');
      rethrow;
    }
  }

  /// null이면 교재 정보가 없어 페이지 매핑을 건드리지 않는다.
  List<Map<String, dynamic>>? _buildPageMappingRows({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
  }) {
    final mappings = item.unitMappings ?? const <Map<String, dynamic>>[];
    final bookId = _uuidOrNull(item.bookId) ?? '';
    final gradeLabel = (item.gradeLabel ?? '').trim();
    if (bookId.isEmpty || gradeLabel.isEmpty) return null;

      int? asIntOpt(dynamic v) {
        if (v == null) return null;
        if (v is int) return v;
        if (v is num) return v.toInt();
        if (v is String) return int.tryParse(v);
        return null;
      }

      final pageRows = <Map<String, dynamic>>[];
      final seenPages = <int>{};

      for (final raw in mappings) {
        final m = Map<String, dynamic>.from(raw);
        final pageCounts = m['pageCounts'];
        final startPage = asIntOpt(m['startPage']);
        final endPage = asIntOpt(m['endPage']);

        if (pageCounts is Map && pageCounts.isNotEmpty) {
          for (final entry in pageCounts.entries) {
            final page = asIntOpt(entry.key);
            final count = asIntOpt(entry.value) ?? 0;
            if (page == null || page <= 0 || !seenPages.add(page)) continue;
            pageRows.add({
              'academy_id': academyId,
              'homework_item_id': item.id,
              'student_id': studentId,
              'book_id': bookId,
              'grade_label': gradeLabel,
              'page_number': page,
              'problem_count': count,
            });
          }
      }
      // 문항이 있는 페이지뿐 아니라 선택 범위의 개념 페이지도 보존한다.
      // 기존 else-if 구조에서는 pageCounts가 하나라도 있으면 범위 내 0문항
      // 페이지가 저장되지 않아 그룹 카드의 페이지 합집합에서 사라졌다.
      if (startPage != null && endPage != null && endPage >= startPage) {
          for (int p = startPage; p <= endPage; p++) {
            if (!seenPages.add(p)) continue;
            pageRows.add({
              'academy_id': academyId,
              'homework_item_id': item.id,
              'student_id': studentId,
              'book_id': bookId,
              'grade_label': gradeLabel,
              'page_number': p,
            'problem_count': 0,
            });
          }
        }
      }

      if (pageRows.isEmpty) {
        pageRows.addAll(
          _buildManualPageRows(
            academyId: academyId,
            studentId: studentId,
            item: item,
            bookId: bookId,
            gradeLabel: gradeLabel,
          ),
        );
      }
    return pageRows;
  }

  Future<void> _syncProblemMappings({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
  }) async {
    try {
      final snapshot = await _buildProblemSnapshotRows(
        academyId: academyId,
        studentId: studentId,
        item: item,
      );
      if (snapshot == null || snapshot.rows.isEmpty) return;
      await Supabase.instance.client.rpc(
        'homework_replace_item_problem_snapshots',
        params: {
          'p_homework_item_id': item.id,
          'p_rows': snapshot.rows,
          'p_expected_count': snapshot.expectedCount,
        },
      );
    } catch (e, st) {
      debugPrint('[HW][problemMappings][ERROR] $e\n$st');
      rethrow;
    }
  }

  /// 문항 단위로 고른 과제의 스냅샷 행. 문항 선택이 없으면 null.
  /// 고른 문항 수와 행 수가 다르면 예외를 던진다.
  Future<({List<Map<String, dynamic>> rows, int expectedCount})?>
      _buildProblemSnapshotRows({
    required String academyId,
    required String studentId,
    required HomeworkItem item,
  }) async {
    final mappings = item.unitMappings ?? const <Map<String, dynamic>>[];
    final hasExplicitProblemMappings =
        mappings.any((mapping) => mapping.containsKey('problemCrops'));
    if (!hasExplicitProblemMappings) return null;
    final bookId = (item.bookId ?? '').trim();
    final gradeLabel = (item.gradeLabel ?? '').trim();
    if (bookId.isEmpty || gradeLabel.isEmpty) return null;
    final supa = Supabase.instance.client;

      int? asIntOpt(dynamic v) {
        if (v == null) return null;
        if (v is int) return v;
        if (v is num) return v.toInt();
        if (v is String) return int.tryParse(v);
        return null;
      }

      String asString(dynamic v, {String fallback = ''}) {
        final s = v == null ? '' : v.toString().trim();
        return s.isEmpty ? fallback : s;
      }

      bool asBool(dynamic v) {
        if (v is bool) return v;
        if (v is num) return v != 0;
        final s = asString(v).toLowerCase();
        return s == 'true' || s == 't' || s == '1' || s == 'yes';
      }

      final uuidPattern = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
      );
      String? asUuidOpt(dynamic v) {
        final s = asString(v);
        return uuidPattern.hasMatch(s) ? s : null;
      }

      int? problemNumberNumeric(String value) {
        final s = value.trim();
        if (!RegExp(r'^\d+$').hasMatch(s)) return null;
        final parsed = int.tryParse(s);
        return parsed != null && parsed > 0 ? parsed : null;
      }

      String normalizeContentGroupKind(dynamic v) {
        final s = asString(v).toLowerCase();
        return s == 'basic_subtopic' || s == 'type' ? s : 'none';
      }

      Iterable<List<T>> chunks<T>(List<T> values, int size) sync* {
        for (var i = 0; i < values.length; i += size) {
          final end = (i + size) > values.length ? values.length : i + size;
          yield values.sublist(i, end);
        }
      }

      final cropIds = <String>{};
      for (final rawMapping in mappings) {
        final mapping = Map<String, dynamic>.from(rawMapping);
        final crops = mapping['problemCrops'];
        if (crops is! List) continue;
        for (final rawCrop in crops) {
          if (rawCrop is! Map) continue;
          final cropId = asUuidOpt(rawCrop['cropId']);
          if (cropId != null) cropIds.add(cropId);
        }
      }

      final cropRowsById = <String, Map<String, dynamic>>{};
      for (final ids in chunks(cropIds.toList(growable: false), 250)) {
        final cropRows = await supa
            .from('textbook_problem_crops')
            .select(
              'id, big_order, mid_order, sub_key, big_name, mid_name, '
              'raw_page, display_page, section, '
              'problem_number, label, is_set_header, set_from, set_to, '
              'content_group_kind, content_group_label, content_group_title, '
              'content_group_order, pb_question_uid, bbox_1k, item_region_1k',
            )
            .eq('academy_id', academyId)
            .eq('book_id', bookId)
            .eq('grade_label', gradeLabel)
            .inFilter('id', ids);
        for (final raw in cropRows) {
          final row = Map<String, dynamic>.from(raw);
          final id = asUuidOpt(row['id']);
          if (id != null) cropRowsById[id] = row;
        }
      }

      final rows = <Map<String, dynamic>>[];
      final seen = <String>{};
      var sortOrder = 0;
      for (final rawMapping in mappings) {
        final mapping = Map<String, dynamic>.from(rawMapping);
        final crops = mapping['problemCrops'];
        if (crops is! List) continue;
        final typeGroups = mapping['typeGroups'];
        final typeGroupLabel = typeGroups is List && typeGroups.isNotEmpty
            ? '${typeGroups.first}'
            : '';
      final sourceStage = _normalizeProblemStage(mapping['problemStage']);
        for (final rawCrop in crops) {
          if (rawCrop is! Map) continue;
          final crop = Map<String, dynamic>.from(rawCrop);
          final cropId = asUuidOpt(crop['cropId']);
          final source = cropId == null
              ? const <String, dynamic>{}
              : (cropRowsById[cropId] ?? const <String, dynamic>{});
          final problemNumber = asString(
            crop['problemNumber'],
            fallback: asString(source['problem_number']),
          );
          final pageNumber =
              asIntOpt(crop['displayPage']) ?? asIntOpt(source['display_page']);
          final rawPage =
              asIntOpt(crop['rawPage']) ?? asIntOpt(source['raw_page']);
          final key = cropId ??
              '$problemNumber|${pageNumber ?? ''}|${crop['subKey'] ?? ''}';
          if (key.trim().isEmpty || !seen.add(key)) continue;
          sortOrder += 1;
          final bigOrder =
              asIntOpt(crop['bigOrder']) ?? asIntOpt(source['big_order']);
          final midOrder =
              asIntOpt(crop['midOrder']) ?? asIntOpt(source['mid_order']);
          final subKey = asString(
            crop['subKey'],
            fallback: asString(source['sub_key']),
          );
          final bigName = asString(
            crop['bigName'],
            fallback: asString(source['big_name']),
          );
          final midName = asString(
            crop['midName'],
            fallback: asString(source['mid_name']),
          );
          final contentGroupKind = normalizeContentGroupKind(
            crop['typeKind'] ?? source['content_group_kind'],
          );
          final contentGroupLabel = asString(
            crop['typeLabel'],
            fallback: asString(source['content_group_label']),
          );
          final contentGroupTitle = asString(
            crop['typeTitle'],
            fallback: asString(source['content_group_title']),
          );
          final contentGroupOrder = asIntOpt(crop['typeOrder']) ??
              asIntOpt(source['content_group_order']);
          final label = asString(
            crop['label'],
            fallback: asString(source['label']),
          );
          final section = asString(
            crop['section'],
            fallback: asString(source['section']),
          );
          final typeGroupKey = [
            bigOrder ?? '',
            midOrder ?? '',
            subKey,
            contentGroupKind == 'none' ? section : contentGroupKind,
            contentGroupOrder ?? '',
            contentGroupLabel,
          ].join('|');
          final resolvedTypeGroupLabel = typeGroupLabel.isNotEmpty
              ? typeGroupLabel
              : [
                  if (contentGroupLabel.isNotEmpty) contentGroupLabel,
                  if (contentGroupTitle.isNotEmpty) contentGroupTitle,
                ].join(' ').trim();
          final pbQuestionUid = asUuidOpt(
            crop['pbQuestionUid'] ?? source['pb_question_uid'],
          );
          final snapshot = <String, dynamic>{
            'cropId': cropId,
            'pbQuestionUid': pbQuestionUid,
            'bigOrder': bigOrder,
            'midOrder': midOrder,
            'subKey': subKey,
            'bigName': bigName,
            'midName': midName,
            'rawPage': rawPage,
            'displayPage': pageNumber,
            'problemNumber': problemNumber,
            'label': label,
            'section': section,
            'isSetHeader': asBool(source['is_set_header']),
            'setFrom': asIntOpt(source['set_from']),
            'setTo': asIntOpt(source['set_to']),
            'contentGroupKind': contentGroupKind,
            'contentGroupLabel': contentGroupLabel,
            'contentGroupTitle': contentGroupTitle,
            'contentGroupOrder': contentGroupOrder,
            'typeGroupKey': typeGroupKey,
            'typeGroupLabel': resolvedTypeGroupLabel,
            'bbox1k': crop['bbox1k'] ?? source['bbox_1k'],
            'itemRegion1k': crop['itemRegion1k'] ?? source['item_region_1k'],
          if (asString(crop['recommenderKey']).isNotEmpty)
            'recommenderKey': asString(crop['recommenderKey']),
          if (asIntOpt(crop['recommenderVersion']) != null)
            'recommenderVersion': asIntOpt(crop['recommenderVersion']),
          if (asString(crop['recommenderSeed']).isNotEmpty)
            'recommenderSeed': asString(crop['recommenderSeed']),
          if (crop['recommenderWeights'] is Map)
            'recommenderWeights': crop['recommenderWeights'],
          if (asString(crop['recommenderCategory']).isNotEmpty)
            'recommenderCategory': asString(crop['recommenderCategory']),
          if (asString(crop['gradingMode']).isNotEmpty)
            'gradingMode': asString(crop['gradingMode']),
          };
          rows.add({
            'academy_id': academyId,
            'homework_item_id': item.id,
            'student_id': studentId,
            'book_id': bookId,
            'grade_label': gradeLabel,
            'crop_id': cropId,
            'pb_question_uid': pbQuestionUid,
            'sort_order': sortOrder,
            'problem_number': problemNumber,
            'problem_number_numeric': problemNumberNumeric(problemNumber),
            'question_label': problemNumber,
            'page_number': pageNumber,
            'display_page': pageNumber,
            'raw_page': rawPage,
            'big_order': bigOrder,
            'mid_order': midOrder,
            'sub_key': subKey,
            'big_name': bigName,
            'mid_name': midName,
            'content_group_kind': contentGroupKind,
            'content_group_label': contentGroupLabel,
            'content_group_title': contentGroupTitle,
            'type_group_key': typeGroupKey,
            'type_group_label': resolvedTypeGroupLabel,
            'bbox_1k': crop['bbox1k'] ?? source['bbox_1k'],
            'item_region_1k': crop['itemRegion1k'] ?? source['item_region_1k'],
            'crop_snapshot': snapshot,
          'source_stage': sourceStage,
          });
        }
      }
    final expectedCount = item.count ?? rows.length;
    if (expectedCount > 0 && rows.length != expectedCount) {
      throw StateError(
        'HOMEWORK_PROBLEM_SNAPSHOT_COUNT_MISMATCH: '
        'item=${item.id} expected=$expectedCount actual=${rows.length}',
      );
    }
    return (rows: rows, expectedCount: expectedCount);
  }

  Future<void> _distributeStatsToPages(
    String academyId,
    HomeworkItem item,
  ) async {
    if (item.accumulatedMs <= 0 && item.checkCount <= 0) return;
    final supa = Supabase.instance.client;
    try {
      final rows = await supa
          .from('homework_item_pages')
          .select('id,problem_count')
          .eq('academy_id', academyId)
          .eq('homework_item_id', item.id);
      final pages = (rows as List<dynamic>).cast<Map<String, dynamic>>();
      if (pages.isEmpty) return;

      int totalWeight = 0;
      for (final p in pages) {
        totalWeight += ((p['problem_count'] as num?)?.toInt() ?? 0);
      }
      if (totalWeight <= 0) {
        totalWeight = pages.length;
        for (final p in pages) {
          p['problem_count'] = 1;
        }
      }

      for (final p in pages) {
        final w = ((p['problem_count'] as num?)?.toInt() ?? 1);
        final ratio = w / totalWeight;
        await supa.from('homework_item_pages').update({
          'allocated_ms': (item.accumulatedMs * ratio).round(),
          'allocated_checks':
              double.parse((item.checkCount * ratio).toStringAsFixed(4)),
        }).eq('id', p['id'] as String);
      }
    } catch (e, st) {
      print('[HW][distributePages][ERROR] $e\n$st');
    }
  }

  HomeworkItem add(
    String studentId, {
    required String title,
    required String body,
    String? assignmentCode,
    String? learningTrackCode,
    Color color = const Color(0xFF1976D2),
    String? flowId,
    String? testOriginFlowId,
    String? type,
    String? page,
    int? count,
    int? timeLimitMinutes,
    int? recommendedMinutes,
    int? recommendedMinutesAuto,
    String? pbPresetId,
    String? memo,
    String? content,
    String? bookId,
    String? gradeLabel,
    String? sourceUnitLevel,
    String? sourceUnitPath,
    List<Map<String, dynamic>>? unitMappings,
    int defaultSplitParts = 1,
    bool deferBump = false,
    bool deferPersist = false,
  }) {
    final id = const Uuid().v4();
    final orderIndex = _nextActiveOrderIndex(studentId);
    final now = DateTime.now();
    final resolvedLearningTrackCode = _inferLearningTrackCode(
      studentId: studentId,
      explicitCode: learningTrackCode,
      courseLabel: gradeLabel,
      referenceDate: now,
    );
    final resolvedAssignmentCode = _ensureAssignmentCodeForTrack(
        assignmentCode, resolvedLearningTrackCode);
    final item = HomeworkItem(
      id: id,
      assignmentCode: resolvedAssignmentCode,
      learningTrackCode: resolvedLearningTrackCode,
      title: title,
      body: body,
      color: color,
      flowId: flowId,
      testOriginFlowId: (testOriginFlowId ?? '').trim().isEmpty
          ? null
          : testOriginFlowId!.trim(),
      type: type,
      page: page,
      count: count,
      timeLimitMinutes: _normalizePositiveInt(timeLimitMinutes),
      recommendedMinutes: _normalizePositiveInt(recommendedMinutes),
      recommendedMinutesAuto: _normalizePositiveInt(recommendedMinutesAuto),
      pbPresetId: (pbPresetId ?? '').trim().isEmpty ? null : pbPresetId!.trim(),
      memo: memo,
      content: content,
      bookId: bookId,
      gradeLabel: gradeLabel,
      sourceUnitLevel: sourceUnitLevel,
      sourceUnitPath: sourceUnitPath,
      unitMappings: unitMappings == null
          ? null
          : List<Map<String, dynamic>>.from(
              unitMappings.map((e) => Map<String, dynamic>.from(e)),
            ),
      defaultSplitParts: defaultSplitParts.clamp(1, 4).toInt(),
      checkCount: 0,
      orderIndex: orderIndex,
      createdAt: now,
      updatedAt: now,
      version: 1,
    );
    final list = _byStudentId.putIfAbsent(studentId, () => <HomeworkItem>[]);
    list.add(item);
    _sortStudentList(list);
    _applyFallbackGroupsForStudent(studentId);
    if (!deferBump) {
      _bump();
    }
    if (!deferPersist) {
      unawaited(_upsertItem(studentId, item, syncMappings: true));
    }
    return item;
  }

  void bumpRevision() {
    _bump();
  }

  Map<String, dynamic> _homeworkItemToReservedRpcPayload(
    HomeworkItem item, {
    required int itemOrderIndex,
    required int splitParts,
  }) {
    final sp = splitParts.clamp(1, 4).toInt();
    return <String, dynamic>{
      'id': item.id,
      'title': item.title,
      'body': item.body,
      'color': item.color.value,
      'flow_id': _uuidOrNull(item.flowId),
      'test_origin_flow_id': _uuidOrNull(item.testOriginFlowId),
      'learning_track_code':
          _normalizeLearningTrackCode(item.learningTrackCode),
      'assignment_code': _ensureAssignmentCodeForTrack(
          item.assignmentCode, item.learningTrackCode),
      'type': item.type ?? '',
      'page': item.page ?? '',
      'count': item.count,
      'time_limit_minutes': _normalizePositiveInt(item.timeLimitMinutes),
      if (_normalizePositiveInt(item.recommendedMinutes) != null)
        'recommended_minutes': _normalizePositiveInt(item.recommendedMinutes),
      if (_normalizePositiveInt(item.recommendedMinutesAuto) != null)
        'recommended_minutes_auto':
            _normalizePositiveInt(item.recommendedMinutesAuto),
      'pb_preset_id': _uuidOrNull(item.pbPresetId),
      if (item.memo != null) 'memo': item.memo,
      'content': item.content ?? '',
      'book_id': _uuidOrNull(item.bookId),
      'grade_label': item.gradeLabel ?? '',
      'source_unit_level': item.sourceUnitLevel ?? '',
      'source_unit_path': item.sourceUnitPath ?? '',
      'default_split_parts': item.defaultSplitParts.clamp(1, 4).toInt(),
      'order_index': item.orderIndex,
      'check_count': item.checkCount,
      'status': item.status.index,
      'phase': item.phase,
      'accumulated_ms': item.accumulatedMs,
      'run_start': item.runStart?.toUtc().toIso8601String(),
      'completed_at': item.completedAt?.toUtc().toIso8601String(),
      'first_started_at': item.firstStartedAt?.toUtc().toIso8601String(),
      'submitted_at': item.submittedAt?.toUtc().toIso8601String(),
      'confirmed_at': item.confirmedAt?.toUtc().toIso8601String(),
      'waiting_at': item.waitingAt?.toUtc().toIso8601String(),
      'item_order_index': itemOrderIndex,
      'split_parts': sp,
    };
  }

  /// 단일 트랜잭션 RPC로 예약 과제(항목 + 그룹 링크 + 예약 배정)를 커밋한다.
  Future<bool> commitReservedHomeworkBundleRpc({
    required String studentId,
    HomeworkGroup? group,
    required List<HomeworkItem> items,
    required Map<String, int> splitPartsByItem,
  }) async {
    if (items.isEmpty) return false;
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      final payloadItems = <Map<String, dynamic>>[];
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        final sp = (splitPartsByItem[it.id] ?? it.defaultSplitParts)
            .clamp(1, 4)
            .toInt();
        payloadItems.add(
          _homeworkItemToReservedRpcPayload(
            it,
            itemOrderIndex: i,
            splitParts: sp,
          ),
        );
      }
      final Map<String, dynamic>? pGroup = group == null
          ? null
          : <String, dynamic>{
              'id': group.id,
              'title': group.title,
              'flow_id': _uuidOrNull(group.flowId),
              'learning_track_code':
                  _normalizeLearningTrackCode(group.learningTrackCode),
              'order_index': group.orderIndex,
            };
      await supa.rpc(
        'homework_create_reserved_homework_bundle',
        params: <String, dynamic>{
          'p_academy_id': academyId,
          'p_student_id': studentId,
          'p_group': pGroup,
          'p_items': payloadItems,
        },
      );
      for (final it in items) {
        await _syncUnitMappings(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
        await _syncPageMappings(
          academyId: academyId,
          studentId: studentId,
          item: it,
        );
      }
      HomeworkAnswerPrebakeService.instance.request(
        academyId: academyId,
        homeworkItemIds: [for (final it in items) it.id],
      );
      await HomeworkAssignmentStore.instance
          .normalizeActiveAssignedOrderForNullDue(studentId);
      await HomeworkAssignmentStore.instance.loadActiveAssignments(studentId);
      final localCodes = <String, String>{};
      for (final it in items) {
        final c = (it.assignmentCode ?? '').trim();
        if (c.isNotEmpty) localCodes[it.id] = c;
      }
      await _reloadStudent(studentId);
      final recoveredCodes = <String, String>{};
      for (final entry in localCodes.entries) {
        final fresh = getById(studentId, entry.key);
        if (fresh != null && (fresh.assignmentCode ?? '').trim().isEmpty) {
          fresh.assignmentCode = entry.value;
          recoveredCodes[entry.key] = entry.value;
          debugPrint(
            '[HW][commitRpc] patched missing assignmentCode '
            'for ${entry.key}: ${entry.value}',
          );
        }
      }
      _syncRecoveredAssignmentCodesToServer(
        studentId: studentId,
        recoveredCodesByItemId: recoveredCodes,
      );
      return true;
    } catch (e, st) {
      print('[HW][commitReservedHomeworkBundleRpc][ERROR] $e\n$st');
      return false;
    }
  }

  /// 바로 내는 그룹 과제를 `homework_create_group_bundle` 한 번으로 저장한다.
  /// 서버 함수가 한 트랜잭션이라 저장 결과는 전부 아니면 전무다.
  Future<_GroupBundleOutcome> _persistGroupBundle({
    required String academyId,
    required String studentId,
    required HomeworkGroup group,
    required List<HomeworkItem> items,
  }) async {
    final linkOrderByItemId = <String, int>{
      for (final link
          in _groupItemsByGroupId[group.id] ?? const <HomeworkGroupItem>[])
        link.homeworkItemId: link.itemOrderIndex,
    };
    final payloadItems = <Map<String, dynamic>>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final payload = _homeworkItemToReservedRpcPayload(
        item,
        itemOrderIndex: linkOrderByItemId[item.id] ?? i,
        splitParts: item.defaultSplitParts,
      );
      final unitRows = _buildUnitMappingRows(
        academyId: academyId,
        studentId: studentId,
        item: item,
      );
      if (unitRows != null) payload['unit_rows'] = unitRows;
      final pageRows = _buildPageMappingRows(
        academyId: academyId,
        studentId: studentId,
        item: item,
      );
      if (pageRows != null) {
        payload['page_rows'] = pageRows;
        try {
          final problems = await _buildProblemSnapshotRows(
            academyId: academyId,
            studentId: studentId,
            item: item,
          );
          if (problems != null && problems.rows.isNotEmpty) {
            payload['problem_rows'] = problems.rows;
            payload['problem_expected_count'] = problems.expectedCount;
          }
        } catch (e) {
          // 개별 저장 경로와 같이 문항 스냅샷 없이 과제는 만든다.
          debugPrint('[HW][groupBundle][problems] item=${item.id} $e');
        }
      }
      payloadItems.add(payload);
    }

    final params = <String, dynamic>{
      'p_academy_id': academyId,
      'p_student_id': studentId,
      'p_group': <String, dynamic>{
        'id': group.id,
        'title': group.title,
        'flow_id': _uuidOrNull(group.flowId),
        'learning_track_code':
            _normalizeLearningTrackCode(group.learningTrackCode),
        'order_index': group.orderIndex,
      },
      'p_items': payloadItems,
    };

    Future<dynamic> send() => Supabase.instance.client.rpc(
          'homework_create_group_bundle',
          params: params,
        );

    dynamic result;
    Object? lastError;
    try {
      result = await send();
    } catch (e) {
      lastError = e;
      if (_isMissingRpcError(e, 'homework_create_group_bundle')) {
        _supportsGroupBundleRpc = false;
        return _GroupBundleOutcome.unsupported;
      }
    }
    if (lastError != null) {
      // 응답을 못 받았으면 서버 반영 여부를 모른다. 같은 id로 다시 보내도
      // 이미 있는 행은 건너뛰므로 간격을 늘려 재시도한다.
      final retryStartedAt = DateTime.now();
      final retryDelays = <Duration>[
        const Duration(milliseconds: 250),
        if (_isTransientWriteError(lastError)) ..._createRetryDelays,
      ];
      for (final delay in retryDelays) {
        if (!_isTransientWriteError(lastError!)) break;
        if (DateTime.now().difference(retryStartedAt) > _createRetryBudget) {
          break;
        }
        await Future<void>.delayed(delay);
        try {
          result = await send();
          lastError = null;
          break;
        } catch (e) {
          lastError = e;
          debugPrint('[HW][groupBundle][RETRY_ERROR] $e');
        }
      }
    }
    if (lastError != null) {
      print('[HW][groupBundle][ERROR] $lastError');
      final onServer = await _checkCreatedItemOnServer(itemId: items.first.id);
      if (onServer == true) return _GroupBundleOutcome.saved;
      if (onServer == false) return _GroupBundleOutcome.failed;
      return _GroupBundleOutcome.unknown;
    }

    if (result is Map) {
      final orderIndex = result['group_order_index'];
      if (orderIndex is num) group.orderIndex = orderIndex.toInt();
      final rows = result['items'];
      if (rows is List) {
        final byId = {for (final item in items) item.id: item};
        for (final raw in rows) {
          if (raw is! Map) continue;
          final item = byId[raw['id']];
          if (item == null) continue;
          item.version = (raw['version'] as num?)?.toInt() ?? item.version;
          item.assignmentCode =
              _normalizeAssignmentCode(raw['assignment_code'] as String?) ??
                  item.assignmentCode;
          item.learningTrackCode = _normalizeLearningTrackCode(
            raw['learning_track_code'] as String?,
          );
        }
      }
      final problemErrors = result['problem_errors'];
      if (problemErrors is List && problemErrors.isNotEmpty) {
        print('[HW][groupBundle][PROBLEM_SNAPSHOT_ERROR] $problemErrors');
      }
    }
    _groupsByStudentId[studentId]?.sort(_compareGroupByOrder);
    HomeworkAnswerPrebakeService.instance.request(
      academyId: academyId,
      homeworkItemIds: [for (final item in items) item.id],
    );
    return _GroupBundleOutcome.saved;
  }

  bool _isMissingRpcError(Object error, String functionName) {
    final message = error.toString().toLowerCase();
    return message.contains(functionName) &&
        (message.contains('does not exist') ||
            message.contains('could not find') ||
            message.contains('pgrst202') ||
            message.contains('42883'));
  }

  /// `add` 등에서 비동기 upsert 전에 예약 배정을 넣으면 행이 없어 실패할 수 있어,
  /// 예약 `recordAssignments` 직전에 한 번에 기다린다.
  Future<void> persistItemsNow(
    String studentId,
    List<HomeworkItem> items,
  ) async {
    for (final item in items) {
      await _upsertItem(studentId, item, syncMappings: true);
    }
  }

  void edit(String studentId, HomeworkItem updated) {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == updated.id);
    if (idx != -1) {
      list[idx] = updated;
      _applyFallbackGroupsForStudent(studentId);
      _bump();
      unawaited(_upsertItem(studentId, updated, syncMappings: true));
    }
  }

  void remove(String studentId, String id) {
    removeMany(studentId, <String>[id]);
  }

  /// 여러 하위과제를 지울 때 하나씩 [remove]하면 항목마다 화면 갱신과 서버
  /// 재조회가 반복된다. 로컬 반영·서버 삭제·순번 정리를 한 번씩만 한다.
  void removeMany(String studentId, Iterable<String> ids) {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (targetIds.isEmpty) return;
    final targetIdSet = targetIds.toSet();
    _forgetPendingItemCreates(studentId, targetIds);
    list.removeWhere((e) => targetIdSet.contains(e.id));
    for (final id in targetIds) {
    final gid = _groupIdByItemId.remove(id);
      if (gid == null) continue;
      _groupItemsByGroupId[gid]?.removeWhere((e) => e.homeworkItemId == id);
      if (_isLegacyGroupId(gid)) {
        _groupItemsByGroupId.remove(gid);
        _groupsByStudentId[studentId]?.removeWhere((g) => g.id == gid);
      }
    }
    _applyFallbackGroupsForStudent(studentId);
    _sortStudentList(list);
    _bump();
    _beginLocalWrite(studentId);
    unawaited(() async {
      try {
      try {
        final supa = Supabase.instance.client;
          await supa.from('homework_items').delete().inFilter('id', targetIds);
      } catch (e) {}
      await _normalizeActiveOrderIndices(studentId);
      } finally {
        _endLocalWrite(studentId);
      }
    }());
  }

  Future<void> reorderActiveItems(
    String studentId,
    List<String> orderedIds,
  ) async {
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    final active =
        list.where((e) => e.status != HomeworkStatus.completed).toList();
    if (active.isEmpty) return;
    final activeById = <String, HomeworkItem>{
      for (final item in active) item.id: item
    };
    final used = <String>{};
    final reordered = <HomeworkItem>[];
    for (final id in orderedIds) {
      final item = activeById[id];
      if (item == null || !used.add(id)) continue;
      reordered.add(item);
    }
    final remaining = active.where((e) => !used.contains(e.id)).toList()
      ..sort(_compareByOrder);
    reordered.addAll(remaining);

    final changed = <HomeworkItem>[];
    for (int i = 0; i < reordered.length; i++) {
      final item = reordered[i];
      if (item.orderIndex != i) {
        item.orderIndex = i;
        changed.add(item);
      }
    }
    if (changed.isEmpty) return;
    _sortStudentList(list);
    _applyFallbackGroupsForStudent(studentId);
    _bump();
    for (final item in changed) {
      await _upsertItem(studentId, item);
    }
  }

  Future<void> reorderGroups(
    String studentId,
    List<String> orderedGroupIds,
  ) async {
    final groups = _groupsByStudentId[studentId];
    if (groups == null || groups.isEmpty) return;
    final byId = <String, HomeworkGroup>{for (final g in groups) g.id: g};
    final used = <String>{};
    final reordered = <HomeworkGroup>[];
    for (final gid in orderedGroupIds) {
      final g = byId[gid];
      if (g == null || !used.add(gid)) continue;
      reordered.add(g);
    }
    final remaining = groups.where((g) => !used.contains(g.id)).toList()
      ..sort(_compareGroupByOrder);
    reordered.addAll(remaining);

    final changed = <HomeworkGroup>[];
    for (int i = 0; i < reordered.length; i++) {
      final g = reordered[i];
      if (g.orderIndex != i) {
        g.orderIndex = i;
        changed.add(g);
      }
    }
    if (changed.isEmpty) return;
    _groupsByStudentId[studentId] = reordered;
    _bump();

    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      final changedIds = <String>[];
      final touchItemIds = <String>{};
      for (final g in changed) {
        if (_isLegacyGroupId(g.id)) continue;
        changedIds.add(g.id);
        await supa
            .from('homework_groups')
            .update({'order_index': g.orderIndex})
            .eq('academy_id', academyId)
            .eq('id', g.id);
        final links = _groupItemsByGroupId[g.id];
        if (links != null && links.isNotEmpty) {
          final itemId = links.first.homeworkItemId.trim();
          if (itemId.isNotEmpty) touchItemIds.add(itemId);
        }
      }
      // Fallback bridge: if homework_groups realtime is delayed/missing,
      // touch representative homework_items so gateway's existing items realtime
      // still pushes the latest order to M5 immediately.
      if (touchItemIds.isNotEmpty) {
        try {
          await supa
              .from('homework_items')
              .update({
                'updated_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('academy_id', academyId)
              .eq('student_id', studentId)
              .inFilter('id', touchItemIds.toList());
        } catch (e, st) {
          debugPrint('[HW][groups][reorder][touch-items][ERROR] $e\n$st');
        }
      }
      if (changedIds.isNotEmpty) {
        try {
          final verifyRaw = await supa
              .from('homework_groups')
              .select('id,order_index')
              .eq('academy_id', academyId)
              .eq('student_id', studentId)
              .inFilter('id', changedIds);
          final verifyRows =
              (verifyRaw as List<dynamic>).cast<Map<String, dynamic>>();
          final byId = <String, int>{
            for (final row in verifyRows)
              (row['id'] as String? ?? ''): _parseInt(row['order_index']),
          };
          final mismatched = changed.where((g) => byId[g.id] != g.orderIndex);
          if (mismatched.isNotEmpty) {
            debugPrint(
              '[HW][groups][reorder] server mismatch student=$studentId ids=${mismatched.map((e) => e.id).toList()}',
            );
          }
        } catch (e, st) {
          debugPrint('[HW][groups][reorder][verify][ERROR] $e\n$st');
        }
      }
    } catch (e, st) {
      debugPrint('[HW][groups][reorder][ERROR] $e\n$st');
    }
  }

  Future<bool> updateGroupTitle({
    required String studentId,
    required String groupId,
    required String title,
  }) async {
    final cleanedGroupId = groupId.trim();
    final cleanedTitle = title.trim();
    if (cleanedGroupId.isEmpty || cleanedTitle.isEmpty) return false;
    final groups = _groupsByStudentId[studentId];
    if (groups == null || groups.isEmpty) return false;
    final idx = groups.indexWhere((g) => g.id == cleanedGroupId);
    if (idx < 0) return false;
    final editableChildren = itemsInGroup(studentId, cleanedGroupId)
        .where((e) => e.status != HomeworkStatus.completed)
        .toList(growable: false);
    final editableInWaiting = editableChildren.isNotEmpty &&
        editableChildren.every((e) => e.phase == 1 && e.completedAt == null);
    if (!editableInWaiting) return false;

    final group = groups[idx];
    final previousTitle = group.title;
    if (previousTitle.trim() == cleanedTitle) return true;

    group.title = cleanedTitle;
    group.updatedAt = DateTime.now();
    _bump();

    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      await supa
          .from('homework_groups')
          .update({
            'title': cleanedTitle,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('academy_id', academyId)
          .eq('id', cleanedGroupId);
      await _reloadGroups(
        academyId: academyId,
        studentId: studentId,
        bump: false,
      );
      _bump();
      return true;
    } catch (e, st) {
      group.title = previousTitle;
      _bump();
      debugPrint('[HW][groups][title-update][ERROR] $e\n$st');
      return false;
    }
  }

  Future<void> moveToBottom(String studentId, String id) async {
    await placeItemAtActiveTail(studentId, id);
  }

  Future<void> _normalizeActiveOrderIndices(String studentId) async {
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    final active = list
        .where((e) => e.status != HomeworkStatus.completed)
        .toList()
      ..sort(_compareByOrder);
    final changed = <HomeworkItem>[];
    for (int i = 0; i < active.length; i++) {
      final item = active[i];
      if (item.orderIndex != i) {
        item.orderIndex = i;
        changed.add(item);
      }
    }
    if (changed.isEmpty) return;
    _sortStudentList(list);
    _applyFallbackGroupsForStudent(studentId);
    _bump();
    for (final item in changed) {
      await _upsertItem(studentId, item);
    }
  }

  /// 숙제(homework) → 진행중(inProgress)으로 status를 전환하고 서버에도 반영한다.
  Future<void> restoreStatusFromHomework(String studentId, String id) async {
    await placeItemAtActiveTail(
      studentId,
      id,
      activateFromHomework: true,
    );
  }

  /// 활성 목록의 "맨 끝 순번"으로 재배치한다.
  /// activateFromHomework=true면 숙제 상태를 진행중으로 함께 복귀시킨다.
  Future<void> placeItemAtActiveTail(
    String studentId,
    String id, {
    bool activateFromHomework = false,
  }) async {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final item = list[idx];
    if (item.status == HomeworkStatus.completed) return;

    bool changed = false;
    if (activateFromHomework && item.status == HomeworkStatus.homework) {
      item.status = HomeworkStatus.inProgress;
      changed = true;
    }
    final nextOrder = _nextActiveOrderIndexExcluding(studentId, excludeId: id);
    if (item.orderIndex != nextOrder) {
      item.orderIndex = nextOrder;
      changed = true;
    }
    if (!changed) return;

    _sortStudentList(list);
    _applyFallbackGroupsForStudent(studentId);
    _bump();
    _beginLocalItemEdits(studentId, <HomeworkItem>[item]);
    try {
    await _upsertItem(studentId, item);
    } finally {
      _endLocalItemEdits(studentId, <String>[item.id]);
    }
  }

  HomeworkItem? getById(String studentId, String id) {
    final list = _byStudentId[studentId];
    if (list != null) {
    final idx = list.indexWhere((e) => e.id == id);
      if (idx != -1) return list[idx];
    }
    final history = _historyByStudentId[studentId];
    if (history == null) return null;
    for (final item in history) {
      if (item.id == id) return item;
    }
    return null;
  }

  HomeworkItem? runningOf(String studentId) {
    final list = _byStudentId[studentId];
    if (list == null) return null;
    final idx = list.indexWhere((e) => e.runStart != null || e.phase == 2);
    return idx == -1 ? null : list[idx];
  }

  Future<void> start(String studentId, String id) async {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final item = list[idx];
    if (_isTestItem(item) && !isStudentInClassTime(studentId)) {
      return;
    }
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      await Supabase.instance.client.rpc('homework_start', params: {
        'p_item_id': id,
        'p_student_id': studentId,
        'p_academy_id': academyId,
        'p_updated_by': updatedBy,
      });
    } catch (e) {
      // ignore
    }
  }

  Future<void> pause(String studentId, String id) async {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      await Supabase.instance.client.rpc('homework_pause', params: {
        'p_item_id': id,
        'p_academy_id': academyId,
        'p_updated_by': updatedBy,
      });
    } catch (_) {}
  }

  /// 그룹 안에서 수행 중인 하위 과제만 대기로 되돌린다.
  /// 이미 제출·확인된 하위 과제와 다른 그룹은 그대로 둔다.
  Future<int> pauseRunningChildrenInGroup(
    String studentId,
    String groupId,
  ) async {
    final cleanedGroupId = groupId.trim();
    if (cleanedGroupId.isEmpty) return 0;
    final targets = itemsInGroup(studentId, cleanedGroupId)
        .where((child) =>
            child.status != HomeworkStatus.completed &&
            child.completedAt == null &&
            (child.runStart != null || child.phase == 2))
        .toList(growable: false);
    if (targets.isEmpty) return 0;

    final undo = _snapshotGroupTransition(studentId);
    final now = DateTime.now();
    var elapsedMs = 0;
    for (final item in targets) {
      for (final copy in _homeworkCopies(item.id)) {
        if (copy.runStart != null) {
          final delta = now.difference(copy.runStart!).inMilliseconds;
          if (delta > elapsedMs) elapsedMs = delta;
          copy.accumulatedMs += delta;
          copy.runStart = null;
        }
        copy.phase = 1;
        copy.waitingAt = now;
        copy.updatedAt = now;
      }
    }
    final group = groupById(studentId, cleanedGroupId);
    if (group != null) {
      final remaining = itemsInGroup(studentId, cleanedGroupId).where(
        (child) =>
            child.status != HomeworkStatus.completed &&
            child.completedAt == null,
      );
      final anyRunning = remaining.any((child) => child.runStart != null);
      final anySubmitted = remaining.any((child) => child.phase == 3);
      final anyConfirmed = remaining.any((child) => child.phase == 4);
      group.runtimePhase =
          anyRunning ? 2 : (anySubmitted ? 3 : (anyConfirmed ? 4 : 1));
      if (!anyRunning) group.runtimeRunStart = null;
      if (elapsedMs > 0) {
        group.runtimeAccumulatedMs += elapsedMs;
      }
      group.runtimeUpdatedAt = now;
    }
    _bump();

    _beginLocalWrite(studentId);
    var pausedOnServer = false;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      for (final item in targets) {
        await Supabase.instance.client.rpc('homework_wait', params: {
          'p_item_id': item.id,
          'p_academy_id': academyId,
          'p_updated_by': updatedBy,
        });
      }
      pausedOnServer = true;
      try {
        await _reloadStudent(studentId);
      } catch (error) {
        // ignore: avoid_print
        print('[HW][pauseGroup][reload][ERROR] $error');
      }
      return targets.length;
    } catch (e) {
      // ignore: avoid_print
      print('[HW][pauseGroup][ERROR] $e');
      if (!pausedOnServer) {
        _restoreGroupTransitionSnapshot(undo);
        unawaited(_reloadStudent(studentId));
      }
      return -1;
    } finally {
      _endLocalWrite(studentId);
    }
  }

  Future<void> completeBatch(String studentId, Iterable<String> ids) async {
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (targetIds.isEmpty) return;

    final byId = <String, HomeworkItem>{for (final item in list) item.id: item};
    final now = DateTime.now();
    final completedIds = <String>[];
    bool changed = false;
    for (final id in targetIds) {
      final item = byId[id];
      if (_optimisticallyCompletingItemIds.remove(id)) {
        changed = true;
      }
      if (item == null || item.status == HomeworkStatus.completed) continue;
      if (item.runStart != null) {
        item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
        item.runStart = null;
      }
      item.status = HomeworkStatus.completed;
      item.phase = 0;
      item.completedAt ??= now;
      item.updatedAt = now;
      changed = true;
      completedIds.add(id);
    }
    if (completedIds.isEmpty) {
      if (changed) _bump();
      return;
    }

    if (changed) {
      _sortStudentList(list);
      // 확인(phase 4)/pending_complete가 아니라 status=completed 확정 후에만
      // 그룹을 숨긴다. 서버 homework_complete도 동일 조건으로 archive한다.
      _archiveLocalGroupsIfFullyCompleted(studentId, completedIds);
      _applyFallbackGroupsForStudent(studentId);
      _bump();
    }

    _beginLocalWrite(studentId);
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      await Future.wait(
        completedIds.map(
          (id) => Supabase.instance.client.rpc(
            'homework_complete',
            params: {
              'p_item_id': id,
              'p_academy_id': academyId,
            },
          ),
        ),
      );
      await _reloadStudent(studentId);
      unawaited(_normalizeActiveOrderIndices(studentId));
      for (final id in completedIds) {
        final completed = getById(studentId, id);
        if (completed != null) {
          unawaited(_distributeStatsToPages(academyId, completed));
        }
      }
    } catch (_) {
      await _reloadStudent(studentId);
    } finally {
      _endLocalWrite(studentId);
    }
  }

  /// 그룹의 모든 하위과제가 status=completed일 때만 로컬에서 archived로 숨긴다.
  /// 확인(phase 4)만 된 상태에서는 호출해도 대상이 되지 않는다.
  void _archiveLocalGroupsIfFullyCompleted(
    String studentId,
    Iterable<String> completedItemIds,
  ) {
    final groups = _groupsByStudentId[studentId];
    if (groups == null || groups.isEmpty) return;
    final candidateGroupIds = <String>{};
    for (final itemId in completedItemIds) {
      final groupId = (_groupIdByItemId[itemId] ?? '').trim();
      if (groupId.isEmpty || _isLegacyGroupId(groupId)) continue;
      candidateGroupIds.add(groupId);
    }
    if (candidateGroupIds.isEmpty) return;

    var changed = false;
    for (final groupId in candidateGroupIds) {
      final groupIdx = groups.indexWhere((g) => g.id == groupId);
      if (groupIdx < 0) continue;
      final group = groups[groupIdx];
      if (group.status == 'archived') continue;
      final children = itemsInGroup(
        studentId,
        groupId,
        includeCompleted: true,
      );
      if (children.isEmpty) continue;
      final allCompleted =
          children.every((child) => child.status == HomeworkStatus.completed);
      if (!allCompleted) continue;
      group.status = 'archived';
      group.updatedAt = DateTime.now();
      changed = true;
    }
    if (changed) {
      groups.sort(_compareGroupByOrder);
    }
  }

  Future<void> complete(String studentId, String id) async {
    await completeBatch(studentId, [id]);
  }

  Future<void> submit(String studentId, String id) async {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final item = list[idx];
    // UI 반응성을 위해 즉시 로컬 phase를 제출(3)로 반영한다.
    final now = DateTime.now();
    if (item.runStart != null) {
      item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
      item.runStart = null;
    }
    _autoCompleteOnNextWaiting.remove(id);
    if (item.status == HomeworkStatus.completed) {
      item.status = HomeworkStatus.inProgress;
    }
    item.completedAt = null;
    item.confirmedAt = null;
    item.phase = 3;
    item.submittedAt = now;
    item.updatedAt = now;
    _bump();
    _beginLocalWrite(studentId);
    _beginLocalItemEdits(studentId, <HomeworkItem>[item]);
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      await Supabase.instance.client.rpc('homework_submit', params: {
        'p_item_id': id,
        'p_academy_id': academyId,
        'p_updated_by': updatedBy,
      });
      _endLocalItemEdits(studentId, <String>[id]);
    } catch (e) {
      // ignore: avoid_print
      print('[HW][submit][ERROR] ' + e.toString());
      // 서버 반영 실패 시 로컬 낙관적 업데이트를 정합 상태로 복구한다.
      _endLocalItemEdits(studentId, <String>[id], failed: true);
      unawaited(_reloadStudent(studentId));
    } finally {
      _endLocalWrite(studentId);
    }
  }

  /// 여러 과제를 한 번에 제출 상태로 전환한다.
  ///
  /// 단일 [submit]과 같은 로컬/서버 상태를 적용하되 RPC는 병렬 실행하고
  /// 학생 전체 재로드는 한 번만 예약한다.
  Future<void> submitBatch(String studentId, Iterable<String> ids) async {
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    final targetIds =
        ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();
    if (targetIds.isEmpty) return;

    final now = DateTime.now();
    final submittedIds = <String>[];
    for (final item in list) {
      if (!targetIds.contains(item.id)) continue;
      if (item.runStart != null) {
        item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
        item.runStart = null;
      }
      _autoCompleteOnNextWaiting.remove(item.id);
      if (item.status == HomeworkStatus.completed) {
        item.status = HomeworkStatus.inProgress;
      }
      item.completedAt = null;
      item.confirmedAt = null;
      item.phase = 3;
      item.submittedAt = now;
      item.updatedAt = now;
      submittedIds.add(item.id);
    }
    if (submittedIds.isEmpty) return;
    _bump();

    _beginLocalWrite(studentId);
    _beginLocalItemEdits(
      studentId,
      list.where((item) => submittedIds.contains(item.id)),
    );
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      await Future.wait(
        submittedIds.map(
          (id) => Supabase.instance.client.rpc('homework_submit', params: {
            'p_item_id': id,
            'p_academy_id': academyId,
            'p_updated_by': updatedBy,
          }),
        ),
      );
      _endLocalItemEdits(studentId, submittedIds);
    } catch (e) {
      // ignore: avoid_print
      print('[HW][submitBatch][ERROR] $e');
      // 일부 RPC만 성공했을 수도 있으므로 서버 상태를 기준으로 복구한다.
      _endLocalItemEdits(studentId, submittedIds, failed: true);
      unawaited(_reloadStudent(studentId));
    } finally {
      _endLocalWrite(studentId);
    }
  }

  /// 원자적 구조화 채점 RPC 성공 직후 서버와 같은 제출 상태를 로컬에 선반영한다.
  ///
  /// 서버 쓰기는 수행하지 않으며 realtime/poll이 version·checkCount를 보정한다.
  void applyStructuredGradingSubmittedLocally(
    String studentId,
    Iterable<String> ids,
  ) {
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    final targetIds = ids
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    if (targetIds.isEmpty) return;

    final targetIdSet = targetIds.toSet();
    final now = DateTime.now();
    var nextOrder = 0;
    for (final item in list) {
      if (item.status == HomeworkStatus.completed ||
          targetIdSet.contains(item.id)) {
        continue;
      }
      nextOrder = math.max(nextOrder, item.orderIndex + 1);
    }
    final byId = <String, HomeworkItem>{for (final item in list) item.id: item};
    final changedItems = <HomeworkItem>[];
    for (final id in targetIds) {
      final item = byId[id];
      if (item == null) continue;
      if (item.runStart != null) {
        item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
        item.runStart = null;
      }
      _autoCompleteOnNextWaiting.remove(id);
      item.status = HomeworkStatus.inProgress;
      item.orderIndex = nextOrder++;
      item.completedAt = null;
      item.confirmedAt = null;
      item.phase = 3;
      item.submittedAt = now;
      item.updatedAt = now;
      changedItems.add(item);
    }
    if (changedItems.isEmpty) return;
    _sortStudentList(list);
    _applyFallbackGroupsForStudent(studentId);
    _markLocalItemEditsSaved(studentId, changedItems);
    _bump();
  }

  Future<void> reloadStudentHomework(String studentId) =>
      _reloadStudent(studentId);

  /// 채점 취소: 롤백·리로드 후 호출. 완료 과제는 `homework_reopen_completed_to_waiting`,
  /// 그 외는 `homework_wait`로 대기(phase 1) 복귀. 마지막에 한 번 리로드한다.
  Future<int> restoreItemsAfterGradingCancel(
    String studentId,
    List<String> itemIds,
  ) async {
    final ids = itemIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return 0;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      var restored = 0;
      for (final id in ids) {
        final item = getById(studentId, id);
        if (item == null) continue;
        try {
          if (item.status == HomeworkStatus.completed) {
            await Supabase.instance.client.rpc(
              'homework_reopen_completed_to_waiting',
              params: {
                'p_item_id': id,
                'p_academy_id': academyId,
                'p_updated_by': updatedBy,
              },
            );
          } else {
            await Supabase.instance.client.rpc(
              'homework_wait',
              params: {
                'p_item_id': id,
                'p_academy_id': academyId,
                'p_updated_by': updatedBy,
              },
            );
          }
          restored++;
        } catch (e) {
          // ignore: avoid_print
          print('[HW][grading_cancel_restore][ERROR] item=$id $e');
        }
      }
      await _reloadStudent(studentId);
      for (final id in ids) {
        final after = getById(studentId, id);
        if (after != null) {
          _maybeAutoCompleteOnWaiting(studentId, after);
        }
      }
      return restored;
    } catch (e) {
      // ignore: avoid_print
      print('[HW][grading_cancel_restore][ERROR] $e');
      await _reloadStudent(studentId);
      return 0;
    }
  }

  Future<void> confirm(
    String studentId,
    String id, {
    bool recordAssignmentCheck = true,
  }) async {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final item = list[idx];
    // 제출 카운트가 즉시 내려가도록 로컬 phase를 먼저 확인(4)으로 반영한다.
    item.phase = 4;
    item.confirmedAt = DateTime.now();
    item.runStart = null;
    item.updatedAt = item.confirmedAt;
    _bump();
    _beginLocalWrite(studentId);
    _beginLocalItemEdits(studentId, <HomeworkItem>[item]);
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      // '완료 예정'(_autoCompleteOnNextWaiting) 여부를 confirm 직전에 서버
      // pending_complete에 반영 → M5 인디케이터 확인(3칸)/완료(4칸) 구분.
      await setPendingComplete([id], _autoCompleteOnNextWaiting.contains(id));
      await Supabase.instance.client.rpc('homework_confirm', params: {
        'p_item_id': id,
        'p_academy_id': academyId,
        'p_updated_by': updatedBy,
      });
      _endLocalItemEdits(studentId, <String>[id]);
      if (recordAssignmentCheck) {
        unawaited(
            HomeworkAssignmentStore.instance.recordAssignmentCheckForConfirm(
          studentId: studentId,
          homeworkItemId: id,
        ));
      }
    } catch (e) {
      // ignore: avoid_print
      print('[HW][confirm][ERROR] ' + e.toString());
      // 서버 반영 실패 시 로컬 낙관적 업데이트를 정합 상태로 복구한다.
      _endLocalItemEdits(studentId, <String>[id], failed: true);
      unawaited(_reloadStudent(studentId));
    } finally {
      _endLocalWrite(studentId);
    }
  }

  Future<void> confirmBatch(
    String studentId,
    Iterable<String> ids, {
    bool recordAssignmentCheck = true,
  }) async {
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    final targetIds = ids
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (targetIds.isEmpty) return;
    final byId = <String, HomeworkItem>{for (final item in list) item.id: item};
    final now = DateTime.now();
    final confirmedIds = <String>[];
    bool changed = false;
    for (final id in targetIds) {
      final item = byId[id];
      if (item == null || item.status == HomeworkStatus.completed) continue;
      item.phase = 4;
      item.confirmedAt = now;
      item.completedAt = null;
      item.runStart = null;
      item.updatedAt = now;
      changed = true;
      confirmedIds.add(id);
    }
    if (confirmedIds.isEmpty) return;
    if (changed) {
      _bump();
    }
    _beginLocalWrite(studentId);
    _beginLocalItemEdits(
      studentId,
      confirmedIds.map((id) => byId[id]!),
    );
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      // '완료 예정'(_autoCompleteOnNextWaiting) 여부를 confirm 직전에 서버
      // pending_complete에 반영 → M5 인디케이터 확인(3칸)/완료(4칸) 구분.
      final trueIds = confirmedIds
          .where((id) => _autoCompleteOnNextWaiting.contains(id))
          .toList(growable: false);
      final falseIds = confirmedIds
          .where((id) => !_autoCompleteOnNextWaiting.contains(id))
          .toList(growable: false);
      if (trueIds.isNotEmpty) await setPendingComplete(trueIds, true);
      if (falseIds.isNotEmpty) await setPendingComplete(falseIds, false);
      await Future.wait(
        confirmedIds.map(
          (id) => Supabase.instance.client.rpc('homework_confirm', params: {
            'p_item_id': id,
            'p_academy_id': academyId,
            'p_updated_by': updatedBy,
          }),
        ),
      );
      await _reconcileGroupRuntimeForItems(academyId, confirmedIds);
      _endLocalItemEdits(studentId, confirmedIds);
      if (recordAssignmentCheck) {
        for (final id in confirmedIds) {
          unawaited(
            HomeworkAssignmentStore.instance.recordAssignmentCheckForConfirm(
              studentId: studentId,
              homeworkItemId: id,
            ),
          );
        }
      }
    } catch (e) {
      // ignore: avoid_print
      print('[HW][confirmBatch][ERROR] ' + e.toString());
      _endLocalItemEdits(studentId, confirmedIds, failed: true);
      unawaited(_reloadStudent(studentId));
    } finally {
      _endLocalWrite(studentId);
    }
  }

  /// '완료'(pending complete) 의도를 서버 homework_items.pending_complete에 기록한다.
  /// M5는 확인(phase 4) 카드 중 pending_complete=true인 그룹을 인디케이터 4칸으로,
  /// 그 외(단순 확인)는 3칸으로 표시한다. value=false면 의도를 해제(확인)한다.
  Future<void> setPendingComplete(Iterable<String> itemIds, bool value) async {
    final ids = itemIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      await Supabase.instance.client.rpc(
        'homework_set_pending_complete',
        params: {
          'p_academy_id': academyId,
          'p_item_ids': ids,
          'p_value': value,
        },
      );
    } catch (e) {
      // ignore: avoid_print
      print('[HW][setPendingComplete][WARN] $e');
    }
  }

  /// 자의로 미리 해온 숙제(추가검사)의 임시 진행률을 homework_items에 기록한다.
  /// assignment를 만들지 않고, 이후 해당 과제를 정식으로 내줄 때 검사로 소비한다.
  Future<void> recordPreDoneProgress({
    required String studentId,
    required List<String> itemIds,
    required int progress,
    String? issueType,
    String? issueNote,
  }) async {
    final ids = itemIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return;
    final clamped = progress.clamp(0, 150);
    final nowUtcIso = DateTime.now().toUtc().toIso8601String();
    final nowLocal = DateTime.now();
    // 로컬 모델 선반영.
    final list = _byStudentId[studentId];
    if (list != null) {
      for (final it in list) {
        if (ids.contains(it.id)) {
          it.preDoneProgress = clamped;
          it.preDoneAt = nowLocal;
          it.preDoneIssueType = issueType;
          it.preDoneIssueNote = issueNote;
        }
      }
    }
    _bump();
    if (!_supportsPreDoneColumns) return;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      await Supabase.instance.client
          .from('homework_items')
          .update(<String, dynamic>{
            'pre_done_progress': clamped,
            'pre_done_at': nowUtcIso,
            'pre_done_issue_type': issueType,
            'pre_done_issue_note': issueNote,
          })
          .eq('academy_id', academyId)
          .inFilter('id', ids);
    } catch (e) {
      if (_isMissingPreDoneColumnError(e)) {
        _supportsPreDoneColumns = false;
        return;
      }
      // ignore: avoid_print
      print('[HW][recordPreDoneProgress][WARN] $e');
    }
  }

  /// 미리 해온 임시 진행률을 비운다(정식 검사로 소비된 뒤 호출).
  Future<void> clearPreDoneProgress(
    String studentId,
    List<String> itemIds,
  ) async {
    final ids = itemIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return;
    final list = _byStudentId[studentId];
    if (list != null) {
      for (final it in list) {
        if (ids.contains(it.id)) {
          it.preDoneProgress = null;
          it.preDoneAt = null;
          it.preDoneIssueType = null;
          it.preDoneIssueNote = null;
        }
      }
    }
    _bump();
    if (!_supportsPreDoneColumns) return;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      await Supabase.instance.client
          .from('homework_items')
          .update(<String, dynamic>{
            'pre_done_progress': null,
            'pre_done_at': null,
            'pre_done_issue_type': null,
            'pre_done_issue_note': null,
          })
          .eq('academy_id', academyId)
          .inFilter('id', ids);
    } catch (e) {
      if (_isMissingPreDoneColumnError(e)) {
        _supportsPreDoneColumns = false;
        return;
      }
      // ignore: avoid_print
      print('[HW][clearPreDoneProgress][WARN] $e');
    }
  }

  Future<void> _reconcileGroupRuntimeForItems(
    String academyId,
    Iterable<String> itemIds,
  ) async {
    final cleanedIds = itemIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (cleanedIds.isEmpty) return;
    try {
      await Supabase.instance.client.rpc(
        'homework_reconcile_group_runtime_for_items',
        params: {
          'p_academy_id': academyId,
          'p_item_ids': cleanedIds,
        },
      );
    } catch (e) {
      // Confirm already succeeded; keep UI responsive and let realtime/reload recover.
      // ignore: avoid_print
      print('[HW][runtime_reconcile][WARN] $e');
    }
  }

  Future<void> waitPhase(String studentId, String id) async {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      await Supabase.instance.client.rpc('homework_wait', params: {
        'p_item_id': id,
        'p_academy_id': academyId,
        'p_updated_by': updatedBy,
      });
      unawaited(_reloadStudent(studentId).then((_) {
        final item = getById(studentId, id);
        if (item != null) {
          _maybeAutoCompleteOnWaiting(studentId, item);
        }
      }));
    } catch (e) {
      // ignore: avoid_print
      print('[HW][wait][ERROR] ' + e.toString());
    }
  }

  Future<void> abandon(
    String studentId,
    String id,
    String reason,
  ) async {
    if (reason.trim().isEmpty) return;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      await supa.from('homework_item_phase_events').insert({
        'academy_id': academyId,
        'item_id': id,
        'phase': 4,
        'note': '포기: ${reason.trim()}',
      });
      await complete(studentId, id);
    } catch (e) {
      // ignore: avoid_print
      print('[HW][abandon][ERROR] ' + e.toString());
    }
  }

  void _maybeAutoCompleteOnWaiting(String studentId, HomeworkItem item) {
    if (item.phase == 1 /* waiting */ &&
        _autoCompleteOnNextWaiting.remove(item.id)) {
      // 확인 → 대기로 전이된 첫 타이밍에 자동 완료
      unawaited(complete(studentId, item.id));
    }
  }

  void _consumeMarkedAutoCompleteForWaitingItems(String studentId) {
    if (_autoCompleteOnNextWaiting.isEmpty) return;
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    final waitingTargets = <String>[];
    for (final item in list) {
      if (item.phase != 1) continue;
      if (item.status == HomeworkStatus.completed) continue;
      if (!_autoCompleteOnNextWaiting.contains(item.id)) continue;
      waitingTargets.add(item.id);
    }
    if (waitingTargets.isEmpty) return;
    for (final itemId in waitingTargets) {
      _autoCompleteOnNextWaiting.remove(itemId);
    }
    unawaited(completeBatch(studentId, waitingTargets));
  }

  // 제출 상태에서 더블클릭 시, 다음 '대기' 진입에 자동 완료되도록 표시
  void markAutoCompleteOnNextWaiting(String id) {
    _autoCompleteOnNextWaiting.add(id);
  }

  void clearAutoCompleteOnNextWaiting(String id) {
    _autoCompleteOnNextWaiting.remove(id);
  }

  bool isOptimisticallyCompleting(String id) {
    return _optimisticallyCompletingItemIds.contains(id);
  }

  HomeworkItem continueAdd(
    String studentId,
    String sourceId, {
    required String body,
    String? flowId,
    String? testOriginFlowId,
    String? type,
    String? page,
    int? count,
    int? timeLimitMinutes,
    String? pbPresetId,
    String? memo,
    String? content,
    int? defaultSplitParts,
  }) {
    final list = _byStudentId[studentId];
    if (list == null) {
      return add(
        studentId,
        title: '과제',
        body: body,
        flowId: flowId,
        testOriginFlowId: testOriginFlowId,
        type: type,
        page: page,
        count: count,
        timeLimitMinutes: _normalizePositiveInt(timeLimitMinutes),
        pbPresetId: pbPresetId,
        memo: memo,
        content: content ?? body,
        defaultSplitParts: defaultSplitParts ?? 1,
      );
    }
    final idx = list.indexWhere((e) => e.id == sourceId);
    if (idx == -1) {
      return add(
        studentId,
        title: '과제',
        body: body,
        flowId: flowId,
        testOriginFlowId: testOriginFlowId,
        type: type,
        page: page,
        count: count,
        timeLimitMinutes: _normalizePositiveInt(timeLimitMinutes),
        pbPresetId: pbPresetId,
        memo: memo,
        content: content ?? body,
        defaultSplitParts: defaultSplitParts ?? 1,
      );
    }
    final src = list[idx];
    final resolvedTimeLimit = _normalizePositiveInt(timeLimitMinutes) ??
        _normalizePositiveInt(src.timeLimitMinutes);
    final resolvedTestOriginFlowId = (testOriginFlowId ?? '').trim().isNotEmpty
        ? testOriginFlowId!.trim()
        : src.testOriginFlowId;
    final created = add(
      studentId,
      title: src.title,
      body: body,
      color: src.color,
      flowId: flowId ?? src.flowId,
      testOriginFlowId: resolvedTestOriginFlowId,
      type: type ?? src.type,
      page: page ?? src.page,
      count: count ?? src.count,
      timeLimitMinutes: resolvedTimeLimit,
      pbPresetId: (pbPresetId ?? '').trim().isEmpty
          ? src.pbPresetId
          : pbPresetId!.trim(),
      memo: memo ?? src.memo,
      content: content ?? src.content ?? body,
      bookId: src.bookId,
      gradeLabel: src.gradeLabel,
      sourceUnitLevel: src.sourceUnitLevel,
      sourceUnitPath: src.sourceUnitPath,
      unitMappings: src.unitMappings == null
          ? null
          : List<Map<String, dynamic>>.from(
              src.unitMappings!.map((e) => Map<String, dynamic>.from(e)),
            ),
      defaultSplitParts:
          (defaultSplitParts ?? src.defaultSplitParts).clamp(1, 4).toInt(),
    );
    // add()가 서버 upsert를 처리함
    return created;
  }

  Map<String, HomeworkAssignmentGroupMeta> _buildAssignmentGroupMetaByItem(
    String studentId,
    Iterable<HomeworkItem> items,
  ) {
    final out = <String, HomeworkAssignmentGroupMeta>{};
    for (final item in items) {
      final itemId = item.id.trim();
      if (itemId.isEmpty) continue;
      final groupId = (_groupIdByItemId[itemId] ?? '').trim();
      if (groupId.isEmpty || _isLegacyGroupId(groupId)) continue;
      final group = groupById(studentId, groupId);
      final groupTitle = (group?.title ?? '').trim();
      final fallbackTitle =
          item.title.trim().isNotEmpty ? item.title.trim() : '그룹 과제';
      out[itemId] = HomeworkAssignmentGroupMeta(
        groupId: groupId,
        groupTitleSnapshot: groupTitle.isEmpty ? fallbackTitle : groupTitle,
      );
    }
    return out;
  }

  Future<Map<String, String>> _buildLiveReleaseIdByItem({
    required String academyId,
    required Iterable<HomeworkItem> items,
  }) async {
    final presetIdByItemId = <String, String>{};
    for (final item in items) {
      final itemId = item.id.trim();
      final presetId = (item.pbPresetId ?? '').trim();
      if (itemId.isEmpty || presetId.isEmpty) continue;
      presetIdByItemId[itemId] = presetId;
    }
    if (presetIdByItemId.isEmpty) return const <String, String>{};
    try {
      final liveReleaseByPreset =
          await _problemBankService.getLatestLiveReleaseMapForPresets(
        academyId: academyId,
        presetIds: presetIdByItemId.values,
      );
      final out = <String, String>{};
      for (final entry in presetIdByItemId.entries) {
        final releaseId = (liveReleaseByPreset[entry.value]?.id ?? '').trim();
        if (releaseId.isEmpty) continue;
        out[entry.key] = releaseId;
      }
      return out;
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<void> _recordAssignmentsWithLiveRelease({
    required String studentId,
    required List<HomeworkItem> items,
    DateTime? dueDate,
    int splitParts = 1,
    Map<String, int>? splitPartsByItem,
    Map<String, HomeworkAssignmentGroupMeta>? groupMetaByItemId,
    Map<String, int>? initialProgressByItemId,
    Map<String, ({String? type, String? note})>? initialIssueByItemId,
  }) async {
    if (items.isEmpty) return;
    Map<String, String> liveReleaseIdByItem = const <String, String>{};
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      liveReleaseIdByItem = await _buildLiveReleaseIdByItem(
        academyId: academyId,
        items: items,
      );
    } catch (_) {
      liveReleaseIdByItem = const <String, String>{};
    }
    await HomeworkAssignmentStore.instance.recordAssignments(
      studentId,
      items,
      dueDate: dueDate,
      splitParts: splitParts,
      splitPartsByItem: splitPartsByItem,
      groupMetaByItemId: groupMetaByItemId,
      liveReleaseIdByItem: liveReleaseIdByItem,
      initialProgressByItemId: initialProgressByItemId,
      initialIssueByItemId: initialIssueByItemId,
    );
  }

  bool _isTestTypeLabel(String? type) => (type ?? '').trim() == '테스트';

  bool _isTestItem(HomeworkItem item) {
    return _isTestTypeLabel(item.type) ||
        (item.testOriginFlowId ?? '').trim().isNotEmpty ||
        ((item.sourceUnitLevel ?? '').trim() == 'naesin' &&
            _normalizePositiveInt(item.timeLimitMinutes) != null);
  }

  bool _isTimeoutEndedTestItem(
    HomeworkItem item, {
    DateTime? at,
  }) {
    if (!_isTestItem(item)) return false;
    final limit = _normalizePositiveInt(item.timeLimitMinutes);
    if (limit == null || limit <= 0) return false;
    final now = at ?? DateTime.now();
    final runningMs = item.runStart == null
        ? 0
        : now.difference(item.runStart!).inMilliseconds;
    final elapsedMs = item.accumulatedMs + runningMs;
    return elapsedMs >= limit * 60000;
  }

  bool isStudentInClassTime(String studentId, {DateTime? at}) {
    final now = (at ?? DateTime.now()).toLocal();
    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    final records =
        AttendanceService.instance.getAttendanceRecordsForStudent(studentId);
    for (final record in records) {
      if (!sameDay(record.classDateTime.toLocal(), now)) continue;
      final hasArrived = record.arrivalTime != null || record.isPresent;
      if (!hasArrived) continue;
      if (record.departureTime != null) continue;
      return true;
    }
    return false;
  }

  void convertAllTestCardsToPrintForDeparture(String studentId) {
    final list = _byStudentId[studentId];
    if (list == null || list.isEmpty) return;
    bool changed = false;
    final now = DateTime.now();
    for (final item in list) {
      if (item.status == HomeworkStatus.completed) continue;
      if (!_isTestItem(item)) continue;
      // 학생앱에서 응시하는 디지털 테스트는 하원 시 종이 과제로 변환하지 않는다.
      if ((item.type ?? '').trim() == '앱') continue;
      bool updated = false;
      final keepTimedOutTestAsHomework =
          item.status == HomeworkStatus.homework &&
              _isTimeoutEndedTestItem(item, at: now);
      if (keepTimedOutTestAsHomework) {
        if (item.runStart != null) {
          item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
          item.runStart = null;
          updated = true;
        }
        if (item.phase == 2) {
          item.phase = 1;
          item.waitingAt = now;
          updated = true;
        }
        if (updated) {
          item.updatedAt = now;
          changed = true;
          unawaited(_upsertItem(studentId, item));
        }
        continue;
      }
      if (item.runStart != null) {
        item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
        item.runStart = null;
        updated = true;
      }
      final restoredFlow = (item.testOriginFlowId ?? '').trim();
      if (restoredFlow.isNotEmpty &&
          (item.flowId ?? '').trim() != restoredFlow) {
        item.flowId = restoredFlow;
        updated = true;
      }
      if ((item.type ?? '').trim() != '프린트') {
        item.type = '프린트';
        updated = true;
      }
      if (item.timeLimitMinutes != null) {
        item.timeLimitMinutes = null;
        updated = true;
      }
      if ((item.testOriginFlowId ?? '').trim().isNotEmpty) {
        item.testOriginFlowId = null;
        updated = true;
      }
      if (item.phase == 2) {
        item.phase = 1;
        item.waitingAt = now;
        updated = true;
      }
      if (updated) {
        item.updatedAt = now;
        changed = true;
        unawaited(_upsertItem(studentId, item));
      }
    }
    if (changed) {
      _bump();
    }
  }

  /// 주어진 아이템들에 대해 서버 원자 RPC로 "수행중 → 대기(phase=1)" 전이를
  /// 수행한다. `homework_wait`가 `run_start` 정지·시간 축적·`waiting_at`·
  /// phase_event까지 한 번에 처리하므로, 클라이언트 OCC 경합과 상관없이
  /// 서버 상태가 먼저 일관되게 수렴된다.
  ///
  /// - 이미 phase==1이고 run_start가 없는 아이템은 스킵.
  /// - 러닝 중(run_start != null)이거나 phase != 1인 경우만 RPC 호출.
  Future<void> _applyWaitPhaseForItems(
    String studentId,
    Iterable<HomeworkItem> items,
  ) async {
    final targets = <HomeworkItem>[];
    for (final it in items) {
      if (it.status == HomeworkStatus.completed) continue;
      final needs = it.runStart != null || it.phase != 1;
      if (!needs) continue;
      targets.add(it);
    }
    if (targets.isEmpty) return;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final String? updatedBy = Supabase.instance.client.auth.currentUser?.id;
      final supa = Supabase.instance.client;
      // 러닝 상태가 하나라도 있으면 학생 단위 pause_all로 일괄 정지(빠르고 안전).
      final bool hasRunning = targets.any((e) => e.runStart != null);
      if (hasRunning) {
        try {
          await supa.rpc('homework_pause_all', params: {
            'p_student_id': studentId,
            'p_academy_id': academyId,
            'p_updated_by': updatedBy,
          });
        } catch (e) {
          // ignore: avoid_print
          print('[HW][pause_all][ERROR] ' + e.toString());
        }
      }
      for (final it in targets) {
        try {
          await supa.rpc('homework_wait', params: {
            'p_item_id': it.id,
            'p_academy_id': academyId,
            'p_updated_by': updatedBy,
          });
        } catch (e) {
          // ignore: avoid_print
          print('[HW][wait][ERROR] id=' + it.id + ' ' + e.toString());
        }
      }
    } catch (e) {
      // ignore: avoid_print
      print('[HW][applyWaitPhaseForItems][ERROR] ' + e.toString());
    }
  }

  /// `status` 컬럼만 서버에 반영한다. run_start/phase/accumulated_ms 등
  /// 타이머 관련 컬럼은 건드리지 않아, RPC와 충돌 없이 OCC UPDATE를 쓸 수 있다.
  /// 실패 시(버전 충돌 등) 학생 단위 reload로 수렴을 시도한다.
  Future<void> _updateItemStatusOnly(
    String studentId,
    String itemId,
    HomeworkStatus status, {
    int retry = 1,
  }) async {
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      HomeworkItem? it = getById(studentId, itemId);
      int attempts = 0;
      while (attempts <= retry) {
        attempts++;
        if (it == null) return;
        final rows = await supa
            .from('homework_items')
            .update({
              'status': status.index,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('id', itemId)
            .eq('academy_id', academyId)
            .eq('version', it.version)
            .select('version');
        final list = (rows as List<dynamic>).cast<Map<String, dynamic>>();
        if (list.isNotEmpty) {
          it.status = status;
          it.version = (list.first['version'] as num?)?.toInt() ?? it.version;
          return;
        }
        // 버전 충돌: 최신 행 재조회 후 재시도
        try {
          final row = await supa
              .from('homework_items')
              .select('version')
              .eq('id', itemId)
              .eq('academy_id', academyId)
              .maybeSingle();
          if (row != null) {
            final v = (row['version'] as num?)?.toInt();
            if (v != null) {
              it.version = v;
            }
          }
        } catch (_) {}
      }
      // 재시도 후에도 실패 → 리로드로 수렴
      unawaited(_reloadStudent(studentId));
    } catch (e) {
      // ignore: avoid_print
      print('[HW][status-only][ERROR] ' + e.toString());
    }
  }

  // 하원 시 미완료 과제들을 숙제로 표시
  void markIncompleteAsHomework(String studentId) {
    final list = _byStudentId[studentId];
    if (list == null) return;
    final List<HomeworkItem> toAssign = [];
    for (final e in list) {
      if (e.status != HomeworkStatus.completed) {
        if (e.status != HomeworkStatus.homework) {
          toAssign.add(e);
        }
      }
    }
    if (toAssign.isEmpty) return;
    // 낙관적 UI: 상태만 선반영(러닝/phase 컬럼은 건드리지 않음).
    for (final e in toAssign) {
      e.status = HomeworkStatus.homework;
    }
    _bump();
    // 서버 반영: pause/wait RPC 후 status-only UPDATE. 마지막에 한 번 reload.
    unawaited(() async {
      await _applyWaitPhaseForItems(studentId, toAssign);
      for (final e in toAssign) {
        await _updateItemStatusOnly(studentId, e.id, HomeworkStatus.homework);
      }
      await _reloadStudent(studentId);
    }());
    final splitPartsByItem = <String, int>{
      for (final item in toAssign)
        item.id: item.defaultSplitParts.clamp(1, 4).toInt(),
    };
    final groupMetaByItem =
        _buildAssignmentGroupMetaByItem(studentId, toAssign);
    unawaited(_recordAssignmentsWithLiveRelease(
      studentId: studentId,
      items: toAssign,
      splitPartsByItem: splitPartsByItem,
      groupMetaByItemId: groupMetaByItem,
    ));
  }

  // 선택된 과제들을 숙제로 표시
  Future<void> markItemsAsHomework(
    String studentId,
    List<String> itemIds, {
    DateTime? dueDate,
    int splitParts = 1,
    bool cloneCompletedItems = false,
  }) async {
    if (itemIds.isEmpty) return;
    final list = _byStudentId[studentId];
    if (list == null) return;
    final Set<String> idSet = itemIds.toSet();
    final Map<String, HomeworkItem> byId = <String, HomeworkItem>{
      for (final item in list) item.id: item,
    };
    final List<HomeworkItem> toAssign = [];
    final Map<String, int> splitPartsByItem = <String, int>{};
    for (final id in idSet) {
      HomeworkItem? e = byId[id];
      if (e == null) continue;
      if (e.status == HomeworkStatus.completed) {
        if (!cloneCompletedItems) continue;
        // 완료본 복제는 신규 아이템을 생성(내부에서 upsert). 이후 동일 처리.
        e = continueAdd(
          studentId,
          e.id,
          body: e.body,
          flowId: e.flowId,
          testOriginFlowId: e.testOriginFlowId,
          type: e.type,
          page: e.page,
          count: e.count,
          timeLimitMinutes: e.timeLimitMinutes,
          content: e.content,
        );
        byId[e.id] = e;
      }
      toAssign.add(e);
      final int itemSplitParts = splitParts > 1
          ? splitParts.clamp(1, 4).toInt()
          : e.defaultSplitParts.clamp(1, 4).toInt();
      splitPartsByItem[e.id] = itemSplitParts;
    }
    if (toAssign.isEmpty) return;
    // 낙관적 UI: 상태만 선반영.
    for (final e in toAssign) {
      if (e.status != HomeworkStatus.homework) {
        e.status = HomeworkStatus.homework;
      }
    }
    _bump();
    unawaited(() async {
      await _applyWaitPhaseForItems(studentId, toAssign);
      for (final e in toAssign) {
        await _updateItemStatusOnly(studentId, e.id, HomeworkStatus.homework);
      }
      await _reloadStudent(studentId);
    }());
    final groupMetaByItem =
        _buildAssignmentGroupMetaByItem(studentId, toAssign);
    // 미리 해온 진행률(추가검사)을 정식 검사로 소비하기 위한 시드 구성.
    final initialProgressByItem = <String, int>{};
    final initialIssueByItem = <String, ({String? type, String? note})>{};
    final preDoneConsumedIds = <String>[];
    for (final e in toAssign) {
      final preDone = e.preDoneProgress;
      if (preDone != null && preDone > 0) {
        initialProgressByItem[e.id] = preDone;
        initialIssueByItem[e.id] =
            (type: e.preDoneIssueType, note: e.preDoneIssueNote);
        preDoneConsumedIds.add(e.id);
      }
    }
    await _recordAssignmentsWithLiveRelease(
      studentId: studentId,
      items: toAssign,
      dueDate: dueDate,
      splitParts: splitParts,
      splitPartsByItem: splitPartsByItem,
      groupMetaByItemId: groupMetaByItem,
      initialProgressByItemId:
          initialProgressByItem.isEmpty ? null : initialProgressByItem,
      initialIssueByItemId:
          initialIssueByItem.isEmpty ? null : initialIssueByItem,
    );
    if (preDoneConsumedIds.isNotEmpty) {
      await clearPreDoneProgress(studentId, preDoneConsumedIds);
    }
  }

  // 하원 시 선택하지 않은 과제를 즉시 "대기(진행중)"로 복귀시키고
  // 홈 메뉴 숨김 기준(active assigned)에서도 해제한다.
  void restoreItemsToWaiting(
    String studentId,
    List<String> itemIds, {
    bool includeCompleted = false,
  }) {
    if (itemIds.isEmpty) return;
    final list = _byStudentId[studentId];
    if (list == null) {
      unawaited(
        HomeworkAssignmentStore.instance.clearActiveAssignmentsForItems(
          studentId,
          itemIds,
        ),
      );
      return;
    }

    final idSet = itemIds.toSet();
    if (includeCompleted) {
      for (final id in idSet) {
        _autoCompleteOnNextWaiting.remove(id);
      }
    }

    final List<HomeworkItem> targets = [];
    for (final e in list) {
      if (!idSet.contains(e.id)) continue;
      if (!includeCompleted && e.status == HomeworkStatus.completed) continue;
      targets.add(e);
    }

    if (targets.isNotEmpty) {
      // 낙관적 UI: status만 선반영. 타이머 컬럼은 RPC로 서버가 권위 처리.
      for (final e in targets) {
        if (e.status != HomeworkStatus.inProgress) {
          e.status = HomeworkStatus.inProgress;
        }
      }
      _bump();
      unawaited(() async {
        try {
          final String academyId =
              (await TenantService.instance.getActiveAcademyId()) ??
                  await TenantService.instance.ensureActiveAcademy();
          final String? updatedBy =
              Supabase.instance.client.auth.currentUser?.id;
          final supa = Supabase.instance.client;
          // 러닝 중이면 먼저 학생 단위 pause_all로 정지(축적/이벤트 기록 포함).
          final bool hasRunning = targets.any((e) => e.runStart != null);
          if (hasRunning) {
            try {
              await supa.rpc('homework_pause_all', params: {
                'p_student_id': studentId,
                'p_academy_id': academyId,
                'p_updated_by': updatedBy,
              });
            } catch (e) {
              // ignore: avoid_print
              print('[HW][restore][pause_all][ERROR] ' + e.toString());
            }
          }
          for (final it in targets) {
            try {
              if (it.status == HomeworkStatus.completed ||
                  it.completedAt != null) {
                // 완료 행은 homework_wait이 배제하므로 reopen RPC 사용.
                await supa.rpc('homework_reopen_completed_to_waiting', params: {
                  'p_item_id': it.id,
                  'p_academy_id': academyId,
                  'p_updated_by': updatedBy,
                });
              } else {
                await supa.rpc('homework_wait', params: {
                  'p_item_id': it.id,
                  'p_academy_id': academyId,
                  'p_updated_by': updatedBy,
                });
              }
            } catch (e) {
              // ignore: avoid_print
              print('[HW][restore][wait][ERROR] id=' +
                  it.id +
                  ' ' +
                  e.toString());
            }
            // status는 RPC가 바꾸지 않으므로(= 0/inProgress 유지 또는 reopen이 0으로 복원),
            // 완료였던 행이 아닌 경우에만 status-only 보정은 생략한다(이미 inProgress).
          }
          await _reloadStudent(studentId);
        } catch (e) {
          // ignore: avoid_print
          print('[HW][restoreItemsToWaiting][ERROR] ' + e.toString());
        }
      }());
    }

    unawaited(
      HomeworkAssignmentStore.instance.clearActiveAssignmentsForItems(
        studentId,
        itemIds,
      ),
    );
  }

  List<String> _stringListFromDynamic(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    }
    return const <String>[];
  }

  Future<bool> _hasActiveAssignmentForAny(
    String studentId,
    Iterable<String> itemIds,
  ) async {
    final idSet =
        itemIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    if (idSet.isEmpty) return false;
    return HomeworkAssignmentStore.instance.hasActiveAssignmentForAnyItems(
      studentId,
      idSet,
    );
  }

  Future<void> _applyGroupCycleDistributionByCount({
    required String studentId,
    required List<String> childIds,
    required Map<String, int> cycleBaseById,
    required Map<String, int> weightById,
    required int cycleDeltaMs,
  }) async {
    if (cycleDeltaMs <= 0 || childIds.isEmpty) return;
    final rows = <HomeworkItem>[];
    for (final id in childIds) {
      final item = getById(studentId, id);
      if (item == null || item.status == HomeworkStatus.completed) continue;
      rows.add(item);
    }
    if (rows.isEmpty) return;

    final weights = <String, int>{};
    int totalWeight = 0;
    for (final item in rows) {
      final fallbackWeight =
          (item.count != null && item.count! > 0) ? item.count! : 1;
      final weight = (weightById[item.id] ?? fallbackWeight);
      final safeWeight = weight > 0 ? weight : 1;
      weights[item.id] = safeWeight;
      totalWeight += safeWeight;
    }
    if (totalWeight <= 0) return;

    final allocated = <String, int>{};
    int allocatedSum = 0;
    for (final item in rows) {
      final w = weights[item.id] ?? 1;
      final ms = (cycleDeltaMs * w) ~/ totalWeight;
      allocated[item.id] = ms;
      allocatedSum += ms;
    }
    int remainder = cycleDeltaMs - allocatedSum;
    if (remainder > 0) {
      final ordered = rows.toList(growable: false)
        ..sort((a, b) {
          final byWeight = (weights[b.id] ?? 1).compareTo(weights[a.id] ?? 1);
          if (byWeight != 0) return byWeight;
          return a.id.compareTo(b.id);
        });
      int idx = 0;
      while (remainder > 0 && ordered.isNotEmpty) {
        final item = ordered[idx % ordered.length];
        allocated[item.id] = (allocated[item.id] ?? 0) + 1;
        remainder -= 1;
        idx += 1;
      }
    }

    final now = DateTime.now();
    bool changed = false;
    for (final item in rows) {
      final base = cycleBaseById[item.id] ?? item.cycleBaseAccumulatedMs;
      final targetAccumulated = base + (allocated[item.id] ?? 0);
      if (item.accumulatedMs == targetAccumulated) continue;
      item.accumulatedMs = targetAccumulated;
      item.updatedAt = now;
      changed = true;
    }
    if (!changed) return;
    _bump();
    for (final item in rows) {
      await _upsertItem(studentId, item);
    }
  }

  Future<int> bulkTransitionGroup(String studentId, String groupId,
      {int? fromPhase}) async {
    final cleanedGroupId = groupId.trim();
    if (cleanedGroupId.isEmpty) return 0;
    final normalizedFromPhase = fromPhase;
    final groupChildren = itemsInGroup(
      studentId,
      cleanedGroupId,
      includeCompleted: true,
    )
        .where((e) => e.status != HomeworkStatus.completed)
        .toList(growable: false);
    final bool hasWaitingTestChild = groupChildren.any(
      (child) => _isTestItem(child) && child.phase == 1,
    );
    final bool hasRunningChild = groupChildren.any((child) => child.phase == 2);
    final bool hasSubmittedOrConfirmedChild = groupChildren.any(
      (child) => child.phase == 3 || child.phase == 4,
    );
    final bool canStartWaiting = normalizedFromPhase == 1 ||
        (normalizedFromPhase == null &&
            hasWaitingTestChild &&
            !hasRunningChild &&
            !hasSubmittedOrConfirmedChild);
    if (canStartWaiting &&
        hasWaitingTestChild &&
        !isStudentInClassTime(studentId)) {
      return 0;
    }
    final now = DateTime.now();
    final beforeChildren = (normalizedFromPhase == 4)
        ? itemsInGroup(studentId, cleanedGroupId, includeCompleted: true)
            .where((e) => e.status != HomeworkStatus.completed)
            .toList(growable: false)
        : const <HomeworkItem>[];
    final beforeIds = <String>[
      for (final child in beforeChildren) child.id,
    ];
    final beforeCycleBaseById = <String, int>{
      for (final child in beforeChildren)
        child.id: (child.cycleBaseAccumulatedMs <= 0 &&
                child.phase == 1 &&
                child.accumulatedMs > 0)
            ? child.accumulatedMs
            : child.cycleBaseAccumulatedMs,
    };
    final beforeWeightById = <String, int>{
      for (final child in beforeChildren)
        child.id: (child.count != null && child.count! > 0) ? child.count! : 1,
    };
    final optimisticallyHiddenIds = normalizedFromPhase == 4
        ? beforeChildren
            .where(
              (child) => _autoCompleteOnNextWaiting.contains(child.id),
            )
            .map((child) => child.id)
            .toSet()
        : const <String>{};
    if (optimisticallyHiddenIds.isNotEmpty) {
      _optimisticallyCompletingItemIds.addAll(optimisticallyHiddenIds);
      _bump();
    }
    int groupCycleDeltaMs = 0;
    for (final child in beforeChildren) {
      final childRunningMs = child.runStart != null
          ? now.difference(child.runStart!).inMilliseconds
          : 0;
      final childCurrent = child.accumulatedMs + childRunningMs;
      final base = beforeCycleBaseById[child.id] ?? 0;
      final delta = childCurrent - base;
      if (delta > groupCycleDeltaMs) {
        groupCycleDeltaMs = delta;
      }
    }
    final undo = _snapshotGroupTransition(studentId);
    _applyOptimisticGroupTransition(
      studentId: studentId,
      groupId: cleanedGroupId,
      fromPhase: normalizedFromPhase,
    );
    var committed = false;
    _beginLocalWrite(studentId);
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      dynamic raw = 0;
      try {
        raw = await Supabase.instance.client.rpc(
          'homework_group_bulk_transition_delta',
          params: {
            'p_group_id': cleanedGroupId,
            'p_academy_id': academyId,
            'p_from_phase': normalizedFromPhase,
          },
        );
        final applied = _applyGroupTransitionDelta(studentId, raw);
        if (!applied) _restoreGroupTransitionSnapshot(undo);
      } catch (e) {
        if (!_isMissingTransitionDeltaFunction(e)) rethrow;
        _restoreGroupTransitionSnapshot(undo);
        raw = await Supabase.instance.client.rpc(
        'homework_group_bulk_transition',
        params: {
          'p_group_id': cleanedGroupId,
          'p_academy_id': academyId,
          'p_from_phase': normalizedFromPhase,
        },
      );
      await _reloadStudent(studentId);
      }
      committed = true;
      if (normalizedFromPhase == 4) {
        // 서버가 pending_complete 항목을 바로 완료했으면 메모리 예약·낙관적
        // 숨김도 소진한다. 이후 같은 ID가 다시 대기 전환될 때 오발화하지 않는다.
        for (final itemId in beforeIds) {
          final item = getById(studentId, itemId);
          if (item?.status == HomeworkStatus.completed ||
              item?.completedAt != null) {
            _autoCompleteOnNextWaiting.remove(itemId);
            _optimisticallyCompletingItemIds.remove(itemId);
          }
        }
      }
      if (normalizedFromPhase == 4 &&
          groupCycleDeltaMs > 0 &&
          beforeIds.isNotEmpty) {
        await _applyGroupCycleDistributionByCount(
          studentId: studentId,
          childIds: beforeIds,
          cycleBaseById: beforeCycleBaseById,
          weightById: beforeWeightById,
          cycleDeltaMs: groupCycleDeltaMs,
        );
      }
      if (normalizedFromPhase == 4 || normalizedFromPhase == null) {
        final afterChildren = itemsInGroup(
          studentId,
          cleanedGroupId,
          includeCompleted: true,
        );
        for (final child in afterChildren) {
          _maybeAutoCompleteOnWaiting(studentId, child);
        }
      }
      final transitionCount = raw is Map
          ? _parseInt(Map<String, dynamic>.from(raw)['transitioned'])
          : _parseInt(raw);
      if (transitionCount <= 0 && optimisticallyHiddenIds.isNotEmpty) {
        _optimisticallyCompletingItemIds.removeAll(optimisticallyHiddenIds);
        _bump();
      }
      return transitionCount;
    } catch (_) {
      if (!committed) _restoreGroupTransitionSnapshot(undo);
      if (optimisticallyHiddenIds.isNotEmpty) {
        _optimisticallyCompletingItemIds.removeAll(optimisticallyHiddenIds);
        _bump();
      }
      return 0;
    } finally {
      _endLocalWrite(studentId);
    }
  }

  bool _isMissingTransitionDeltaFunction(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('homework_group_bulk_transition_delta') &&
        (message.contains('does not exist') ||
            message.contains('could not find') ||
            message.contains('pgrst202') ||
            message.contains('42883'));
  }

  _GroupTransitionSnapshot _snapshotGroupTransition(String studentId) {
    final items = <String, _ItemTransitionSnapshot>{};
    for (final item in _byStudentId[studentId] ?? const <HomeworkItem>[]) {
      items[item.id] = _ItemTransitionSnapshot.from(item);
    }
    final groups = <String, _GroupTransitionSnapshotFields>{};
    for (final group in _groupsByStudentId[studentId] ?? const <HomeworkGroup>[]) {
      groups[group.id] = _GroupTransitionSnapshotFields.from(group);
    }
    return _GroupTransitionSnapshot(items: items, groups: groups);
  }

  void _restoreGroupTransitionSnapshot(_GroupTransitionSnapshot snapshot) {
    for (final entry in snapshot.items.entries) {
      final copies = _homeworkCopies(entry.key);
      if (copies.isEmpty) continue;
      for (final item in copies) {
        entry.value.apply(item);
      }
    }
    for (final entry in snapshot.groups.entries) {
      for (final groups in _groupsByStudentId.values) {
        for (final group in groups) {
          if (group.id == entry.key) entry.value.apply(group);
        }
      }
    }
    _bump();
  }

  HomeworkItem? _findMutableHomeworkItem(String itemId) {
    final copies = _homeworkCopies(itemId);
    if (copies.isEmpty) return null;
    return copies.first;
  }

  List<HomeworkItem> _homeworkCopies(String itemId) {
    final copies = <HomeworkItem>[];
    for (final list in _byStudentId.values) {
      for (final item in list) {
        if (item.id == itemId) copies.add(item);
      }
    }
    for (final list in _historyByStudentId.values) {
      for (final item in list) {
        if (item.id == itemId && !copies.contains(item)) copies.add(item);
      }
    }
    return copies;
  }

  void _applyOptimisticGroupTransition({
    required String studentId,
    required String groupId,
    required int? fromPhase,
  }) {
    if (fromPhase != 1 &&
        fromPhase != 2 &&
        fromPhase != 4 &&
        fromPhase != 99) {
      return;
    }
    final now = DateTime.now();
    final list = _byStudentId[studentId] ?? const <HomeworkItem>[];
    final inGroup = <String>{
      for (final link in groupLinks(groupId)) link.homeworkItemId,
    };
    var submittedWaitingOrRunning = false;
    if (fromPhase == 1) {
      final pausedGroupIds = <String>{};
      for (final item in list) {
        if (item.status == HomeworkStatus.completed) continue;
        if (inGroup.contains(item.id) || item.runStart == null) continue;
        item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
        item.runStart = null;
        item.phase = 1;
        item.waitingAt = now;
        final pausedGroupId = _groupIdByItemId[item.id];
        if (pausedGroupId != null && pausedGroupId.isNotEmpty) {
          pausedGroupIds.add(pausedGroupId);
        }
      }
      for (final pausedGroupId in pausedGroupIds) {
        final paused = groupById(studentId, pausedGroupId);
        if (paused == null || paused.id == groupId) continue;
        paused.runtimePhase = 1;
        paused.runtimeRunStart = null;
        paused.runtimeUpdatedAt = now;
      }
      for (final item in list) {
        if (!inGroup.contains(item.id) || item.phase != 1) continue;
        if (item.status == HomeworkStatus.completed) continue;
        item.phase = 2;
        item.runStart ??= now;
        item.firstStartedAt ??= now;
      }
    } else if (fromPhase == 2) {
      for (final item in list) {
        if (!inGroup.contains(item.id) || item.phase != 2) continue;
        if (item.status == HomeworkStatus.completed) continue;
        if (item.runStart != null) {
          item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
          item.runStart = null;
        }
        item.phase = 3;
        item.submittedAt = now;
      }
    } else if (fromPhase == 99) {
      for (final item in list) {
        if (!inGroup.contains(item.id)) continue;
        if (item.status == HomeworkStatus.completed ||
            item.completedAt != null) {
          continue;
        }
        if (item.phase != 1 && item.phase != 2) continue;
        if (item.runStart != null) {
          item.accumulatedMs += now.difference(item.runStart!).inMilliseconds;
          item.runStart = null;
        }
        _autoCompleteOnNextWaiting.remove(item.id);
        item.phase = 3;
        item.submittedAt = now;
        item.updatedAt = now;
        submittedWaitingOrRunning = true;
      }
    } else {
      for (final item in list) {
        if (!inGroup.contains(item.id) || item.phase != 4) continue;
        if (item.status == HomeworkStatus.completed) continue;
        if (_autoCompleteOnNextWaiting.contains(item.id)) {
          item.status = HomeworkStatus.completed;
          item.phase = 0;
          item.completedAt ??= now;
          item.runStart = null;
          continue;
        }
        item.phase = 1;
        item.runStart = null;
        item.waitingAt = now;
      }
    }
    final group = groupById(studentId, groupId);
    if (group != null &&
        (fromPhase != 99 || submittedWaitingOrRunning)) {
      if (fromPhase == 1) {
        group.cycleStartedAt ??= now;
        group.runtimePhase = 2;
        group.runtimeRunStart ??= now;
      } else if (fromPhase == 2 || fromPhase == 99) {
        group.runtimePhase = 3;
        group.runtimeRunStart = null;
      } else {
        group.cycleStartedAt = null;
        group.runtimePhase = 1;
        group.runtimeRunStart = null;
      }
      group.runtimeUpdatedAt = now;
    }
    final history = _historyByStudentId[studentId];
    if (history != null) {
      final liveById = {for (final item in list) item.id: item};
      for (final copy in history) {
        final live = liveById[copy.id];
        if (live == null || identical(live, copy)) continue;
        copy.status = live.status;
        copy.phase = live.phase;
        copy.accumulatedMs = live.accumulatedMs;
        copy.cycleBaseAccumulatedMs = live.cycleBaseAccumulatedMs;
        copy.runStart = live.runStart;
        copy.completedAt = live.completedAt;
        copy.firstStartedAt = live.firstStartedAt;
        copy.submittedAt = live.submittedAt;
        copy.confirmedAt = live.confirmedAt;
        copy.waitingAt = live.waitingAt;
        copy.updatedAt = live.updatedAt;
        copy.version = live.version;
      }
    }
    _bump();
  }

  bool _applyGroupTransitionDelta(String studentId, dynamic raw) {
    if (raw is! Map) {
      _bump();
      return false;
    }
    final payload = Map<String, dynamic>.from(raw);
    final items = payload['items'];
    if (items is! List || items.isEmpty) {
      if (_parseInt(payload['transitioned']) <= 0) return false;
    }
    if (items is List) {
      for (final row in items) {
        if (row is! Map) continue;
        final map = Map<String, dynamic>.from(row);
        final itemId = '${map['id'] ?? ''}'.trim();
        if (itemId.isEmpty || _findMutableHomeworkItem(itemId) == null) {
          continue;
        }
        final status = HomeworkStatus.values[
            (_parseInt(map['status'])).clamp(0, HomeworkStatus.values.length - 1)];
        final phase = (_parseInt(map['phase'], fallback: 1)).clamp(0, 4);
        final accumulatedMs = _parseInt(map['accumulated_ms']);
        final cycleBase = _parseInt(map['cycle_base_accumulated_ms']);
        final runStart = _parseTsOpt(map['run_start']);
        final completedAt = _parseTsOpt(map['completed_at']);
        final firstStartedAt = _parseTsOpt(map['first_started_at']);
        final submittedAt = _parseTsOpt(map['submitted_at']);
        final confirmedAt = _parseTsOpt(map['confirmed_at']);
        final waitingAt = _parseTsOpt(map['waiting_at']);
        final updatedAt = _parseTsOpt(map['updated_at']);
        final version = _parseInt(map['version']);
        for (final item in _homeworkCopies(itemId)) {
          item.status = status;
          item.phase = phase;
          item.accumulatedMs = accumulatedMs;
          item.cycleBaseAccumulatedMs = cycleBase;
          item.runStart = runStart;
          item.completedAt = completedAt;
          item.firstStartedAt = firstStartedAt;
          item.submittedAt = submittedAt;
          item.confirmedAt = confirmedAt;
          item.waitingAt = waitingAt;
          item.updatedAt = updatedAt;
          if (version > 0) item.version = version;
        }
      }
    }
    final groups = payload['groups'];
    if (groups is List) {
      for (final row in groups) {
        if (row is! Map) continue;
        final map = Map<String, dynamic>.from(row);
        final group = groupById(studentId, '${map['id'] ?? ''}'.trim());
        if (group == null) continue;
        final status = '${map['status'] ?? ''}'.trim();
        if (status.isNotEmpty) group.status = status;
        group.cycleStartedAt = _parseTsOpt(map['cycle_started_at']);
        group.updatedAt = _parseTsOpt(map['updated_at']);
        group.version = _parseInt(map['version'], fallback: group.version);
      }
    }
    final runtimes = payload['runtimes'];
    if (runtimes is List) {
      for (final row in runtimes) {
        if (row is! Map) continue;
        final map = Map<String, dynamic>.from(row);
        final group = groupById(studentId, '${map['group_id'] ?? ''}'.trim());
        if (group == null) continue;
        group.runtimePhase =
            (_parseInt(map['phase'], fallback: 0)).clamp(0, 4);
        group.runtimeAccumulatedMs = _parseInt(map['accumulated_ms']);
        group.runtimeRunStart = _parseTsOpt(map['run_start']);
        group.runtimeFirstStartedAt = _parseTsOpt(map['first_started_at']);
        group.runtimeCheckCount = _parseInt(map['check_count']);
        group.runtimeUpdatedAt = _parseTsOpt(map['updated_at']);
      }
    }
    _bump();
    return true;
  }

  Future<bool> moveWaitingItemToGroup({
    required String studentId,
    required String itemId,
    required String targetGroupId,
    String? targetBeforeItemId,
  }) async {
    final cleanedItemId = itemId.trim();
    final cleanedTargetGroupId = targetGroupId.trim();
    final cleanedBeforeId = (targetBeforeItemId ?? '').trim();
    if (cleanedItemId.isEmpty || cleanedTargetGroupId.isEmpty) return false;

    final sourceItem = getById(studentId, cleanedItemId);
    if (sourceItem == null) return false;
    if (sourceItem.status == HomeworkStatus.completed ||
        sourceItem.phase != 1) {
      throw StateError('MOVE_ONLY_WAITING_PHASE');
    }
    if (await _hasActiveAssignmentForAny(studentId, [cleanedItemId])) {
      throw StateError('ASSIGNMENT_EXISTS_FOR_MOVE_ITEM');
    }

    final sourceGroupId = (_groupIdByItemId[cleanedItemId] ?? '').trim();
    if (sourceGroupId.isEmpty) {
      throw StateError('MOVE_SOURCE_GROUP_NOT_FOUND');
    }
    if (sourceGroupId == cleanedTargetGroupId &&
        cleanedBeforeId.isNotEmpty &&
        cleanedBeforeId == cleanedItemId) {
      return true;
    }
    if (sourceGroupId != cleanedTargetGroupId &&
        !_groupAllowsLearningTrack(
          studentId: studentId,
          groupId: cleanedTargetGroupId,
          learningTrackCode: sourceItem.learningTrackCode,
        )) {
      throw StateError('MIXED_LEARNING_TRACK_GROUP');
    }

    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final raw = await Supabase.instance.client.rpc(
        'homework_group_move_waiting',
        params: {
          'p_item_id': cleanedItemId,
          'p_target_group_id': cleanedTargetGroupId,
          'p_target_before_item_id':
              cleanedBeforeId.isEmpty ? null : cleanedBeforeId,
          'p_academy_id': academyId,
        },
      );
      await _reloadStudent(studentId);
      final result = (raw is Map<String, dynamic>) ? raw : <String, dynamic>{};
      final moved = result['moved'];
      return moved is bool ? moved : true;
    } catch (e) {
      throw StateError(e.toString());
    }
  }

  Future<List<String>> splitWaitingItemInGroup({
    required String studentId,
    required String groupId,
    required String sourceItemId,
    required List<HomeworkSplitPartInput> parts,
  }) async {
    final cleanedGroupId = groupId.trim();
    final cleanedSourceId = sourceItemId.trim();
    if (cleanedGroupId.isEmpty || cleanedSourceId.isEmpty || parts.isEmpty) {
      return const <String>[];
    }
    final sourceItem = getById(studentId, cleanedSourceId);
    final sourceTrackCode =
        _normalizeLearningTrackCode(sourceItem?.learningTrackCode);
    if (await _hasActiveAssignmentForAny(studentId, [cleanedSourceId])) {
      throw StateError('ASSIGNMENT_EXISTS_FOR_SPLIT_ITEM');
    }
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final payload = parts
          .map((part) => part.toJson())
          .where((part) => (part['page'] as String? ?? '').trim().isNotEmpty)
          .toList(growable: false);
      if (payload.isEmpty) return const <String>[];
      final raw = await Supabase.instance.client.rpc(
        'homework_group_split_waiting',
        params: {
          'p_group_id': cleanedGroupId,
          'p_source_item_id': cleanedSourceId,
          'p_parts': payload,
          'p_academy_id': academyId,
        },
      );
      final result = (raw is Map<String, dynamic>) ? raw : <String, dynamic>{};
      final createdIds = _stringListFromDynamic(result['created_item_ids']);
      await _reloadStudent(studentId);
      for (int i = 0; i < createdIds.length && i < payload.length; i++) {
        final memo = (payload[i]['memo'] as String?)?.trim() ?? '';
        final item = getById(studentId, createdIds[i]);
        if (item == null) continue;
        var shouldUpsert = false;
        if ((item.learningTrackCode).trim() != sourceTrackCode) {
          item.learningTrackCode = sourceTrackCode;
          item.assignmentCode = _ensureAssignmentCodeForTrack(
              item.assignmentCode, sourceTrackCode);
          shouldUpsert = true;
        }
        if (memo.isNotEmpty && (item.memo ?? '').trim() != memo) {
          item.memo = memo;
          shouldUpsert = true;
        }
        if (!shouldUpsert) continue;
        item.updatedAt = DateTime.now();
        await _upsertItem(studentId, item);
      }
      for (final id in createdIds) {
        final item = getById(studentId, id);
        if (item == null) continue;
        await _syncPageMappings(
          academyId: academyId,
          studentId: studentId,
          item: item,
        );
      }
      await _normalizeActiveOrderIndices(studentId);
      return createdIds;
    } catch (e) {
      throw StateError(e.toString());
    }
  }

  Future<String?> mergeWaitingItemsInGroup({
    required String studentId,
    required String groupId,
    required List<String> itemIds,
    required String mergedTitle,
    required String mergedPage,
    int? mergedCount,
    String? mergedType,
    String? mergedMemo,
    String? mergedContent,
  }) async {
    final cleanedGroupId = groupId.trim();
    final cleanedIds = itemIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (cleanedGroupId.isEmpty || cleanedIds.length < 2) return null;
    final mergeTracks = <String>{};
    for (final id in cleanedIds) {
      final item = getById(studentId, id);
      if (item != null) {
        mergeTracks.add(_normalizeLearningTrackCode(item.learningTrackCode));
      }
    }
    if (mergeTracks.length > 1) {
      throw StateError('MIXED_LEARNING_TRACK_GROUP');
    }
    final mergeTrackCode = mergeTracks.isEmpty
        ? _normalizeLearningTrackCode(_groupLearningTrackCode(
            studentId,
            cleanedGroupId,
          ))
        : mergeTracks.first;
    if (await _hasActiveAssignmentForAny(studentId, cleanedIds)) {
      throw StateError('ASSIGNMENT_EXISTS_FOR_MERGE_ITEMS');
    }
    try {
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final mergedPayload = <String, dynamic>{
        'title': mergedTitle.trim(),
        'page': mergedPage.trim(),
        if (mergedCount != null) 'count': mergedCount,
        if (mergedType != null && mergedType.trim().isNotEmpty)
          'type': mergedType.trim(),
        if (mergedMemo != null && mergedMemo.trim().isNotEmpty)
          'memo': mergedMemo.trim(),
        if (mergedContent != null && mergedContent.trim().isNotEmpty)
          'content': mergedContent.trim(),
      };
      final raw = await Supabase.instance.client.rpc(
        'homework_group_merge_waiting',
        params: {
          'p_group_id': cleanedGroupId,
          'p_item_ids': cleanedIds,
          'p_merged_payload': mergedPayload,
          'p_academy_id': academyId,
        },
      );
      final result = (raw is Map<String, dynamic>) ? raw : <String, dynamic>{};
      final mergedId = (result['merged_item_id'] as String?)?.trim();
      await _reloadStudent(studentId);
      final normalizedMergedMemo = (mergedMemo ?? '').trim();
      if (mergedId != null && mergedId.isNotEmpty) {
        final mergedItem = getById(studentId, mergedId);
        if (mergedItem != null) {
          var shouldUpsert = false;
          if (mergedItem.learningTrackCode.trim() != mergeTrackCode) {
            mergedItem.learningTrackCode = mergeTrackCode;
            mergedItem.assignmentCode = _ensureAssignmentCodeForTrack(
              mergedItem.assignmentCode,
              mergeTrackCode,
            );
            shouldUpsert = true;
          }
          if (normalizedMergedMemo.isNotEmpty &&
              (mergedItem.memo ?? '').trim() != normalizedMergedMemo) {
            mergedItem.memo = normalizedMergedMemo;
            shouldUpsert = true;
          }
          if (shouldUpsert) {
            mergedItem.updatedAt = DateTime.now();
            await _upsertItem(studentId, mergedItem);
          }
          await _syncPageMappings(
            academyId: academyId,
            studentId: studentId,
            item: mergedItem,
          );
        }
      }
      await _normalizeActiveOrderIndices(studentId);
      return (mergedId == null || mergedId.isEmpty) ? null : mergedId;
    } catch (e) {
      throw StateError(e.toString());
    }
  }

  Future<String?> addWaitingItemToGroup({
    required String studentId,
    required String groupId,
    required String title,
    String? assignmentCode,
    String? learningTrackCode,
    String? body,
    String? page,
    int? count,
    int? timeLimitMinutes,
    int? recommendedMinutes,
    int? recommendedMinutesAuto,
    String? testOriginFlowId,
    String? pbPresetId,
    String? type,
    String? memo,
    String? content,
    String? bookId,
    String? gradeLabel,
    String? sourceUnitLevel,
    String? sourceUnitPath,
    List<Map<String, dynamic>>? unitMappings,
    String? templateItemId,
    String? flowId,
    Color? color,
    int? defaultSplitParts,
    int? itemOrderIndexOverride,
    bool deferReload = false,
    bool deferBump = false,
    bool localOnly = false,
    Future<void>? persistenceBarrier,
  }) async {
    final cleanedGroupId = groupId.trim();
    if (cleanedGroupId.isEmpty) return null;

    HomeworkItem? template;
    final cleanedTemplateId = (templateItemId ?? '').trim();
    if (cleanedTemplateId.isNotEmpty) {
      template = getById(studentId, cleanedTemplateId);
    }
    template ??= () {
      final children =
          itemsInGroup(studentId, cleanedGroupId, includeCompleted: true);
      return children.isEmpty ? null : children.first;
    }();

    final group = groupById(studentId, cleanedGroupId);
    final now = DateTime.now();
    final resolvedTitle = title.trim().isNotEmpty
        ? title.trim()
        : ((template?.title ?? '').trim().isNotEmpty
            ? template!.title.trim()
            : '과제');
    final resolvedBody = (body ?? '').trim().isNotEmpty
        ? body!.trim()
        : ((template?.body ?? '').trim().isNotEmpty
            ? template!.body.trim()
            : resolvedTitle);
    final resolvedPage = (page ?? '').trim();
    final resolvedType = (type ?? '').trim();
    final resolvedMemo = (memo ?? '').trim();
    final resolvedContent = (content ?? '').trim();
    final resolvedBookId = (bookId ?? '').trim();
    final resolvedGradeLabel = (gradeLabel ?? '').trim();
    final resolvedSourceUnitLevel = (sourceUnitLevel ?? '').trim();
    final resolvedSourceUnitPath = (sourceUnitPath ?? '').trim();
    final resolvedUnitMappings = unitMappings == null
        ? null
        : List<Map<String, dynamic>>.from(
            unitMappings.map((e) => Map<String, dynamic>.from(e)),
          );
    final templateUnitMappings = template?.unitMappings;
    final resolvedFlowId = (flowId ?? '').trim();
    final int? resolvedCount = (count != null && count > 0) ? count : null;
    final int? resolvedTimeLimit = _normalizePositiveInt(timeLimitMinutes) ??
        _normalizePositiveInt(template?.timeLimitMinutes);
    final int? resolvedRecommended = _normalizePositiveInt(recommendedMinutes);
    final int? resolvedRecommendedAuto =
        _normalizePositiveInt(recommendedMinutesAuto);
    final String? resolvedTestOriginFlowId =
        (testOriginFlowId ?? '').trim().isNotEmpty
            ? testOriginFlowId!.trim()
            : ((template?.testOriginFlowId ?? '').trim().isNotEmpty
                ? template!.testOriginFlowId!.trim()
                : null);
    final String? resolvedPbPresetId = (pbPresetId ?? '').trim().isNotEmpty
        ? pbPresetId!.trim()
        : ((template?.pbPresetId ?? '').trim().isNotEmpty
            ? template!.pbPresetId!.trim()
            : null);
    final resolvedColor = color ?? template?.color ?? const Color(0xFF1976D2);
    final resolvedCourseLabel =
        resolvedGradeLabel.isEmpty ? template?.gradeLabel : resolvedGradeLabel;
    final resolvedLearningTrackCode = _inferLearningTrackCode(
      studentId: studentId,
      explicitCode: learningTrackCode ?? template?.learningTrackCode,
      courseLabel: resolvedCourseLabel,
      referenceDate: now,
    );
    await ensureHistoryItems(
      studentId,
      groupLinks(cleanedGroupId).map((link) => link.homeworkItemId),
    );
    if (!_groupAllowsLearningTrack(
      studentId: studentId,
      groupId: cleanedGroupId,
      learningTrackCode: resolvedLearningTrackCode,
    )) {
      debugPrint(
        '[HW][groups][learningTrack] mixed track blocked group=$cleanedGroupId',
      );
      return null;
    }
    if (group != null) {
      group.learningTrackCode = resolvedLearningTrackCode;
    }
    // 그룹에 이미 있는 하위과제의 코드를 재사용해 그룹당 1코드로 맞춘다.
    final inheritedGroupCode = () {
      for (final existing in itemsInGroup(
        studentId,
        cleanedGroupId,
        includeCompleted: true,
      )) {
        final code = _normalizeAssignmentCode(existing.assignmentCode);
        if (code != null &&
            HomeworkLearningTrack.assignmentCodeMatchesTrack(
              code,
              resolvedLearningTrackCode,
            )) {
          return code;
        }
      }
      return null;
    }();
    final resolvedAssignmentCode = _ensureAssignmentCodeForTrack(
      assignmentCode ?? inheritedGroupCode,
      resolvedLearningTrackCode,
    );
    final resolvedSplitParts =
        (defaultSplitParts ?? template?.defaultSplitParts ?? 1)
            .clamp(1, 4)
            .toInt();

    final item = HomeworkItem(
      id: const Uuid().v4(),
      assignmentCode: resolvedAssignmentCode,
      learningTrackCode: resolvedLearningTrackCode,
      title: resolvedTitle,
      body: resolvedBody,
      color: resolvedColor,
      flowId: resolvedFlowId.isNotEmpty
          ? resolvedFlowId
          : (template?.flowId ?? group?.flowId),
      testOriginFlowId: resolvedTestOriginFlowId,
      type: resolvedType.isEmpty ? template?.type : resolvedType,
      page: resolvedPage.isEmpty ? template?.page : resolvedPage,
      count: resolvedCount,
      timeLimitMinutes: resolvedTimeLimit,
      recommendedMinutes: resolvedRecommended,
      recommendedMinutesAuto: resolvedRecommendedAuto,
      pbPresetId: resolvedPbPresetId,
      memo: resolvedMemo.isEmpty ? template?.memo : resolvedMemo,
      content: resolvedContent.isEmpty ? template?.content : resolvedContent,
      bookId: resolvedBookId.isEmpty ? template?.bookId : resolvedBookId,
      gradeLabel: resolvedGradeLabel.isEmpty
          ? template?.gradeLabel
          : resolvedGradeLabel,
      sourceUnitLevel: resolvedSourceUnitLevel.isEmpty
          ? template?.sourceUnitLevel
          : resolvedSourceUnitLevel,
      sourceUnitPath: resolvedSourceUnitPath.isEmpty
          ? template?.sourceUnitPath
          : resolvedSourceUnitPath,
      unitMappings: resolvedUnitMappings ??
          (templateUnitMappings == null
              ? null
              : List<Map<String, dynamic>>.from(
                  templateUnitMappings.map((e) => Map<String, dynamic>.from(e)),
                )),
      defaultSplitParts: resolvedSplitParts,
      checkCount: 0,
      orderIndex: _nextActiveOrderIndex(studentId),
      createdAt: now,
      updatedAt: now,
      status: HomeworkStatus.inProgress,
      phase: 1,
      accumulatedMs: 0,
      runStart: null,
      completedAt: null,
      firstStartedAt: null,
      submittedAt: null,
      confirmedAt: null,
      waitingAt: now,
      version: 1,
    );

    final list = _byStudentId.putIfAbsent(studentId, () => <HomeworkItem>[]);
    list.add(item);
    _sortStudentList(list);
    final localLinkOrder = _ensureLocalGroupLink(
      studentId: studentId,
      groupId: cleanedGroupId,
      itemId: item.id,
      itemOrderIndex: itemOrderIndexOverride,
      createdAt: now,
      updatedAt: now,
    );
    if (!deferBump) {
      _bump();
    }

    if (localOnly) {
      return item.id;
    }
    _registerPendingItemCreate(
      studentId: studentId,
      groupId: cleanedGroupId,
      item: item,
    );

    Future<void> persistToServer() async {
      if (persistenceBarrier != null) {
        try {
          await persistenceBarrier;
        } catch (barrierError) {
          throw _CreateBarrierFailed(barrierError);
        }
      }
      final academyId = (await TenantService.instance.getActiveAcademyId()) ??
          await TenantService.instance.ensureActiveAcademy();
      final supa = Supabase.instance.client;
      final base = {
        'student_id': studentId,
        'title': item.title,
        'body': item.body,
        'color': item.color.value,
        'flow_id': _uuidOrNull(item.flowId),
        if (_supportsTestOriginFlowIdColumn)
          'test_origin_flow_id': _uuidOrNull(item.testOriginFlowId),
        if (_supportsAssignmentCodeColumn)
          'assignment_code': _normalizeAssignmentCode(item.assignmentCode),
        if (_supportsLearningTrackColumn)
          'learning_track_code':
              _normalizeLearningTrackCode(item.learningTrackCode),
        'type': item.type,
        'page': item.page,
        'count': item.count,
        'time_limit_minutes': _normalizePositiveInt(item.timeLimitMinutes),
        if (_supportsRecommendedMinutesColumns) ...<String, dynamic>{
          'recommended_minutes': _normalizePositiveInt(item.recommendedMinutes),
          'recommended_minutes_auto':
              _normalizePositiveInt(item.recommendedMinutesAuto),
        },
        if (_supportsPbPresetIdColumn)
          'pb_preset_id': _uuidOrNull(item.pbPresetId),
        if (item.memo != null) 'memo': item.memo,
        'content': item.content,
        'book_id': _uuidOrNull(item.bookId),
        'grade_label': item.gradeLabel,
        'source_unit_level': item.sourceUnitLevel,
        'source_unit_path': item.sourceUnitPath,
        'default_split_parts': item.defaultSplitParts.clamp(1, 4).toInt(),
        'order_index': item.orderIndex,
        'check_count': item.checkCount,
        'status': item.status.index,
        'phase': item.phase,
        'accumulated_ms': item.accumulatedMs,
        'run_start': item.runStart?.toUtc().toIso8601String(),
        'completed_at': item.completedAt?.toUtc().toIso8601String(),
        'first_started_at': item.firstStartedAt?.toUtc().toIso8601String(),
        'submitted_at': item.submittedAt?.toUtc().toIso8601String(),
        'confirmed_at': item.confirmedAt?.toUtc().toIso8601String(),
        'waiting_at': item.waitingAt?.toUtc().toIso8601String(),
      };

      // 응답 유실 뒤 재시도돼도 같은 item id로 이어서 group link를 만들 수
      // 있도록 creation write 자체를 idempotent하게 유지한다.
      final insRows = await supa.from('homework_items').upsert({
        'id': item.id,
        'academy_id': academyId,
        ...base,
        'version': item.version,
      }, onConflict: 'id').select(
        [
          'version',
          if (_supportsAssignmentCodeColumn) 'assignment_code',
          if (_supportsLearningTrackColumn) 'learning_track_code',
        ].join(','),
      );
      final typedInsertRows =
          (insRows as List<dynamic>).cast<Map<String, dynamic>>();
      if (typedInsertRows.isNotEmpty) {
        item.version = (typedInsertRows.first['version'] as num?)?.toInt() ?? 1;
        if (_supportsAssignmentCodeColumn) {
          item.assignmentCode = _normalizeAssignmentCode(
                typedInsertRows.first['assignment_code'] as String?,
              ) ??
              _normalizeAssignmentCode(item.assignmentCode) ??
              _issueAssignmentCode(item.learningTrackCode);
        }
        if (_supportsLearningTrackColumn) {
          item.learningTrackCode = _normalizeLearningTrackCode(
            typedInsertRows.first['learning_track_code'] as String?,
          );
        }
      }

      await supa.from('homework_group_items').upsert({
        'academy_id': academyId,
        'group_id': cleanedGroupId,
        'student_id': studentId,
        'homework_item_id': item.id,
        'item_order_index': localLinkOrder,
      }, onConflict: 'academy_id,homework_item_id');

      await _syncUnitMappings(
        academyId: academyId,
        studentId: studentId,
        item: item,
      );
      await _syncPageMappings(
        academyId: academyId,
        studentId: studentId,
        item: item,
      );
      HomeworkAnswerPrebakeService.instance.request(
        academyId: academyId,
        homeworkItemIds: <String>[item.id],
      );
      _settlePendingItemCreate(studentId, item.id);
      if (!deferReload) {
        await _reloadStudent(studentId);
      }
    }

    try {
      await persistToServer();
      return item.id;
    } catch (e, st) {
      if (e is _CreateBarrierFailed) {
        // 그룹 저장이 실패해 이 하위과제는 서버에 보내지도 않았다.
        print('[HW][addWaitingItemToGroup][GROUP_NOT_SAVED] ${e.cause}');
        _dropLocalCreatedItem(studentId, item.id);
        _bump();
        _scheduleRealtimeReload(studentId);
        return null;
      }
      if (_supportsRecommendedMinutesColumns &&
          _isMissingRecommendedMinutesColumnError(e)) {
        _supportsRecommendedMinutesColumns = false;
        try {
          await persistToServer();
          return item.id;
        } catch (retryError, retrySt) {
          print(
            '[HW][addWaitingItemToGroup][RETRY_RECOMMENDED_ERROR] $retryError\n$retrySt',
          );
        }
      }
      if (_supportsPbPresetIdColumn && _isMissingPbPresetIdColumnError(e)) {
        _supportsPbPresetIdColumn = false;
        try {
          await persistToServer();
          return item.id;
        } catch (retryError, retrySt) {
          print(
            '[HW][addWaitingItemToGroup][RETRY_ERROR] $retryError\n$retrySt',
          );
        }
      }
      if (_supportsAssignmentCodeColumn &&
          _isMissingAssignmentCodeColumnError(e)) {
        _supportsAssignmentCodeColumn = false;
        try {
          await persistToServer();
          return item.id;
        } catch (retryError, retrySt) {
          print(
            '[HW][addWaitingItemToGroup][RETRY_ASSIGNMENT_CODE_ERROR] $retryError\n$retrySt',
          );
        }
      }
      if (_supportsTestOriginFlowIdColumn &&
          _isMissingTestOriginFlowIdColumnError(e)) {
        _supportsTestOriginFlowIdColumn = false;
        try {
          await persistToServer();
          return item.id;
        } catch (retryError, retrySt) {
          print(
            '[HW][addWaitingItemToGroup][RETRY_TEST_ORIGIN_ERROR] $retryError\n$retrySt',
          );
        }
      }
      if (_supportsLearningTrackColumn &&
          _isMissingLearningTrackColumnError(e)) {
        _supportsLearningTrackColumn = false;
        try {
          await persistToServer();
          return item.id;
        } catch (retryError, retrySt) {
          print(
            '[HW][addWaitingItemToGroup][RETRY_LEARNING_TRACK_ERROR] $retryError\n$retrySt',
          );
        }
      }
      if (_supportsAssignmentCodeColumn && _isAssignmentCodeConflictError(e)) {
        // 그룹 공유 코드가 아직 unique 제약에 걸리면(마이그레이션 전) 개별 코드로 폴백.
        item.assignmentCode = _issueAssignmentCode(item.learningTrackCode);
        try {
          await persistToServer();
          return item.id;
        } catch (retryError, retrySt) {
          print(
            '[HW][addWaitingItemToGroup][RETRY_ASSIGNMENT_CODE_CONFLICT] $retryError\n$retrySt',
          );
        }
      }
      // 네트워크 timeout은 서버 commit 여부를 알 수 없다. item/group link
      // 모두 같은 id로 upsert하므로 간격을 늘려 재시도해 부분 커밋을 완성한다.
      Object lastError = e;
      final retryStartedAt = DateTime.now();
      final retryDelays = <Duration>[
        const Duration(milliseconds: 250),
        if (_isTransientWriteError(e)) ..._createRetryDelays,
      ];
      for (final delay in retryDelays) {
        if (DateTime.now().difference(retryStartedAt) > _createRetryBudget) {
          break;
        }
        try {
          await Future<void>.delayed(delay);
          await persistToServer();
          return item.id;
        } catch (retryError, retrySt) {
          lastError = retryError;
          print(
            '[HW][addWaitingItemToGroup][RETRY_NETWORK_ERROR] '
            '$retryError\n$retrySt',
          );
          if (!_isTransientWriteError(retryError)) break;
        }
      }
      print('[HW][addWaitingItemToGroup][ERROR] $lastError\n$st');
      // 실패로 단정하기 전에 서버에 실제로 저장됐는지 확인한다.
      final onServer = await _checkCreatedItemOnServer(itemId: item.id);
      if (onServer == true) {
        _settlePendingItemCreate(studentId, item.id);
        return item.id;
      }
      if (onServer == false) {
        _dropLocalCreatedItem(studentId, item.id);
        _bump();
      } else {
        // 확인도 못 했으면 카드는 두고, 다음 서버 조회 결과를 따른다.
        _settlePendingItemCreate(studentId, item.id);
      }
      _scheduleRealtimeReload(studentId);
      return null;
    }
  }

  /// `reserveAssignments`: 로컬 스테이징 후 낙관적 예약 배정 캐시 + `homework_create_reserved_homework_bundle` RPC로
  /// 그룹·항목·예약 배정을 한 트랜잭션에 반영한다.
  Future<List<HomeworkItem>> createGroupWithWaitingItems({
    required String studentId,
    required String groupTitle,
    String? flowId,
    required List<Map<String, dynamic>> items,
    bool reserveAssignments = false,
  }) async {
    if (items.isEmpty) return const <HomeworkItem>[];
    String asText(dynamic value) {
      if (value == null) return '';
      if (value is String) return value.trim();
      // 즐겨찾기 드롭 경로에서는 count 등이 int/num으로 들어올 수 있다.
      return '$value'.trim();
    }

    String? asNullableText(dynamic value) {
      final v = asText(value);
      return v.isEmpty ? null : v;
    }

    List<Map<String, dynamic>>? asUnitMappings(dynamic value) {
      if (value is! List) return null;
      final out = <Map<String, dynamic>>[];
      for (final row in value) {
        if (row is Map<String, dynamic>) {
          out.add(Map<String, dynamic>.from(row));
        } else if (row is Map) {
          out.add(Map<String, dynamic>.from(row));
        }
      }
      return out;
    }

    int? asPositiveInt(dynamic value) {
      if (value is int) return value > 0 ? value : null;
      if (value is num) {
        final parsed = value.toInt();
        return parsed > 0 ? parsed : null;
      }
      if (value is String) {
        final parsed = int.tryParse(value.trim());
        return (parsed != null && parsed > 0) ? parsed : null;
      }
      return null;
    }

    Color? asColor(dynamic value) {
      if (value is Color) return value;
      if (value is int) return Color(value);
      if (value is num) return Color(value.toInt());
      return null;
    }

    int asSplitParts(dynamic value) {
      final parsed = asPositiveInt(value) ?? 1;
      return parsed.clamp(1, 4).toInt();
    }

    final classificationDate = DateTime.now();
    final normalized = <Map<String, dynamic>>[];
    for (final raw in items) {
      final entry = Map<String, dynamic>.from(raw);
      final titleRaw = asText(entry['title']);
      final page = asText(entry['page']);
      final countText = asText(entry['count']);
      final timeLimitMinutes = asPositiveInt(entry['timeLimitMinutes']);
      final testOriginFlowId = asNullableText(entry['testOriginFlowId']);
      final pbPresetId = asNullableText(entry['pbPresetId']);
      final content = asText(entry['content']);
      final gradeLabel = asNullableText(entry['gradeLabel']);
      final learningTrackCode = _inferLearningTrackCode(
        studentId: studentId,
        explicitCode: asNullableText(
          entry['learningTrackCode'] ?? entry['learning_track_code'],
        ),
        courseLabel: gradeLabel,
        referenceDate: classificationDate,
      );
      final title = titleRaw.isEmpty ? '과제' : titleRaw;
      var body = asText(entry['body']);
      if (body.isEmpty) {
        final parts = <String>[];
        if (page.isNotEmpty) parts.add('p.$page');
        if (countText.isNotEmpty) parts.add('${countText}문항');
        if (timeLimitMinutes != null) parts.add('제한시간 ${timeLimitMinutes}분');
        if (parts.isEmpty) {
          body = content.isEmpty ? title : content;
        } else {
          body = content.isEmpty
              ? parts.join(' / ')
              : '${parts.join(' / ')}\n$content';
        }
      }
      normalized.add({
        ...entry,
        'title': title,
        'body': body,
        'learningTrackCode': learningTrackCode,
        if (timeLimitMinutes != null) 'timeLimitMinutes': timeLimitMinutes,
        if (testOriginFlowId != null) 'testOriginFlowId': testOriginFlowId,
        if (pbPresetId != null) 'pbPresetId': pbPresetId,
      });
    }
    if (normalized.isEmpty) return const <HomeworkItem>[];
    final groupTrackCodes = normalized
        .map((entry) => _normalizeLearningTrackCode(
              entry['learningTrackCode'] as String?,
            ))
        .toSet();
    if (groupTrackCodes.length != 1) {
      debugPrint(
          '[HW][groups][learningTrack] mixed track group create blocked');
      return const <HomeworkItem>[];
    }
    final groupLearningTrackCode = groupTrackCodes.first;
    // 그룹 전체 하위과제가 하나의 과제코드를 공유한다.
    final sharedAssignmentCode = () {
      for (final entry in normalized) {
        final fromEntry = _normalizeAssignmentCode(
          asNullableText(
            entry['assignmentCode'] ?? entry['assignment_code'],
          ),
        );
        if (fromEntry != null &&
            HomeworkLearningTrack.assignmentCodeMatchesTrack(
              fromEntry,
              groupLearningTrackCode,
            )) {
          return fromEntry;
        }
      }
      return _issueAssignmentCode(groupLearningTrackCode);
    }();

    final cleanedFlowId = (flowId ?? '').trim();
    final cleanedGroupTitle =
        groupTitle.trim().isEmpty ? '그룹 과제' : groupTitle.trim();
    final now = DateTime.now();
    final groupId = const Uuid().v4();
    final academyId = (await TenantService.instance.getActiveAcademyId()) ??
        await TenantService.instance.ensureActiveAcademy();
    final useBundle = !reserveAssignments && _supportsGroupBundleRpc;
    // 로컬 max와 서버 active max 중 큰 값을 써서 유령 그룹/캐시 공백에도
    // 새 그룹이 항상 활성 목록 꼬리에 붙게 한다. 일괄 저장 함수는 서버에서
    // 같은 비교를 하므로 미리 조회하지 않는다.
    final nextGroupOrder = useBundle
        ? _nextGroupOrderIndex(studentId)
        : await _resolveNextGroupOrderIndex(
            academyId: academyId,
            studentId: studentId,
          );
    final group = HomeworkGroup(
      id: groupId,
      studentId: studentId,
      title: cleanedGroupTitle,
      flowId: cleanedFlowId.isEmpty ? null : cleanedFlowId,
      learningTrackCode: groupLearningTrackCode,
      orderIndex: nextGroupOrder,
      status: 'active',
      sourceHomeworkItemId: null,
      createdAt: now,
      updatedAt: now,
      version: 1,
    );
    final studentGroups =
        _groupsByStudentId.putIfAbsent(studentId, () => <HomeworkGroup>[]);
    studentGroups.add(group);
    studentGroups.sort(_compareGroupByOrder);

    final suppressRealtimeReload = !reserveAssignments;
    if (suppressRealtimeReload) {
      _registerPendingGroupCreate(group);
      _beginLocalWrite(studentId);
    }
    try {
      final supa = Supabase.instance.client;

      Future<String?> createChild(
        Map<String, dynamic> entry,
        int idx, {
        required bool localOnly,
        Future<void>? persistenceBarrier,
      }) {
        return addWaitingItemToGroup(
            studentId: studentId,
            groupId: groupId,
            title: asText(entry['title']),
          assignmentCode: sharedAssignmentCode,
            learningTrackCode: asNullableText(entry['learningTrackCode']),
            body: asText(entry['body']),
            page: asText(entry['page']),
            count: asPositiveInt(entry['count']),
            timeLimitMinutes: asPositiveInt(entry['timeLimitMinutes']),
          recommendedMinutes: asPositiveInt(entry['recommendedMinutes']),
          recommendedMinutesAuto:
              asPositiveInt(entry['recommendedMinutesAuto']),
            pbPresetId: asNullableText(entry['pbPresetId']),
            type: asText(entry['type']),
            memo: asText(entry['memo']),
            content: asText(entry['content']),
            bookId: asNullableText(entry['bookId']),
            gradeLabel: asNullableText(entry['gradeLabel']),
            sourceUnitLevel: asNullableText(entry['sourceUnitLevel']),
            sourceUnitPath: asNullableText(entry['sourceUnitPath']),
            unitMappings: asUnitMappings(entry['unitMappings']),
            flowId: asNullableText(entry['flowId']) ??
                (cleanedFlowId.isEmpty ? null : cleanedFlowId),
            testOriginFlowId: asNullableText(entry['testOriginFlowId']),
            color: asColor(entry['color']),
            defaultSplitParts: asSplitParts(entry['splitParts']),
            itemOrderIndexOverride: idx,
            deferReload: true,
            deferBump: true,
          localOnly: localOnly,
          persistenceBarrier: persistenceBarrier,
        );
      }

      if (useBundle) {
        final localItems = <HomeworkItem>[];
        for (int idx = 0; idx < normalized.length; idx++) {
          final id = await createChild(normalized[idx], idx, localOnly: true);
          final item = id == null ? null : getById(studentId, id);
          if (item == null) continue;
          localItems.add(item);
          _registerPendingItemCreate(
            studentId: studentId,
            groupId: groupId,
            item: item,
          );
        }
        _bump();
        final localIds = [for (final item in localItems) item.id];
        final outcome = localItems.isEmpty
            ? _GroupBundleOutcome.failed
            : await _persistGroupBundle(
                academyId: academyId,
                studentId: studentId,
                group: group,
                items: localItems,
              );
        switch (outcome) {
          case _GroupBundleOutcome.saved:
            _settlePendingGroupCreate(studentId, groupId);
            for (final id in localIds) {
              _settlePendingItemCreate(studentId, id);
            }
            return localItems;
          case _GroupBundleOutcome.unknown:
            // 확인도 못 했으면 카드는 두고, 다음 서버 조회 결과를 따른다.
            _settlePendingGroupCreate(studentId, groupId);
            for (final id in localIds) {
              _settlePendingItemCreate(studentId, id);
            }
            _scheduleRealtimeReload(studentId);
            return const <HomeworkItem>[];
          case _GroupBundleOutcome.failed:
            _dropLocalCreatedGroup(studentId, groupId, localIds);
            _bump();
            _scheduleRealtimeReload(studentId);
            return const <HomeworkItem>[];
          case _GroupBundleOutcome.unsupported:
            // 서버 함수 배포 전이다. 아무것도 저장되지 않았으니 로컬 카드를
            // 걷어내고 기존 개별 저장 경로로 다시 만든다.
            _dropLocalCreatedGroup(studentId, groupId, localIds);
            return createGroupWithWaitingItems(
              studentId: studentId,
              groupTitle: groupTitle,
              flowId: flowId,
              items: items,
            );
        }
      }

      Future<void> groupPersistence = Future<void>.value();
      if (!reserveAssignments) {
        Future<void> persistGroup() async {
          await supa.from('homework_groups').upsert({
            'id': groupId,
            'academy_id': academyId,
            'student_id': studentId,
            'title': cleanedGroupTitle,
            'flow_id': _uuidOrNull(cleanedFlowId),
            if (_supportsLearningTrackColumn)
              'learning_track_code': groupLearningTrackCode,
            'order_index': group.orderIndex,
            'status': 'active',
            'created_at': now.toUtc().toIso8601String(),
            'updated_at': now.toUtc().toIso8601String(),
            'version': 1,
          }, onConflict: 'id');
        }

        groupPersistence = () async {
          try {
            await persistGroup();
            return;
          } catch (firstError) {
            Object lastError = firstError;
            final retryStartedAt = DateTime.now();
            final retryDelays = <Duration>[
              const Duration(milliseconds: 250),
              if (_isTransientWriteError(firstError)) ..._createRetryDelays,
            ];
            for (final delay in retryDelays) {
              if (DateTime.now().difference(retryStartedAt) >
                  _createRetryBudget) {
                break;
              }
              await Future<void>.delayed(delay);
              try {
                await persistGroup();
                return;
              } catch (retryError) {
                lastError = retryError;
                if (!_isTransientWriteError(retryError)) break;
              }
            }
            print('[HW][createGroupWithWaitingItems][GROUP_ERROR] $lastError');
            throw lastError;
          }
        }();
      }

      final createFutures = <Future<String?>>[];
      // 항목 하나가 여러 테이블 쓰기를 수행하므로 완전 병렬화하면 Supabase
      // 게이트웨이에 순간적으로 수십 개 요청이 몰린다. 세 개 lane으로 제한한다.
      final persistenceLanes = List<Future<void>>.generate(
        3,
        (_) => Future<void>.value(),
      );
      final createdIds = <String>[];
      for (int idx = 0; idx < normalized.length; idx++) {
        final entry = normalized[idx];
        final laneIndex = idx % persistenceLanes.length;
        final itemPersistenceBarrier = reserveAssignments
            ? null
            : Future.wait<void>([
                groupPersistence,
                persistenceLanes[laneIndex],
              ]);
        final createFuture = createChild(
          entry,
          idx,
          localOnly: reserveAssignments,
          persistenceBarrier: itemPersistenceBarrier,
        );
        createFutures.add(createFuture);
        if (!reserveAssignments) {
          persistenceLanes[laneIndex] =
              createFuture.then<void>((_) {}, onError: (_) {});
        }
      }
      // 모든 로컬 하위과제/링크를 먼저 만든 뒤 한 번만 렌더링한다.
      // 서버 저장은 그룹 생성 이후 제한된 동시성으로 진행한다.
      if (!reserveAssignments) {
        _bump();
      }
      final createdResults = await Future.wait(createFutures);
      for (final createdId in createdResults) {
        if (createdId != null && createdId.isNotEmpty) {
          createdIds.add(createdId);
        }
      }
      if (!reserveAssignments) {
        _settlePendingGroupCreate(studentId, groupId);
        if (createdIds.length < normalized.length) {
          _scheduleRealtimeReload(studentId);
        }
      }

      // 저장 도중 끝난 재조회가 로컬 목록을 바꿨어도 성공 판정이 흔들리지 않게
      // 보류 목록의 객체도 함께 본다.
      final createdBeforeReload = <HomeworkItem>[];
      for (final id in createdIds) {
        final item = getById(studentId, id) ??
            _pendingItemCreatesByStudentId[studentId]?[id]?.item;
        if (item != null) createdBeforeReload.add(item);
      }

      if (reserveAssignments && createdBeforeReload.isNotEmpty) {
        HomeworkAssignmentStore.instance.applyOptimisticReservedAssignments(
          studentId,
          createdBeforeReload,
          groupId: groupId,
          groupTitleSnapshot: cleanedGroupTitle,
        );
        _bump();
        final splitMap = <String, int>{
          for (final hw in createdBeforeReload)
            hw.id: hw.defaultSplitParts.clamp(1, 4).toInt(),
        };
        final ok = await commitReservedHomeworkBundleRpc(
          studentId: studentId,
          group: group,
          items: createdBeforeReload,
          splitPartsByItem: splitMap,
        );
        if (!ok) {
          for (final id in createdIds.reversed) {
            remove(studentId, id);
          }
          _groupsByStudentId[studentId]?.removeWhere((g) => g.id == groupId);
          _groupItemsByGroupId.remove(groupId);
          for (final id in createdIds) {
            _groupIdByItemId.remove(id);
          }
          HomeworkAssignmentStore.instance
              .revertOptimisticReservedAssignmentsForItems(
                  studentId, createdIds);
          await _reloadStudent(studentId);
          return const <HomeworkItem>[];
        }
        final createdItems = <HomeworkItem>[];
        for (final id in createdIds) {
          final item = getById(studentId, id);
          if (item != null) createdItems.add(item);
        }
        return createdItems;
      }

      // 서버 저장 결과는 각 로컬 item에 이미 반영되었다. 여기서 다시 전체 조회하면
      // 낙관적으로 완성된 단일 그룹 카드가 중간 서버 상태로 교체되어 깜빡인다.
      return createdBeforeReload;
    } catch (e, st) {
      print('[HW][createGroupWithWaitingItems][ERROR] $e\n$st');
      _settlePendingGroupCreate(studentId, groupId);
      await _reloadStudent(studentId);
      return const <HomeworkItem>[];
    } finally {
      if (suppressRealtimeReload) {
        _endLocalWrite(studentId);
      }
    }
  }

  void _bump() {
    revision.value++;
  }

  bool get isRealtimeHealthy => _rtHealthy;

  /// 홈 복구용: 현재 등원 중인 학생들의 과제만 제한된 동시성으로 갱신한다.
  Future<void> reloadStudentsForHome(
    Iterable<String> studentIds, {
    int maxConcurrent = 4,
  }) async {
    final ids = studentIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (ids.isEmpty) return;

    final loading = _loadAllInFlight;
    if (loading != null) {
      await loading;
      // 진행 중이던 전체 스냅샷이 성공했다면 같은 학생을 즉시 다시 읽지 않는다.
      if (_fullServerSnapshotLoaded) return;
    }

    final academyId = (await TenantService.instance.getActiveAcademyId()) ??
        await TenantService.instance.ensureActiveAcademy();
    await _ensureAcademyBoundary(academyId);
    _subscribeRealtime(academyId);
    _startRealtimeFallbackPoll(academyId);

    final concurrency = maxConcurrent.clamp(1, 8);
    try {
      for (var offset = 0; offset < ids.length; offset += concurrency) {
        final end = math.min(offset + concurrency, ids.length);
        await Future.wait<void>(
          ids.sublist(offset, end).map(
                (studentId) => ensureStudentHomeworkLoaded(
                  studentId,
                  forceRefresh: true,
                  persistSnapshot: false,
                ),
              ),
        );
      }
    } finally {
      // 학생별 완료 시마다 전체 스냅샷을 직렬화하지 않고, 홈 갱신 배치가
      // 끝난 뒤 마지막 상태를 한 번만 저장한다.
      _scheduleSnapshotPersist(academyId);
    }
  }

  Future<void> _reloadStudent(
    String studentId, {
    bool reconcileServerState = true,
    bool persistSnapshot = true,
  }) async {
    final stopwatch = Stopwatch()..start();
    final reloadStartedAt = DateTime.now();
    late int reloadGeneration;
    try {
      final String academyId =
          (await TenantService.instance.getActiveAcademyId()) ??
              await TenantService.instance.ensureActiveAcademy();
      await _ensureAcademyBoundary(academyId);
      final sessionGeneration = _sessionGeneration;
      reloadGeneration = (_reloadGenerationByStudentId[studentId] ?? 0) + 1;
      _reloadGenerationByStudentId[studentId] = reloadGeneration;
      final oldCodes = <String, String>{};
      final oldMappings = <String, List<Map<String, dynamic>>>{};
      final oldRecommended = <String, ({int? minutes, int? minutesAuto})>{};
      for (final old in _byStudentId[studentId] ?? <HomeworkItem>[]) {
        final c = (old.assignmentCode ?? '').trim();
        if (c.isNotEmpty) oldCodes[old.id] = c;
        final mappings = old.unitMappings;
        if (mappings != null && mappings.isNotEmpty) {
          oldMappings[old.id] = mappings
              .map((e) => Map<String, dynamic>.from(e))
              .toList(growable: false);
        }
        if ((old.recommendedMinutes ?? 0) > 0 ||
            (old.recommendedMinutesAuto ?? 0) > 0) {
          oldRecommended[old.id] = (
            minutes: old.recommendedMinutes,
            minutesAuto: old.recommendedMinutesAuto,
          );
        }
      }
      final data = await _fetchHomeworkRows(
        supa: Supabase.instance.client,
        academyId: academyId,
        studentId: studentId,
        workingSetOnly: true,
      );
      final List<HomeworkItem> list = [];
      for (final r in data) {
        list.add(_parseHomeworkItemRow(r));
      }

      final recoveredCodes = <String, String>{};
      final recoveredRecommended =
          <String, ({int? minutes, int? minutesAuto})>{};
      for (final item in list) {
        if ((item.assignmentCode ?? '').trim().isEmpty &&
            oldCodes.containsKey(item.id)) {
          item.assignmentCode = oldCodes[item.id];
          recoveredCodes[item.id] = oldCodes[item.id]!;
          debugPrint(
            '[HW][_reloadStudent] restored local assignmentCode '
            'for ${item.id}: ${oldCodes[item.id]}',
          );
        }
        // reload 행에는 unitMappings 가 없어 페이지 요약이 비게 된다.
        // 직전 로컬 매핑을 잠시 보존한 뒤 서버 page 행으로 보강한다.
        if ((item.unitMappings == null || item.unitMappings!.isEmpty) &&
            oldMappings.containsKey(item.id)) {
          item.unitMappings = oldMappings[item.id];
        }
        // attachRecommendedMinutes 실패/누락 시에도 진행 중 권장시간이
        // 사라지지 않도록 직전 로컬 값을 복원한다.
        final prevRecommended = oldRecommended[item.id];
        if (prevRecommended != null) {
          var restored = false;
          if ((item.recommendedMinutes ?? 0) <= 0 &&
              (prevRecommended.minutes ?? 0) > 0) {
            item.recommendedMinutes = prevRecommended.minutes;
            restored = true;
          }
          if ((item.recommendedMinutesAuto ?? 0) <= 0 &&
              (prevRecommended.minutesAuto ?? 0) > 0) {
            item.recommendedMinutesAuto = prevRecommended.minutesAuto;
            restored = true;
          }
          if (restored) {
            recoveredRecommended[item.id] = (
              minutes: item.recommendedMinutes,
              minutesAuto: item.recommendedMinutesAuto,
            );
          }
        }
      }

      // 더 늦게 시작된 조회가 있으면 이 응답은 오래된 상태일 수 있으므로 버린다.
      if (_reloadGenerationByStudentId[studentId] != reloadGeneration) return;
      _sortStudentList(list);
      _byStudentId[studentId] = list;
      _restorePendingItemCreates(studentId, reloadStartedAt);
      _restoreLocalItemEdits(studentId, reloadStartedAt);
      _historyByStudentId[studentId]?.removeWhere(
        (item) => list.any((live) => live.id == item.id),
      );
      await _hydratePageMappingsFromServer(
        academyId: academyId,
        items: list,
      );
      await _hydrateUnitAndProblemMappingsFromServer(
        academyId: academyId,
        items: list,
      );
      if (sessionGeneration != _sessionGeneration ||
          _reloadGenerationByStudentId[studentId] != reloadGeneration) {
        return;
      }
      await _reloadGroups(
        academyId: academyId,
        studentId: studentId,
        bump: false,
        expectedSessionGeneration: sessionGeneration,
      );
      if (reconcileServerState) {
        // 새 그룹을 저장하는 중이면 서버가 아직 일부만 저장된 상태라, 과제코드
        // 정리가 그 중간 상태를 중복으로 보고 고칠 수 있다. 다음 조회로 미룬다.
        if (!_hasPendingCreates(studentId)) {
          await _unifyGroupAssignmentCodes(
            academyId: academyId,
            studentId: studentId,
          );
          final reconciledGroups =
              await _reconcileDuplicateAssignmentCodeGroups(
            academyId: academyId,
            studentId: studentId,
          );
          if (reconciledGroups) {
            await _reloadGroups(
              academyId: academyId,
              studentId: studentId,
              bump: false,
              expectedSessionGeneration: sessionGeneration,
            );
          }
        }
      _syncRecoveredAssignmentCodesToServer(
        studentId: studentId,
        recoveredCodesByItemId: recoveredCodes,
      );
        _syncRecoveredRecommendedMinutesToServer(
          recoveredByItemId: recoveredRecommended,
        );
      }
      _consumeMarkedAutoCompleteForWaitingItems(studentId);
      _loadedStudentIds.add(studentId);
      _loaded = true;
      _bump();
      if (persistSnapshot) {
        _scheduleSnapshotPersist(academyId);
      }
      debugPrint(
        '[HW][reloadStudent] student=$studentId items=${list.length} '
        'elapsedMs=${stopwatch.elapsedMilliseconds}',
      );
    } catch (e, st) {
      debugPrint('[HW][reloadStudent][ERROR] student=$studentId $e\n$st');
    }
  }

  void _syncRecoveredRecommendedMinutesToServer({
    required Map<String, ({int? minutes, int? minutesAuto})> recoveredByItemId,
  }) {
    if (!_supportsRecommendedMinutesColumns || recoveredByItemId.isEmpty) {
      return;
    }
    for (final entry in recoveredByItemId.entries) {
      final itemId = entry.key.trim();
      if (itemId.isEmpty) continue;
      final minutes = _normalizePositiveInt(entry.value.minutes);
      final minutesAuto = _normalizePositiveInt(entry.value.minutesAuto);
      if (minutes == null && minutesAuto == null) continue;
      unawaited(() async {
        try {
          final payload = <String, dynamic>{
            if (minutes != null) 'recommended_minutes': minutes,
            if (minutesAuto != null) 'recommended_minutes_auto': minutesAuto,
          };
          await Supabase.instance.client
              .from('homework_items')
              .update(payload)
              .eq('id', itemId);
        } catch (e) {
          if (_isMissingRecommendedMinutesColumnError(e)) {
            _supportsRecommendedMinutesColumns = false;
          }
          debugPrint(
            '[HW][_syncRecoveredRecommendedMinutes] skipped $itemId: $e',
          );
        }
      }());
    }
  }

  /// `homework_item_pages` → unitMappings.pageCounts 복원.
  /// (reload 후 page 필드가 비어 있어도 그룹 카드 페이지 요약이 유지되게 한다.)
  Future<void> _hydratePageMappingsFromServer({
    required String academyId,
    required List<HomeworkItem> items,
  }) async {
    if (items.isEmpty) return;
    final ids = <String>[];
    final byId = <String, HomeworkItem>{};
    for (final item in items) {
      final id = item.id.trim();
      if (id.isEmpty) continue;
      ids.add(id);
      byId[id] = item;
    }
    if (ids.isEmpty) return;

    final pageCountsByItem = <String, Map<String, int>>{};
    final supa = Supabase.instance.client;
    const batchSize = 200;
    try {
      for (var offset = 0; offset < ids.length; offset += batchSize) {
        final batch = ids.sublist(
          offset,
          offset + batchSize > ids.length ? ids.length : offset + batchSize,
        );
        final rows = await _selectAllPaged(
          () => supa
              .from('homework_item_pages')
              .select('homework_item_id, page_number, problem_count')
              .eq('academy_id', academyId)
              .inFilter('homework_item_id', batch)
              .order('homework_item_id', ascending: true)
              .order('page_number', ascending: true),
        );
        for (final row in rows) {
          final itemId = (row['homework_item_id'] as String?)?.trim() ?? '';
          final page = _parseIntOpt(row['page_number']);
          if (itemId.isEmpty || page == null || page <= 0) continue;
          final count = _parseIntOpt(row['problem_count']) ?? 0;
          pageCountsByItem.putIfAbsent(itemId, () => <String, int>{})['$page'] =
              count < 0 ? 0 : count;
        }
      }
    } catch (e, st) {
      debugPrint('[HW][hydratePages][ERROR] $e\n$st');
      return;
    }

    for (final entry in pageCountsByItem.entries) {
      final item = byId[entry.key];
      if (item == null) continue;
      final counts = entry.value;
      if (counts.isEmpty) continue;
      final pageNums = counts.keys
          .map((e) => int.tryParse(e))
          .whereType<int>()
          .where((e) => e > 0)
          .toList()
        ..sort();
      if (pageNums.isEmpty) continue;

      final existing = item.unitMappings;
      if (existing == null || existing.isEmpty) {
        item.unitMappings = <Map<String, dynamic>>[
          {
            'pageCounts': Map<String, int>.from(counts),
            'startPage': pageNums.first,
            'endPage': pageNums.last,
            'sourceScope': 'hydrated_pages',
          },
        ];
        continue;
      }

      final first = Map<String, dynamic>.from(existing.first);
      final current = first['pageCounts'] ?? first['page_counts'];
      final hasCounts = current is Map && current.isNotEmpty;
      if (!hasCounts) {
        first['pageCounts'] = Map<String, int>.from(counts);
        first['startPage'] =
            first['startPage'] ?? first['start_page'] ?? pageNums.first;
        first['endPage'] =
            first['endPage'] ?? first['end_page'] ?? pageNums.last;
        item.unitMappings = <Map<String, dynamic>>[
          first,
          ...existing.skip(1).map((e) => Map<String, dynamic>.from(e)),
        ];
      }
    }
  }

  /// `homework_item_units` / `homework_item_problems` → unitMappings 복원.
  /// reload 행에는 JSON 매핑이 없어, 단원·문항 집계(특히 중단원 배지)가
  /// 당일 로컬 세션에서만 되는 문제를 막는다.
  Future<void> _hydrateUnitAndProblemMappingsFromServer({
    required String academyId,
    required List<HomeworkItem> items,
  }) async {
    if (items.isEmpty) return;
    final ids = <String>[];
    final byId = <String, HomeworkItem>{};
    for (final item in items) {
      final id = item.id.trim();
      if (id.isEmpty) continue;
      ids.add(id);
      byId[id] = item;
    }
    if (ids.isEmpty) return;

    final supa = Supabase.instance.client;
    const batchSize = 200;

    final unitRowsByItem = <String, List<Map<String, dynamic>>>{};
    try {
      for (var offset = 0; offset < ids.length; offset += batchSize) {
        final batch = ids.sublist(
          offset,
          offset + batchSize > ids.length ? ids.length : offset + batchSize,
        );
        final rows = await _selectAllPaged(
          () => supa
              .from('homework_item_units')
              .select(
                'homework_item_id, big_order, mid_order, small_order, '
                'big_name, mid_name, small_name, start_page, end_page, '
                'page_count, weight, source_scope',
              )
              .eq('academy_id', academyId)
              .inFilter('homework_item_id', batch)
              .order('homework_item_id', ascending: true)
              .order('big_order', ascending: true)
              .order('mid_order', ascending: true)
              .order('small_order', ascending: true),
        );
        for (final row in rows) {
          final itemId = (row['homework_item_id'] as String?)?.trim() ?? '';
          if (itemId.isEmpty) continue;
          unitRowsByItem
              .putIfAbsent(itemId, () => <Map<String, dynamic>>[])
              .add(Map<String, dynamic>.from(row));
        }
      }
    } catch (e, st) {
      debugPrint('[HW][hydrateUnits][ERROR] $e\n$st');
    }

    final problemRowsByItem = <String, List<Map<String, dynamic>>>{};
    const problemSelectWithStage =
        'homework_item_id, crop_id, crop_snapshot, sort_order, '
        'pb_question_uid, problem_number, page_number, display_page, '
        'raw_page, big_order, mid_order, sub_key, big_name, mid_name, '
        'content_group_kind, content_group_label, content_group_title, '
        'bbox_1k, item_region_1k, source_stage';
    const problemSelectNoStage =
        'homework_item_id, crop_id, crop_snapshot, sort_order, '
        'pb_question_uid, problem_number, page_number, display_page, '
        'raw_page, big_order, mid_order, sub_key, big_name, mid_name, '
        'content_group_kind, content_group_label, content_group_title, '
        'bbox_1k, item_region_1k';
    var problemSelect = problemSelectWithStage;
    try {
      for (var offset = 0; offset < ids.length; offset += batchSize) {
        final batch = ids.sublist(
          offset,
          offset + batchSize > ids.length ? ids.length : offset + batchSize,
        );
        List<Map<String, dynamic>> rows;
        try {
          rows = await _selectAllPaged(
            () => supa
                .from('homework_item_problems')
                .select(problemSelect)
                .eq('academy_id', academyId)
                .inFilter('homework_item_id', batch)
                .order('homework_item_id', ascending: true)
                .order('sort_order', ascending: true),
          );
        } catch (e) {
          if (problemSelect == problemSelectWithStage &&
              _isMissingSourceStageColumnError(e)) {
            problemSelect = problemSelectNoStage;
            rows = await _selectAllPaged(
              () => supa
                  .from('homework_item_problems')
                  .select(problemSelect)
                  .eq('academy_id', academyId)
                  .inFilter('homework_item_id', batch)
                  .order('homework_item_id', ascending: true)
                  .order('sort_order', ascending: true),
            );
          } else {
            rethrow;
          }
        }
        for (final row in rows) {
          final itemId = (row['homework_item_id'] as String?)?.trim() ?? '';
          if (itemId.isEmpty) continue;
          problemRowsByItem
              .putIfAbsent(itemId, () => <Map<String, dynamic>>[])
              .add(Map<String, dynamic>.from(row));
        }
      }
    } catch (e, st) {
      // Optional table in some environments.
      debugPrint('[HW][hydrateProblems][ERROR] $e\n$st');
    }

    if (unitRowsByItem.isEmpty && problemRowsByItem.isEmpty) return;

    for (final itemId in <String>{
      ...unitRowsByItem.keys,
      ...problemRowsByItem.keys,
    }) {
      final item = byId[itemId];
      if (item == null) continue;
      _mergeHydratedUnitMappings(
        item,
        unitRows: unitRowsByItem[itemId] ?? const <Map<String, dynamic>>[],
        problemRows:
            problemRowsByItem[itemId] ?? const <Map<String, dynamic>>[],
      );
    }
  }

  void _mergeHydratedUnitMappings(
    HomeworkItem item, {
    required List<Map<String, dynamic>> unitRows,
    required List<Map<String, dynamic>> problemRows,
  }) {
    if (unitRows.isEmpty && problemRows.isEmpty) return;

    final existing = item.unitMappings;
    final hasCrops = _unitMappingsHaveProblemCrops(existing);
    final hasUnitOrders = _unitMappingsHaveUnitOrders(existing);
    if (hasCrops && hasUnitOrders) return;

    final hydratedCrops = <Map<String, dynamic>>[];
    if (!hasCrops) {
      final seenCropIds = <String>{};
      for (final row in problemRows) {
        final crop = _problemRowToCropMapping(row);
        if (crop == null) continue;
        final cropId = '${crop['cropId'] ?? ''}'.trim();
        if (cropId.isNotEmpty && !seenCropIds.add(cropId)) continue;
        hydratedCrops.add(crop);
      }
    }

    // crops는 있는데 단원 order만 없을 때: 기존 매핑에 order만 보강.
    if (hasCrops && !hasUnitOrders && existing != null && existing.isNotEmpty) {
      if (unitRows.isEmpty) return;
      final firstUnit = unitRows.first;
      final bigOrder = _parseIntOpt(firstUnit['big_order']);
      final midOrder = _parseIntOpt(firstUnit['mid_order']);
      final smallOrder = _parseIntOpt(firstUnit['small_order']);
      if (bigOrder == null || midOrder == null || smallOrder == null) return;
      final first = Map<String, dynamic>.from(existing.first);
      first['bigOrder'] = first['bigOrder'] ?? first['big_order'] ?? bigOrder;
      first['midOrder'] = first['midOrder'] ?? first['mid_order'] ?? midOrder;
      first['smallOrder'] =
          first['smallOrder'] ?? first['small_order'] ?? smallOrder;
      first['bigName'] =
          '${first['bigName'] ?? first['big_name'] ?? ''}'.trim().isNotEmpty
              ? first['bigName'] ?? first['big_name']
              : (firstUnit['big_name'] as String?)?.trim() ?? '';
      first['midName'] =
          '${first['midName'] ?? first['mid_name'] ?? ''}'.trim().isNotEmpty
              ? first['midName'] ?? first['mid_name']
              : (firstUnit['mid_name'] as String?)?.trim() ?? '';
      first['smallName'] =
          '${first['smallName'] ?? first['small_name'] ?? ''}'.trim().isNotEmpty
              ? first['smallName'] ?? first['small_name']
              : (firstUnit['small_name'] as String?)?.trim() ?? '';
      item.unitMappings = <Map<String, dynamic>>[
        first,
        ...existing.skip(1).map((e) => Map<String, dynamic>.from(e)),
      ];
      return;
    }

    // 단원 order는 있는데 crops만 없을 때: 기존 매핑에 crops만 보강.
    if (hasUnitOrders && !hasCrops && existing != null && existing.isNotEmpty) {
      if (hydratedCrops.isEmpty) return;
      final first = Map<String, dynamic>.from(existing.first);
      first['problemCrops'] = hydratedCrops;
      first['problemCount'] = hydratedCrops.length;
      item.unitMappings = <Map<String, dynamic>>[
        first,
        ...existing.skip(1).map((e) => Map<String, dynamic>.from(e)),
      ];
      return;
    }

    // 둘 다 없거나 매핑 자체가 비어 있을 때: units/problems로 재구성.
    final next = <Map<String, dynamic>>[];
    if (unitRows.isNotEmpty) {
      for (final row in unitRows) {
        final bigOrder = _parseIntOpt(row['big_order']);
        final midOrder = _parseIntOpt(row['mid_order']);
        final smallOrder = _parseIntOpt(row['small_order']);
        if (bigOrder == null || midOrder == null || smallOrder == null) {
          continue;
        }
        next.add(<String, dynamic>{
          'selectionMode': 'hydrated_unit',
          'sourceScope':
              (row['source_scope'] as String?)?.trim().isNotEmpty == true
                  ? (row['source_scope'] as String).trim()
                  : 'hydrated_units',
          'bigOrder': bigOrder,
          'midOrder': midOrder,
          'smallOrder': smallOrder,
          'bigName': (row['big_name'] as String?)?.trim() ?? '',
          'midName': (row['mid_name'] as String?)?.trim() ?? '',
          'smallName': (row['small_name'] as String?)?.trim() ?? '',
          'startPage': _parseIntOpt(row['start_page']),
          'endPage': _parseIntOpt(row['end_page']),
          'pageCount': _parseIntOpt(row['page_count']),
          'weight':
              row['weight'] is num ? (row['weight'] as num).toDouble() : 1.0,
        });
      }
    }

    if (existing != null && existing.isNotEmpty) {
      final base = Map<String, dynamic>.from(existing.first);
      if (next.isEmpty) {
        next.add(base);
      } else {
        final first = Map<String, dynamic>.from(next.first);
        final pageCounts = base['pageCounts'] ?? base['page_counts'];
        if (pageCounts is Map && pageCounts.isNotEmpty) {
          first['pageCounts'] = Map<String, dynamic>.from(pageCounts);
        }
        first['startPage'] =
            first['startPage'] ?? base['startPage'] ?? base['start_page'];
        first['endPage'] =
            first['endPage'] ?? base['endPage'] ?? base['end_page'];
        if ((first['sourceScope'] as String?)?.trim().isEmpty ?? true) {
          first['sourceScope'] =
              base['sourceScope'] ?? base['source_scope'] ?? 'hydrated_units';
        }
        next[0] = first;
      }
    } else if (next.isEmpty) {
      next.add(<String, dynamic>{
        'selectionMode': 'hydrated_problems',
        'sourceScope': 'hydrated_problems',
      });
    }

    if (hydratedCrops.isNotEmpty) {
      final first = Map<String, dynamic>.from(next.first);
      first['problemCrops'] = hydratedCrops;
      first['problemCount'] = hydratedCrops.length;
      final sample = hydratedCrops.first;
      first['bigOrder'] = first['bigOrder'] ?? sample['bigOrder'];
      first['midOrder'] = first['midOrder'] ?? sample['midOrder'];
      first['subKey'] = first['subKey'] ?? sample['subKey'];
      first['bigName'] = first['bigName'] ?? sample['bigName'];
      first['midName'] = first['midName'] ?? sample['midName'];
      final pages = <int>{};
      for (final crop in hydratedCrops) {
        final p = crop['displayPage'] is int
            ? crop['displayPage'] as int
            : (crop['rawPage'] is int ? crop['rawPage'] as int : null);
        if (p != null && p > 0) pages.add(p);
      }
      if (pages.isNotEmpty) {
        final sorted = pages.toList()..sort();
        first['startPage'] = first['startPage'] ?? sorted.first;
        first['endPage'] = first['endPage'] ?? sorted.last;
        final existingCounts = first['pageCounts'];
        if (existingCounts is! Map || existingCounts.isEmpty) {
          final pageCounts = <String, int>{
            for (final p in sorted) '$p': 0,
          };
          for (final crop in hydratedCrops) {
            final p = crop['displayPage'] is int
                ? crop['displayPage'] as int
                : (crop['rawPage'] is int ? crop['rawPage'] as int : null);
            if (p == null || p <= 0) continue;
            pageCounts['$p'] = (pageCounts['$p'] ?? 0) + 1;
          }
          first['pageCounts'] = pageCounts;
        }
      }
      final stage = problemRows
          .map((r) => (r['source_stage'] as String?)?.trim() ?? '')
          .firstWhere((s) => s.isNotEmpty, orElse: () => '');
      if (stage.isNotEmpty) first['problemStage'] = stage;
      next[0] = first;
    }

    item.unitMappings = next;
  }

  bool _unitMappingsHaveProblemCrops(List<Map<String, dynamic>>? mappings) {
    if (mappings == null || mappings.isEmpty) return false;
    for (final raw in mappings) {
      final crops = raw['problemCrops'] ?? raw['problem_crops'];
      if (crops is List && crops.isNotEmpty) return true;
    }
    return false;
  }

  bool _unitMappingsHaveUnitOrders(List<Map<String, dynamic>>? mappings) {
    if (mappings == null || mappings.isEmpty) return false;
    for (final raw in mappings) {
      final big = _parseIntOpt(raw['bigOrder'] ?? raw['big_order']);
      final mid = _parseIntOpt(raw['midOrder'] ?? raw['mid_order']);
      final small = _parseIntOpt(raw['smallOrder'] ?? raw['small_order']);
      if (big != null && mid != null && small != null) return true;
    }
    return false;
  }

  Map<String, dynamic>? _problemRowToCropMapping(Map<String, dynamic> row) {
    final snapshotRaw = row['crop_snapshot'];
    final snapshot = snapshotRaw is Map
        ? Map<String, dynamic>.from(snapshotRaw)
        : const <String, dynamic>{};

    String asString(dynamic v) => v == null ? '' : v.toString().trim();
    final cropId = asString(row['crop_id']).isNotEmpty
        ? asString(row['crop_id'])
        : asString(snapshot['cropId'] ?? snapshot['crop_id']);
    final problemNumber = asString(row['problem_number']).isNotEmpty
        ? asString(row['problem_number'])
        : asString(snapshot['problemNumber'] ?? snapshot['problem_number']);
    if (cropId.isEmpty && problemNumber.isEmpty) return null;

    final bigOrder =
        _parseIntOpt(row['big_order']) ?? _parseIntOpt(snapshot['bigOrder']);
    final midOrder =
        _parseIntOpt(row['mid_order']) ?? _parseIntOpt(snapshot['midOrder']);
    final subKey = asString(row['sub_key']).isNotEmpty
        ? asString(row['sub_key'])
        : asString(snapshot['subKey'] ?? snapshot['sub_key']);

    return <String, dynamic>{
      'cropId': cropId,
      'bigOrder': bigOrder,
      'midOrder': midOrder,
      'subKey': subKey,
      'bigName': asString(row['big_name']).isNotEmpty
          ? asString(row['big_name'])
          : asString(snapshot['bigName']),
      'midName': asString(row['mid_name']).isNotEmpty
          ? asString(row['mid_name'])
          : asString(snapshot['midName']),
      'rawPage':
          _parseIntOpt(row['raw_page']) ?? _parseIntOpt(snapshot['rawPage']),
      'displayPage': _parseIntOpt(row['display_page']) ??
          _parseIntOpt(row['page_number']) ??
          _parseIntOpt(snapshot['displayPage']),
      'problemNumber': problemNumber,
      'label': asString(snapshot['label']),
      'section': asString(snapshot['section']),
      'pbQuestionUid': asString(row['pb_question_uid']).isNotEmpty
          ? asString(row['pb_question_uid'])
          : asString(snapshot['pbQuestionUid']),
      'typeKind': asString(row['content_group_kind']).isNotEmpty
          ? asString(row['content_group_kind'])
          : asString(snapshot['contentGroupKind'] ?? snapshot['typeKind']),
      'typeLabel': asString(row['content_group_label']).isNotEmpty
          ? asString(row['content_group_label'])
          : asString(snapshot['contentGroupLabel'] ?? snapshot['typeLabel']),
      'typeTitle': asString(row['content_group_title']).isNotEmpty
          ? asString(row['content_group_title'])
          : asString(snapshot['contentGroupTitle'] ?? snapshot['typeTitle']),
      'bbox1k': row['bbox_1k'] ?? snapshot['bbox1k'] ?? snapshot['bbox_1k'],
      'itemRegion1k': row['item_region_1k'] ??
          snapshot['itemRegion1k'] ??
          snapshot['item_region_1k'],
    };
  }

  /// 그룹 내 하위과제가 서로 다른 과제코드를 가지면 대표 코드로 통일한다.
  Future<void> _unifyGroupAssignmentCodes({
    required String academyId,
    required String studentId,
  }) async {
    if (!_supportsAssignmentCodeColumn) return;
    final groups = _groupsByStudentId[studentId] ?? const <HomeworkGroup>[];
    if (groups.isEmpty) return;
    final supa = Supabase.instance.client;

    for (final group in groups) {
      final children = itemsInGroup(
        studentId,
        group.id,
        includeCompleted: true,
      );
      if (children.length <= 1) continue;

      String? canonical;
      for (final child in children) {
        final code = _normalizeAssignmentCode(child.assignmentCode);
        if (code != null) {
          canonical = code;
          break;
        }
      }
      canonical ??= _issueAssignmentCode(
        _groupLearningTrackCode(studentId, group.id) ??
            HomeworkLearningTrack.extra.code,
      );

      for (final child in children) {
        final current = _normalizeAssignmentCode(child.assignmentCode);
        if (current == canonical) continue;
        child.assignmentCode = canonical;
        try {
          await supa
              .from('homework_items')
              .update({
                'assignment_code': canonical,
              })
              .eq('id', child.id)
              .eq('academy_id', academyId);
        } catch (e) {
          if (_isMissingAssignmentCodeColumnError(e)) {
            _supportsAssignmentCodeColumn = false;
            return;
          }
          // unique 제약이 아직 남아 있으면 통일은 건너뛴다.
          if (_isAssignmentCodeConflictError(e)) {
            debugPrint(
              '[HW][unifyAssignmentCode] conflict group=${group.id} '
              'item=${child.id} code=$canonical',
            );
            continue;
          }
          debugPrint('[HW][unifyAssignmentCode][ERROR] $e');
        }
      }
    }
  }

  Future<bool> _reconcileDuplicateAssignmentCodeGroups({
    required String academyId,
    required String studentId,
  }) async {
    if (!_supportsAssignmentCodeGroupReconcileRpc) return false;
    final groupIdsByCode = <String, Set<String>>{};
    for (final item in _byStudentId[studentId] ?? const <HomeworkItem>[]) {
      if (item.status == HomeworkStatus.completed || item.completedAt != null) {
        continue;
      }
      final code = _normalizeAssignmentCode(item.assignmentCode);
      final groupId = (_groupIdByItemId[item.id] ?? '').trim();
      if (code == null || groupId.isEmpty) continue;
      groupIdsByCode.putIfAbsent(code, () => <String>{}).add(groupId);
    }
    if (!groupIdsByCode.values.any((ids) => ids.length > 1)) return false;

    try {
      final raw = await Supabase.instance.client.rpc(
        'homework_reconcile_assignment_code_groups',
        params: {
          'p_academy_id': academyId,
          'p_student_id': studentId,
        },
      );
      final moved = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
      if (moved > 0) {
        debugPrint(
          '[HW][reconcileAssignmentCodeGroups] '
          'student=$studentId moved=$moved',
        );
      }
      return moved > 0;
    } catch (e) {
      final message = e.toString().toLowerCase();
      if (message.contains('homework_reconcile_assignment_code_groups') &&
          (message.contains('does not exist') ||
              message.contains('could not find') ||
              message.contains('pgrst202') ||
              message.contains('42883'))) {
        _supportsAssignmentCodeGroupReconcileRpc = false;
        return false;
      }
      debugPrint('[HW][reconcileAssignmentCodeGroups][ERROR] $e');
      return false;
    }
  }
}

enum _GroupBundleOutcome { saved, failed, unknown, unsupported }

class _LocalItemEdit {
  _LocalItemEdit({
    required this.item,
    required this.touchedAt,
  });

  HomeworkItem item;
  int inFlight = 0;
  DateTime touchedAt;
  DateTime? settledAt;
}

class _PendingItemCreate {
  _PendingItemCreate({
    required this.item,
    required this.link,
    required this.registeredAt,
  });

  final HomeworkItem item;
  final HomeworkGroupItem? link;
  final DateTime registeredAt;

  /// 서버 저장이 끝났거나(성공·결과 불명) 판단을 넘긴 시각. 이후 시작된 조회가 사실이다.
  DateTime? settledAt;
}

class _PendingGroupCreate {
  _PendingGroupCreate({
    required this.group,
    required this.registeredAt,
  });

  final HomeworkGroup group;
  final DateTime registeredAt;
  DateTime? settledAt;
}

class _CreateBarrierFailed implements Exception {
  _CreateBarrierFailed(this.cause);

  final Object cause;

  @override
  String toString() => '_CreateBarrierFailed($cause)';
}

class _ItemTransitionSnapshot {
  final HomeworkStatus status;
  final int phase;
  final int accumulatedMs;
  final int cycleBaseAccumulatedMs;
  final DateTime? runStart;
  final DateTime? completedAt;
  final DateTime? firstStartedAt;
  final DateTime? submittedAt;
  final DateTime? confirmedAt;
  final DateTime? waitingAt;
  final DateTime? updatedAt;
  final int version;

  _ItemTransitionSnapshot.from(HomeworkItem item)
      : status = item.status,
        phase = item.phase,
        accumulatedMs = item.accumulatedMs,
        cycleBaseAccumulatedMs = item.cycleBaseAccumulatedMs,
        runStart = item.runStart,
        completedAt = item.completedAt,
        firstStartedAt = item.firstStartedAt,
        submittedAt = item.submittedAt,
        confirmedAt = item.confirmedAt,
        waitingAt = item.waitingAt,
        updatedAt = item.updatedAt,
        version = item.version;

  void apply(HomeworkItem item) {
    item.status = status;
    item.phase = phase;
    item.accumulatedMs = accumulatedMs;
    item.cycleBaseAccumulatedMs = cycleBaseAccumulatedMs;
    item.runStart = runStart;
    item.completedAt = completedAt;
    item.firstStartedAt = firstStartedAt;
    item.submittedAt = submittedAt;
    item.confirmedAt = confirmedAt;
    item.waitingAt = waitingAt;
    item.updatedAt = updatedAt;
    item.version = version;
  }
}

class _GroupTransitionSnapshotFields {
  final String status;
  final DateTime? cycleStartedAt;
  final int runtimePhase;
  final int runtimeAccumulatedMs;
  final DateTime? runtimeRunStart;
  final DateTime? runtimeFirstStartedAt;
  final int runtimeCheckCount;
  final DateTime? runtimeUpdatedAt;
  final DateTime? updatedAt;
  final int version;

  _GroupTransitionSnapshotFields.from(HomeworkGroup group)
      : status = group.status,
        cycleStartedAt = group.cycleStartedAt,
        runtimePhase = group.runtimePhase,
        runtimeAccumulatedMs = group.runtimeAccumulatedMs,
        runtimeRunStart = group.runtimeRunStart,
        runtimeFirstStartedAt = group.runtimeFirstStartedAt,
        runtimeCheckCount = group.runtimeCheckCount,
        runtimeUpdatedAt = group.runtimeUpdatedAt,
        updatedAt = group.updatedAt,
        version = group.version;

  void apply(HomeworkGroup group) {
    group.status = status;
    group.cycleStartedAt = cycleStartedAt;
    group.runtimePhase = runtimePhase;
    group.runtimeAccumulatedMs = runtimeAccumulatedMs;
    group.runtimeRunStart = runtimeRunStart;
    group.runtimeFirstStartedAt = runtimeFirstStartedAt;
    group.runtimeCheckCount = runtimeCheckCount;
    group.runtimeUpdatedAt = runtimeUpdatedAt;
    group.updatedAt = updatedAt;
    group.version = version;
  }
}

class _GroupTransitionSnapshot {
  final Map<String, _ItemTransitionSnapshot> items;
  final Map<String, _GroupTransitionSnapshotFields> groups;

  const _GroupTransitionSnapshot({
    required this.items,
    required this.groups,
  });
}
