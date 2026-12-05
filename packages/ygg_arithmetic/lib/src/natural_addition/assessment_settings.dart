import 'dart:convert';

import '../features.dart';
import '../rational.dart';
import '../integer_addition.dart';
import '../integer_subtraction.dart';
import '../natural_subtraction.dart';
import '../natural_product.dart';
import 'addition_training.dart';

extension TrainingOperation on ArithmeticOp {
  String get shortLabel => switch (this) {
        ArithmeticOp.add => '덧셈',
        ArithmeticOp.sub => '뺄셈',
        ArithmeticOp.mul => '곱셈',
        ArithmeticOp.div => '나눗셈',
        ArithmeticOp.integerAdd => '정수 덧셈',
        ArithmeticOp.integerSub => '정수 뺄셈',
        ArithmeticOp.integerMul => '정수 곱셈',
        ArithmeticOp.integerDiv => '정수 나눗셈',
        ArithmeticOp.rationalAdd => '유리수 덧셈',
        ArithmeticOp.rationalSub => '유리수 뺄셈',
        ArithmeticOp.rationalMul => '유리수 곱셈',
        ArithmeticOp.rationalDiv => '유리수 나눗셈',
      };
  bool get isSigned => this == ArithmeticOp.integerAdd || this == ArithmeticOp.integerSub || isSignedProduct;
  bool get isSignedProduct => this == ArithmeticOp.integerMul || this == ArithmeticOp.integerDiv;
  String get naturalLabel => isSigned || isRational ? shortLabel : '자연수 $shortLabel';
  String get assessmentKind => switch (this) {
        ArithmeticOp.add => AdditionAssessmentSettings.kind,
        ArithmeticOp.sub => AdditionAssessmentSettings.subtractionKind,
        ArithmeticOp.mul => 'natural_multiplication_assessment_v1',
        ArithmeticOp.div => 'natural_division_assessment_v1',
        ArithmeticOp.integerAdd => 'integer_addition_assessment_v1',
        ArithmeticOp.integerSub => 'integer_subtraction_assessment_v1',
        ArithmeticOp.integerMul => 'integer_multiplication_assessment_v1',
        ArithmeticOp.integerDiv => 'integer_division_assessment_v1',
        ArithmeticOp.rationalAdd => 'rational_addition_assessment_v1',
        ArithmeticOp.rationalSub => 'rational_subtraction_assessment_v1',
        ArithmeticOp.rationalMul => 'rational_multiplication_assessment_v1',
        ArithmeticOp.rationalDiv => 'rational_division_assessment_v1',
      };
  String get cutoffVersion => switch (this) {
        ArithmeticOp.add => additionCutoffVersion,
        ArithmeticOp.sub => subtractionCutoffVersion,
        ArithmeticOp.mul => multiplicationCutoffVersion,
        ArithmeticOp.div => divisionCutoffVersion,
        ArithmeticOp.integerAdd => integerAdditionCutoffVersion,
        ArithmeticOp.integerSub => integerSubtractionCutoffVersion,
        ArithmeticOp.integerMul => 'integer-multiplication-v0.1',
        ArithmeticOp.integerDiv => 'integer-division-v0.1',
        ArithmeticOp.rationalAdd => 'rational-addition-v0.2',
        ArithmeticOp.rationalSub => 'rational-subtraction-v0.2',
        ArithmeticOp.rationalMul => 'rational-multiplication-v0.2',
        ArithmeticOp.rationalDiv => 'rational-division-v0.2',
      };
  bool get isProduct => this == ArithmeticOp.mul || this == ArithmeticOp.div || isSignedProduct;
  (String, String) get _filter => switch (this) {
        ArithmeticOp.integerAdd || ArithmeticOp.integerSub =>
          ('받아올림·받아내림', 'hasRegrouping'),
        ArithmeticOp.integerDiv => ('몫 중간·끝의 0', 'hasQuotientZero'),
        ArithmeticOp.div => ('나머지', 'hasRemainder'),
        ArithmeticOp.rationalAdd || ArithmeticOp.rationalSub => ('통분 필요', 'needsCommonDenominator'),
        ArithmeticOp.rationalMul || ArithmeticOp.rationalDiv => ('약분 가능', 'hasCancellation'),
        ArithmeticOp.sub => ('받아내림', 'hasBorrow'),
        ArithmeticOp.add || ArithmeticOp.mul || ArithmeticOp.integerMul =>
          ('받아올림', 'hasCarry'),
      };
  String get filterLabel => _filter.$1;
  String get filterKey => _filter.$2;
}

/// 학습앱이 배정한 덧셈 평가 설정. 이전 v4 과제에는 연산명이 없다.
class AdditionAssessmentSettings {
  static const kind = 'natural_addition_assessment_v4';
  static const automaticKind = 'automatic_arithmetic_assessment_v1';
  static const automaticScope = 'middle_rational_completed_v1';
  static const subtractionKind = 'natural_subtraction_assessment_v1';
  static const subtractionLabel = '자연수 뺄셈';
  static bool supportsKind(Object? value) =>
      value == automaticKind || ArithmeticOp.values.any((op) => op.assessmentKind == value);
  static const defaultOperationLabel = '자연수 덧셈';
  static const assignmentFields = {
    'kind': kind,
    'operationLabel': defaultOperationLabel,
  };

  const AdditionAssessmentSettings._(this.operation, this.operationLabel,
      this.byTime, this.timeLimitSec, this.questionLimit, this.isAutomatic);

  final ArithmeticOp operation;
  final bool isAutomatic;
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
      plan['kind'] == automaticKind,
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
