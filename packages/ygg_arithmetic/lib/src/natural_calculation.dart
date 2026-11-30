/// Properties shared by natural-number training and assessment items.
abstract interface class NaturalCalculation {
  List<BigInt> get operands;
  BigInt get answer;
  String get display;
  int get costMilli;
  int get timeMs;
  bool get hasRegrouping;
  int cutoffMs({int? targetGrade});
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
