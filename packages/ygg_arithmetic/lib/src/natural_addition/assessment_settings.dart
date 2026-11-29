import 'dart:convert';

/// 학습앱이 배정한 덧셈 평가 설정. 이전 v4 과제에는 연산명이 없다.
class AdditionAssessmentSettings {
  static const kind = 'natural_addition_assessment_v4';
  static const defaultOperationLabel = '자연수 덧셈';
  static const assignmentFields = {
    'kind': kind,
    'operationLabel': defaultOperationLabel,
  };

  const AdditionAssessmentSettings._(
      this.operationLabel, this.byTime, this.timeLimitSec, this.questionLimit);

  final String operationLabel;
  final bool byTime;
  final int timeLimitSec;
  final int questionLimit;

  factory AdditionAssessmentSettings.fromPlan(Map plan) {
    final label = plan['operationLabel'];
    return AdditionAssessmentSettings._(
      label is String && label.trim().isNotEmpty
          ? label.trim()
          : defaultOperationLabel,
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
    if (content == null || !content.contains(kind)) return null;
    try {
      final plan = jsonDecode(content);
      if (plan is Map && plan['kind'] == kind) {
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
