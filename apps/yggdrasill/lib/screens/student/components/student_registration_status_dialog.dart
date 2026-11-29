import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../services/student_archive_service.dart';
import '../../../services/tenant_service.dart';
import '../../../widgets/app_dialog_action_button.dart';
import '../../../widgets/app_snackbar.dart';
import '../../../widgets/dialog_tokens.dart';
import '../../../widgets/pill_tab_selector.dart';
import '../../../widgets/utility_glass_dialog_shell.dart';
import 'registration_headcount.dart';

class StudentRegistrationStatusDialog extends StatefulWidget {
  const StudentRegistrationStatusDialog({super.key});

  @override
  State<StudentRegistrationStatusDialog> createState() =>
      _StudentRegistrationStatusDialogState();
}

class _StudentRegistrationStatusDialogState
    extends State<StudentRegistrationStatusDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _searchText = '';
  _RegistrationRangePreset _rangePreset = _RegistrationRangePreset.month1;
  DateTimeRange? _customRange;
  int _tabIndex = 0; // 0: 신규, 1: 퇴원

  String? _academyId;
  bool _listLoading = false;
  bool _seriesLoading = false;
  bool _seriesPartial = false;
  bool _seriesFailed = false;
  int _listGeneration = 0;
  int _seriesGeneration = 0;
  List<_NewStudentMeta> _newStudents = const <_NewStudentMeta>[];
  List<StudentArchiveMeta> _archivedStudents = const <StudentArchiveMeta>[];
  List<HeadcountPoint> _headcount = const <HeadcountPoint>[];

  @override
  void initState() {
    super.initState();
    _loadLists();
    _loadSeries();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTimeRange? _effectiveRange() {
    final now = DateTime.now();
    switch (_rangePreset) {
      case _RegistrationRangePreset.week:
        return DateTimeRange(
          start: now.subtract(const Duration(days: 7)),
          end: now,
        );
      case _RegistrationRangePreset.month1:
        return DateTimeRange(
          start: DateTime(now.year, now.month - 1, now.day),
          end: now,
        );
      case _RegistrationRangePreset.month3:
        return DateTimeRange(
          start: DateTime(now.year, now.month - 3, now.day),
          end: now,
        );
      case _RegistrationRangePreset.month6:
        return DateTimeRange(
          start: DateTime(now.year, now.month - 6, now.day),
          end: now,
        );
      case _RegistrationRangePreset.year1:
        return DateTimeRange(
          start: DateTime(now.year - 1, now.month, now.day),
          end: now,
        );
      case _RegistrationRangePreset.custom:
        return _customRange;
    }
  }

  String _rangeLabel(_RegistrationRangePreset p) {
    switch (p) {
      case _RegistrationRangePreset.week:
        return '최근 1주';
      case _RegistrationRangePreset.month1:
        return '최근 1개월';
      case _RegistrationRangePreset.month3:
        return '최근 3개월';
      case _RegistrationRangePreset.month6:
        return '최근 6개월';
      case _RegistrationRangePreset.year1:
        return '최근 1년';
      case _RegistrationRangePreset.custom:
        return '사용자 지정';
    }
  }

  String _educationLevelLabel(int? value) {
    switch (value) {
      case 0:
        return '초등';
      case 1:
        return '중등';
      case 2:
        return '고등';
      default:
        return '-';
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final initial = _customRange ??
        DateTimeRange(start: now.subtract(const Duration(days: 30)), end: now);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2018, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: initial,
      builder: (context, child) {
        final brightness = Theme.of(context).brightness;
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: kDlgAccent,
              brightness: brightness,
            ).copyWith(primary: kDlgAccent, surface: kDlgBg),
            dialogTheme: const DialogThemeData(backgroundColor: kDlgBg),
          ),
          child: child!,
        );
      },
    );
    if (picked == null) return;
    setState(() {
      _customRange = picked;
      _rangePreset = _RegistrationRangePreset.custom;
    });
    await _loadLists();
    await _loadSeries();
  }

  Future<String> _ensureAcademyId() async {
    _academyId ??= (await TenantService.instance.getActiveAcademyId()) ??
        await TenantService.instance.ensureActiveAcademy();
    return _academyId!;
  }

  Future<void> _loadLists() async {
    final generation = ++_listGeneration;
    final academyId = await _ensureAcademyId();
    if (!mounted || generation != _listGeneration) return;
    final range = _effectiveRange();
    final text = _searchText.trim();

    setState(() => _listLoading = true);
    try {
      final results = await Future.wait([
        _loadNewStudents(
          academyId: academyId,
          startInclusive: range?.start,
          endInclusive: range?.end,
          searchText: text,
        ),
        StudentArchiveService.instance.loadArchives(
          academyId: academyId,
          startInclusive: range?.start,
          endInclusive: range?.end,
          searchText: text,
          limit: 300,
        ),
      ]);
      if (!mounted || generation != _listGeneration) return;
      setState(() {
        _newStudents = results[0] as List<_NewStudentMeta>;
        _archivedStudents = results[1] as List<StudentArchiveMeta>;
      });
    } finally {
      if (mounted && generation == _listGeneration) {
        setState(() => _listLoading = false);
      }
    }
  }

  Future<void> _loadSeries() async {
    final generation = ++_seriesGeneration;
    final academyId = await _ensureAcademyId();
    if (!mounted || generation != _seriesGeneration) return;
    final range = _effectiveRange();
    final end = range?.end ?? DateTime.now();
    final start = range?.start ?? end.subtract(const Duration(days: 30));

    setState(() {
      _seriesLoading = true;
      _seriesFailed = false;
    });
    try {
      final loaded = await _loadEnrollment(academyId);
      if (!mounted || generation != _seriesGeneration) return;
      setState(() {
        _headcount = buildHeadcountSeries(
          spans: loaded.spans,
          start: start,
          end: end,
        );
        _seriesPartial = loaded.partial;
      });
    } catch (_) {
      if (!mounted || generation != _seriesGeneration) return;
      setState(() {
        _headcount = const [];
        _seriesFailed = true;
        _seriesPartial = false;
      });
    } finally {
      if (mounted && generation == _seriesGeneration) {
        setState(() => _seriesLoading = false);
      }
    }
  }

  Future<({List<EnrollmentSpan> spans, bool partial})> _loadEnrollment(
    String academyId,
  ) async {
    final supa = Supabase.instance.client;
    final currentRows = await _fetchPages((from, to) {
      return supa
          .from('students')
          .select('id,created_at')
          .eq('academy_id', academyId)
          .order('id')
          .range(from, to);
    });
    final current = <EnrollmentEvent>[
      for (final row in currentRows)
        EnrollmentEvent(
          studentId: (row['id'] ?? '').toString(),
          joined: _parseDt(row['created_at']),
        ),
    ];

    var partial = false;
    List<Map<String, dynamic>> archiveRows;
    try {
      archiveRows = await _fetchPages((from, to) {
        return supa
            .from('student_archives')
            .select(
              'student_id,archived_at,joined_at:payload->students->>created_at',
            )
            .eq('academy_id', academyId)
            .order('id')
            .range(from, to);
      });
    } catch (_) {
      partial = true;
      archiveRows = await _fetchPages((from, to) {
        return supa
            .from('student_archives')
            .select('student_id,archived_at')
            .eq('academy_id', academyId)
            .order('id')
            .range(from, to);
      });
    }

    if (current.any((event) => event.joined == null)) partial = true;
    final currentIds = <String>{
      for (final event in current)
        if (event.studentId.isNotEmpty) event.studentId,
    };
    final archived = <EnrollmentEvent>[];
    for (final row in archiveRows) {
      final studentId = (row['student_id'] ?? '').toString();
      final joined = _joinedAtFromArchiveRow(row);
      if (!partial &&
          joined == null &&
          _parseDt(row['archived_at']) != null &&
          !currentIds.contains(studentId)) {
        partial = true;
      }
      archived.add(
        EnrollmentEvent(
          studentId: studentId,
          joined: joined,
          left: _parseDt(row['archived_at']),
        ),
      );
    }
    return (
      spans: enrollmentSpans(current: current, archived: archived),
      partial: partial,
    );
  }

  Future<List<Map<String, dynamic>>> _fetchPages(
    Future<dynamic> Function(int from, int to) page,
  ) async {
    const size = 1000;
    final out = <Map<String, dynamic>>[];
    for (var from = 0; ; from += size) {
      final raw = await page(from, from + size - 1);
      final rows = (raw as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      out.addAll(rows);
      if (rows.length < size || from >= 20000) break;
    }
    return out;
  }

  DateTime? _parseDt(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  DateTime? _joinedAtFromArchiveRow(Map<String, dynamic> row) {
    final direct = _parseDt(row['joined_at']);
    if (direct != null) return direct;
    for (final entry in row.entries) {
      if (entry.key == 'student_id' ||
          entry.key == 'archived_at' ||
          entry.key == 'id') {
        continue;
      }
      final parsed = _parseDt(entry.value);
      if (parsed != null) return parsed;
    }
    return null;
  }

  Future<List<_NewStudentMeta>> _loadNewStudents({
    required String academyId,
    DateTime? startInclusive,
    DateTime? endInclusive,
    required String searchText,
  }) async {
    final supa = Supabase.instance.client;
    var q = supa
        .from('students')
        .select('id,name,school,education_level,grade,created_at')
        .eq('academy_id', academyId);

    if (startInclusive != null && endInclusive != null) {
      final start = _startOfDay(startInclusive);
      final endExclusive =
          _startOfDay(endInclusive).add(const Duration(days: 1));
      q = q.gte('created_at', start.toUtc().toIso8601String());
      q = q.lt('created_at', endExclusive.toUtc().toIso8601String());
    }

    if (searchText.isNotEmpty) {
      q = q.ilike('name', '%$searchText%');
    }

    final rows = await q.order('created_at', ascending: false).limit(300);
    return (rows as List)
        .map((row) => _NewStudentMeta.fromMap(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> _restoreArchive(StudentArchiveMeta meta) async {
    final academyId = _academyId ??
        (await TenantService.instance.getActiveAcademyId()) ??
        await TenantService.instance.ensureActiveAcademy();
    _academyId = academyId;

    final exists = await StudentArchiveService.instance.studentExistsOnServer(
      academyId: academyId,
      studentId: meta.studentId,
    );

    bool includeHistory = false;
    bool deleteArchiveAfter = false;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
        backgroundColor: kDlgBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: kDlgBorder),
        ),
        title: Text(
          meta.studentName.isNotEmpty ? '${meta.studentName} 복원' : '학생 복원',
          style: const TextStyle(
            color: kDlgText,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (exists)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: Text(
                      '같은 학생 ID가 이미 있습니다.\n복원하면 학생, 기본 정보, 결제 정보, 시간표가 덮어써질 수 있습니다.',
                      style: TextStyle(
                        color: kDlgText,
                        height: 1.35,
                      ),
                    ),
                  ),
                const Text(
                  '기본 복원 항목: 학생 정보 · 기본 정보 · 결제 정보 · 수업시간(시간표)',
                  style: TextStyle(color: kDlgTextSub, height: 1.35),
                ),
                const SizedBox(height: 10),
                CheckboxListTile(
                  value: includeHistory,
                  onChanged: (v) => setLocal(() => includeHistory = v ?? false),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  fillColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) return kDlgAccent;
                    return kDlgBorder;
                  }),
                  checkColor: Colors.white,
                  title: const Text(
                    '출석/결제/보강 기록까지 복원',
                    style: TextStyle(color: kDlgText),
                  ),
                  subtitle: const Text(
                    '데이터가 많으면 시간이 오래 걸릴 수 있습니다. (권장: 필요할 때만)',
                    style: TextStyle(color: kDlgTextSub),
                  ),
                ),
                CheckboxListTile(
                  value: deleteArchiveAfter,
                  onChanged: (v) =>
                      setLocal(() => deleteArchiveAfter = v ?? false),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  fillColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) return kDlgAccent;
                    return kDlgBorder;
                  }),
                  checkColor: Colors.white,
                  title: const Text(
                    '복원 후 아카이브에서 제거',
                    style: TextStyle(color: kDlgText),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            AppDialogCloseButton(
              label: '취소',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            AppDialogConfirmButton(
              label: '복원',
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        backgroundColor: kDlgBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(28)),
          side: BorderSide(color: kDlgBorder),
        ),
        content: SizedBox(
          width: 320,
          child: Row(
            children: [
              YggLoadingIndicator(),
              SizedBox(width: 16),
              Text('복원 중...', style: TextStyle(color: kDlgTextSub)),
            ],
          ),
        ),
      ),
    );

    try {
      final result = await StudentArchiveService.instance.restoreArchive(
        academyId: academyId,
        meta: meta,
        options: StudentArchiveRestoreOptions(
          includeHistory: includeHistory,
          deleteArchiveAfter: deleteArchiveAfter,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop();

      final firstError = result.historyErrors.isEmpty
          ? ''
          : '\n일부 기록 복원 실패: ${result.historyErrors.first}';
      showAppSnackBar(
        context,
        meta.studentName.isNotEmpty
            ? '${meta.studentName} 복원 완료$firstError'
            : '복원 완료$firstError',
      );
      await _loadLists();
      await _loadSeries();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      final s = e.toString();
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: kDlgBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: const BorderSide(color: kDlgBorder),
          ),
          title: const Text(
            '복원 실패',
            style: TextStyle(
              color: kDlgText,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(
            s.contains('student_archives')
                ? '아카이브 테이블/마이그레이션이 아직 적용되지 않았습니다.\n\n$s'
                : s,
            style: const TextStyle(color: kDlgTextSub),
          ),
          actions: [
            AppDialogConfirmButton(
              label: '확인',
              showIcon: false,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    }
  }

  String _fmtDateTime(DateTime? dt) {
    if (dt == null) return '-';
    return DateFormat('yyyy.MM.dd HH:mm').format(dt.toLocal());
  }

  Widget _buildNewStudentsList() {
    if (_newStudents.isEmpty) {
      return const Center(
        child:
            Text('기간 내 신규학생이 없습니다.', style: TextStyle(color: kDlgTextSub)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 4),
      itemCount: _newStudents.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final item = _newStudents[i];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: kDlgPanelBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kDlgBorder),
          ),
          child: Row(
            children: [
              const Icon(Icons.person_add_alt_1_rounded,
                  color: kDlgAccent, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name.isEmpty ? '(이름 없음)' : item.name,
                      style: const TextStyle(
                        color: kDlgText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.school.isEmpty ? '학교 미입력' : item.school} · ${_educationLevelLabel(item.educationLevel)} ${item.grade}학년',
                      style:
                          const TextStyle(color: kDlgTextSub, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _fmtDateTime(item.createdAt),
                style: const TextStyle(color: kDlgTextSub, fontSize: 12),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildArchivedStudentsList() {
    if (_archivedStudents.isEmpty) {
      return const Center(
        child:
            Text('기간 내 퇴원학생이 없습니다.', style: TextStyle(color: kDlgTextSub)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 4),
      itemCount: _archivedStudents.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final meta = _archivedStudents[i];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: kDlgPanelBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kDlgBorder),
          ),
          child: Row(
            children: [
              const Icon(Icons.inventory_2_outlined,
                  color: kDlgTextSub, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meta.studentName.isNotEmpty
                          ? meta.studentName
                          : '(이름 없음)',
                      style: const TextStyle(
                        color: kDlgText,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '아카이브: ${_fmtDateTime(meta.archivedAt)}   ·   만료: ${_fmtDateTime(meta.purgeAfter)}',
                      style:
                          const TextStyle(color: kDlgTextSub, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => _restoreArchive(meta),
                icon: const Icon(Icons.restore_rounded, size: 16),
                label: const Text('복원'),
                style: TextButton.styleFrom(foregroundColor: kDlgAccent),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _selectRange(_RegistrationRangePreset preset) async {
    if (preset == _RegistrationRangePreset.custom) {
      await _pickCustomRange();
      return;
    }
    if (_rangePreset == preset) return;
    setState(() => _rangePreset = preset);
    await _loadLists();
    await _loadSeries();
  }

  @override
  Widget build(BuildContext context) {
    final dlg = YggDialogColors.of(context);
    final media = MediaQuery.of(context);
    final width = math.min(860.0, math.max(320.0, media.size.width - 48));
    final height = math.min(720.0, math.max(420.0, media.size.height - 48));
    final range = _effectiveRange();
    final rangeText = range == null
        ? _rangeLabel(_rangePreset)
        : '${DateFormat('yyyy.MM.dd').format(range.start)} ~ ${DateFormat('yyyy.MM.dd').format(range.end)}';
    final totalText = _tabIndex == 0
        ? '신규 ${_newStudents.length}명'
        : '퇴원 ${_archivedStudents.length}명';

    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(24),
      child: UtilityGlassDialogShell(
        title: '등록 현황',
        icon: Icons.how_to_reg_outlined,
        preferredWidth: width,
        maxWidth: width,
        maxHeight: height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 36,
                child: TextField(
                  controller: _searchController,
                  style: TextStyle(color: dlg.text, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: '학생 이름 검색',
                    hintStyle: TextStyle(color: dlg.hint, fontSize: 13),
                    filled: true,
                    fillColor: dlg.fieldBg,
                    prefixIcon: Icon(Icons.search_rounded,
                        color: dlg.textSub, size: 18),
                    suffixIcon: _searchText.trim().isEmpty
                        ? null
                        : IconButton(
                            tooltip: '지우기',
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchText = '');
                              _loadLists();
                            },
                            icon: Icon(Icons.close_rounded,
                                color: dlg.textSub, size: 18),
                            splashRadius: 18,
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: dlg.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: dlg.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: kDlgAccent),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onChanged: (value) {
                    setState(() => _searchText = value);
                    _loadLists();
                  },
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final preset in _RegistrationRangePreset.values) ...[
                        Align(
                          alignment: Alignment.center,
                          child: YggDialogFilterChip(
                            label: _rangeLabel(preset),
                            selected: _rangePreset == preset,
                            onSelected: (_) => _selectRange(preset),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      IconButton(
                        tooltip: '새로고침',
                        onPressed: () {
                          _loadLists();
                          _loadSeries();
                        },
                        icon: Icon(Icons.refresh_rounded, color: dlg.textSub),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$totalText · $rangeText',
                style: TextStyle(color: dlg.textSub, fontSize: 12),
              ),
              const SizedBox(height: 12),
              const YggDialogSectionHeader(
                icon: Icons.show_chart_rounded,
                title: '재원 수',
              ),
              _HeadcountCard(
                points: _headcount,
                loading: _seriesLoading && _headcount.isEmpty,
                failed: _seriesFailed,
                partial: _seriesPartial,
              ),
              const SizedBox(height: 12),
              Center(
                child: PillTabSelector(
                  selectedIndex: _tabIndex,
                  tabs: const ['신규학생', '퇴원학생'],
                  onTabSelected: (idx) => setState(() => _tabIndex = idx),
                  width: 320,
                  height: 42,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _listLoading
                    ? const Center(child: YggLoadingIndicator())
                    : (_tabIndex == 0
                        ? _buildNewStudentsList()
                        : _buildArchivedStudentsList()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeadcountCard extends StatelessWidget {
  const _HeadcountCard({
    required this.points,
    required this.loading,
    required this.failed,
    required this.partial,
  });

  final List<HeadcountPoint> points;
  final bool loading;
  final bool failed;
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final dlg = YggDialogColors.of(context);
    final summary = points.isEmpty
        ? '이 기간의 재원 수가 없습니다.'
        : headcountChangeLabel(points.first.count, points.last.count);
    final note = failed
        ? '재원 수 그래프를 읽지 못했습니다.'
        : partial
            ? '등록일이 없는 퇴원 기록은 그래프에서 빠졌습니다.'
            : '재원 등록일과 보관 중인 퇴원 기록으로 계산했습니다.';

    return Container(
      key: const Key('registration-headcount-chart'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: kDlgPanelBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kDlgBorder),
      ),
      child: loading
          ? const SizedBox(
              height: 96,
              child: Center(child: YggLoadingIndicator()),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  failed ? note : summary,
                  style: TextStyle(
                    color: dlg.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (!failed) ...[
                  const SizedBox(height: 4),
                  Text(
                    note,
                    style: TextStyle(color: dlg.textSub, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 96,
                    child: CustomPaint(
                      painter: _HeadcountPainter(
                        points: points,
                        lineColor: kDlgAccent,
                        fillColor: kDlgAccent.withValues(alpha: 0.16),
                        gridColor: dlg.border,
                        labelColor: dlg.textSub,
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _HeadcountPainter extends CustomPainter {
  _HeadcountPainter({
    required this.points,
    required this.lineColor,
    required this.fillColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<HeadcountPoint> points;
  final Color lineColor;
  final Color fillColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.width <= 0 || size.height <= 0) return;
    const leftPad = 32.0;
    const rightPad = 8.0;
    const topPad = 4.0;
    const bottomPad = 20.0;
    final plot = Rect.fromLTRB(
      leftPad,
      topPad,
      math.max(leftPad + 1, size.width - rightPad),
      math.max(topPad + 1, size.height - bottomPad),
    );

    var minY = points.first.count;
    var maxY = points.first.count;
    for (final point in points) {
      if (point.count < minY) minY = point.count;
      if (point.count > maxY) maxY = point.count;
    }
    if (minY == maxY) {
      minY = math.max(0, minY - 1);
      maxY = maxY + 1;
    } else {
      final pad = math.max(1, ((maxY - minY) * 0.15).ceil());
      minY = math.max(0, minY - pad);
      maxY = maxY + pad;
    }
    final span = math.max(1, maxY - minY);

    double yOf(int count) =>
        plot.bottom - ((count - minY) / span) * plot.height;
    double xOf(int index) {
      if (points.length == 1) return plot.center.dx;
      return plot.left + (index / (points.length - 1)) * plot.width;
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final labelStyle = TextStyle(
      color: labelColor,
      fontSize: 12,
      fontWeight: FontWeight.w600,
    );
    for (final tick in [minY, ((minY + maxY) / 2).round(), maxY]) {
      final y = yOf(tick);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final tp = TextPainter(
        text: TextSpan(text: '$tick', style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad);
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final offset = Offset(xOf(i), yOf(points[i].count));
      if (i == 0) {
        path.moveTo(offset.dx, offset.dy);
      } else {
        path.lineTo(offset.dx, offset.dy);
      }
    }
    final fill = Path.from(path)
      ..lineTo(xOf(points.length - 1), plot.bottom)
      ..lineTo(xOf(0), plot.bottom)
      ..close();
    canvas.drawPath(fill, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    void xLabel(int index) {
      final sameYear = points.first.day.year == points.last.day.year;
      final text = DateFormat(sameYear ? 'M.d' : 'yy.M.d').format(points[index].day);
      final tp = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      var x = xOf(index) - tp.width / 2;
      x = x.clamp(0.0, math.max(0.0, size.width - tp.width));
      tp.paint(canvas, Offset(x, plot.bottom + 4));
    }

    xLabel(0);
    if (points.length > 2) xLabel(points.length ~/ 2);
    if (points.length > 1) xLabel(points.length - 1);
  }

  @override
  bool shouldRepaint(covariant _HeadcountPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.labelColor != labelColor;
  }
}

class _NewStudentMeta {
  final String id;
  final String name;
  final String school;
  final int grade;
  final int? educationLevel;
  final DateTime? createdAt;

  const _NewStudentMeta({
    required this.id,
    required this.name,
    required this.school,
    required this.grade,
    required this.educationLevel,
    required this.createdAt,
  });

  factory _NewStudentMeta.fromMap(Map<String, dynamic> m) {
    int asInt(dynamic v, {int fallback = 0}) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? fallback;
      return fallback;
    }

    DateTime? parseDt(dynamic v) {
      if (v == null) return null;
      if (v is DateTime) return v;
      return DateTime.tryParse(v.toString());
    }

    return _NewStudentMeta(
      id: (m['id'] ?? '').toString(),
      name: (m['name'] ?? '').toString(),
      school: (m['school'] ?? '').toString(),
      grade: asInt(m['grade']),
      educationLevel:
          m['education_level'] == null ? null : asInt(m['education_level']),
      createdAt: parseDt(m['created_at']),
    );
  }
}

enum _RegistrationRangePreset {
  week,
  month1,
  month3,
  month6,
  year1,
  custom,
}
