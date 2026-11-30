import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:ygg_figure/ygg_figure.dart';

List<Map<String, dynamic>> objects(String name) {
  final figure = jsonDecode(File('figures/kice/kice-$name-1.json').readAsStringSync());
  return (figure['objects'] as List).cast<Map<String, dynamic>>();
}

void main() {
  Scene render(String name) {
    final file = File('figures/kice/kice-$name-1.json');
    return buildFigure(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
  }

  test('2016년 6월 나형 18번 함수는 왼쪽 끝부터 한 번만 지난다', () {
    final scene = render('2016-06-na-18');
    final curve = scene.items.whereType<PathItem>().singleWhere((p) => p.source == 'f');
    final points = curve.path.flatten(.05).single;
    for (var i = 1; i < points.length; i++) {
      expect(points[i].x, greaterThan(points[i - 1].x));
    }
  });

  test('2022년 6월 공통 13번 계단은 두 지수곡선 사이에서 수직과 수평을 번갈아 잇는다', () {
    final scene = render('2022-06-common-13');
    final steps = scene.items.whereType<PathItem>().where((p) => p.stroke?.width == .17);
    final edges = steps.map((p) => p.path.pts).toList();
    expect(edges.length, greaterThanOrEqualTo(10));
    for (final edge in edges) {
      expect(edge, hasLength(2));
      final dx = (edge.first.x - edge.last.x).abs();
      final dy = (edge.first.y - edge.last.y).abs();
      expect(dx < .00001 || dy < .00001, isTrue);
    }
    for (var i = 1; i < edges.length - 1; i++) {
      expect(edges[i - 1].last.distanceTo(edges[i].first), lessThan(.00001));
    }
  });

  test('2026년 6월 공통 4번 우극한 가지가 열린 점에서 시작하여 닫힌 점까지 내려간다', () {
    final scene = render('2026-06-common-4');
    final curves = scene.items.whereType<PathItem>().where((p) =>
        p.stroke != null && p.fill == null && p.path.cmds.length > 4).toList();
    expect(curves, hasLength(2));
    final pieces = curves.map((p) => p.path.flatten(.05).single).toList()
      ..sort((a, b) => a.first.x.compareTo(b.first.x));
    expect(pieces.first.last.distanceTo(pieces.last.first), lessThan(.00001));
    for (final piece in pieces) {
      for (var i = 1; i < piece.length; i++) {
        expect(piece[i].x, greaterThan(piece[i - 1].x));
        expect(piece[i].y, greaterThanOrEqualTo(piece[i - 1].y));
      }
    }
    final dots = scene.items.whereType<PathItem>().where((p) => p.layer == 30);
    for (final endpoint in [pieces.first.first, pieces.last.last]) {
      expect(dots.any((p) {
        final rim = p.path.flatten(.025).single;
        final xs = rim.map((q) => q.x).toList()..sort();
        final ys = rim.map((q) => q.y).toList()..sort();
        final center = P((xs.first + xs.last) / 2, (ys.first + ys.last) / 2);
        return center.distanceTo(endpoint) < .015;
      }), isTrue);
    }
  });

  test('2021년 6월 공통 12번 길이 표시는 삼각형의 꼭짓점에 닿고 숫자 양쪽에서 매끄럽다', () {
    final scene = objects('2021-06-common-12');
    final guides = scene.where((o) => o['line'] == 'dashed');
    expect(guides, hasLength(2));
    final ends = <String>{};
    for (final guide in guides) {
      final path = guide['path'] as List;
      final segments = path.skip(1).cast<Map>();
      ends.add('${path.first}-${segments.last['to']}');
      for (var i = 1; i < segments.length; i++) {
        final before = segments.elementAt(i - 1);
        final after = segments.elementAt(i);
        final join = before['to'] as List;
        final incoming = (before['controls'] as List).last as List;
        final outgoing = (after['controls'] as List).first as List;
        for (final axis in [0, 1]) {
          expect(join[axis] - incoming[axis], closeTo(outgoing[axis] - join[axis], .001));
        }
      }
    }
    expect(ends, {'B-A', 'A-C'});
    for (final number in ['4', '5']) {
      expect(scene.singleWhere((o) => o['text'] == number)['bg'], isTrue);
    }
  });

  test('2021년 6월 미적분 26번 반복 도형에서 아랫부채꼴의 대각선이 윗부채꼴의 끝까지 이어진다', () {
    final scene = objects('2021-06-calculus-26');
    final points = {for (final o in scene.where((o) => o['type'] == 'point')) o['id']: o['at']};
    P position(String id) {
      final at = points[id];
      if (at is String) return position(at);
      return P((at[0] as num).toDouble(), (at[1] as num).toDouble());
    }
    final origin = position('O1'), lower = position('B1'), upper = position('A2');
    expect(scene.any((o) => o['type'] == 'segment' && o['from'] == 'B1' && o['to'] == 'A2'), isTrue);
    final axis = upper - origin;
    final offset = lower - origin;
    expect(axis.cross(offset).abs() / axis.length, lessThan(.1));
    expect(offset.dot(axis), inExclusiveRange(0, axis.dot(axis)));
    expect(position('O2').distanceTo(position('U1')), lessThan(.001));
  });
}

