import 'package:flutter_test/flutter_test.dart';
import 'package:mneme_flutter/screens/student/components/registration_headcount.dart';

void main() {
  test('기간 안에 등록한 재원생은 그 날부터 센다', () {
    final spans = enrollmentSpans(
      current: [
        EnrollmentEvent(
          studentId: 'a',
          joined: DateTime(2026, 1, 2, 15),
        ),
      ],
      archived: const [],
    );
    final points = buildHeadcountSeries(
      spans: spans,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 1, 3),
    );

    expect(points.map((point) => point.count), [0, 1, 1]);
    expect(headcountChangeLabel(0, 1), '시작 0명, 끝 1명, 1명 늘었습니다');
  });

  test('퇴원일은 포함하고 다음 날부터 빠진다', () {
    final spans = enrollmentSpans(
      current: const [],
      archived: [
        EnrollmentEvent(
          studentId: 'gone',
          joined: DateTime(2025, 12, 1),
          left: DateTime(2026, 1, 2, 9),
        ),
      ],
    );
    final points = buildHeadcountSeries(
      spans: spans,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 1, 3),
    );

    expect(points.map((point) => point.count), [1, 1, 0]);
    expect(headcountChangeLabel(1, 0), '시작 1명, 끝 0명, 1명 줄었습니다');
  });

  test('복원된 학생의 옛 퇴원 기록은 다시 세지 않는다', () {
    const id = 'back';
    final spans = enrollmentSpans(
      current: [
        EnrollmentEvent(studentId: id, joined: DateTime(2025, 3, 1)),
      ],
      archived: [
        EnrollmentEvent(
          studentId: id,
          joined: DateTime(2025, 3, 1),
          left: DateTime(2026, 1, 2),
        ),
      ],
    );
    final points = buildHeadcountSeries(
      spans: spans,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 1, 3),
    );

    expect(spans, hasLength(1));
    expect(points.map((point) => point.count), [1, 1, 1]);
    expect(headcountChangeLabel(1, 1), '시작 1명, 끝 1명');
  });

  test('등록일이 없는 퇴원 기록과 퇴원보다 늦은 등록일은 뺀다', () {
    final spans = enrollmentSpans(
      current: const [],
      archived: [
        const EnrollmentEvent(studentId: 'no-join', left: null),
        EnrollmentEvent(
          studentId: 'bad',
          joined: DateTime(2026, 2, 1),
          left: DateTime(2026, 1, 1),
        ),
      ],
    );
    expect(spans, isEmpty);
  });

  test('긴 기간은 일주일 간격이고 마지막 날은 넣는다', () {
    final points = buildHeadcountSeries(
      spans: const [],
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 3, 15),
    );

    expect(points.first.day, DateTime(2026, 1, 1));
    expect(points[1].day, DateTime(2026, 1, 8));
    expect(points.last.day, DateTime(2026, 3, 15));
  });
}
