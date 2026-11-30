import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../models/education_level.dart';
import '../../../models/student_payment_info.dart';
import '../../../services/data_manager.dart';
import '../../../services/tenant_service.dart';
import '../../../widgets/dialog_tokens.dart';
import '../../../widgets/utility_glass_dialog_shell.dart';

/// 학생 알림 동의 다이얼로그. 전체 학생 리스트를 학년별로 표시하고,
/// 연락처 여부(본인/부모) + 알림 동의 체크박스를 노출한다.
/// 동의 상태는 student_basic_info.notification_consent에 저장된다.
class StudentNotificationConsentDialog extends StatefulWidget {
  const StudentNotificationConsentDialog({super.key});

  @override
  State<StudentNotificationConsentDialog> createState() =>
      _StudentNotificationConsentDialogState();
}

class _StudentNotificationConsentDialogState
    extends State<StudentNotificationConsentDialog> {
  static const double _cardHeight = 42.0;
  static double get _allStudentsListRowHeight => (_cardHeight * 1.3) + 12;

  final Set<String> _agreedStudentIds = {};
  final Set<String> _latenessAgreedStudentIds = {};
  final Set<String> _todoSheetAgreedStudentIds = {};
  final Set<String> _studentSheetAgreedStudentIds = {};
  final List<DateTime> _pauseDates = [];
  String? _expandedGradeKey;
  bool _initialized = false;
  bool _latenessInitialized = false;
  bool _pauseDatesLoading = false;
  String? _pauseDatesError;

  @override
  void initState() {
    super.initState();
    _loadPauseDates();
    _loadLatenessNotifications();
  }

  DateTime _normalizeDate(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  String _dateKey(DateTime date) {
    final d = _normalizeDate(date);
    final month = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$month-$day';
  }

  DateTime? _parseDateKey(dynamic value) {
    final text = value?.toString();
    if (text == null || text.isEmpty) return null;
    try {
      return _normalizeDate(DateTime.parse(text));
    } catch (_) {
      return null;
    }
  }

  String _dateLabel(DateTime date) {
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return '${date.month}/${date.day}(${weekdays[date.weekday - 1]})';
  }

  Future<String> _activeAcademyId() async {
    return await TenantService.instance.getActiveAcademyId() ??
        await TenantService.instance.ensureActiveAcademy();
  }

  Future<void> _loadPauseDates() async {
    setState(() {
      _pauseDatesLoading = true;
      _pauseDatesError = null;
    });
    try {
      final academyId = await _activeAcademyId();
      final rows = await Supabase.instance.client
          .from('academy_notification_pause_dates')
          .select('pause_date')
          .eq('academy_id', academyId)
          .order('pause_date');
      final dates = <DateTime>[];
      for (final row in rows as List) {
        final parsed = _parseDateKey(row['pause_date']);
        if (parsed != null) dates.add(parsed);
      }
      if (!mounted) return;
      setState(() {
        _pauseDates
          ..clear()
          ..addAll(dates);
        _pauseDatesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pauseDatesLoading = false;
        _pauseDatesError = '중지 날짜를 불러오지 못했습니다.';
      });
    }
  }

  Future<void> _addPauseDate() async {
    final today = _normalizeDate(DateTime.now());
    final selected = await showDatePicker(
      context: context,
      initialDate: today,
      firstDate: today,
      lastDate: DateTime(today.year + 2, 12, 31),
      helpText: '알림톡 발송 중지 날짜 선택',
      cancelText: '취소',
      confirmText: '추가',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF1B6B63),
              surface: kDlgBg,
            ),
          ),
          child: child!,
        );
      },
    );
    if (selected == null) return;

    final date = _normalizeDate(selected);
    final key = _dateKey(date);
    try {
      final academyId = await _activeAcademyId();
      await Supabase.instance.client
          .from('academy_notification_pause_dates')
          .upsert({
        'academy_id': academyId,
        'pause_date': key,
      }, onConflict: 'academy_id,pause_date');
      await _loadPauseDates();
      _showSnack('${_dateLabel(date)} 알림톡 발송을 중지합니다.');
    } catch (e) {
      _showSnack('중지 날짜 저장에 실패했습니다.');
    }
  }

  Future<void> _deletePauseDate(DateTime date) async {
    try {
      final academyId = await _activeAcademyId();
      await Supabase.instance.client
          .from('academy_notification_pause_dates')
          .delete()
          .eq('academy_id', academyId)
          .eq('pause_date', _dateKey(date));
      await _loadPauseDates();
      _showSnack('${_dateLabel(date)} 중지를 해제했습니다.');
    } catch (e) {
      _showSnack('중지 날짜 삭제에 실패했습니다.');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _loadLatenessNotifications() async {
    try {
      await DataManager.instance.loadStudentPaymentInfos();
    } catch (_) {
      // 결제 정보 로드 실패 시 기존 메모리 값만 사용한다.
    }
    _initLatenessFromPaymentInfos();
  }

  void _initLatenessFromPaymentInfos({bool force = false}) {
    if (_latenessInitialized && !force) return;
    _latenessInitialized = true;
    _latenessAgreedStudentIds
      ..clear()
      ..addAll(DataManager.instance.studentPaymentInfos
          .where((info) => info.latenessNotification)
          .map((info) => info.studentId));
    if (mounted) setState(() {});
  }

  Map<String, List<StudentWithInfo>> _groupStudentsByGrade(
    List<StudentWithInfo> students,
  ) {
    final grouped = <String, List<StudentWithInfo>>{};
    for (final s in students) {
      final key =
          '${_educationLevelPrefix(s.student.educationLevel)}${s.student.grade}';
      grouped.putIfAbsent(key, () => <StudentWithInfo>[]).add(s);
    }
    for (final list in grouped.values) {
      list.sort((a, b) => a.student.name.compareTo(b.student.name));
    }
    int levelOrder(String key) {
      if (key.startsWith('초')) return 0;
      if (key.startsWith('중')) return 1;
      if (key.startsWith('고')) return 2;
      return 3;
    }

    int gradeNum(String key) {
      final m = RegExp(r'\d+').firstMatch(key);
      if (m == null) return 0;
      return int.tryParse(m.group(0)!) ?? 0;
    }

    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) {
        final byLevel = levelOrder(a).compareTo(levelOrder(b));
        if (byLevel != 0) return byLevel;
        return gradeNum(a).compareTo(gradeNum(b));
      });
    return {for (final k in sortedKeys) k: grouped[k]!};
  }

  static String _educationLevelToKorean(EducationLevel level) {
    switch (level) {
      case EducationLevel.elementary:
        return '초등';
      case EducationLevel.middle:
        return '중등';
      case EducationLevel.high:
        return '고등';
    }
    return '';
  }

  static String _educationLevelPrefix(EducationLevel level) {
    switch (level) {
      case EducationLevel.elementary:
        return '초';
      case EducationLevel.middle:
        return '중';
      case EducationLevel.high:
        return '고';
    }
    return '';
  }

  void _initFromStudents(List<StudentWithInfo> students) {
    if (_initialized) return;
    _initialized = true;
    for (final s in students) {
      if (s.basicInfo.notificationConsent) {
        _agreedStudentIds.add(s.student.id);
      }
      if (s.basicInfo.todoSheetAlimtalkConsent) {
        _todoSheetAgreedStudentIds.add(s.student.id);
      }
      if (s.basicInfo.studentSheetAlimtalkConsent && _hasOwnPhone(s)) {
        _studentSheetAgreedStudentIds.add(s.student.id);
      }
    }
  }

  bool _hasOwnPhone(StudentWithInfo info) {
    return (info.student.phoneNumber ?? '').trim().isNotEmpty ||
        (info.basicInfo.phoneNumber ?? '').trim().isNotEmpty;
  }

  Future<void> _toggleConsent(StudentWithInfo info, bool value) async {
    setState(() {
      if (value) {
        _agreedStudentIds.add(info.student.id);
      } else {
        _agreedStudentIds.remove(info.student.id);
      }
    });
    final updated = info.basicInfo.copyWith(notificationConsent: value);
    await DataManager.instance.updateStudentBasicInfo(info.student.id, updated);
  }

  StudentPaymentInfo _paymentInfoForStudent(String studentId) {
    final existing = DataManager.instance.getStudentPaymentInfo(studentId);
    if (existing != null) return existing;
    final now = DateTime.now();
    return StudentPaymentInfo(
      studentId: studentId,
      registrationDate: now,
      paymentMethod: 'monthly',
      tuitionFee: 0,
      latenessThreshold: 10,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<void> _toggleLatenessConsent(StudentWithInfo info, bool value) async {
    setState(() {
      if (value) {
        _latenessAgreedStudentIds.add(info.student.id);
      } else {
        _latenessAgreedStudentIds.remove(info.student.id);
      }
    });
    try {
      final academyId = await _activeAcademyId();
      final paymentInfo = _paymentInfoForStudent(info.student.id)
          .copyWith(latenessNotification: value, updatedAt: DateTime.now());
      final payload = <String, dynamic>{
        'academy_id': academyId,
        'student_id': paymentInfo.studentId,
        'registration_date': paymentInfo.registrationDate.toIso8601String(),
        'payment_method': paymentInfo.paymentMethod,
        'tuition_fee': paymentInfo.tuitionFee,
        'lateness_threshold': paymentInfo.latenessThreshold,
        'schedule_notification': paymentInfo.scheduleNotification,
        'attendance_notification': paymentInfo.attendanceNotification,
        'departure_notification': paymentInfo.departureNotification,
        'lateness_notification': paymentInfo.latenessNotification,
        'payment_channel': paymentInfo.paymentChannel,
        'payment_note': paymentInfo.paymentNote,
      };
      if (paymentInfo.id != null && paymentInfo.id!.isNotEmpty) {
        payload['id'] = paymentInfo.id;
      }
      await Supabase.instance.client
          .from('student_payment_info')
          .upsert(payload, onConflict: 'student_id');
      await DataManager.instance.loadStudentPaymentInfos();
      _initLatenessFromPaymentInfos(force: true);
    } catch (e) {
      setState(() {
        if (value) {
          _latenessAgreedStudentIds.remove(info.student.id);
        } else {
          _latenessAgreedStudentIds.add(info.student.id);
        }
      });
      _showSnack('지각 알림 동의 저장에 실패했습니다.');
    }
  }

  Future<void> _toggleTodoSheetConsent(
      StudentWithInfo info, bool value) async {
    setState(() {
      if (value) {
        _todoSheetAgreedStudentIds.add(info.student.id);
      } else {
        _todoSheetAgreedStudentIds.remove(info.student.id);
      }
    });
    final updated =
        info.basicInfo.copyWith(todoSheetAlimtalkConsent: value);
    try {
      await DataManager.instance
          .updateStudentBasicInfo(info.student.id, updated);
    } catch (_) {
      setState(() {
        if (value) {
          _todoSheetAgreedStudentIds.remove(info.student.id);
        } else {
          _todoSheetAgreedStudentIds.add(info.student.id);
        }
      });
      _showSnack('알림장 동의 저장에 실패했습니다.');
    }
  }

  Future<void> _toggleStudentSheetConsent(
      StudentWithInfo info, bool value) async {
    if (!_hasOwnPhone(info)) return;
    setState(() {
      if (value) {
        _studentSheetAgreedStudentIds.add(info.student.id);
      } else {
        _studentSheetAgreedStudentIds.remove(info.student.id);
      }
    });
    final updated =
        info.basicInfo.copyWith(studentSheetAlimtalkConsent: value);
    try {
      await DataManager.instance
          .updateStudentBasicInfo(info.student.id, updated);
    } catch (_) {
      setState(() {
        if (value) {
          _studentSheetAgreedStudentIds.remove(info.student.id);
        } else {
          _studentSheetAgreedStudentIds.add(info.student.id);
        }
      });
      _showSnack('학생 알림장 동의 저장에 실패했습니다.');
    }
  }

  Future<void> _toggleGradeAll(
      List<StudentWithInfo> students, bool value) async {
    setState(() {
      for (final s in students) {
        if (value) {
          _agreedStudentIds.add(s.student.id);
        } else {
          _agreedStudentIds.remove(s.student.id);
        }
      }
    });
    for (final s in students) {
      final updated = s.basicInfo.copyWith(notificationConsent: value);
      await DataManager.instance.updateStudentBasicInfo(s.student.id, updated);
    }
  }

  Future<void> _toggleGradeAllLateness(
      List<StudentWithInfo> students, bool value) async {
    setState(() {
      for (final s in students) {
        if (value) {
          _latenessAgreedStudentIds.add(s.student.id);
        } else {
          _latenessAgreedStudentIds.remove(s.student.id);
        }
      }
    });
    for (final s in students) {
      await _toggleLatenessConsent(s, value);
    }
  }

  void _toggleGrade(String key) {
    setState(() {
      if (_expandedGradeKey == key) {
        _expandedGradeKey = null;
      } else {
        _expandedGradeKey = key;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final dlg = YggDialogColors.of(context);
    final media = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
      child: SizedBox(
        width: 760,
        height: media.height * 0.78,
        child: UtilityGlassDialogShell(
      title: '알림 동의',
      icon: Symbols.notifications,
      maxWidth: 760,
      maxHeight: media.height * 0.78,
      child: Column(
        children: [
          _buildPauseDateSection(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              '학생 칸은 본인 연락처가 있는 학생만 켤 수 있습니다.',
              style: TextStyle(
                color: dlg.hint,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<List<StudentWithInfo>>(
              valueListenable: DataManager.instance.studentsNotifier,
              builder: (context, students, _) {
                _initFromStudents(students);
                final grouped = _groupStudentsByGrade(students);
                if (grouped.isEmpty) {
                  return Center(
                    child: Text(
                      '등록된 학생이 없습니다.',
                      style: TextStyle(
                        color: dlg.textSub,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }
                final entries = grouped.entries.toList();
                return ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  children: [
                    for (final entry in entries)
                      _buildGradeSection(entry.key, entry.value),
                  ],
                );
              },
            ),
          ),
        ],
      ),
        ),
      ),
    );
  }

  Widget _buildPauseDateSection() {
    final dlg = YggDialogColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dlg.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: dlg.cardBorder),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_busy, color: dlg.textSub, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '발송 중지 날짜',
                  style: TextStyle(
                    color: dlg.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _pauseDatesLoading ? null : _addPauseDate,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('날짜 추가'),
                style: TextButton.styleFrom(
                  foregroundColor: kDlgAccent,
                  overlayColor: Colors.transparent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '고른 날짜에는 등원, 하원, 지각, 보강 알림을 보내지 않습니다.',
            style: TextStyle(
              color: dlg.textSub,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          if (_pauseDatesLoading)
            const SizedBox(
              height: 28,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (_pauseDatesError != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    _pauseDatesError!,
                    style: TextStyle(
                      color: dlg.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _loadPauseDates,
                  style: TextButton.styleFrom(
                    foregroundColor: kDlgAccent,
                    overlayColor: Colors.transparent,
                  ),
                  child: const Text('다시 시도'),
                ),
              ],
            )
          else if (_pauseDates.isEmpty)
            Text(
              '등록된 중지 날짜가 없습니다.',
              style: TextStyle(
                color: dlg.hint,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final date in _pauseDates)
                  InputChip(
                    label: Text(_dateLabel(date)),
                    onDeleted: () => _deletePauseDate(date),
                    deleteIcon: const Icon(Icons.close, size: 16),
                    backgroundColor: dlg.fieldBg,
                    side: BorderSide(color: dlg.border),
                    labelStyle: TextStyle(
                      color: dlg.text,
                      fontWeight: FontWeight.w700,
                    ),
                    deleteIconColor: dlg.textSub,
                  ),
              ],
            ),
        ],
          ),
        ),
      ),
    );
  }

  Widget _buildGradeSection(
    String gradeKey,
    List<StudentWithInfo> students,
  ) {
    final isExpanded = _expandedGradeKey == gradeKey;
    final String levelName = students.isEmpty
        ? gradeKey
        : _educationLevelToKorean(students.first.student.educationLevel);
    final int grade = students.isEmpty ? 0 : students.first.student.grade;
    final String gradeLabel = grade > 0 ? '$levelName $grade학년' : levelName;
    final allAgreed = students.isNotEmpty &&
        students.every((s) => _agreedStudentIds.contains(s.student.id));
    final allLatenessAgreed = students.isNotEmpty &&
        students.every((s) => _latenessAgreedStudentIds.contains(s.student.id));
    final allTodoSheetAgreed = students.isNotEmpty &&
        students.every(
            (s) => _todoSheetAgreedStudentIds.contains(s.student.id));
    final withPhone = students.where(_hasOwnPhone).toList();
    final allStudentSheetAgreed = withPhone.isNotEmpty &&
        withPhone.every(
            (s) => _studentSheetAgreedStudentIds.contains(s.student.id));
    final dlg = YggDialogColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        children: [
          InkWell(
            onTap: () => _toggleGrade(gradeKey),
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            child: SizedBox(
              height: _allStudentsListRowHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Text(
                      gradeLabel,
                      style: TextStyle(
                        color: dlg.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Spacer(),
                    Text(
                      '${students.length}명',
                      style: TextStyle(
                        color: dlg.textSub,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 12),
                    _buildHeaderCheckbox(
                      label: '알림',
                      value: allAgreed,
                      onChanged: (_) => _toggleGradeAll(students, !allAgreed),
                    ),
                    const SizedBox(width: 8),
                    _buildHeaderCheckbox(
                      label: '지각',
                      value: allLatenessAgreed,
                      onChanged: (_) =>
                          _toggleGradeAllLateness(students, !allLatenessAgreed),
                    ),
                    const SizedBox(width: 8),
                    _buildHeaderCheckbox(
                      label: '알림장',
                      value: allTodoSheetAgreed,
                      onChanged: (_) async {
                        final next = !allTodoSheetAgreed;
                        for (final student in students) {
                          await _toggleTodoSheetConsent(student, next);
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    _buildHeaderCheckbox(
                      label: '학생',
                      value: allStudentSheetAgreed,
                      onChanged: withPhone.isEmpty
                          ? null
                          : (_) async {
                              final next = !allStudentSheetAgreed;
                              for (final student in withPhone) {
                                await _toggleStudentSheetConsent(student, next);
                              }
                            },
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      isExpanded ? Icons.expand_less : Icons.expand_more,
                      color: Colors.white70,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isExpanded) ...[
            Divider(height: 1, thickness: 1, color: dlg.divider),
            const SizedBox(height: 6),
            for (final info in students) _buildStudentRow(info),
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }

  Widget _buildHeaderCheckbox({
    required String label,
    required bool value,
    required ValueChanged<bool?>? onChanged,
  }) {
    final dlg = YggDialogColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: onChanged == null ? dlg.hint : dlg.textSub,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(
          width: 30,
          height: 30,
          child: Checkbox(
            value: value,
            tristate: true,
            onChanged: onChanged,
            activeColor: const Color(0xFF1B6B63),
            fillColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.selected)) {
                return const Color(0xFF1B6B63);
              }
              return Colors.white24;
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildStudentRow(StudentWithInfo info) {
    final student = info.student;
    final schoolText =
        student.school.trim().isEmpty ? '학교 정보 없음' : student.school.trim();
    final initial = student.name.characters.take(1).toString();
    final hasSelf = (student.phoneNumber ?? '').trim().isNotEmpty ||
        (info.basicInfo.phoneNumber ?? '').trim().isNotEmpty;
    final hasParent = (student.parentPhoneNumber ?? '').trim().isNotEmpty ||
        (info.basicInfo.parentPhoneNumber ?? '').trim().isNotEmpty;
    final agreed = _agreedStudentIds.contains(student.id);
    final latenessAgreed = _latenessAgreedStudentIds.contains(student.id);
    final todoSheetAgreed = _todoSheetAgreedStudentIds.contains(student.id);
    final studentSheetAgreed =
        _studentSheetAgreedStudentIds.contains(student.id);
    final dlg = YggDialogColors.of(context);

    return SizedBox(
      height: _allStudentsListRowHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor:
                  student.groupInfo?.color ?? const Color(0xFF2C3A3A),
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: student.name,
                      style: TextStyle(
                        color: dlg.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(
                      text: '  $schoolText',
                      style: TextStyle(
                        color: dlg.textSub,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '본인 ${hasSelf ? '있음' : '없음'} · 부모 ${hasParent ? '있음' : '없음'}',
              style: TextStyle(
                color: dlg.hint,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(width: 8),
            _buildStudentCheckbox(
              label: '알림',
              value: agreed,
              onChanged: (value) => _toggleConsent(info, value ?? false),
            ),
            const SizedBox(width: 6),
            _buildStudentCheckbox(
              label: '지각',
              value: latenessAgreed,
              onChanged: (value) =>
                  _toggleLatenessConsent(info, value ?? false),
            ),
            const SizedBox(width: 6),
            _buildStudentCheckbox(
              label: '알림장',
              value: todoSheetAgreed,
              onChanged: (value) =>
                  _toggleTodoSheetConsent(info, value ?? false),
            ),
            const SizedBox(width: 6),
            _buildStudentCheckbox(
              label: '학생',
              value: hasSelf && studentSheetAgreed,
              enabled: hasSelf,
              onChanged: hasSelf
                  ? (value) => _toggleStudentSheetConsent(info, value ?? false)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStudentCheckbox({
    required String label,
    required bool value,
    required ValueChanged<bool?>? onChanged,
    bool enabled = true,
  }) {
    final dlg = YggDialogColors.of(context);
    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              color: dlg.textSub,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(
            width: 34,
            height: 30,
            child: Checkbox(
              value: value,
              onChanged: enabled ? onChanged : null,
              activeColor: kDlgAccent,
              fillColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return kDlgAccent;
                }
                return dlg.border;
              }),
            ),
          ),
        ],
      ),
    );
  }
}
