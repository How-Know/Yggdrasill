/// Timing, display and exact answers shared by every arithmetic domain.
abstract interface class TrainingCalculation {
  List<Object> get operands;
  Object get answer;
  String get display;
  int get costMilli;
  int get timeMs;
  bool get hasRegrouping;
  int cutoffMs({int? targetGrade});
}

abstract interface class NaturalCalculation implements TrainingCalculation {
  @override
  List<BigInt> get operands;
  @override
  BigInt get answer;
}

abstract interface class SkillCalculation implements TrainingCalculation {
  String get skillId;
  String get skillLabel;
}

int trainingCutoffMs(int standardMs, int? targetGrade,
    {required bool basic, required int allowanceMs}) {
  final percent = switch (basic ? null : targetGrade) {
    1 => 110,
    2 => 120,
    3 => 135,
    _ => 150,
  };
  final extraMs = standardMs > 1000 ? standardMs - 1000 : 0;
  return 2000 + ((extraMs * percent + 12500) ~/ 25000) * 250 + allowanceMs;
}
