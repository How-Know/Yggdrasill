import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mneme_flutter/models/student_flow.dart';
import 'package:mneme_flutter/screens/learning/addition_problem_bank.dart';
import 'package:mneme_flutter/screens/learning/homework_quick_add_proxy_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final inserts = <String, Map<String, dynamic>>{};
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(
        {'active_academy_id': 'test-academy'});
    await Supabase.initialize(
      url: 'https://example.invalid',
      anonKey: 'test-only',
      httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          inserts[request.url.pathSegments.last] =
              jsonDecode(request.body) as Map<String, dynamic>;
        }
        return http.Response('[]', 200, request: request,
            headers: {'content-type': 'application/json'});
      }),
      authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(), detectSessionInUri: false),
    );
  });
  tearDownAll(() => Supabase.instance.dispose());
  test('시간제 유리수 과제를 목록에 저장하면 과정과 평가 설정을 보존한다', () async {
    final content = jsonEncode({
      'kind': ArithmeticOp.rationalDiv.assessmentKind,
      'stop': 'time',
      'items': [],
      'scope': {'rationalCourse': 'elementary'},
    });
    await saveDialogPayloadAsLibrary({
      'groupTitle': '유리수 나눗셈',
      'flowName': '연산',
      'items': [
        {'type': '앱', 'title': '유리수 나눗셈', 'content': content}
      ],
    });
    expect(inserts['pb_documents']?['curriculum_code'], 'rev_2022');
    expect(inserts['pb_export_presets']?['render_config']['libraryContent'],
        content);
  });
  testWidgets('과제 추가에서 연산 플로우를 골라 유리수 과제를 학생용 형식으로 배정한다', (tester) async {
    tester.view.physicalSize = const Size(1366, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Map<String, dynamic>? submitted;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                    body: TextButton(
                  child: const Text('열기'),
                  onPressed: () async {
                    submitted = await showDialog<Map<String, dynamic>>(
                      context: context,
                      builder: (_) => const HomeworkQuickAddProxyDialog(
                        studentId: 'student-test',
                        flows: [
                          StudentFlow(id: 'concept', name: '개념', enabled: true),
                          StudentFlow(
                              id: 'arithmetic', name: '연산', enabled: true),
                        ],
                      ),
                    );
                  },
                )))));
    Future<void> tap(String label) async {
      final button = find.text(label, findRichText: true);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await tap('열기');
    expect(find.text('트레이닝', findRichText: true), findsNothing);
    await tap('연산');
    await tap('트레이닝');
    for (final op in ArithmeticOp.values) {
      expect(find.text(op.naturalLabel), findsOneWidget);
    }
    await tap('개념');
    expect(find.text('유리수 나눗셈'), findsNothing);
    await tap('연산');
    await tap('트레이닝');
    await tap('유리수 나눗셈');
    await tap('초등');
    await tap('과제 내기');
    expect(submitted?['flowId'], 'arithmetic');
    expect(submitted?['studentId'], 'student-test');
    final row = (submitted!['items'] as List).single as Map;
    expect(row['type'], '앱');
    final settings =
        AdditionAssessmentSettings.tryRead(row['content'] as String)!;
    expect(settings.operation, ArithmeticOp.rationalDiv);
    final plan = jsonDecode(row['content'] as String) as Map;
    expect(plan['scope']['rationalCourse'], 'elementary');
    expect(settings.timeLimitSec, 300);
  });
}
