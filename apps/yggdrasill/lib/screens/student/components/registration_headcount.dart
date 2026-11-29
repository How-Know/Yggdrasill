/// 등록 현황 꺾은선. 재원생은 등록일부터, 보관 중인 퇴원생은 등록일부터 퇴원일까지 센다.
class EnrollmentEvent {
  const EnrollmentEvent({
    required this.studentId,
    this.joined,
    this.left,
  });

  final String studentId;
  final DateTime? joined;

  /// 없으면 아직 재원.
  final DateTime? left;
}

class EnrollmentSpan {
  const EnrollmentSpan({required this.joined, this.left});

  final DateTime joined;
  final DateTime? left;
}

class HeadcountPoint {
  const HeadcountPoint({required this.day, required this.count});

  final DateTime day;
  final int count;
}

DateTime headcountDay(DateTime value) {
  final local = value.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// 지금 재원인 학생의 옛 퇴원 기록은 빼서 같은 기간을 두 번 세지 않는다.
List<EnrollmentSpan> enrollmentSpans({
  required List<EnrollmentEvent> current,
  required List<EnrollmentEvent> archived,
}) {
  final currentIds = <String>{
    for (final event in current)
      if (event.studentId.isNotEmpty) event.studentId,
  };
  final spans = <EnrollmentSpan>[];
  for (final event in current) {
    final joined = event.joined;
    if (joined == null) continue;
    spans.add(EnrollmentSpan(joined: joined));
  }
  for (final event in archived) {
    if (event.studentId.isNotEmpty && currentIds.contains(event.studentId)) {
      continue;
    }
    final joined = event.joined;
    final left = event.left;
    if (joined == null || left == null) continue;
    if (headcountDay(left).isBefore(headcountDay(joined))) continue;
    spans.add(EnrollmentSpan(joined: joined, left: left));
  }
  return spans;
}

int headcountOn(List<EnrollmentSpan> spans, DateTime day) {
  final target = headcountDay(day);
  var count = 0;
  for (final span in spans) {
    if (headcountDay(span.joined).isAfter(target)) continue;
    final left = span.left;
    if (left != null && headcountDay(left).isBefore(target)) continue;
    count += 1;
  }
  return count;
}

/// 45일 이하는 하루, 180일 이하는 일주일, 그 이상은 한 달.
List<HeadcountPoint> buildHeadcountSeries({
  required List<EnrollmentSpan> spans,
  required DateTime start,
  required DateTime end,
}) {
  final startDay = headcountDay(start);
  final endDay = headcountDay(end);
  if (endDay.isBefore(startDay)) return const [];

  final points = <HeadcountPoint>[];
  var day = startDay;
  while (!day.isAfter(endDay)) {
    points.add(HeadcountPoint(day: day, count: headcountOn(spans, day)));
    if (day == endDay) break;
    var next = _advance(day, startDay, endDay);
    if (!next.isAfter(day)) break;
    if (next.isAfter(endDay)) next = endDay;
    day = next;
  }
  return points;
}

DateTime _advance(DateTime day, DateTime startDay, DateTime endDay) {
  final spanDays = endDay.difference(startDay).inDays;
  if (spanDays <= 45) return day.add(const Duration(days: 1));
  if (spanDays <= 180) return day.add(const Duration(days: 7));
  return DateTime(day.year, day.month + 1, day.day);
}

String headcountChangeLabel(int startCount, int endCount) {
  final delta = endCount - startCount;
  if (delta == 0) return '시작 $startCount명, 끝 $endCount명';
  if (delta > 0) {
    return '시작 $startCount명, 끝 $endCount명, $delta명 늘었습니다';
  }
  return '시작 $startCount명, 끝 $endCount명, ${-delta}명 줄었습니다';
}
