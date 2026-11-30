import 'dart:convert';

import '../features.dart';
import '../natural_subtraction.dart';
import '../natural_product.dart';
import 'addition_training.dart';

extension TrainingOperation on ArithmeticOp {
  String get shortLabel => switch (this) {
        ArithmeticOp.add => '덧셈',
        ArithmeticOp.sub => '뺄셈',
        ArithmeticOp.mul => '곱셈',
        ArithmeticOp.div => '나눗셈',
      };
  String get naturalLabel => '자연수 $shortLabel';
  String get assessmentKind => switch (this) {
        ArithmeticOp.add => AdditionAssessmentSettings.kind,
        ArithmeticOp.sub => AdditionAssessmentSettings.subtractionKind,
        ArithmeticOp.mul => 'natural_multiplication_assessment_v1',
        ArithmeticOp.div => 'natural_division_assessment_v1',
      };
  String get cutoffVersion => switch (this) {
        ArithmeticOp.add => additionCutoffVersion,
        ArithmeticOp.sub => subtractionCutoffVersion,
        ArithmeticOp.mul => multiplicationCutoffVersion,
        ArithmeticOp.div => divisionCutoffVersion,
      };
  bool get isProduct => this == ArithmeticOp.mul || this == ArithmeticOp.div;
  String get filterLabel => this == ArithmeticOp.div
      ? '나머지'
      : this == ArithmeticOp.sub
          ? '받아내림'
          : '받아올림';
  String get filterKey => this == ArithmeticOp.div
      ? 'hasRemainder'
      : this == ArithmeticOp.sub
          ? 'hasBorrow'
          : 'hasCarry';
}

/// 학습앱이 배정한 덧셈 평가 설정. 이전 v4 과제에는 연산명이 없다.
class AdditionAssessmentSettings {
  static const kind = 'natural_addition_assessment_v4';
  static const subtractionKind = 'natural_subtraction_assessment_v1';
  static const subtractionLabel = '자연수 뺄셈';
  static bool supportsKind(Object? value) =>
      ArithmeticOp.values.any((op) => op.assessmentKind == value);
  static const defaultOperationLabel = '자연수 덧셈';
  static const assignmentFields = {
    'kind': kind,
    'operationLabel': defaultOperationLabel,
  };

  const AdditionAssessmentSettings._(this.operation, this.operationLabel,
      this.byTime, this.timeLimitSec, this.questionLimit);

  final ArithmeticOp operation;
  bool get isSubtraction => operation == ArithmeticOp.sub;
  final String operationLabel;
  final bool byTime;
  final int timeLimitSec;
  final int questionLimit;

  factory AdditionAssessmentSettings.fromPlan(Map plan) {
    final op = ArithmeticOp.values.firstWhere(
        (op) => op.assessmentKind == plan['kind'],
        orElse: () => ArithmeticOp.add);
    final label = plan['operationLabel'];
    return AdditionAssessmentSettings._(
      op,
      label is String && label.trim().isNotEmpty
          ? label.trim()
          : op.naturalLabel,
      plan['stop'] != 'count',
      _positiveInt(plan['timeLimitSec'], 300),
      _positiveInt(plan['questionLimit'], 30),
    );
  }

  static int _positiveInt(Object? value, int fallback) =>
      value is num && value.isFinite && value.toInt() > 0
          ? value.toInt()
          : fallback;

  static AdditionAssessmentSettings? tryRead(String? content) {
    if (content == null || !content.contains('_assessment_')) {
      return null;
    }
    try {
      final plan = jsonDecode(content);
      if (plan is Map && supportsKind(plan['kind'])) {
        return AdditionAssessmentSettings.fromPlan(plan);
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  String get limitLabel {
    if (!byTime) return '$questionLimit문항';
    final minutes = timeLimitSec ~/ 60;
    final seconds = timeLimitSec % 60;
    if (seconds == 0) return '$minutes분';
    return minutes == 0 ? '$seconds초' : '$minutes분 $seconds초';
  }

  String get description => '$operationLabel, $limitLabel';
}
