import 'dart:convert';
import 'dart:io';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

// The PostgreSQL integration driver supplies the actual RPC response.
Future<void> main() async {
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final input = jsonDecode(line) as Map;
    final run = input['run'] as Map;
    final events = run['events'] as List, id = run['id'] as String;
    final q = nextAutoQuestion(
      [
        ...run['history'],
        ...events,
      ].cast<Map>().map(TrainingEvidence.new).toList(),
      seed: int.parse(id.substring(0, 8), radix: 16),
      day: run['training_day'],
      step: events.length,
      remainingMs: run['budget_ms'] - run['active_ms'] + run['item_ms'],
    );
    final answer = parseRationalAnswer(q.calculation.answer.toString())!;
    final negate = '${-answer.numerator}/${answer.denominator}';
    final e = q.answer(
      key: '$id:${events.length}',
      day: run['training_day'],
      raw: input['action'] == 'sign' ? negate : answer.toString(),
      grade: run['target_grade'],
      inputMs: input['action'] == 'slow'
          ? q.calculation.cutoffMs(targetGrade: run['target_grade']) + 1000
          : 1000,
      inputMethod: 'keyboard',
    );
    stdout.writeln(jsonEncode(e.data));
  }
}
