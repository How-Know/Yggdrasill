import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Acknowledged submissions are idempotent per student, assessment run and position.
class ArithmeticFollowupStore {
  String get _prefix =>
      'arithmetic-paper-v1/${Supabase.instance.client.auth.currentUser!.id}/';

  Future<Map> _call(Map<String, dynamic> packet) async =>
      await Supabase.instance.client
          .rpc('student_fixed_arithmetic_followup_v1', params: packet) as Map;

  Future<Map> load(String item, String run) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key
        in prefs.getKeys().where((k) => k.startsWith(_prefix)).toList()
          ..sort()) {
      final raw = prefs.getString(key);
      if (raw == null) continue;
      try {
        await _call(jsonDecode(raw) as Map<String, dynamic>);
      } on PostgrestException catch (e) {
        if (e.code != 'P0002') rethrow;
      }
      if (prefs.getString(key) == raw) await prefs.remove(key);
    }
    return _call({'p_item': item, 'p_run': run});
  }

  Future<Map> submit(
      String item, String run, int step, Map event, List<Map>? bank) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_prefix$item/$run/${step.toString().padLeft(4, '0')}';
    final packet = {
      'p_item': item,
      'p_run': run,
      'p_step': step,
      'p_event': event,
      'p_bank': bank
    };
    final raw = jsonEncode(packet);
    if (!await prefs.setString(key, raw)) throw StateError('기기 저장 실패');
    final result = await _call(packet);
    if (prefs.getString(key) == raw) await prefs.remove(key);
    return result;
  }
}
