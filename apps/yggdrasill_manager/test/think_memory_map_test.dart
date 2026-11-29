import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yggdrasill_manager/screens/think/think_memory_map.dart';
import 'package:yggdrasill_manager/services/think/think_models.dart';

void main() {
  testWidgets('지도에서 기억을 찾고 후보의 두 원문을 열어 편집한다', (tester) async {
    const memories = [
      ThinkMemory(
        id: 'first',
        kind: ThinkMemoryKind.principle,
        status: ThinkMemoryStatus.active,
        title: '질문 먼저',
        content: '막힌 부분부터 묻는다. 이유를 확인한다.',
        version: 1,
        tags: ['해설'],
      ),
      ThinkMemory(
        id: 'second',
        kind: ThinkMemoryKind.decision,
        status: ThinkMemoryStatus.active,
        title: '절차 먼저',
        content: '풀이 절차를 제시한다.',
        version: 1,
        tags: ['해설'],
      ),
      ThinkMemory(
        id: 'archived',
        kind: ThinkMemoryKind.note,
        status: ThinkMemoryStatus.archived,
        title: '예전 기준',
        content: '보관된 설명.',
        version: 1,
        tags: ['해설'],
      ),
    ];
    String? selected;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: ThinkMemoryMap(
        memories: memories,
        loading: false,
        error: null,
        onRefresh: () {},
        onOpenMemory: (id) => selected = id,
      ),
    )));

    expect(find.text('전체 3건'), findsOneWidget);
    expect(find.text('막힌 부분부터 묻는다.'), findsOneWidget);
    expect(find.text('예전 기준'), findsNothing);
    await tester.tap(find.text('질문 먼저'));
    expect(selected, 'first');

    await tester.tap(find.text('충돌 검토'));
    await tester.pumpAndSettle();
    expect(find.text('비교 전 · 확정 2건'), findsOneWidget);
    await tester.tap(find.text('후보 찾기'));
    await tester.pumpAndSettle();
    expect(find.text('확정 2건 · 비교 후보 1쌍'), findsOneWidget);
    await tester.tap(find.text('질문 먼저 ↔ 절차 먼저'));
    await tester.pumpAndSettle();
    expect(find.text('막힌 부분부터 묻는다. 이유를 확인한다.'), findsOneWidget);
    expect(find.text('풀이 절차를 제시한다.'), findsOneWidget);
    await tester.tap(find.text('편집·보관').last);
    expect(selected, 'second');
  });
}
