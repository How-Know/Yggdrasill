import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart' show ArithmeticOp, TrainingOperation;
import 'package:yggdrasill_manager/screens/arithmetic/model_lab/natural_subtraction_lab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasill_manager/screens/arithmetic/model_lab/arithmetic_model_lab.dart';

void main() {
  testWidgets('곱셈과 나눗셈 모델 화면은 같은 문항 기준을 사용한다', (tester) async {
    for (final (op, time) in [(ArithmeticOp.mul, '2.25'),(ArithmeticOp.div,'2.75')]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NaturalSubtractionLab(key: ValueKey(op), operation: op, onClose: () {}))));
      expect(find.text('${op.naturalLabel} 모델'), findsOneWidget);
      expect(find.textContaining('과락선 $time초'), findsOneWidget);
      if (op == ArithmeticOp.div) {
        await tester.enterText(find.byType(TextField), '29÷4');
        await tester.pump();
        expect(find.textContaining('몫 7 · 나머지 1'), findsOneWidget);
      }
    }
  });
  testWidgets('뺄셈 분석기는 식과 목표 등급에 맞는 결과를 표시한다', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NaturalSubtractionLab(onClose: () {}))));
    expect(find.textContaining('과락선 6.25초'), findsOneWidget);
    await tester.tap(find.text('목표 1등급'));
    await tester.pump();
    expect(find.textContaining('과락선 5.75초'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '63−59');
    await tester.pump();
    expect(find.textContaining('가까운 두 수의 차이'), findsOneWidget);
  });
  testWidgets('연산 모델 시뮬레이터는 예시 점수를 보이고 운영 발행 버튼은 잠겨 있다', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ArithmeticModelLab())));
    await tester.pumpAndSettle();

    expect(find.text('연산 모델'), findsOneWidget);
    await tester.tap(find.text('시뮬레이터'));
    await tester.pumpAndSettle();
    expect(find.textContaining('66.7'), findsWidgets);
    expect(find.textContaining('63.3'), findsWidgets);

    await tester.tap(find.text('기준 시간'));
    await tester.pumpAndSettle();
    expect(find.textContaining('880.0'), findsWidgets);
    expect(find.textContaining('12.0%'), findsWidgets);

    await tester.tap(find.text('설명'));
    await tester.pumpAndSettle();
    expect(find.textContaining('연산 비용은 그 연산 한 번의 작업량'), findsOneWidget);

    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    final publishFinder = find.widgetWithText(ElevatedButton, '새 버전으로 발행');
    await tester.ensureVisible(publishFinder);
    await tester.pumpAndSettle();
    final publish = tester.widget<ElevatedButton>(publishFinder);
    expect(publish.onPressed, isNull);
  });
}
