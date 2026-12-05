import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mneme_flutter/screens/learning/addition_assessment_report_page.dart';
import 'package:mneme_flutter/screens/learning/addition_training_panel.dart';
import 'package:mneme_flutter/screens/learning/arithmetic_library_dialog.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

void main() {
  testWidgets('미리 만든 과제에서 자동 훈련과 시간 선택이 바로 열린다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ArithmeticLibraryDialog())));
    expect(find.text('중1-1 유리수 사칙연산을 배운 학생용'), findsOneWidget);
    expect(find.text('자릿수'), findsNothing);
    await tester.tap(find.text('10분'));
    await tester.pump();
    final panel = tester.state<AdditionTrainingPanelState>(find.byType(AdditionTrainingPanel));
    expect(panel.takeApplyPayload()!.title, '자동 연산 훈련 10분');
    expect(find.text('목록에 저장'), findsOneWidget);
  });
  testWidgets('same reusable automatic plan only asks for duration',
      (tester) async {
    final key = GlobalKey<AdditionTrainingPanelState>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: AdditionTrainingPanel(
                    key: key, onClose: () {}, embedded: true)))));
    await tester.tap(find.text('자동 훈련'));
    await tester.pump();
    expect(find.text('자릿수'), findsNothing);
    final five = key.currentState!.takeApplyPayload()!;
    expect(AdditionAssessmentSettings.tryRead(five.content)!.isAutomatic, true);
    expect(jsonDecode(five.content)['timeLimitSec'], 300);
    expect(five.content, isNot(contains('student')));
    await tester.tap(find.text('10분'));
    await tester.pump();
    expect(
        jsonDecode(
            key.currentState!.takeApplyPayload()!.content)['timeLimitSec'],
        600);
    final evaluated = jsonDecode(five.content);
    evaluated['result'] = {
      'mode': 'automatic',
      'answered': 4,
      'correct': 3,
      'lateCorrect': 2,
      'skipped': 1
    };
    final facts = additionCardFacts([
      AdditionCardSource(content: jsonEncode(evaluated)),
    ])!;
    expect(facts.scoreLabel, '정답 3/4');
    expect(facts.lateCorrectCount, 2);
    expect(facts.unknownCount, 1);
    expect(additionGroupResultSummary([jsonEncode(evaluated)]),
        '정답 3/4 · 목표 시간 넘긴 정답 2 · 모르겠어요 1');
    await tester.tap(find.text('유형 지정'));
    await tester.pump();
    expect(
        AdditionAssessmentSettings.tryRead(
                key.currentState!.takeApplyPayload()!.content)!
            .isAutomatic,
        false);
  });
}
