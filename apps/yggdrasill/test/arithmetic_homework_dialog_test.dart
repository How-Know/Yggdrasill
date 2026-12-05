import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mneme_flutter/models/student_flow.dart';
import 'package:mneme_flutter/screens/learning/addition_problem_bank.dart';
import 'package:mneme_flutter/screens/learning/homework_quick_add_proxy_dialog.dart';
import 'package:mneme_flutter/services/homework_store.dart';
import 'package:mneme_flutter/widgets/left_side_sheet/favorite_templates_panel.dart';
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
        final table = request.url.pathSegments.last;
        final row = inserts[table];
        var response = '[]';
        if (request.method == 'POST') {
          inserts[table] = jsonDecode(request.body) as Map<String, dynamic>;
        } else if (request.method == 'GET' && row != null) {
          response = jsonEncode([
            {'id': 'preset-test', ...row}
          ]);
        }
        return http.Response(response, 200,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
      authOptions: const FlutterAuthClientOptions(
          localStorage: EmptyLocalStorage(), detectSessionInUri: false),
    );
  });
  setUp(inserts.clear);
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
  testWidgets('미리 만든 과제 탭에서 유리수 과제를 저장하고 학생 카드로 드래그한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    HomeworkRecentTemplate? dropped;
    final localGateway = MockClient((request) async {
      // 교사용 PC에서 로컬 게이트웨이를 실행하지 않은 경우도 포함한다.
      throw http.ClientException('connection refused', request.url);
    });
    await http.runWithClient(
      () => tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Row(children: [
            const SizedBox(
                width: 350, child: FavoriteTemplatesPanel(containerWidth: 350)),
            Expanded(
              child: DragTarget<HomeworkRecentTemplate>(
                onAcceptWithDetails: (details) => dropped = details.data,
                builder: (_, __, ___) => const ColoredBox(
                  color: Colors.white,
                  child: Center(child: Text('학생 카드')),
                ),
              ),
            ),
          ]),
        ),
      )),
      () => localGateway,
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final match = find.text(text, findRichText: true);
      await tester.ensureVisible(match);
      await tester.tap(match);
      await tester.pumpAndSettle();
    }

    await tap('연산 과제 만들기');
    await tap('유형 지정');
    for (final operation in ArithmeticOp.values) {
      expect(find.text(operation.naturalLabel), findsOneWidget);
    }
    await tap('유리수 나눗셈');
    await tap('초등');
    await tap('3분');
    await tap('목록에 저장');
    expect(
        inserts.keys, unorderedEquals(['pb_documents', 'pb_export_presets']));
    final card = find.byType(Draggable<HomeworkRecentTemplate>);
    expect(card, findsOneWidget);
    final from = tester.getCenter(card);
    await tester.dragFrom(from, tester.getCenter(find.text('학생 카드')) - from);
    await tester.pumpAndSettle();
    expect(dropped?.title, '유리수 나눗셈 테스트 3분');
    expect(dropped?.isGroup, isTrue);
    expect(dropped?.primaryPreferredFlowName, '연산');
    final part = dropped!.parts.single;
    expect(part.type, '앱');
    expect(part.timeLimitMinutes, 3);
    final content = part.content!;
    expect(AdditionAssessmentSettings.tryRead(content)?.operation,
        ArithmeticOp.rationalDiv);
    expect(jsonDecode(content)['scope']['rationalCourse'], 'elementary');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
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
    await tap('유형 지정');
    for (final op in ArithmeticOp.values) {
      expect(find.text(op.naturalLabel), findsOneWidget);
    }
    await tap('개념');
    expect(find.text('유리수 나눗셈'), findsNothing);
    await tap('연산');
    await tap('트레이닝');
    await tap('유형 지정');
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
