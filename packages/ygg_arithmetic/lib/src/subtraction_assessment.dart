import 'dart:collection';

import 'natural_addition/adaptive_assessment.dart';
import 'natural_addition/addition_training.dart';
import 'natural_subtraction.dart';
import 'features.dart';
import 'integer_addition.dart';
import 'integer_subtraction.dart';
import 'rational.dart';
import 'natural_addition/assessment_settings.dart';
import 'natural_product.dart';

typedef SubtractionAssessmentDeck = NaturalAssessmentDeck;

/// Finite bank for subtraction, multiplication and division. Addition uses its own adaptive cursor.
class NaturalAssessmentDeck {
  NaturalAssessmentDeck(TrainingRequest request,
      {this.operation = ArithmeticOp.sub}) {
    for (final item in operationAssessmentPool(request, operation)) {
      final skill = switch (operation) {
        ArithmeticOp.sub => parseSubtractionList(item.expr)!.skill.id,
        ArithmeticOp.integerAdd => parseIntegerAddition(item.expr)!.skill.id,
        ArithmeticOp.integerSub => parseIntegerSubtraction(item.expr)!.skill.id,
        ArithmeticOp.integerMul || ArithmeticOp.integerDiv || ArithmeticOp.rationalAdd || ArithmeticOp.rationalSub || ArithmeticOp.rationalMul || ArithmeticOp.rationalDiv => item.skillId!,
        _ => parseProduct(item.expr, operation)!.skillId,
      };
      final key = (band: item.band, skill: skill);
      (_remaining[key] ??= Queue<TrainingItem>()).add(item);
    }
  }

  final ArithmeticOp operation;
  final _remaining = <({int band, String skill}), Queue<TrainingItem>>{};
  final _bandCount = <int, int>{};
  final _skillCount = <String, int>{};
  bool get isEmpty => _remaining.isEmpty;

  TrainingItem? next({Map<String, SkillEstimate>? estimates}) {
    if (isEmpty) return null;
    // Fixed assessments balance bands. Adaptive assessments prioritise less
    // observed and weaker skills, then balance bands within the chosen skill.
    double skillLoad(String skill) {
      if (estimates == null) {
        return operation.isSigned || operation.isRational ? (_skillCount[skill] ?? 0).toDouble() : 0;
      }
      final estimate = estimates[skill];
      final fluency = estimate?.fluency ?? estimate?.accuracy ?? 50.0;
      return (_skillCount[skill] ?? 0) * (0.5 + fluency / 100);
    }

    final key = _remaining.keys.reduce((a, b) {
      final order = skillLoad(a.skill).compareTo(skillLoad(b.skill));
      if (order != 0) return order < 0 ? a : b;
      return (_bandCount[a.band] ?? 0) <= (_bandCount[b.band] ?? 0) ? a : b;
    });
    final items = _remaining[key]!;
    final item = items.removeFirst();
    if (items.isEmpty) _remaining.remove(key);
    _bandCount.update(key.band, (n) => n + 1, ifAbsent: () => 1);
    _skillCount.update(key.skill, (n) => n + 1, ifAbsent: () => 1);
    return item;
  }
}
