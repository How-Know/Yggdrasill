import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasill_student/screens/addition_assessment_page.dart';
import 'package:yggdrasill_student/screens/automatic_training_page.dart';
import 'package:yggdrasill_student/services/student_api.dart';
import 'package:yggdrasill_student/widgets/student_score_card_surface.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

import 'addition_combo_challenge_test.dart' show submitAnswer;
import 'automatic_training_page_test.dart' show TestStore;

void main() {
  for (final theme in [buildYggLightTheme(), buildYggDarkTheme()]) {
    testWidgets(
        'both arithmetic results use the profile surface in ${theme.brightness}',
        (tester) async {
      void checkSurface() {
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).last);
        expect(scaffold.backgroundColor ?? theme.scaffoldBackgroundColor,
            theme.extension<YggSemanticColors>()!.surfaceBase);
        final surface = find.byType(StudentScoreCardSurface).first;
        final material = tester.widget<Material>(find
            .descendant(of: surface, matching: find.byType(Material))
            .first);
        expect(
            material.color,
            theme.brightness == Brightness.dark
                ? theme.colorScheme.surfaceContainerHigh
                : Colors.white);
      }

      final store = TestStore();
      store.raw['done'] = true;
      await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: AutomaticTrainingPage(itemId: 'fixture', store: store)));
      await tester.pump();
      expect(find.text('훈련 결과'), findsOneWidget);
      checkSurface();

      final group = HomeworkGroup.fromRow({
        'group_id': 'fixture',
        'content': jsonEncode({
          'mode': 'fixed',
          'stop': 'count',
          'questionLimit': 1,
          'items': [
            {'expr': '2+3', 'answer': '5'}
          ],
        })
      });
      await tester.pumpWidget(MaterialApp(
          theme: theme, home: AdditionAssessmentPage(group: group)));
      await tester.pump();
      await submitAnswer(tester, 5);
      expect(find.text('테스트를 마쳤습니다'), findsOneWidget);
      checkSurface();
    });
  }
}
