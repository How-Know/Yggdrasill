import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

abstract interface class AutoTrainingStore {
  Future<AutoTrainingRun> open(String itemId, int? grade);
  Future<Map?> checkpoint(
      String run, int revision, Map<String, dynamic> change);
}

class ServerAutoTrainingStore implements AutoTrainingStore {
  const ServerAutoTrainingStore();
  String get _prefix {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) throw StateError('학생 로그인이 필요합니다.');
    return 'auto-training-v1/${user.id}/';
  }

  Future<Map?> _deliver(Map packet) async => await Supabase.instance.client
          .rpc('student_checkpoint_auto_arithmetic_v2', params: {
        'p_run': packet['run'],
        'p_revision': packet['revision'],
        'p_change': packet['change'],
      }) as Map?;

  Future<AutoTrainingRun> _openRun(String itemId, int? grade) async {
    final raw = await Supabase.instance.client.rpc(
        'student_open_auto_arithmetic_v2',
        params: {'p_item': itemId, 'p_grade': grade});
    return AutoTrainingRun.fromMap(raw as Map);
  }

  @override
  Future<AutoTrainingRun> open(String itemId, int? grade) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _prefix;
    for (final key in prefs.getKeys().where((key) => key.startsWith(prefix))) {
      final packet = prefs.getString(key);
      if (packet == null) continue;
      final pending = jsonDecode(packet) as Map;
      try {
        await _deliver(pending);
      } on PostgrestException catch (e) {
        if (e.code == 'P0001' && e.message == 'invalid activity clock') {
          final run = await _openRun(itemId, grade);
          final corrected = run.repairHeartbeat(pending);
          if (corrected == null) rethrow;
          await _deliver(corrected);
        } else if (e.code != 'P0002') {
          rethrow;
        }
      }
      if (prefs.getString(key) == packet) await prefs.remove(key);
    }
    return _openRun(itemId, grade);
  }

  @override
  Future<Map?> checkpoint(
      String run, int revision, Map<String, dynamic> change) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_prefix$run';
    final packet = {'run': run, 'revision': revision, 'change': change};
    final encoded = jsonEncode(packet);
    if (!await prefs.setString(key, encoded)) throw StateError('기기 저장 실패');
    final applied = await _deliver(packet);
    if (prefs.getString(key) == encoded) await prefs.remove(key);
    return applied;
  }
}

class AutoTrainingRun {
  AutoTrainingRun.fromMap(Map raw)
      : id = raw['id'],
        day = raw['training_day'],
        grade = raw['target_grade'],
        revision = raw['revision'],
        budgetMs = raw['budget_ms'],
        activeMs = raw['active_ms'],
        itemMs = raw['item_ms'],
        done = raw['done'],
        assigned = raw['total'] ?? 0,
        reviews = (raw['reviews'] as List? ?? []).cast<Map>(),
        previous = (raw['history'] as List)
            .cast<Map>()
            .map(TrainingEvidence.new)
            .toList(),
        events = (raw['events'] as List)
            .cast<Map>()
            .map(TrainingEvidence.new)
            .toList();
  final String id, day;
  final int? grade;
  final int budgetMs;
  int revision, activeMs, itemMs;
  bool done;
  int assigned;
  List<Map> reviews;
  Map? get dueReview => reviews.firstOrNull;
  final List<TrainingEvidence> previous, events;

  String get nextKey => '$id:${events.length}';

  // Recover an unacknowledged heartbeat written by the original Windows app.
  // Reconcile only the current revision of the same run with no student answer.
  Map? repairHeartbeat(Map packet) {
    final change = packet['change'];
    if (id != packet['run'] ||
        revision != packet['revision'] ||
        change is! Map ||
        change['event'] != null) {
      return null;
    }
    final active = change['activeMs'];
    if (active is! int || active < activeMs || active > budgetMs) return null;
    return {
      ...packet,
      'change': {...change, 'itemMs': itemMs + (active - activeMs)}
    };
  }

  int get spentLives => events
      .where((e) =>
          e.data['targetExceeded'] == true ||
          (e.data['targetExceeded'] == null &&
              e.data['timeValid'] == true &&
              (e.data['inputMs'] as int) > (e.data['targetMs'] as int)))
      .length;

  AutoQuestion next() {
    final due = dueReview;
    if (due != null) {
      final op = ArithmeticOp.values.byName(due['op']);
      final source = parseTrainingCalculation(op, due['expr'])!;
      final options = autoTrainingVariants(op, source,
          seed: int.parse(id.substring(0, 8), radix: 16) + events.length,
          count: 12);
      final seen = [...previous, ...events]
          .where((e) => e.op == op)
          .map((e) => e.data['expression'])
          .toSet();
      final item = options
              .where((q) =>
                  q.display != source.display && !seen.contains(q.display))
              .firstOrNull ??
          options.last;
      return AutoQuestion(op, op, TrainingIntent.review, null, item,
          !seen.contains(item.display));
    }
    return nextAutoQuestion([...previous, ...events],
        seed: int.parse(id.substring(0, 8), radix: 16),
        day: day,
        supplemental: spentLives >= 3,
        step: events.length,
        remainingMs: budgetMs - activeMs + itemMs);
  }
}
