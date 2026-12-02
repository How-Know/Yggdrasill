import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:test/test.dart';
import 'package:ygg_figure/src/io/library.dart';
import 'package:ygg_figure/ygg_figure.dart';

double _eval(String source, [Map<String, double> vars = const {}]) => Expr.parse(source).eval((n) => vars[n]);

Iterable<File> _examFigures() sync* {
  for (final group in ['csat', 'kice', 'edu']) {
    final dir = Directory('figures/$group');
    if (dir.existsSync()) yield* dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
  }
}

Map<String, dynamic> _doc(List<Map<String, dynamic>> objects, {Map<String, dynamic>? params}) => {
      'format': figureFormat,
      'canvas': {
        'width': 40,
        'height': 40,
        'origin': [20, 20],
        'unit': 10,
      },
      if (params != null) 'params': params,
      'objects': objects,
    };

/// 이름으로 찾은 조각의 첫 점(mm, 왼쪽 위 기준).
P _first(Scene scene, String source) => scene.items.whereType<PathItem>().firstWhere((i) => i.source == source).path.pts.first;

void main() {
  // 수능 삽화는 저장소의 부품 묶음(figures/parts)을 쓴다.
  setUpAll(() => loadPartLibraries(Directory('figures/parts')));

  group('수식', () {
    test('사칙연산과 우선순위', () {
      expect(_eval('1+2*3'), 7);
      expect(_eval('-2^2'), -4);
      expect(_eval('2^-1'), 0.5);
      expect(_eval('(1+2)*3'), 9);
    });

    test('곱하기 생략', () {
      expect(_eval('2x', {'x': 3}), 6);
      expect(_eval('2x^2', {'x': 3}), 18);
      expect(_eval('3(x+1)', {'x': 1}), 6);
      expect(_eval('2sin(pi/2)'), closeTo(2, 1e-12));
    });

    test('함수와 상수', () {
      expect(_eval('sqrt(16)+abs(-2)'), 6);
      expect(_eval('ln(e)'), closeTo(1, 1e-12));
      expect(_eval('log(100)'), closeTo(2, 1e-12));
      expect(_eval('log(2, 8)'), closeTo(3, 1e-12));
      expect(_eval('(-8)^(1/3)'), closeTo(-2, 1e-12));
    });

    test('모르는 이름은 오류', () {
      expect(() => _eval('a+1'), throwsA(isA<ExprError>()));
    });
  });

  group('관계', () {
    test('길이 표시의 베지에 조각은 공통 꼭짓점에서 시작하고 끝난다', () {
      final scene = buildFigure(_doc([
        {'type': 'point', 'id': 'A', 'at': [-1, 0]},
        {'type': 'point', 'id': 'B', 'at': [1, 0]},
        {
          'type': 'path',
          'id': 'guide',
          'line': 'dashed',
          'path': [
            'A',
            {
              'controls': [[-1, 1], [1, 1]],
              'to': 'B',
            },
          ],
        },
      ]));
      final guide = scene.items.whereType<PathItem>().single;
      expect(guide.stroke!.dash, isNotEmpty);
      expect(guide.path.pts.first.x, 10);
      expect(guide.path.pts.last.x, 30);
      expect(guide.path.pts.first.y, guide.path.pts.last.y);
      expect(guide.path.pts.any((p) => p.y < guide.path.pts.first.y), isTrue);
    });

    test('동그란 점선은 길이 0 인 토막에 둥근 끝을 씌워 그리고, 흰 바탕 여백은 글자마다 정한다', () {
      final scene = buildFigure(_doc([
        {'type': 'segment', 'id': 's', 'from': [-1, 0], 'to': [1, 0], 'line': 'dotted'},
        {'type': 'label', 'id': 'brk', 'at': [0, 0], 'text': '\\approx', 'offset': [0, 0], 'bg': true, 'bg_pad': -0.3},
      ]));
      final stroke = scene.items.whereType<PathItem>().single.stroke!;
      expect(stroke.dash!.first, 0);
      expect(stroke.dash!.last, greaterThan(stroke.width));
      expect(stroke.roundCap, isTrue);
      final tikz = sceneToTikz(scene);
      expect(tikz, contains('line cap=round'));
      expect(tikz, contains('inner sep=-0.3mm,fill=white'));
    });

    test('벡터의 화살촉을 키워도 끝점은 그대로이고 몸통은 촉 안에서 끝난다', () {
      List<PathItem> arrow(double scale) => buildFigure(_doc([
            {'type': 'segment', 'from': [-1, 0], 'to': [1, 0], 'arrow': 'end', 'arrow_size': scale},
          ])).items.whereType<PathItem>().toList();
      final small = arrow(1);
      final large = arrow(1.5);
      final head = large.singleWhere((p) => p.fill != null);
      final tip = head.path.pts.map((p) => p.x).reduce(math.max);
      expect(tip, 30);
      final shaft = large.singleWhere((p) => p.stroke != null);
      expect(shaft.path.pts.last.x, lessThan(small.singleWhere((p) => p.stroke != null).path.pts.last.x));
      expect(shaft.path.pts.last.x, greaterThan(head.path.pts.map((p) => p.x).reduce(math.min)));
    });

    test('교점·중점·수선의 발은 관계대로 정해진다', () {
      final scene = buildFigure(_doc([
        {'id': 'A', 'type': 'point', 'at': [0, 0]},
        {'id': 'B', 'type': 'point', 'at': [1, 0]},
        {'id': 'C', 'type': 'point', 'at': [0, 1]},
        {'id': 'k', 'type': 'circle', 'center': 'A', 'radius': 1, 'draw': false},
        {'id': 'M', 'type': 'midpoint', 'of': ['B', 'C'], 'dot': 'small'},
        {'id': 'X', 'type': 'intersect', 'of': ['k', ['A', 'M']], 'near': 'M', 'dot': 'small'},
        {'id': 'H', 'type': 'foot', 'from': 'A', 'to': ['B', 'C'], 'dot': 'small'},
      ]));
      // 점은 반지름 0.4mm 의 원으로 그려지고, 첫 점은 중심에서 오른쪽으로 반지름만큼 떨어진 곳이다.
      final m = _first(scene, 'M'), x = _first(scene, 'X'), h = _first(scene, 'H');
      expect(m.x, closeTo(20 + 5 + 0.4, 1e-6));
      expect(m.y, closeTo(20 - 5, 1e-6));
      expect(x.x, closeTo(20 + 10 * math.sqrt1_2 + 0.4, 1e-6));
      expect(h.x, closeTo(m.x, 1e-6)); // 직각이등변삼각형이라 수선의 발이 중점과 같다.
    });

    test('변수를 바꾸면 관계에 걸린 점이 따라 움직인다', () {
      final doc = _doc([
        {'id': 'f', 'type': 'function', 'expr': 'a*x^2', 'domain': [-1, 1], 'draw': false},
        {'id': 'P', 'type': 'on', 'of': 'f', 'x': 1, 'dot': 'small'},
      ], params: {'a': 1});
      final before = _first(buildFigure(doc), 'P');
      final after = _first(buildFigure(doc, params: {'a': 0.5}), 'P');
      expect(before.y, closeTo(10, 1e-6));
      expect(after.y, closeTo(15, 1e-6));
    });

    test('함수와 직선의 교점', () {
      final scene = buildFigure(_doc([
        {'id': 'f', 'type': 'function', 'expr': 'x^2', 'domain': [-1.5, 1.5], 'draw': false},
        {'id': 'P', 'type': 'intersect', 'of': ['f', [[0, 1], [1, 1]]], 'near': [1, 1], 'dot': 'small'},
      ]));
      expect(_first(scene, 'P').x, closeTo(20 + 10 + 0.4, 1e-5));
    });

    test('공간의 점은 정한 방향으로 비춘다', () {
      final doc = _doc([
        {'id': 'A', 'type': 'point', 'at': [1, 1, 1], 'dot': 'small'},
      ])
        ..['projection'] = {
          'x': [1, 0],
          'y': [0.5, 0.5],
          'z': [0, 1],
        };
      final a = _first(buildFigure(doc), 'A');
      expect(a.x, closeTo(20 + 15 + 0.4, 1e-6));
      expect(a.y, closeTo(20 - 15, 1e-6));
    });

    test('단면의 투영 배율은 공간에서 구한 중점과 함수의 실제 좌표를 보존한다', () {
      final doc = _doc([
        {'type': 'point', 'id': 'A', 'at': [0, 0, 0]},
        {'type': 'point', 'id': 'B', 'at': [2, 2, 2]},
        {'type': 'midpoint', 'id': 'M', 'of': ['A', 'B']},
        {'type': 'point', 'id': 'N', 'at': ['M.x', 'M.y', 'M.z']},
        {'type': 'parametric', 'id': 'edge', 'x': 't', 'y': 't', 'z': 't', 't': [1, 2]},
      ])..['projection'] = {
        'x': [1, 0], 'y': [0.5, 0], 'z': [0, 1], 'section_scale': '1-x/4',
      };
      final layout = layoutFigure(doc);
      final m = layout.points['M']!;
      expect(m.x, closeTo(33.75, 1e-6));
      expect(m.y, closeTo(12.5, 1e-6));
      expect(layout.points['N']!.distanceTo(m), lessThan(1e-6));
      expect(_first(layout.scene, 'edge').distanceTo(m), lessThan(1e-6));
    });

    test('성립하지 않는 관계는 어느 요소인지 알려 준다', () {
      expect(
        () => buildFigure(_doc([
          {'id': 'k', 'type': 'circle', 'center': [0, 0], 'radius': 1},
          {'id': 'X', 'type': 'intersect', 'of': ['k', [[0, 2], [1, 2]]]},
        ])),
        throwsA(isA<FigureError>().having((e) => e.objectId, 'objectId', 'X')),
      );
    });
  });

  group('출력', () {
    test('2021년 9월 미적분 27번의 각 삼등분점과 직각 표시는 축소해도 읽을 수 있다', () {
      final doc = jsonDecode(File('figures/kice/kice-2021-09-calculus-27-3.json').readAsStringSync()) as Map<String, dynamic>;
      for (final scale in [1.0, 0.78]) {
        final scene = buildFigure(doc, scale: scale);
        final paths = scene.items.whereType<PathItem>();
        // R₁의 한 꼭짓점과 R₂의 두 꼭짓점에 각각 세 개씩 찍는다.
        expect(paths.where((p) => p.fill == 0 && p.stroke == null), hasLength(9));
        final squares = paths.where((p) => p.source == 'squareAtF').toList();
        expect(squares, hasLength(3));
        for (final mark in squares) {
          final points = mark.path.flatten(0.1).single;
          final side = points.map((p) => p.x).reduce(math.max) - points.map((p) => p.x).reduce(math.min);
          expect(side, greaterThanOrEqualTo(1.99));
        }
        final labels = scene.items.whereType<TextItem>().map((t) => t.tex).toList();
        expect(labels.where((s) => s == r'\mathrm{D}_{2}'), hasLength(1));
        expect(labels, isNot(contains(r'\mathrm{H}_{2}')));
      }
    });

    test('같은 그림은 언제나 같은 글자열이 된다', () {
      final doc = _doc([
        {'type': 'axes', 'x': [-1.8, 1.8], 'y': [-1.8, 1.8]},
        {'id': 'f', 'type': 'function', 'expr': 'sin(3x)', 'domain': [-1.5, 1.5]},
        {'id': 'A', 'type': 'point', 'at': [1, 1], 'label': 'NE'},
      ]);
      expect(sceneToTikz(buildFigure(doc)), sceneToTikz(buildFigure(doc)));
    });

    test('그림판 크기와 판 번호가 출력에 적힌다', () {
      final scene = buildFigure(_doc([
        {'id': 'A', 'type': 'point', 'at': [0, 0], 'label': 'N'},
      ]));
      expect(scene.width, 40);
      expect(scene.height, 40);
      final tikz = sceneToTikz(scene);
      expect(tikz, contains('engine=$engineVersion'));
      expect(tikz, contains('style=${FigureStyle.latest.name}'));
      expect(tikz, contains(r'\mathrm{A}'));
    });

    test('라벨 미세 이동은 관계와 따로 적는다', () {
      final doc = _doc([
        {'id': 'A', 'type': 'point', 'at': [0, 0], 'label': 'N'},
      ]);
      final before = buildFigure(doc).items.whereType<TextItem>().single.pos;
      doc['label_nudge'] = {
        'A': [1, 2],
      };
      final after = buildFigure(doc).items.whereType<TextItem>().single.pos;
      expect(after.x - before.x, closeTo(1, 1e-9));
      expect(after.y - before.y, closeTo(-2, 1e-9)); // 위쪽이 +, 화면에서는 y 가 줄어든다.
    });

    test('모르는 그림체 규격은 받지 않는다', () {
      expect(() => buildFigure({'style': 'unknown-1', 'objects': []}), throwsArgumentError);
    });
  });

  group('부품', () {
    Map<String, dynamic> withParts(List<Map<String, dynamic>> objects, {Map<String, dynamic>? nudge}) => {
          ..._doc(objects),
          'parts': {
            'bar': [
              {'id': 's', 'type': 'segment', 'from': [0, 0], 'to': [1, 0]},
            ],
            'stage': [
              {'id': 'A#{k}', 'type': 'point', 'at': [1, 0], 'label': 'E'},
              {'id': 'e#{k}', 'type': 'segment', 'from': [0, 0], 'to': 'A#{k}'},
            ],
          },
          if (nudge != null) 'label_nudge': nudge,
        };

    test('옮기고 키워서 그린다', () {
      final scene = buildFigure(withParts([
        {'id': 'u', 'type': 'use', 'part': 'bar', 'at': [1, 1], 'scale': 0.5},
      ]));
      final pts = scene.items.whereType<PathItem>().firstWhere((i) => i.source == 's').path.pts;
      expect(pts.first.x, closeTo(30, 1e-9));
      expect(pts.first.y, closeTo(10, 1e-9));
      expect(pts.last.x, closeTo(35, 1e-9));
      expect(pts.last.y, closeTo(10, 1e-9));
    });

    test('되풀이하면 단계마다 닮음 변환이 거듭되고 이름의 #{k} 가 바뀐다', () {
      final scene = buildFigure(withParts([
        {'id': 'u', 'type': 'use', 'part': 'stage', 'count': 3, 'step': {'scale': 0.5, 'about': [0, 0]}},
      ]));
      final texts = scene.items.whereType<TextItem>().toList();
      expect(texts.map((t) => t.key), ['u.1/A1', 'u.2/A2', 'u.3/A3']);
      expect(texts.map((t) => t.tex), [r'\mathrm{A}_{1}', r'\mathrm{A}_{2}', r'\mathrm{A}_{3}']);
      // 세 번째 단계의 선분 끝은 (1/4, 0).
      final end = scene.items.whereType<PathItem>().firstWhere((i) => i.source == 'e3').path.pts.last;
      expect(end.x, closeTo(22.5, 1e-9));
      expect(end.y, closeTo(20, 1e-9));
    });

    test('돌린 부품도 제자리에 놓인다', () {
      final scene = buildFigure(withParts([
        {'id': 'u', 'type': 'use', 'part': 'bar', 'at': [1, 0], 'rotate': 90},
      ]));
      final pts = scene.items.whereType<PathItem>().firstWhere((i) => i.source == 's').path.pts;
      expect(pts.last.x, closeTo(30, 1e-9));
      expect(pts.last.y, closeTo(10, 1e-9));
    });

    test('같은 부품을 두 번 써도 라벨을 따로 옮길 수 있다', () {
      List<TextItem> labels(Map<String, dynamic>? nudge) => buildFigure(withParts([
            {'id': 'p1', 'type': 'use', 'part': 'stage', 'with': {'k': 1}, 'index': 'i'},
            {'id': 'p2', 'type': 'use', 'part': 'stage', 'at': [0, -1], 'with': {'k': 1}, 'index': 'i'},
          ], nudge: nudge))
              .items
              .whereType<TextItem>()
              .toList();
      final before = labels(null), after = labels({'p2/A1': [2, 0]});
      expect(before.map((t) => t.key), ['p1/A1', 'p2/A1']);
      expect(after[0].pos.x, closeTo(before[0].pos.x, 1e-9));
      expect(after[1].pos.x, closeTo(before[1].pos.x + 2, 1e-9));
    });

    test('부품 밖에서는 부품 안의 점을 쓸 수 없다', () {
      expect(
        () => buildFigure(withParts([
          {'id': 'u', 'type': 'use', 'part': 'stage', 'with': {'k': 1}, 'index': 'i'},
          {'type': 'segment', 'from': [0, 0], 'to': 'A1'},
        ])),
        throwsA(isA<FigureError>()),
      );
    });

    test('없는 부품은 오류', () {
      expect(
        () => buildFigure(withParts([
          {'type': 'use', 'part': 'nope'},
        ])),
        throwsA(isA<FigureError>()),
      );
    });
  });

  group('삽화 부품', () {
    test('본뜬 조각(shape)은 고리를 한 번에 칠하고 안쪽 고리는 구멍으로 둔다', () {
      final scene = buildFigure(_doc([
        {'id': 'ring', 'type': 'shape', 'fill': 0.5, 'd': 'M -1 -1 L 1 -1 1 1 -1 1 Z m 0.5 0.5 l 1 0 0 1 -1 0 z'},
      ]));
      final item = scene.items.whereType<PathItem>().single;
      expect(item.evenOdd, isTrue);
      expect(item.stroke, isNull);
      expect(item.path.cmds.where((c) => c == Cmd.move).length, 2);
      expect(item.path.cmds.where((c) => c == Cmd.close).length, 2);
      // 둘째 고리는 첫 고리의 시작점(-1,-1)에서 (0.5,0.5)만큼 간 곳에서 시작해 오른쪽으로 1 간다.
      expect(item.path.pts[4].x, closeTo(15, 1e-9));
      expect(item.path.pts[4].y, closeTo(25, 1e-9));
      expect(item.path.pts[5].x, closeTo(25, 1e-9));
      expect(sceneToTikz(scene), contains('even odd rule'));
    });

    test('shape 의 굽은 길은 앞 점을 기준으로 읽는다', () {
      final scene = buildFigure(_doc([
        {'id': 'bow', 'type': 'shape', 'line': 'thin', 'd': 'M 0 0 c 0 1 1 1 1 0'},
      ]));
      final item = scene.items.whereType<PathItem>().single;
      expect(item.fill, isNull);
      expect(item.path.cmds, [Cmd.move, Cmd.cubic]);
      expect(item.path.pts.last.x, closeTo(30, 1e-9));
      expect(item.path.pts.last.y, closeTo(20, 1e-9));
      expect(item.path.pts[1].y, closeTo(10, 1e-9));
    });

    test('M 으로 시작하지 않는 길은 오류', () {
      expect(
        () => buildFigure(_doc([
          {'type': 'shape', 'fill': 0.5, 'd': 'L 1 1'},
        ])),
        throwsA(isA<FigureError>()),
      );
    });

    Map<String, dynamic> withBar(List<Map<String, dynamic>> objects) => {
          ..._doc(objects),
          'parts': {
            'bar': [
              {'id': 's', 'type': 'segment', 'from': [0, 0], 'to': [1, 1]},
            ],
            'turned': [
              {'id': 'inner', 'type': 'use', 'part': 'bar', 'rotate': 30},
            ],
          },
        };

    test('부품을 가로·세로 따로 늘릴 수 있다', () {
      final scene = buildFigure(withBar([
        {'id': 'u', 'type': 'use', 'part': 'bar', 'at': [1, 0], 'stretch': [0.5, 2]},
      ]));
      final pts = scene.items.whereType<PathItem>().firstWhere((i) => i.source == 's').path.pts;
      expect(pts.first.x, closeTo(30, 1e-9));
      expect(pts.first.y, closeTo(20, 1e-9));
      expect(pts.last.x, closeTo(35, 1e-9));
      expect(pts.last.y, closeTo(0, 1e-9));
    });

    test('따로 늘린 부품 안에서 돌리면 오류', () {
      expect(
        () => buildFigure(withBar([
          {'id': 'u', 'type': 'use', 'part': 'turned', 'stretch': [0.5, 2]},
        ])),
        throwsA(isA<FigureError>()),
      );
    });

    test('부품 묶음에 넣어 둔 부품을 여러 그림이 함께 쓴다', () {
      registerPartLibrary('test-lib', {
        'tag': {
          'objects': [
            {'id': 'box', 'type': 'shape', 'fill': 'white', 'line': 'thin', 'd': 'M 0 0 L 1 0 1 1 0 1 Z'},
            {'id': 'number', 'type': 'label', 'at': [0.5, 0.5], 'text': '#{n}', 'color': 'white'},
          ],
        },
      });
      final doc = {
        ..._doc([
          {'id': 'a', 'type': 'use', 'part': 'tag', 'with': {'n': 7}},
          {'id': 'b', 'type': 'use', 'part': 'tag', 'at': [1, 0], 'with': {'n': 8}, 'override': {'number': {'offset': [0, 1]}}},
        ]),
        'library': ['test-lib'],
      };
      final scene = buildFigure(doc);
      final texts = scene.items.whereType<TextItem>().toList();
      expect(texts.map((t) => t.tex), ['7', '8']);
      expect(texts.map((t) => t.gray), [1.0, 1.0]);
      // 둘째 것만 숫자를 1mm 올렸다(그 자리의 것만 고친다).
      expect(texts[0].pos.y, closeTo(15, 1e-9));
      expect(texts[1].pos.y, closeTo(14, 1e-9));
      expect(sceneToTikz(scene), contains('text=white'));
      // 묶음을 적지 않은 그림에서는 그 부품이 보이지 않는다.
      expect(() => buildFigure(doc..remove('library')), throwsA(isA<FigureError>()));
    });

    test('읽어 두지 않은 부품 묶음을 적으면 오류', () {
      expect(
        () => buildFigure({
          ..._doc([
            {'type': 'use', 'part': 'tag'},
          ]),
          'library': 'no-such-lib',
        }),
        throwsA(isA<FigureError>()),
      );
    });

    test('원판 음영(shade)은 원 밖으로 나가지 않고 바깥 띠부터 칠한다', () {
      final scene = buildFigure(_doc([
        {'id': 'rim', 'type': 'circle', 'center': [0, 0], 'radius': 1, 'draw': false},
        {
          'id': 'glow',
          'type': 'shade',
          'of': 'rim',
          'center': [-0.4, 0.3],
          'steps': 10,
          'stops': [
            [0, 0.4],
            [1.5, 0.1],
          ],
        },
      ]));
      final bands = scene.items.whereType<PathItem>().where((i) => i.source == 'glow').toList();
      expect(bands.length, 10);
      // 밝기의 중심에서 멀수록 어둡고, 먼 띠가 먼저(아래에) 칠해진다.
      for (var i = 1; i < bands.length; i++) {
        expect(bands[i].fill!, greaterThan(bands[i - 1].fill!));
      }
      // 어느 띠도 원(가운데 (20,20)mm, 반지름 10mm) 밖으로 나가지 않는다.
      for (final band in bands) {
        for (final ring in band.path.flatten(0.5)) {
          for (final p in ring) {
            expect(p.distanceTo(const P(20, 20)), lessThan(10.01));
          }
        }
      }
      // 맨 아래 띠는 원 전체를 덮는다.
      final xs = bands.first.path.flatten(0.5).expand((r) => r).map((p) => p.x);
      expect(xs.reduce(math.min), closeTo(10, 0.01));
      expect(xs.reduce(math.max), closeTo(30, 0.01));
    });

    test('밝기가 같은 띠는 한 번만 칠한다', () {
      final scene = buildFigure(_doc([
        {'id': 'rim', 'type': 'circle', 'center': [0, 0], 'radius': 1, 'draw': false},
        {
          'id': 'flat',
          'type': 'shade',
          'of': 'rim',
          'steps': 10,
          'stops': [
            [0.8, 1],
            [1, 0.9],
          ],
        },
      ]));
      final bands = scene.items.whereType<PathItem>().where((i) => i.source == 'flat').toList();
      // 0.8 안쪽 여덟 띠는 모두 흰색이라 하나로 줄어든다.
      expect(bands.length, 3);
      expect(bands.last.fill, 1.0);
    });

    Map<String, dynamic> withCard(List<Map<String, dynamic>> objects, {Map<String, dynamic>? more}) => {
          ..._doc(objects),
          ...?more,
          'parts': {
            'card': {
              'defaults': {'pt': 14, 'n': 0},
              'objects': [
                {'id': 'edge', 'type': 'shape', 'fill': 'white', 'line': 'thin', 'd': 'M -1 -1 L 1 -1 1 1 -1 1 Z'},
                {'id': 'number', 'type': 'label', 'at': [0, 0], 'text': '#{n}', 'size': 'pt', 'offset': [1, 0], 'attach': true},
              ],
            },
          },
        };

    test('물건에 붙은 글자는 부품과 함께 돌고, 크기는 부품을 키워도 그대로다', () {
      final scene = buildFigure(withCard([
        {'id': 'a', 'type': 'use', 'part': 'card', 'with': {'n': 3}},
        {'id': 'b', 'type': 'use', 'part': 'card', 'scale': 2, 'rotate': 90, 'with': {'n': 4, 'pt': 12}},
      ]));
      final texts = scene.items.whereType<TextItem>().toList();
      final edges = scene.items.whereType<PathItem>().where((i) => i.stroke != null).toList();
      expect(texts.map((t) => t.tex), ['3', '4']);
      // 부품에 적어 둔 기본값(14pt)과 그 자리에서 준 값(12pt).
      expect(texts.map((t) => t.sizePt), [14.0, 12.0]);
      expect(texts.map((t) => t.rotateDeg), [0.0, closeTo(90, 1e-9)]);
      // 오른쪽으로 1mm 비켜 둔 글자가, 90도 돌린 카드에서는 위로 1mm 간다(배율과 상관없이 1mm).
      expect(texts[0].pos.x, closeTo(21, 1e-9));
      expect(texts[1].pos.x, closeTo(20, 1e-9));
      expect(texts[1].pos.y, closeTo(19, 1e-9));
      // 카드 모양은 두 배가 되지만 선 굵기는 그대로다.
      expect(edges[1].stroke!.width, edges[0].stroke!.width);
      expect(sceneToTikz(scene), contains('rotate=90'));
    });

    test('통째로 키우는 부품("whole")은 선 굵기와 글자도 함께 커진다', () {
      final scene = buildFigure(withCard([
        {'id': 'a', 'type': 'use', 'part': 'card', 'with': {'n': 3}},
        {'id': 'b', 'type': 'use', 'part': 'card', 'scale': 2, 'whole': true, 'with': {'n': 4}},
      ]));
      final texts = scene.items.whereType<TextItem>().toList();
      final edges = scene.items.whereType<PathItem>().where((i) => i.stroke != null).toList();
      expect(texts.map((t) => t.sizePt), [14.0, 28.0]);
      expect(texts[1].pos.x, closeTo(22, 1e-9));
      expect(edges[1].stroke!.width, closeTo(edges[0].stroke!.width * 2, 1e-9));
    });

    test('"z" 를 준 부품은 뒤에 적은 것보다 위에 그려진다', () {
      final scene = buildFigure(withCard([
        {'id': 'top', 'type': 'use', 'part': 'card', 'z': 100, 'with': {'n': 1}},
        {'id': 'under', 'type': 'use', 'part': 'card', 'with': {'n': 2}},
      ]));
      // 그리는 순서: 아래 카드의 모양과 글자가 먼저, 위 카드의 모양과 글자가 나중.
      expect(scene.items.whereType<TextItem>().map((t) => t.tex), ['2', '1']);
      expect(scene.items.last, isA<TextItem>());
      expect(scene.items.indexWhere((i) => i is PathItem && i.layer > 100), greaterThan(scene.items.indexWhere((i) => i is TextItem && i.tex == '2')));
    });

    test('글로 넘기는 값("words")은 숫자 대신 글자를 카드에 넣는다', () {
      final scene = buildFigure(withCard([
        {'id': 'a', 'type': 'use', 'part': 'card', 'words': {'n': 'A'}},
        {'id': 'b', 'type': 'use', 'part': 'card', 'with': {'n': 2}},
      ]));
      expect(scene.items.whereType<TextItem>().map((t) => t.tex), ['A', '2']);
    });

    test('글자의 "layer" 는 그리는 순서를 올리고, 모양의 "cast" 는 부품을 돌려도 종이 기준으로 민다', () {
      Map<String, dynamic> doc(num rotate) => {
            ..._doc([
              {'id': 'u', 'type': 'use', 'part': 'tile', 'rotate': rotate},
            ]),
            'parts': {
              'tile': [
                {'id': 'shadow', 'type': 'shape', 'fill': 0.5, 'd': 'M -1 -1 L 1 -1 1 1 -1 1 Z', 'cast': [0.5, -0.25]},
                {'id': 'face', 'type': 'shape', 'fill': 'white', 'd': 'M -1 -1 L 1 -1 1 1 -1 1 Z'},
                {'id': 'name', 'type': 'label', 'at': [0, 0], 'text': 'A', 'layer': 900},
              ],
            },
          };
      P centre(Scene s, int index) {
        final pts = s.items.whereType<PathItem>().toList()[index].path.pts;
        final xs = pts.map((p) => p.x), ys = pts.map((p) => p.y);
        return P((xs.reduce(math.min) + xs.reduce(math.max)) / 2, (ys.reduce(math.min) + ys.reduce(math.max)) / 2);
      }

      for (final rotate in [0, 90]) {
        final scene = buildFigure(doc(rotate));
        final shadow = centre(scene, 0), face = centre(scene, 1);
        // 오른쪽으로 0.5mm, 아래로 0.25mm(종이에서는 y 가 아래로 커진다).
        expect(shadow.x - face.x, closeTo(0.5, 1e-9));
        expect(shadow.y - face.y, closeTo(0.25, 1e-9));
        expect(scene.items.whereType<TextItem>().single.layer, 900);
      }
    });

    test('점이 아주 많은 그림만 칠하기 길을 빠른 명령으로 적는다', () {
      String ring(int count) {
        final b = StringBuffer();
        for (var i = 0; i < count; i++) {
          final a = 2 * math.pi * i / count;
          b.write('${i == 0 ? 'M' : 'L'} ${math.cos(a).toStringAsFixed(4)} ${math.sin(a).toStringAsFixed(4)} ');
        }
        return '${b}Z';
      }

      Map<String, dynamic> doc(int count) => _doc([
            {'id': 'blob', 'type': 'shape', 'fill': 0.5, 'd': ring(count)},
            {'id': 'edge', 'type': 'segment', 'from': [0, 0], 'to': [1, 0]},
          ]);
      final light = sceneToTikz(buildFigure(doc(200))), heavy = sceneToTikz(buildFigure(doc(7000)));
      expect(light, isNot(contains('pgfusepathqfill')));
      expect(light, contains(r'\path[fill=black!50,even odd rule]'));
      // 무거운 그림: 칠하기는 빠른 명령으로, 선은 여느 때처럼. 첫 점 (1, 0) 은 그림판의 (30mm, 20mm) 이고 세로 부호가 바뀐다.
      expect(heavy, contains(r'\begin{pgfscope}\pgfsetfillcolor{black!50}\pgfseteorule\pgfpathqmoveto{30mm}{-20mm}\pgfpathqlineto{'));
      expect(heavy, contains(r'\pgfpathclose\pgfusepathqfill\end{pgfscope}'));
      expect(heavy, contains(r'\path[draw,'));
      expect(RegExp(r'\\path\[fill').hasMatch(heavy), isFalse);
    });

    test('삽화는 크기를 바꾸면 글자와 선 굵기까지 통째로 커진다', () {
      final doc = withCard([
        {'id': 'a', 'type': 'use', 'part': 'card', 'at': [1, 0], 'with': {'n': 3}},
      ], more: {'kind': 'illustration'});
      final one = buildFigure(doc), two = buildFigure(doc, scale: 2);
      expect(two.width, one.width * 2);
      expect(two.height, one.height * 2);
      final t1 = one.items.whereType<TextItem>().single, t2 = two.items.whereType<TextItem>().single;
      expect(t2.sizePt, t1.sizePt * 2);
      expect(t2.pos.x, closeTo(t1.pos.x * 2, 1e-9));
      final e1 = one.items.whereType<PathItem>().firstWhere((i) => i.stroke != null), e2 = two.items.whereType<PathItem>().firstWhere((i) => i.stroke != null);
      expect(e2.stroke!.width, closeTo(e1.stroke!.width * 2, 1e-9));
      expect(e2.path.pts.first.x, closeTo(e1.path.pts.first.x * 2, 1e-9));
      // 화면용 크기 어림도 너비 비율 그대로다.
      final fitted = sizedSceneEstimate(doc, widthMm: 60);
      expect(fitted.scale, closeTo(1.5, 1e-9));
      expect(fitted.heightMm, closeTo(60, 1e-9));
    });

    test('묶음의 부품을 그림 파일 안으로 옮겨 적으면 묶음 없이도 같은 그림이 된다', () {
      registerPartLibrary('test-lib2', {
        'pair': [
          {'id': 'l', 'type': 'use', 'part': 'unit'},
          {'id': 'r', 'type': 'use', 'part': 'unit', 'at': [1, 0]},
        ],
        'unit': [
          {'id': 's', 'type': 'segment', 'from': [0, 0], 'to': [0, 1]},
        ],
        'unused': [
          {'id': 's', 'type': 'segment', 'from': [0, 0], 'to': [1, 0]},
        ],
      });
      final doc = {
        ..._doc([
          {'id': 'p', 'type': 'use', 'part': 'pair'},
        ]),
        'library': ['test-lib2'],
      };
      final packed = withLibraryParts(doc);
      expect(packed.containsKey('library'), isFalse);
      // 쓰인 부품과 그 부품이 쓰는 부품만 옮겨 적는다.
      expect((packed['parts'] as Map).keys, unorderedEquals(['pair', 'unit']));
      expect(sceneToTikz(buildFigure(packed)), sceneToTikz(buildFigure(doc)));
      // 원래 그림 파일은 그대로다.
      expect(doc.containsKey('parts'), isFalse);
    });

    test('저장소의 부품 묶음으로 시험 삽화 두 장이 그려진다', () {
      expect(loadPartLibraries(Directory('figures/parts')), contains('csat-illust'));
      Scene load(String name) => buildFigure((jsonDecode(File('figures/csat/$name.json').readAsStringSync()) as Map).cast<String, dynamic>());
      final cards = load('csat-2026-probstats-30-1'), balls = load('csat-2025-probstats-25-1');
      expect(cards.items.whereType<TextItem>().map((t) => t.tex), ['1', '2', '3', '4', '5', '6']);
      expect(balls.items.whereType<TextItem>().length, 10);
      // 검은 공 다섯 개의 숫자만 흰색이다.
      expect(balls.items.whereType<TextItem>().where((t) => t.gray == 1.0).length, 5);
      // 같은 주머니를 가로·세로 다른 비율로 줄여 쓴다: 그림판을 넘지 않는다.
      for (final item in balls.items.whereType<PathItem>()) {
        for (final p in item.path.pts) {
          expect(p.x, inInclusiveRange(-0.05, balls.width + 0.05));
          expect(p.y, inInclusiveRange(-0.05, balls.height + 0.05));
        }
      }
    });
  });

  test('호 끝에 화살촉을 달 수 있다', () {
    final scene = buildFigure(_doc([
      {'id': 'c', 'type': 'arc', 'center': [0, 0], 'radius': 1, 'angles': [0, 90], 'arrow': 'end'},
    ]));
    final parts = scene.items.whereType<PathItem>().where((i) => i.source == 'c').toList();
    expect(parts.where((i) => i.fill == 0).length, 1); // 촉
    expect(parts.where((i) => i.stroke != null).length, 1); // 호
  });

  group('크기', () {
    test('배율은 도형과 그림판에만 곱해지고 글자·선 굵기는 그대로다', () {
      final doc = _doc([
        {'id': 'A', 'type': 'point', 'at': [1, 1], 'label': {'dir': 'NE', 'dist': 1.0}},
        {'id': 'B', 'type': 'point', 'at': [-1, 0]},
        {'id': 's', 'type': 'segment', 'from': 'A', 'to': 'B'},
      ]);
      final one = buildFigure(doc), half = buildFigure(doc, scale: 0.5);
      expect(half.width, 20);
      expect(half.height, 20);
      // 원점(20,20)에서 A(1,1)까지: 10mm → 5mm.
      expect(_first(one, 's').x, closeTo(30, 1e-9));
      expect(_first(half, 's').x, closeTo(15, 1e-9));
      expect(_first(half, 's').y, closeTo(5, 1e-9));
      final strokeOne = one.items.whereType<PathItem>().firstWhere((i) => i.source == 's').stroke!.width;
      final strokeHalf = half.items.whereType<PathItem>().firstWhere((i) => i.source == 's').stroke!.width;
      expect(strokeHalf, strokeOne);
      final labelOne = one.items.whereType<TextItem>().first, labelHalf = half.items.whereType<TextItem>().first;
      expect(labelHalf.sizePt, labelOne.sizePt);
      // 글자와 점 사이 간격(mm)도 그대로다.
      expect((labelHalf.pos - _first(half, 's')).x, closeTo((labelOne.pos - _first(one, 's')).x, 1e-9));
      expect(() => buildFigure(doc, scale: 0), throwsA(isA<FigureError>()));
    });

    test('크기 표: 양식 × 자리로 찾고, 나눈 칸과 그림에 따로 적은 값이 먼저다', () {
      final table = FigureSizeTable.fromJson({
        'format': 'ygg-figure-sizes/1',
        'slots': [
          {'format': 'mock', 'position': 'below-stem', 'width_em': 17.5, 'max_height_em': 17.5},
          {'format': 'mock', 'position': 'below-stem', 'variant': 'wide', 'width_em': 24},
          {'format': 'naesin', 'position': 'inline-right', 'width_em': 10},
        ],
      });
      expect(table.slot('mock', 'below-stem')!.widthEm, 17.5);
      expect(table.slot('mock', 'below-stem', variant: 'wide')!.widthEm, 24);
      expect(table.slot('mock', 'below-stem', variant: 'none')!.widthEm, 17.5);
      expect(table.slot('assignment', 'below-stem'), isNull);

      expect(table.slotFor({}, 'mock', 'below-stem')!.fromFigure, isFalse);
      expect(table.slotFor({'size': {'variant': 'wide'}}, 'mock', 'below-stem')!.widthEm, 24);
      final own = table.slotFor({
        'size': {
          'overrides': {
            'mock/below-stem': {'width_em': 26, 'note': '평면이 넓다'},
          },
        },
      }, 'mock', 'below-stem')!;
      expect(own.widthEm, 26);
      expect(own.maxHeightEm, 17.5);
      expect(own.note, '평면이 넓다');
      expect(own.fromFigure, isTrue);
      // 다른 칸은 표 그대로다.
      expect(table.slotFor({'size': {'overrides': {'mock/below-stem': {'width_em': 26}}}}, 'naesin', 'inline-right')!.widthEm, 10);
      expect(() => FigureSizeTable.fromJson({'format': 'x'}), throwsFormatException);
    });

    test('크기 표: 본문 너비의 비율로 적은 칸과 크기 부류(소·중·대)', () {
      final json = {
        'format': 'ygg-figure-sizes/1',
        'columns': {'assignment': 22.0},
        'slots': [
          {'format': 'assignment', 'position': 'below-stem', 'variant': 'small', 'width_ratio': 0.5},
          {'format': 'assignment', 'position': 'below-stem', 'width_ratio': 0.7},
          {'format': 'assignment', 'position': 'below-stem', 'variant': 'large', 'width_ratio': 0.85},
          {'format': 'assignment', 'position': 'inline-right', 'width_ratio': 0.3333},
        ],
      };
      final table = FigureSizeTable.fromJson(json);
      double width(String? cls, [String position = 'below-stem']) =>
          table.slotFor({if (cls != null) 'size': {'variant': cls}}, 'assignment', position)!.widthEm;
      expect(width('small'), closeTo(11.0, 1e-9));
      // 부류를 안 적었거나 "중"이면 기본 칸이다.
      expect(width(null), closeTo(15.4, 1e-9));
      expect(width('medium'), closeTo(15.4, 1e-9));
      expect(width('large'), closeTo(18.7, 1e-9));
      // 어울림 자리는 부류와 상관없이 한 크기다.
      expect(width('large', 'inline-right'), closeTo(7.3326, 1e-9));
      // 비율로 읽은 칸은 비율로 다시 적힌다.
      expect(table.toJson(), json);
      expect(
        () => FigureSizeTable.fromJson({
          'format': 'ygg-figure-sizes/1',
          'slots': [
            {'format': 'mock', 'position': 'below-stem', 'width_ratio': 0.5},
          ],
        }),
        throwsFormatException,
      );
      // 저장소의 크기 표가 읽히고, 수능 그림마다 부류가 적혀 있다.
      final repo = FigureSizeTable.fromJson(jsonDecode(File('figures/size_table.json').readAsStringSync()) as Map<String, dynamic>);
      for (final f in _examFigures()) {
        final doc = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        expect(doc['kind'], isA<String>(), reason: f.path);
        // 삽화는 크기 부류 없이 본래 크기로 찍는다(본문 글자 크기에 맞춰 통째로 커진다).
        if (doc['kind'] == 'illustration') continue;
        expect(figureSizeClasses, contains((doc['size'] as Map)['variant']), reason: f.path);
        expect(repo.slotFor(doc, 'assignment', 'below-stem'), isNotNull);
      }
    });

    test('화면용 크기 어림: 정한 너비에 맞추고, 높이 한도를 넘으면 높이에 맞춘다', () {
      // 그림판 40×40mm, 도형은 가로 20mm(선 굵기 제외) × 세로 30mm.
      final doc = _doc([
        {'id': 'A', 'type': 'point', 'at': [-1, -1.5], 'label': {'dir': 'SW', 'dist': 1.0}},
        {'id': 'B', 'type': 'point', 'at': [1, 1.5]},
        {'id': 's', 'type': 'segment', 'from': 'A', 'to': 'B'},
      ]);
      final natural = buildFigure(doc);
      final wide = sizedSceneEstimate(doc, widthMm: 60);
      expect(wide.widthMm, closeTo(60, 0.05));
      expect(wide.scene.width, wide.widthMm);
      expect(wide.scale, closeTo(2, 0.02));
      // 글자 크기와, 도형 밖 여백(그림판 − 도형)은 그대로다.
      expect(wide.scene.items.whereType<TextItem>().first.sizePt, natural.items.whereType<TextItem>().first.sizePt);
      final g0 = natural.geometryBounds()!, g1 = wide.scene.geometryBounds()!;
      expect(g1.left, closeTo(g0.left, 0.05));
      expect(wide.scene.width - g1.right, closeTo(natural.width - g0.right, 0.05));

      final capped = sizedSceneEstimate(doc, widthMm: 60, maxHeightMm: 50);
      expect(capped.heightMm, closeTo(50, 0.05));
      expect(capped.widthMm, lessThan(60));
    });
  });

  group('편집', () {
    Map<String, dynamic> load(String name) =>
        jsonDecode(File('figures/csat/$name.json').readAsStringSync()) as Map<String, dynamic>;

    test('자유로운 점은 끈 자리로 가고, 이어진 선이 따라온다', () {
      final doc = jsonDecode(jsonEncode(_doc([
        {'id': 'A', 'type': 'point', 'at': [1, 1]},
        {'id': 'B', 'type': 'point', 'at': [-1, 0]},
        {'id': 's', 'type': 'segment', 'from': 'A', 'to': 'B'},
      ]))) as Map<String, dynamic>;
      expect(movePoint(doc, 'A', const P(35, 8)), isTrue);
      final after = layoutFigure(doc);
      expect(after.points['A']!.distanceTo(const P(35, 8)), lessThan(0.01));
      expect(_first(after.scene, 's').distanceTo(const P(35, 8)), lessThan(0.01));
      // 그림판 (35, 8)mm 는 원점 (20, 20), 단위 10mm 에서 수학 좌표 (1.5, 1.2) 다.
      expect(after.toMath(const P(35, 8)).x, closeTo(1.5, 1e-9));
      expect(((doc['objects'] as List)[0] as Map)['at'], [1.5, 1.2]);
    });

    test('원 위의 점은 원 위에서만 움직이고, 식에 쓰인 변수를 고친다', () {
      final doc = load('csat-2022-calculus-28-1');
      final before = layoutFigure(doc);
      final o = before.points['O']!, p = before.points['P']!;
      final r = o.distanceTo(p);
      // 원 밖 먼 곳으로 끌어도 원 위에 남는다.
      expect(movePoint(doc, 'P', o + const P(30, -60)), isTrue);
      final after = layoutFigure(doc);
      expect(after.points['P']!.distanceTo(o), closeTo(r, 0.01));
      expect(after.points['P']!.distanceTo(p), greaterThan(5));
      expect((doc['params'] as Map)['th'], isNot(17.4297));
      // 다른 것에서 계산되는 점(교점)은 끌 수 없다.
      expect(canMovePoint(doc, 'R'), isFalse);
      expect(movePoint(doc, 'R', const P(10, 10)), isFalse);
    });

    test('이름 붙이기와 저장 모양은 그림을 바꾸지 않는다', () {
      for (final file in _examFigures()) {
        final name = file.path;
        final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        final before = sceneToTikz(buildFigure(doc));
        ensureObjectIds(doc);
        expect(sceneToTikz(buildFigure(doc)), before, reason: name);
        final again = jsonDecode(formatFigureJson(doc)) as Map<String, dynamic>;
        expect(sceneToTikz(buildFigure(again)), before, reason: name);
        expect(formatFigureJson(doc).split('\n').length, greaterThan(figureObjects(doc).length));
      }
      final doc = _doc([]);
      expect(nextPointName(doc), 'A');
      figureObjects(doc);
      (doc['objects'] as List).add({'id': 'A', 'type': 'point', 'at': [0, 0]});
      expect(nextPointName(doc), 'B');
      expect(nextObjectId(doc, 's'), 's1');
    });
  });

  test('저장소의 그림 파일은 모두 그려진다', () {
    final files = _examFigures().toList();
    expect(files, isNotEmpty);
    for (final file in files) {
      final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final scene = buildFigure(doc);
      expect(scene.items, isNotEmpty, reason: file.path);
      expect(doc['format'], figureFormat, reason: file.path);
    }
  });

  group('이름표', () {
    test('요소 태그는 그림 파일에서 저절로 나온다', () {
      final doc = _doc([
        {'type': 'point', 'name': 'A', 'at': [0, 0]},
        {'type': 'point', 'name': 'B', 'at': [1, 0]},
        {'type': 'point', 'name': 'C', 'at': [0, 1]},
        {'type': 'polygon', 'points': ['A', 'B', 'C'], 'fill': 'gray'},
        {'type': 'circle', 'center': 'A', 'radius': 1, 'line': 'dashed'},
        {'type': 'segment', 'from': 'A', 'to': 'B', 'line': 'dashed', 'draw': false},
      ]);
      expect(figureElements(doc), ['triangle', 'polygon', 'circle', 'fill', 'dashed-line']);
      expect(figureElements({...doc, 'elements': ['quadrilateral']}), contains('quadrilateral'));
    });

    test('저장소의 그림은 모두 태그 목록에 있는 이름표만 쓴다', () {
      final vocabulary = jsonDecode(File('figures/tags.json').readAsStringSync()) as Map<String, dynamic>;
      for (final entry in (vocabulary['tags'] as Map).entries) {
        expect((vocabulary['groups'] as Map).containsKey((entry.value as Map)['group']), isTrue, reason: '${entry.key}');
      }
      final files = _examFigures();
      for (final file in files) {
        final doc = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        expect(checkFigureTags(doc, vocabulary), isEmpty, reason: file.path);
      }
    });
  });
}
