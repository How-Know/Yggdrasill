import 'dart:math' as math;

import 'expr.dart';
import 'geom.dart';
import 'scene.dart';
import 'style.dart';

/// 엔진 판 번호. 같은 그림 파일이 다르게 그려질 수 있는 변경을 하면 올린다.
const engineVersion = '0.1.0';

/// 그림 파일의 형식 이름.
const figureFormat = 'ygg-figure/1';

class FigureError implements Exception {
  FigureError(this.message, [this.objectId]);
  final String message;
  final String? objectId;
  @override
  String toString() => objectId == null ? '그림 오류: $message' : '그림 오류($objectId): $message';
}

sealed class Ent {}

class PointEnt extends Ent {
  PointEnt(this.p, [this.p3]);
  final P p;

  /// 공간의 점이면 원래 좌표(x, y, z).
  final List<double>? p3;
}

class LineEnt extends Ent {
  LineEnt(this.a, this.b, {this.infA = false, this.infB = false});
  final P a, b;
  final bool infA, infB;
}

class CircleEnt extends Ent {
  CircleEnt(this.c, this.r);
  final P c;
  final double r;
}

/// 함수 그래프·매개변수 곡선·타원. 잘게 나눈 점들과, 매개변수로 점을 내는 식을 함께 가진다.
class CurveEnt extends Ent {
  CurveEnt(this.at, this.pieces, this.params);
  final P Function(double t) at;
  final List<List<P>> pieces;
  final List<List<double>> params;
}

/// 여러 그림이 함께 쓰는 부품 묶음(이름 → 부품들). 그림 파일이 "library" 에 묶음 이름을 적으면 그 안의 부품을
/// 자기 "parts" 처럼 쓸 수 있다. 엔진은 파일을 읽지 않으므로, 묶음은 쓰는 쪽(명령줄 도구 등)이 미리 넣어 둔다.
final _partLibraries = <String, Map<String, dynamic>>{};

/// 부품 묶음을 넣어 둔다. [parts] 는 그림 파일의 "parts" 와 같은 모양(부품 이름 → 요소 목록)이다.
void registerPartLibrary(String name, Map<String, dynamic> parts) => _partLibraries[name] = parts;

/// 부품 묶음에서 가져다 쓴 부품을 그림 파일 안("parts")에 옮겨 적은 사본. 묶음을 쓰지 않는 그림은 그대로 돌려준다.
///
/// 이렇게 적은 파일은 부품 묶음 없이도 똑같이 그려진다(실서비스에 올리는 그림 파일에 쓴다).
Map<String, dynamic> withLibraryParts(Map<String, dynamic> doc) {
  final wanted = doc['library'];
  final libs = wanted is List ? wanted : [if (wanted is String) wanted];
  if (libs.isEmpty) return doc;
  final own = (doc['parts'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
  final taken = <String, dynamic>{};
  void see(dynamic objects) {
    if (objects is! List) return;
    for (final o in objects) {
      if (o is! Map || o['type'] != 'use') continue;
      final name = '${o['part']}';
      if (own.containsKey(name)) {
        final part = own[name];
        if (!taken.containsKey('=$name')) {
          taken['=$name'] = true;
          see(part is Map ? part['objects'] : part);
        }
        continue;
      }
      if (taken.containsKey(name)) continue;
      for (final lib in libs) {
        final parts = _partLibraries['$lib'];
        if (parts == null) throw FigureError('부품 묶음 "$lib" 을(를) 읽어 두지 않았습니다');
        final part = parts[name];
        if (part == null) continue;
        taken[name] = part;
        see(part is Map ? part['objects'] : part);
        break;
      }
    }
  }

  see(doc['objects']);
  taken.removeWhere((key, _) => key.startsWith('='));
  return {
    for (final e in doc.entries)
      if (e.key != 'library' && e.key != 'parts') e.key: e.value,
    'parts': {...own, ...taken},
  };
}

/// 그림 파일(JSON)을 읽어 관계를 풀고, 그릴 조각 목록([Scene])을 만든다.
///
/// 같은 파일·같은 판·같은 부품 묶음이면 언제나 같은 결과를 낸다(시각·난수 등을 쓰지 않는다).
///
/// [scale] 은 도형의 배율이다. 도형(점·선·곡선의 자리)과 그림판만 커지거나 작아지고,
/// 글자 크기·선 굵기·점 크기·글자와 도형 사이 간격은 그대로다. 같은 그림을 다른 크기로
/// 실어도 그림 속 글자가 본문과 같은 크기로 남게 하는 데 쓴다.
///
/// 삽화("kind": "illustration")만은 통째로 커지거나 작아진다. 카드 위의 숫자나 주머니의 선은 그 물건의
/// 일부라서, 물건만 커지고 숫자가 그대로면 그림이 달라지기 때문이다.
Scene buildFigure(Map<String, dynamic> doc, {Map<String, double>? params, double scale = 1}) {
  if (!(scale > 0) || scale.isInfinite) throw FigureError('배율은 0보다 커야 합니다');
  return _Builder(doc, params, scale).build();
}

/// 편집 화면용: 그림과 함께, 이름 있는 점들이 그림판 어디에 놓였는지 돌려준다.
///
/// [points] 는 점 이름 → 그림판 위 자리(mm, 왼쪽 위 기준). [origin] 은 수학 좌표 원점의 자리(mm),
/// [unit] 은 수학 단위 하나의 길이(mm)다. 부품(use) 안의 점은 넣지 않는다.
FigureLayout layoutFigure(Map<String, dynamic> doc, {Map<String, double>? params, double scale = 1}) {
  if (!(scale > 0) || scale.isInfinite) throw FigureError('배율은 0보다 커야 합니다');
  final b = _Builder(doc, params, scale);
  final scene = b.build();
  final top = {
    for (final o in (doc['objects'] as List? ?? const []))
      if (o is Map && o['id'] is String) o['id'] as String,
  };
  return FigureLayout(
    scene: scene,
    origin: b._shift * b._whole,
    unit: b._baseUnit * b._whole,
    points: {
      for (final e in b.ents.entries)
        if (e.value is PointEnt && top.contains(e.key)) e.key: (b.mm((e.value as PointEnt).p) + b._shift) * b._whole,
    },
  );
}

class FigureLayout {
  FigureLayout({required this.scene, required this.points, required this.origin, required this.unit});
  final Scene scene;
  final Map<String, P> points;
  final P origin;
  final double unit;

  /// 그림판 위 자리(mm) → 수학 좌표.
  P toMath(P mm) => P((mm.x - origin.x) / unit, -(mm.y - origin.y) / unit);
}

/// 그림 파일에 적힌 변수 값(이름 → 값).
Map<String, double> figureParams(Map<String, dynamic> doc) {
  final out = <String, double>{};
  final raw = doc['params'];
  if (raw is Map) {
    raw.forEach((k, v) {
      final value = v is Map ? v['value'] : v;
      if (value is num) out['$k'] = value.toDouble();
    });
  }
  return out;
}

const _compass = {'E': 0.0, 'NE': 45.0, 'N': 90.0, 'NW': 135.0, 'W': 180.0, 'SW': 225.0, 'S': 270.0, 'SE': 315.0};

class _Builder {
  _Builder(this.doc, Map<String, double>? override, double scale)
      : style = FigureStyle.byName(doc['style'] as String?),
        scale = doc['kind'] == 'illustration' ? 1 : scale,
        _whole = doc['kind'] == 'illustration' ? scale : 1 {
    params.addAll(figureParams(doc));
    if (override != null) params.addAll(override);
  }

  final Map<String, dynamic> doc;
  final FigureStyle style;

  /// 도형의 배율. 수학 단위의 길이와 그림판에만 곱한다.
  final double scale;

  /// 그림 전체의 배율(삽화에만 쓴다). 다 그린 뒤에 선 굵기·글자 크기까지 통째로 곱한다.
  final double _whole;
  final params = <String, double>{};
  final ents = <String, Ent>{};
  final items = <SceneItem>[];
  String? _current;

  /// 지금 읽는 요소의 열쇠(이름이 있으면 이름, 없으면 '#순번'). 라벨 미세 이동을 적는 데 쓴다.
  String _key = '';

  /// 수학 단위 하나의 길이(mm). 부품(use) 안에서는 그 부품의 배율이 곱해진다.
  double get unit => _baseUnit * _tScale;
  late final double _baseUnit;

  // 지금 그리는 부품의 자리: 배율, 돌린 각(라디안, 반시계), 부품 원점의 자리(원점 기준 mm).
  double _tScale = 1, _tRot = 0;
  P _tOff = const P(0, 0);

  // 지금 그리는 부품을 가로·세로로 따로 늘린 배율(부품 자기 좌표 기준, 돌리기 전에 곱한다).
  double _tSx = 1, _tSy = 1;

  // 선 굵기·글자 크기에 곱할 배율. 통째로 커지는 부품("whole": true) 안에서만 부품 배율을 따라간다.
  double _tLine = 1;
  bool _tWhole = false;
  String _keyPrefix = '';
  int _depth = 0;
  double? width, height, ox, oy;
  List<P>? proj;
  Expr? sectionScale;

  /// 원점 기준 mm → 그림판 위 자리로 옮긴 양([build] 뒤에 정해진다).
  P _shift = const P(0, 0);

  // ---- 값 읽기 ----

  double? _lookup(String name) {
    final v = params[name];
    if (v != null) return v;
    final dot = name.lastIndexOf('.');
    if (dot > 0) {
      final e = ents[name.substring(0, dot)];
      if (e is PointEnt) {
        return switch (name.substring(dot + 1)) {
          'x' => e.p3?[0] ?? e.p.x,
          'y' => e.p3?[1] ?? e.p.y,
          _ => e.p3?[2] ?? 0,
        };
      }
    }
    return null;
  }

  double n(dynamic v, [String what = '값']) {
    if (v is num) return v.toDouble();
    if (v is String) {
      try {
        final r = Expr.parse(v).eval(_lookup);
        if (r.isNaN || r.isInfinite) throw FigureError('$what "$v" 를 계산할 수 없습니다', _current);
        return r;
      } on ExprError catch (e) {
        throw FigureError('$what: ${e.message}', _current);
      }
    }
    throw FigureError('$what 가 없습니다', _current);
  }

  double nOr(dynamic v, double fallback) => v == null ? fallback : n(v);

  PointEnt ptEnt(dynamic v, [String what = '점']) {
    if (v is String) {
      final e = ents[v];
      if (e is PointEnt) return e;
      throw FigureError('$what "$v" 을(를) 찾을 수 없습니다', _current);
    }
    if (v is List && v.length == 2) return PointEnt(P(n(v[0]), n(v[1])));
    if (v is List && v.length == 3) {
      final c = [n(v[0]), n(v[1]), n(v[2])];
      return PointEnt(project(c), c);
    }
    throw FigureError('$what 을(를) 읽을 수 없습니다', _current);
  }

  P pt(dynamic v, [String what = '점']) => ptEnt(v, what).p;

  P project(List<double> c) {
    final m = proj;
    if (m == null) throw FigureError('공간 좌표를 쓰려면 projection 이 있어야 합니다', _current);
    final scaleAtX = sectionScale;
    if (scaleAtX != null) {
      // 단면의 실제 y, z와 길이 관계를 보존하면서 종이 위의 깊이만 조절한다.
      final s = scaleAtX.eval((name) => name == 'x' ? c[0] : _lookup(name));
      if (!s.isFinite || s <= 0) throw FigureError('단면의 투영 배율은 양수여야 합니다', _current);
      return m[0] * c[0] + (m[1] * c[1] + m[2] * c[2]) * s;
    }
    return m[0] * c[0] + m[1] * c[1] + m[2] * c[2];
  }

  Ent ent(dynamic v, [String what = '대상']) {
    if (v is String) {
      final e = ents[v];
      if (e == null) throw FigureError('$what "$v" 을(를) 찾을 수 없습니다', _current);
      return e;
    }
    if (v is List && v.length == 2) return LineEnt(pt(v[0]), pt(v[1]), infA: true, infB: true);
    throw FigureError('$what 을(를) 읽을 수 없습니다', _current);
  }

  LineEnt lineEnt(dynamic v, [String what = '직선']) {
    final e = ent(v, what);
    if (e is LineEnt) return e;
    throw FigureError('$what 이(가) 직선이 아닙니다', _current);
  }

  double? dirDeg(dynamic v) {
    if (v == null) return null;
    if (v is String && _compass.containsKey(v.toUpperCase())) return _compass[v.toUpperCase()];
    return n(v, '방향');
  }

  // ---- 좌표 ----

  /// 수학 좌표 → 원점 기준 mm(y 는 아래로).
  P mm(P m) {
    final s = (_tSx == 1 && _tSy == 1) ? m : P(m.x * _tSx, m.y * _tSy);
    final q = (_tRot == 0 ? s : s.rotate(_tRot)) * unit;
    return P(q.x, -q.y) + _tOff;
  }

  /// 그림판 안에 보이는 수학 좌표 범위(xmin, ymin, xmax, ymax). 그림판 크기를 모르면 null.
  List<double>? get frame {
    if (width == null) return null;
    if (_depth == 0) return [-ox! / unit, -(height! - oy!) / unit, (width! - ox!) / unit, oy! / unit];
    // 부품 안에서는 그림판의 네 귀퉁이를 부품 좌표로 되돌려 그 범위를 쓴다.
    var x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
    for (final c in [P(-ox!, -oy!), P(width! - ox!, -oy!), P(width! - ox!, height! - oy!), P(-ox!, height! - oy!)]) {
      final d = c - _tOff;
      final r = P(d.x, -d.y).rotate(-_tRot) * (1 / unit);
      final m = P(r.x / _tSx, r.y / _tSy);
      x0 = math.min(x0, m.x);
      y0 = math.min(y0, m.y);
      x1 = math.max(x1, m.x);
      y1 = math.max(y1, m.y);
    }
    return [x0, y0, x1, y1];
  }

  // ---- 조립 ----

  Scene build() {
    final canvas = doc['canvas'];
    if (canvas is Map) {
      _baseUnit = nOr(canvas['unit'] ?? doc['unit'], 10) * scale;
      width = n(canvas['width'], '그림판 너비') * scale;
      height = n(canvas['height'], '그림판 높이') * scale;
      final origin = canvas['origin'] as List?;
      ox = origin == null ? width! / 2 : n(origin[0]) * scale;
      oy = origin == null ? height! / 2 : n(origin[1]) * scale;
    } else {
      _baseUnit = nOr(doc['unit'], 10) * scale;
    }
    final projection = doc['projection'];
    if (projection is Map) {
      P axis(String k) => P(n((projection[k] as List)[0]), n((projection[k] as List)[1]));
      proj = [axis('x'), axis('y'), axis('z')];
      final expression = projection['section_scale'];
      if (expression != null) sectionScale = Expr.parse(expression.toString());
    }

    final objects = (doc['objects'] as List? ?? const []).cast<Map>();
    for (var i = 0; i < objects.length; i++) {
      final o = objects[i].cast<String, dynamic>();
      _current = (o['id'] as String?) ?? '${i + 1}번째(${o['type']})';
      _key = (o['id'] as String?) ?? '#${i + 1}';
      _object(o);
    }
    _current = null;

    double w, h, dx, dy;
    if (width != null) {
      w = width!;
      h = height!;
      dx = ox!;
      dy = oy!;
    } else {
      var x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
      void see(P p, double pad) {
        x0 = math.min(x0, p.x - pad);
        y0 = math.min(y0, p.y - pad);
        x1 = math.max(x1, p.x + pad);
        y1 = math.max(y1, p.y + pad);
      }

      for (final it in items) {
        if (it is PathItem) {
          for (final p in it.path.pts) {
            see(p, 0.5);
          }
        } else if (it is TextItem) {
          see(it.pos, 3);
        }
      }
      if (x0 == double.infinity) {
        x0 = y0 = 0;
        x1 = y1 = 10;
      }
      const pad = 1.0;
      w = x1 - x0 + 2 * pad;
      h = y1 - y0 + 2 * pad;
      dx = pad - x0;
      dy = pad - y0;
    }
    final shift = _shift = P(dx, dy);
    final placed = <SceneItem>[
      for (final it in items)
        switch (it) {
          PathItem() => it.moved((p) => p + shift),
          TextItem() => it.movedTo(it.pos + shift),
        },
    ];
    // 같은 층 안에서는 파일에 적힌 순서를 지킨다.
    final order = {for (var i = 0; i < placed.length; i++) placed[i]: i};
    placed.sort((a, b) => a.layer != b.layer ? a.layer.compareTo(b.layer) : order[a]!.compareTo(order[b]!));
    if (_whole != 1) {
      return Scene(
        width: _r(w * _whole),
        height: _r(h * _whole),
        items: [
          for (final it in placed)
            switch (it) {
              PathItem() => it.scaled(_whole),
              TextItem() => it.scaled(_whole),
            },
        ],
        style: style.name,
        engine: engineVersion,
      );
    }
    return Scene(width: _r(w), height: _r(h), items: placed, style: style.name, engine: engineVersion);
  }

  void _object(Map<String, dynamic> o) {
    final type = o['type'];
    final id = o['id'] as String?;
    switch (type) {
      // ---- 점 ----
      case 'use':
        _use(o);
      case 'point':
        _point(o, ptEnt(o['at'], '자리'));
      case 'midpoint':
        final of = o['of'] as List;
        _point(o, _combine(ptEnt(of[0]), ptEnt(of[1]), 0.5));
      case 'divide':
        // of: [A, B], ratio: [m, n] → 선분 AB 를 m:n 으로 나누는 점. t 를 직접 줄 수도 있다.
        final of = o['of'] as List;
        final ratio = o['ratio'] as List?;
        final t = ratio != null ? n(ratio[0]) / (n(ratio[0]) + n(ratio[1])) : n(o['t'], '비율');
        _point(o, _combine(ptEnt(of[0]), ptEnt(of[1]), t));
      case 'foot':
        _point(o, _foot(ptEnt(o['from']), o['to']));
      case 'intersect':
        final of = o['of'] as List;
        final found = _intersections(ent(of[0]), ent(of[1]));
        if (found.isEmpty) throw FigureError('만나는 점이 없습니다', id);
        _point(o, PointEnt(_choose(found, o)));
      case 'rotate':
        final center = pt(o['center'] ?? o['about'], '중심');
        _point(o, PointEnt(pt(o['of']).rotate(n(o['angle'], '각') * math.pi / 180, center)));
      case 'reflect':
        final p = pt(o['of']);
        final across = o['across'];
        if (across is String && ents[across] is PointEnt) {
          _point(o, PointEnt(pt(across) * 2 - p));
        } else {
          final l = lineEnt(across, '대칭축');
          _point(o, PointEnt(footOnLine(p, l.a, l.b) * 2 - p));
        }
      case 'translate':
        final by = o['by'] as List;
        final delta = by.every((e) => e is String && ents[e] is PointEnt) ? pt(by[1]) - pt(by[0]) : P(n(by[0]), n(by[1]));
        _point(o, PointEnt(pt(o['of']) + delta));
      case 'polar':
        // center 에서 angle(도) 방향으로 radius 만큼 떨어진 점.
        _point(o, PointEnt(pt(o['center'], '중심') + P.polar(n(o['radius'], '반지름'), n(o['angle'], '각') * math.pi / 180)));
      case 'on':
        _point(o, PointEnt(_pointOn(o)));
      case 'tangent_point':
        final c = ent(o['circle'], '원');
        if (c is! CircleEnt) throw FigureError('접점은 원에만 구합니다', id);
        final from = pt(o['from']);
        final d = from.distanceTo(c.c);
        if (d < c.r) throw FigureError('점이 원 안에 있어 접선이 없습니다', id);
        final mid = (from + c.c) * 0.5;
        _point(o, PointEnt(_choose(circleCircle(c.c, c.r, mid, d / 2), o)));

      // ---- 선 ----
      case 'segment':
        final pts = o['points'] as List?;
        _line(o, LineEnt(pt(pts?[0] ?? o['from']), pt(pts?[1] ?? o['to'])));
      case 'ray':
        _line(o, LineEnt(pt(o['from']), pt(o['through']), infB: true));
      case 'line':
        final th = o['through'] as List;
        _line(o, LineEnt(pt(th[0]), pt(th[1]), infA: true, infB: true));
      case 'perpendicular' || 'parallel':
        final l = lineEnt(o['to'], '기준 직선');
        final p = pt(o['through']);
        final d = type == 'parallel' ? (l.b - l.a).unit : (l.b - l.a).unit.normal;
        _line(o, LineEnt(p, p + d, infA: true, infB: true));
      case 'tangent':
        final p = pt(o['at']);
        final target = ent(o['to'], '곡선');
        P d;
        if (target is CircleEnt) {
          d = (p - target.c).unit.normal;
        } else if (target is CurveEnt) {
          final t = _nearestParam(target, p);
          const h = 1e-5;
          d = (target.at(t + h) - target.at(t - h)).unit;
        } else {
          throw FigureError('접선은 원이나 곡선에 긋습니다', id);
        }
        _line(o, LineEnt(p, p + d, infA: true, infB: true));
      case 'polyline' || 'polygon':
        final pts = [for (final v in o['points'] as List) pt(v)];
        final path = Path2()..polyline(pts);
        if (type == 'polygon') path.close();
        _draw(o, path, 'main');

      // ---- 원·곡선 ----
      case 'circle':
        final c = _circle(o);
        if (id != null) ents[id] = c;
        _draw(o, Path2()..arc(c.c, c.r, 0, 2 * math.pi)..close(), 'main');
      case 'arc':
        final c = _circle(o);
        if (id != null) ents[id] = c;
        double a0, a1;
        final angles = o['angles'] as List?;
        if (angles != null) {
          a0 = n(angles[0]) * math.pi / 180;
          a1 = n(angles[1]) * math.pi / 180;
        } else {
          a0 = (pt(o['from']) - c.c).angle;
          a1 = (pt(o['to']) - c.c).angle;
          a1 = _sweepEnd(a0, a1, o['dir'] as String? ?? 'ccw');
        }
        // 호 끝의 화살촉(가리킴 선 등). 촉은 호를 따라 촉 길이만큼 되돌아간 점에서 끝점을 향하게 놓는다.
        final arrow = o['arrow'] as String?;
        if (arrow != null && c.r > 0) {
          final size = nOr(o['arrow_size'], 1);
          final back = style.arrowLength * size / unit / c.r, cut = (style.arrowLength - style.arrowNotch) * size / unit / c.r;
          final sign = a1 >= a0 ? 1.0 : -1.0;
          final stroke = _stroke(o, 'main');
          final layer = stroke == null || stroke.width >= style.mainLine ? 20 : 10;
          P on(double a) => c.c + P.polar(c.r, a);
          final end = a1, start = a0;
          if (arrow == 'end' || arrow == 'both') {
            _arrowHead(on(end), (on(end) - on(end - sign * back)).unit, layer, id, size);
            a1 -= sign * cut;
          }
          if (arrow == 'start' || arrow == 'both') {
            _arrowHead(on(start), (on(start) - on(start + sign * back)).unit, layer, id, size);
            a0 += sign * cut;
          }
        }
        _draw(o, Path2()..arc(c.c, c.r, a0, a1), 'main');
      case 'ellipse':
        final c = pt(o['center'], '중심');
        final a = n(o['a'], '가로 반지름'), b = n(o['b'], '세로 반지름');
        final rot = nOr(o['rotate'], 0) * math.pi / 180;
        final angles = o['angles'] as List?;
        final t0 = angles == null ? 0.0 : n(angles[0]) * math.pi / 180;
        final t1 = angles == null ? 2 * math.pi : n(angles[1]) * math.pi / 180;
        P at(double t) => c + P(a * math.cos(t), b * math.sin(t)).rotate(rot);
        _curve(o, at, t0, t1, clip: false);
      case 'function':
        final expr = Expr.parse(o['expr'] as String);
        final name = o['var'] as String? ?? 'x';
        final domain = o['domain'] as List?;
        final f = frame;
        if (domain == null && f == null) throw FigureError('정의역(domain)이 필요합니다', id);
        final t0 = domain != null ? n(domain[0]) : f![0];
        final t1 = domain != null ? n(domain[1]) : f![2];
        P at(double t) => P(t, expr.eval((s) => s == name ? t : _lookup(s)));
        _curve(o, at, t0, t1, clip: true);
      case 'parametric':
        final ex = Expr.parse(o['x'] as String), ey = Expr.parse(o['y'] as String);
        final ez = o['z'] == null ? null : Expr.parse(o['z'] as String);
        final name = o['var'] as String? ?? 't';
        final range = o['t'] as List;
        P at(double t) {
          double? look(String s) => s == name ? t : _lookup(s);
          return ez == null ? P(ex.eval(look), ey.eval(look)) : project([ex.eval(look), ey.eval(look), ez.eval(look)]);
        }
        _curve(o, at, n(range[0]), n(range[1]), clip: o['clip'] == true);

      // ---- 채움·길 ----
      case 'fill':
        final shade = o['shade'];
        final gray = shade == null || shade == 'light' ? style.lightGray : (shade == 'dark' ? style.darkGray : n(shade));
        items.add(PathItem(_tracePath(o['path'] as List, close: true).map(mm), fill: gray, layer: 0, source: id));
      case 'path':
        _draw(o, _tracePath(o['path'] as List, close: o['close'] == true), 'main');
      case 'shape':
        // 원본을 본떠 얻은 조각(삽화 부품). 고리 여러 개를 한 번에 칠하고 안쪽 고리는 구멍으로 둔다.
        //   선은 따로 적을 때만 긋는다.
        var shape = _shapePath(o['d'] as String? ?? '').map(mm);
        // 종이 위에서 비켜 놓기("cast": [오른쪽, 위] mm): 부품을 돌려도 같은 쪽으로 떨어지는 그림자에 쓴다.
        final cast = o['cast'] as List?;
        if (cast != null) {
          final by = P(n(cast[0]), -n(cast[1])) * _tLine;
          shape = shape.map((p) => p + by);
        }
        final fill = o['fill'];
        if (fill != null && fill != false) {
          items.add(PathItem(shape, fill: _gray(fill), evenOdd: true, layer: nOr(o['fill_layer'], 0).round(), source: id));
        }
        final stroke = _stroke(o, 'none');
        if (stroke != null) items.add(PathItem(shape, stroke: stroke, layer: nOr(o['layer'], 20).round(), source: id));
      case 'shade':
        _shade(o);

      // ---- 표시 ----
      case 'axes':
        _axes(o);
      case 'right_angle':
        final v = pt(o['at']);
        final s = nOr(o['size'], style.rightAngleSize) / unit;
        final u = (pt(o['from']) - v).unit * s, w = (pt(o['to']) - v).unit * s;
        _draw(o, Path2()..polyline([v + u, v + u + w, v + w]), 'thin');
      case 'angle':
        _angle(o);
      case 'dimension':
        _dimension(o);
      case 'dot':
        _dot(pt(o['at']), o['kind'] as String? ?? 'filled', o['size'], id);
      case 'label':
        final at = o['at'];
        final anchor = pt(at);
        _label(anchor, o, defaultText: at is String ? _pointTex(at) : null, source: id);
      default:
        throw FigureError('모르는 종류입니다: $type', id);
    }
  }

  // ---- 점 ----

  /// 부품(parts 에 적어 둔 요소 묶음)을 옮기고·키우고·돌려서 그린다. count 를 주면 step 만큼씩 거듭 변환하며 되풀이한다.
  ///
  /// 부품 안의 점·선은 부품 자기 좌표로 풀고, 그릴 때만 자리를 옮긴다. 그래서 부품 밖의 요소는 부품 안의 점을 쓸 수 없다.
  void _use(Map<String, dynamic> o) {
    final name = o['part'];
    final raw = (doc['parts'] as Map?)?[name] ?? _libraryPart(name);
    final list = raw is Map ? raw['objects'] : raw;
    if (list is! List) throw FigureError('부품 "$name" 을(를) 찾을 수 없습니다', _current);
    if (_depth >= 8) throw FigureError('부품이 너무 깊이 겹쳤습니다(자기 자신을 부르고 있는지 확인하세요)', _current);

    final at = o['at'] == null ? const P(0, 0) : pt(o['at'], '자리');
    final scale = nOr(o['scale'], 1), rot = nOr(o['rotate'], 0) * math.pi / 180;
    final step = (o['step'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final stepScale = nOr(step['scale'], 1), stepRot = nOr(step['rotate'], 0) * math.pi / 180;
    final about = step['about'] == null ? const P(0, 0) : pt(step['about'], '닮음의 중심');
    final count = nOr(o['count'], 1).round(), from = nOr(o['from'], 1).round();
    final index = o['index'] as String? ?? 'k';
    final given = (o['with'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final givenWords = (o['words'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final override = (o['override'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    // 가로·세로를 따로 늘린다(시험지가 같은 삽화를 문항마다 다른 비율로 늘려 싣는 것을 그대로 따라가는 데 쓴다).
    final stretch = o['stretch'] as List?;
    final sx = stretch == null ? 1.0 : n(stretch[0], '가로 배율'), sy = stretch == null ? 1.0 : n(stretch[1], '세로 배율');
    if ((_tSx != 1 || _tSy != 1) && (rot != 0 || stepRot != 0)) {
      throw FigureError('가로·세로를 따로 늘린 부품 안에서는 부품을 돌릴 수 없습니다', _current);
    }

    // 통째로 커지는 부품("whole": true): 부품을 키우면 선 굵기와 글자도 함께 커진다. 그 안에 든 부품도 따라간다.
    // 적지 않으면 여느 그림처럼 모양만 커지고 선 굵기·글자는 그대로다.
    final savedWhole = _tWhole;
    final whole = savedWhole || (raw is Map && raw['whole'] == true) || o['whole'] == true;
    // 그리는 순서를 통째로 올린다(서로 가리는 물건: 앞의 공이 뒤의 공의 테두리와 숫자를 덮는다).
    final raise = nOr(o['z'], 0).round();
    final firstItem = items.length;

    final savedEnts = Map<String, Ent>.of(ents), savedParams = Map<String, double>.of(params);
    final savedScale = _tScale, savedRot = _tRot, savedOff = _tOff, savedSx = _tSx, savedSy = _tSy, savedLine = _tLine;
    final savedPrefix = _keyPrefix, savedKey = _key, savedCurrent = _current;
    // 부품이 정해 둔 기본값("defaults", 예: 숫자 크기) 위에, 쓰는 쪽이 넘긴 값을 덮는다.
    final defaults = raw is Map ? (raw['defaults'] as Map?)?.cast<String, dynamic>() : null;
    final values = <String, double>{
      for (final e in (defaults ?? const <String, dynamic>{}).entries) e.key: n(e.value, '부품의 기본값'),
      for (final e in given.entries) e.key: n(e.value, '부품에 넘기는 값'),
    };
    _depth++;
    try {
      for (var i = 0; i < count; i++) {
        // 부품 좌표 p 가 바깥 좌표로 가는 길: at + scale·R(rot)·[about + stepScale^i·R(i·stepRot)·(p − about)]
        final s = scale * math.pow(stepScale, i).toDouble(), r = rot + i * stepRot;
        final origin = at + about.rotate(rot) * scale - about.rotate(r) * s;
        _tScale = savedScale;
        _tRot = savedRot;
        _tOff = savedOff;
        _tSx = savedSx;
        _tSy = savedSy;
        final off = mm(origin);
        _tOff = off;
        _tScale = savedScale * s;
        _tRot = savedRot + r;
        _tSx = savedSx * sx;
        _tSy = savedSy * sy;
        _tLine = whole ? savedLine * s : savedLine;
        _tWhole = whole;

        final vars = {...values, index: (from + i).toDouble()};
        // 글로 넘기는 값("words": {"n": "A"}): 숫자가 아닌 글자를 #{이름} 자리에 넣는다(글자 카드).
        final words = {
          for (final e in vars.entries) e.key: e.value == e.value.roundToDouble() ? '${e.value.round()}' : '${e.value}',
          for (final e in givenWords.entries) e.key: '${e.value}',
        };
        ents.clear();
        params
          ..clear()
          ..addAll(savedParams)
          ..addAll(vars);
        final prefix = '$savedPrefix$savedKey${o['count'] != null ? '.${from + i}' : ''}/';
        for (var j = 0; j < list.length; j++) {
          var obj = (_fill(list[j], words) as Map).cast<String, dynamic>();
          final id = obj['id'] as String?;
          final patch = id == null ? null : override[id];
          if (patch is Map) obj = {...obj, ...patch.cast<String, dynamic>()};
          _keyPrefix = prefix;
          _key = id ?? '#${j + 1}';
          _current = id ?? '$name 의 ${j + 1}번째(${obj['type']})';
          _object(obj);
        }
      }
    } finally {
      _depth--;
      ents
        ..clear()
        ..addAll(savedEnts);
      params
        ..clear()
        ..addAll(savedParams);
      _tScale = savedScale;
      _tRot = savedRot;
      _tOff = savedOff;
      _tSx = savedSx;
      _tSy = savedSy;
      _tLine = savedLine;
      _tWhole = savedWhole;
      _keyPrefix = savedPrefix;
      _key = savedKey;
      _current = savedCurrent;
    }
    if (raise != 0) {
      for (var i = firstItem; i < items.length; i++) {
        items[i] = switch (items[i]) {
          final PathItem it => it.raised(raise),
          final TextItem it => it.raised(raise),
        };
      }
    }
  }

  /// 그림 파일의 "library" 에 적힌 부품 묶음에서 부품을 찾는다. 없으면 null.
  dynamic _libraryPart(dynamic name) {
    final wanted = doc['library'];
    for (final lib in wanted is List ? wanted : [if (wanted is String) wanted]) {
      final parts = _partLibraries['$lib'];
      if (parts == null) throw FigureError('부품 묶음 "$lib" 을(를) 읽어 두지 않았습니다', _current);
      final part = parts[name];
      if (part != null) return part;
    }
    return null;
  }

  /// 본뜬 그림 조각("shape")의 길 글자열을 읽는다. SVG 의 길 글자열과 같은 꼴이며 M·L·C·Z 와
  /// 그 소문자(앞 점 기준의 이동량)만 쓴다. 좌표는 부품 좌표(y 는 위로)다.
  Path2 _shapePath(String d) {
    final path = Path2();
    final tokens = RegExp(r'[MLCZmlcz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?').allMatches(d).map((m) => m[0]!).toList();
    var i = 0;
    var cur = const P(0, 0), start = const P(0, 0);
    String? cmd;
    double num() {
      if (i >= tokens.length) throw FigureError('길 글자열이 중간에 끝났습니다', _current);
      final v = double.tryParse(tokens[i++]);
      if (v == null) throw FigureError('길 글자열의 숫자를 읽을 수 없습니다', _current);
      return v;
    }

    P point(bool relative) {
      final p = P(num(), num());
      return relative ? cur + p : p;
    }

    while (i < tokens.length) {
      final t = tokens[i];
      if (RegExp(r'^[MLCZmlcz]$').hasMatch(t)) {
        cmd = t;
        i++;
        if (t == 'Z' || t == 'z') {
          path.close();
          cur = start;
          cmd = null;
        }
        continue;
      }
      if (path.isEmpty && cmd != 'M' && cmd != 'm') throw FigureError('길 글자열은 M 으로 시작해야 합니다', _current);
      switch (cmd) {
        case 'M' || 'm':
          cur = start = point(cmd == 'm');
          path.moveTo(cur);
          // 첫 점 뒤에 이어지는 좌표는 선으로 잇는다.
          cmd = cmd == 'm' ? 'l' : 'L';
        case 'L' || 'l':
          cur = point(cmd == 'l');
          path.lineTo(cur);
        case 'C' || 'c':
          final rel = cmd == 'c';
          final c1 = point(rel), c2 = point(rel), end = point(rel);
          path.cubicTo(c1, c2, end);
          cur = end;
        default:
          throw FigureError('길 글자열의 Z 뒤에는 M·L·C 가 와야 합니다', _current);
      }
    }
    return path;
  }

  /// 원판 음영(공의 입체감): 원("of") 안을, 한 점("center")에서 멀어질수록 밝기가 바뀌게 칠한다.
  ///
  /// "stops" 는 [거리, 밝기] 의 목록이고 그 사이는 고르게 잇는다. 밝기가 조금씩 다른 띠 "steps" 개를 바깥부터
  /// 덧칠하며, 띠는 원 밖으로 나가지 않게 원과 겹치는 부분만 그린다.
  void _shade(Map<String, dynamic> o) {
    final disk = ent(o['of'], '원');
    if (disk is! CircleEnt) throw FigureError('shade 의 of 는 원이어야 합니다', _current);
    final h = o['center'] == null ? disk.c : pt(o['center'], '밝기의 중심');
    final stops = [
      for (final s in (o['stops'] as List? ?? const []))
        (n((s as List)[0], '거리'), _gray(s[1])),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (stops.isEmpty) throw FigureError('shade 에는 stops 가 있어야 합니다', _current);
    double gray(double r) {
      if (r <= stops.first.$1) return stops.first.$2;
      for (var i = 1; i < stops.length; i++) {
        final (r0, g0) = stops[i - 1];
        final (r1, g1) = stops[i];
        if (r <= r1) return r1 == r0 ? g1 : g0 + (g1 - g0) * (r - r0) / (r1 - r0);
      }
      return stops.last.$2;
    }

    final steps = nOr(o['steps'], 20).round().clamp(1, 200);
    final layer = nOr(o['fill_layer'], 0).round();
    final d = h.distanceTo(disk.c), far = d + disk.r;
    final toward = d == 0 ? 0.0 : (disk.c - h).angle;
    double? last;
    for (var k = steps; k >= 1; k--) {
      final g = (gray(far * (k - 0.5) / steps) * 1000).round() / 1000;
      // 바로 앞(더 큰) 띠와 밝기가 같으면 이미 칠해져 있다.
      if (g == last) continue;
      last = g;
      final r = far * k / steps;
      final path = Path2();
      if (r >= far - 1e-9) {
        path.arc(disk.c, disk.r, 0, 2 * math.pi);
      } else if (r <= disk.r - d) {
        path.arc(h, r, 0, 2 * math.pi);
      } else {
        // 두 원이 겹친 렌즈 모양: 밝기 원의 호(원판 안쪽 부분)와 원판의 호(밝기 원 안쪽 부분)를 잇는다.
        final a = (d * d + r * r - disk.r * disk.r) / (2 * d);
        final half1 = math.acos((a / r).clamp(-1.0, 1.0)), half0 = math.acos(((d - a) / disk.r).clamp(-1.0, 1.0));
        path.arc(h, r, toward - half1, toward + half1);
        path.arc(disk.c, disk.r, toward + math.pi - half0, toward + math.pi + half0, continuing: true);
      }
      path.close();
      items.add(PathItem(path.map(mm), fill: g, layer: layer, source: o['id'] as String?));
    }
  }

  /// 채움 밝기 값을 읽는다: true·"light"·"dark"·"white"·"black" 또는 0(검정)~1(흰색).
  double _gray(dynamic v) => v == true || v == 'light'
      ? style.lightGray
      : (v == 'dark' ? style.darkGray : (v == 'white' ? 1.0 : (v == 'black' ? 0.0 : n(v, '밝기'))));

  /// 글 안의 #{이름} 을 넘겨받은 값으로 바꾼다(예: "P#{k}" → "P2"). TeX 의 {k} 와 헷갈리지 않게 # 을 붙인다.
  static dynamic _fill(dynamic v, Map<String, String> words) {
    if (v is String) {
      if (!v.contains('#{')) return v;
      var out = v;
      words.forEach((k, w) => out = out.replaceAll('#{$k}', w));
      return out;
    }
    if (v is List) return [for (final e in v) _fill(e, words)];
    if (v is Map) return {for (final e in v.entries) e.key: _fill(e.value, words)};
    return v;
  }

  void _point(Map<String, dynamic> o, PointEnt e) {
    final id = o['id'] as String?;
    if (!e.p.x.isFinite || !e.p.y.isFinite) throw FigureError('점의 자리를 계산할 수 없습니다', id);
    if (id != null) ents[id] = e;
    final dot = o['dot'];
    if (dot != null && dot != 'none' && dot != false) _dot(e.p, dot == true ? 'small' : '$dot', o['dot_size'], id);
    final label = o['label'];
    if (label != null && label != false) {
      _label(e.p, label is Map ? label.cast<String, dynamic>() : {'dir': label}, defaultText: id == null ? null : _pointTex(id), source: id);
    }
  }

  PointEnt _combine(PointEnt a, PointEnt b, double t) {
    final a3 = a.p3, b3 = b.p3;
    final p3 = (a3 != null && b3 != null) ? [for (var i = 0; i < 3; i++) a3[i] + (b3[i] - a3[i]) * t] : null;
    return PointEnt(p3 != null && sectionScale != null ? project(p3) : a.p + (b.p - a.p) * t, p3);
  }

  PointEnt _foot(PointEnt from, dynamic to) {
    // 공간의 점이면 공간에서 수선의 발을 구한 뒤 비춘다(비춘 그림에서는 직각이 보존되지 않는다).
    if (to is List && to.length == 2) {
      final a = ptEnt(to[0]), b = ptEnt(to[1]);
      final f3 = from.p3, a3 = a.p3, b3 = b.p3;
      if (f3 != null && a3 != null && b3 != null) {
        var num = 0.0, den = 0.0;
        for (var i = 0; i < 3; i++) {
          num += (f3[i] - a3[i]) * (b3[i] - a3[i]);
          den += (b3[i] - a3[i]) * (b3[i] - a3[i]);
        }
        final t = num / den;
        final c = [for (var i = 0; i < 3; i++) a3[i] + (b3[i] - a3[i]) * t];
        return PointEnt(project(c), c);
      }
      return PointEnt(footOnLine(from.p, a.p, b.p));
    }
    final l = lineEnt(to, '직선');
    return PointEnt(footOnLine(from.p, l.a, l.b));
  }

  P _choose(List<P> found, Map<String, dynamic> o) {
    final near = o['near'];
    if (near != null) {
      final target = pt(near, '가까운 점');
      return found.reduce((a, b) => a.distanceTo(target) <= b.distanceTo(target) ? a : b);
    }
    final sorted = [...found]..sort((a, b) => (a.x - b.x).abs() > 1e-9 ? a.x.compareTo(b.x) : a.y.compareTo(b.y));
    final pick = (o['pick'] as num?)?.toInt() ?? 0;
    if (pick < 0 || pick >= sorted.length) {
      throw FigureError('만나는 점이 ${sorted.length}개인데 ${pick + 1}번째를 골랐습니다', o['id'] as String?);
    }
    return sorted[pick];
  }

  P _pointOn(Map<String, dynamic> o) {
    final target = ent(o['of'] ?? o['on'], '대상');
    switch (target) {
      case CircleEnt():
        return target.c + P.polar(target.r, n(o['angle'], '각') * math.pi / 180);
      case LineEnt():
        return target.a + (target.b - target.a) * n(o['t'], '자리');
      case CurveEnt():
        return target.at(n(o['x'] ?? o['t'], '자리'));
      case PointEnt():
        throw FigureError('점 위에는 점을 놓을 수 없습니다', o['id'] as String?);
    }
  }

  List<P> _intersections(Ent a, Ent b) {
    if (a is PointEnt || b is PointEnt) throw FigureError('점과는 교점을 구할 수 없습니다', _current);
    if (a is LineEnt && b is LineEnt) {
      final p = lineLine(a.a, a.b, b.a, b.b);
      return p == null ? const [] : [p];
    }
    if (a is LineEnt && b is CircleEnt) return lineCircle(a.a, a.b, b.c, b.r);
    if (a is CircleEnt && b is LineEnt) return lineCircle(b.a, b.b, a.c, a.r);
    if (a is CircleEnt && b is CircleEnt) return circleCircle(a.c, a.r, b.c, b.r);
    if (a is CurveEnt && b is CurveEnt) {
      final out = <P>[];
      for (final pa in a.pieces) {
        for (final pb in b.pieces) {
          for (var i = 0; i + 1 < pa.length; i++) {
            for (var j = 0; j + 1 < pb.length; j++) {
              final p = segmentSegment(pa[i], pa[i + 1], pb[j], pb[j + 1]);
              if (p != null && out.every((q) => q.distanceTo(p) > 1e-6)) out.add(p);
            }
          }
        }
      }
      return out;
    }
    final curve = (a is CurveEnt ? a : b) as CurveEnt;
    final other = a is CurveEnt ? b : a;
    double side(P p) => switch (other) {
          LineEnt() => (p - other.a).cross((other.b - other.a).unit),
          CircleEnt() => p.distanceTo(other.c) - other.r,
          _ => 0.0,
        };
    final out = <P>[];
    for (var k = 0; k < curve.pieces.length; k++) {
      final ts = curve.params[k], ps = curve.pieces[k];
      for (var i = 0; i + 1 < ps.length; i++) {
        var f0 = side(ps[i]);
        final f1 = side(ps[i + 1]);
        if (f0 == 0) {
          out.add(ps[i]);
          continue;
        }
        if (f0 * f1 >= 0) continue;
        var lo = ts[i], hi = ts[i + 1];
        for (var it = 0; it < 60; it++) {
          final mid = (lo + hi) / 2;
          final fm = side(curve.at(mid));
          if (f0 * fm <= 0) {
            hi = mid;
          } else {
            lo = mid;
            f0 = fm;
          }
        }
        out.add(curve.at((lo + hi) / 2));
      }
    }
    return out;
  }

  double _nearestParam(CurveEnt c, P p) {
    var best = double.infinity, bk = 0, bi = 0;
    for (var k = 0; k < c.pieces.length; k++) {
      for (var i = 0; i < c.pieces[k].length; i++) {
        final d = c.pieces[k][i].distanceTo(p);
        if (d < best) {
          best = d;
          bk = k;
          bi = i;
        }
      }
    }
    final ts = c.params[bk];
    var lo = ts[math.max(0, bi - 1)], hi = ts[math.min(ts.length - 1, bi + 1)];
    for (var it = 0; it < 50; it++) {
      final m1 = lo + (hi - lo) / 3, m2 = hi - (hi - lo) / 3;
      if (c.at(m1).distanceTo(p) < c.at(m2).distanceTo(p)) {
        hi = m2;
      } else {
        lo = m1;
      }
    }
    return (lo + hi) / 2;
  }

  // ---- 선 ----

  Stroke? _stroke(Map<String, dynamic> o, String fallback) {
    final name = o['line'] as String? ?? fallback;
    final w = o['width'] == null ? null : n(o['width']);
    final dash = [style.dashOn, style.dashOff];
    final stroke = switch (name) {
      'none' => null,
      'main' => Stroke(w ?? style.mainLine),
      'thin' => Stroke(w ?? style.thinLine),
      'mid' => Stroke(w ?? style.midLine),
      'mid_dashed' => Stroke(w ?? style.midLine, dash: dash, roundCap: false),
      'dashed' => Stroke(w ?? style.thinLine, dash: dash, roundCap: false),
      // 동그란 점을 띄엄띄엄 찍는 점선. 길이 0 인 토막에 둥근 끝을 씌워 점으로 만든다.
      'dotted' => Stroke(w ?? style.thinLine * 2.2, dash: [0, (style.dashOn + style.dashOff) * 1.1]),
      'main_dashed' => Stroke(w ?? style.mainLine, dash: [style.dashOn * 1.6, style.dashOff * 1.6], roundCap: false),
      _ => throw FigureError('모르는 선 종류입니다: $name', _current),
    };
    if (stroke == null || _tLine == 1) return stroke;
    return Stroke(stroke.width * _tLine, dash: stroke.dash?.map((d) => d * _tLine).toList(), roundCap: stroke.roundCap);
  }

  void _draw(Map<String, dynamic> o, Path2 path, String fallback) {
    if (o['draw'] == false) return;
    final stroke = _stroke(o, fallback);
    final fill = o['fill'];
    final gray = fill == null || fill == false
        ? null
        : (fill == true || fill == 'light' ? style.lightGray : (fill == 'dark' ? style.darkGray : (fill == 'white' ? 1.0 : n(fill))));
    final id = o['id'] as String?;
    final shape = path.map(mm);
    if (gray != null) items.add(PathItem(shape, fill: gray, layer: nOr(o['fill_layer'], 0).round(), source: id));
    if (stroke != null) {
      items.add(PathItem(shape, stroke: stroke, layer: nOr(o['layer'], stroke.width >= style.mainLine ? 20 : 10).round(), source: id));
    }
  }

  void _line(Map<String, dynamic> o, LineEnt l) {
    final id = o['id'] as String?;
    if (id != null) ents[id] = l;
    if (o['draw'] == false) return;
    final d = (l.b - l.a).unit;
    if (d.length == 0) throw FigureError('두 점이 같아 선을 그을 수 없습니다', id);
    var a = l.a, b = l.b;
    final span = o['span'] as List?;
    final extend = o['extend'] as List?;
    if (span != null) {
      // 기준 점(a)에서 앞뒤로 뻗는 길이(mm).
      a = l.a - d * (n(span[0]) * scale / unit);
      b = l.a + d * (n(span[1]) * scale / unit);
    } else if (extend != null) {
      a = l.a - d * (n(extend[0]) * scale / unit);
      b = l.b + d * (n(extend[1]) * scale / unit);
    } else if (l.infA || l.infB) {
      final f = frame;
      if (f == null) throw FigureError('끝없는 선은 그림판 크기(canvas)나 span 이 있어야 그립니다', id);
      final clipped = _clipLine(l.a, d, f, l.infA, l.infB ? null : l.a.distanceTo(l.b));
      if (clipped == null) return;
      a = clipped.$1;
      b = clipped.$2;
    }
    final arrow = o['arrow'] as String?;
    final stroke = _stroke(o, 'main');
    final layer = stroke == null || stroke.width >= style.mainLine ? 20 : 10;
    if (arrow != null) {
      final size = nOr(o['arrow_size'], 1);
      if (arrow == 'end' || arrow == 'both') b = _arrowHead(b, d, layer, id, size);
      if (arrow == 'start' || arrow == 'both') a = _arrowHead(a, d * -1, layer, id, size);
    }
    _draw(o, Path2()..polyline([a, b]), 'main');
  }

  /// 화살촉을 그리고, 선이 촉 밖으로 삐져나오지 않게 선의 끝점을 촉 안쪽으로 당겨 돌려준다.
  P _arrowHead(P tip, P dir, int layer, String? source, [double size = 1]) {
    final len = style.arrowLength * size / unit, half = style.arrowWidth * size / 2 / unit, notch = style.arrowNotch * size / unit;
    final back = tip - dir * len;
    final inner = tip - dir * (len - notch);
    final path = Path2()
      ..polyline([tip, back + dir.normal * half, inner, back - dir.normal * half])
      ..close();
    items.add(PathItem(path.map(mm), fill: 0, layer: layer + 1, source: source));
    return inner;
  }

  (P, P)? _clipLine(P a, P d, List<double> f, bool backward, double? forwardLimit) {
    var t0 = backward ? -1e9 : 0.0, t1 = forwardLimit ?? 1e9;
    bool clip(double p, double q) {
      if (p.abs() < 1e-14) return q >= 0;
      final r = q / p;
      if (p < 0) {
        if (r > t1) return false;
        if (r > t0) t0 = r;
      } else {
        if (r < t0) return false;
        if (r < t1) t1 = r;
      }
      return true;
    }

    if (clip(-d.x, a.x - f[0]) && clip(d.x, f[2] - a.x) && clip(-d.y, a.y - f[1]) && clip(d.y, f[3] - a.y) && t1 > t0) {
      return (a + d * t0, a + d * t1);
    }
    return null;
  }

  // ---- 원·곡선 ----

  CircleEnt _circle(Map<String, dynamic> o) {
    final through3 = o['through3'] as List?;
    if (through3 != null) {
      final a = pt(through3[0]), b = pt(through3[1]), c = pt(through3[2]);
      final center = circumcenter(a, b, c);
      if (center == null) throw FigureError('세 점이 한 직선 위에 있습니다', o['id'] as String?);
      return CircleEnt(center, center.distanceTo(a));
    }
    final diameter = o['diameter'] as List?;
    if (diameter != null) {
      final a = pt(diameter[0]), b = pt(diameter[1]);
      return CircleEnt((a + b) * 0.5, a.distanceTo(b) / 2);
    }
    final c = pt(o['center'], '중심');
    if (o['radius'] != null) return CircleEnt(c, n(o['radius'], '반지름'));
    final on = o['through'] ?? o['from'];
    if (on == null) throw FigureError('반지름(radius)이나 지나는 점(through)이 필요합니다', o['id'] as String?);
    return CircleEnt(c, c.distanceTo(pt(on)));
  }

  double _sweepEnd(double a0, double a1, String dir) {
    var d = a1 - a0;
    switch (dir) {
      case 'ccw':
        while (d <= 0) {
          d += 2 * math.pi;
        }
        while (d > 2 * math.pi) {
          d -= 2 * math.pi;
        }
      case 'cw':
        while (d >= 0) {
          d -= 2 * math.pi;
        }
        while (d < -2 * math.pi) {
          d += 2 * math.pi;
        }
      default:
        while (d <= -math.pi) {
          d += 2 * math.pi;
        }
        while (d > math.pi) {
          d -= 2 * math.pi;
        }
    }
    return a0 + d;
  }

  void _curve(Map<String, dynamic> o, P Function(double) at, double t0, double t1, {required bool clip}) {
    final id = o['id'] as String?;
    final samples = (o['samples'] as num?)?.toInt() ?? 600;
    final f = clip ? frame : null;
    final range = o['range'] as List?;
    final lo = range != null ? n(range[0]) : f?[1], hi = range != null ? n(range[1]) : f?[3];
    final xlo = f?[0], xhi = f?[2];
    bool inside(P p) {
      if (p.x.isNaN || p.y.isNaN || p.x.isInfinite || p.y.isInfinite) return false;
      if (lo != null && p.y < lo - 1e-9) return false;
      if (hi != null && p.y > hi + 1e-9) return false;
      if (xlo != null && p.x < xlo - 1e-9) return false;
      if (xhi != null && p.x > xhi + 1e-9) return false;
      return true;
    }

    // 안쪽 t 와 바깥쪽 t 사이에서, 보이는 범위의 끝에 닿는 t 를 찾는다.
    double edge(double tin, double tout) {
      for (var i = 0; i < 50; i++) {
        final m = (tin + tout) / 2;
        inside(at(m)) ? tin = m : tout = m;
      }
      return tin;
    }

    final pieces = <List<P>>[], params = <List<double>>[];
    var cur = <P>[], curT = <double>[];
    void flush() {
      if (cur.length > 1) {
        pieces.add(cur);
        params.add(curT);
      }
      cur = <P>[];
      curT = <double>[];
    }

    final jump = 4.0 / unit; // 이웃한 두 점이 이보다 멀면 끊어진 곳으로 본다(mm 기준 4).
    double? prevT;
    var prevIn = false;
    for (var i = 0; i <= samples; i++) {
      final t = t0 + (t1 - t0) * i / samples;
      final p = at(t);
      final isIn = inside(p);
      if (isIn) {
        if (!prevIn && prevT != null) {
          final te = edge(t, prevT);
          cur.add(at(te));
          curT.add(te);
        } else if (prevIn && cur.isNotEmpty && cur.last.distanceTo(p) > math.max(jump, 20 * (t1 - t0).abs() / samples)) {
          flush();
        }
        cur.add(p);
        curT.add(t);
      } else if (prevIn && prevT != null) {
        final te = edge(prevT, t);
        cur.add(at(te));
        curT.add(te);
        flush();
      }
      prevIn = isIn;
      prevT = t;
    }
    flush();
    if (pieces.isEmpty) throw FigureError('곡선이 보이는 범위 안에 없습니다', id);
    final e = CurveEnt(at, pieces, params);
    if (id != null) ents[id] = e;
    final path = Path2();
    for (final piece in pieces) {
      path.polyline(piece);
    }
    if (o['type'] == 'ellipse' && o['angles'] == null) path.close();
    _draw(o, path, 'main');
  }

  // ---- 채움·길 ----

  Path2 _tracePath(List spec, {required bool close}) {
    final path = Path2();
    P? cur;
    for (final item in spec) {
      if (item is Map) {
        if (cur == null) throw FigureError('길은 점에서 시작해야 합니다', _current);
        final target = pt(item['to'], '끝점');
        if (item['arc'] != null) {
          final arc = item['arc'];
          final c = arc is String && ents[arc] is CircleEnt ? (ents[arc] as CircleEnt).c : pt(arc, '호의 중심');
          final a0 = (cur - c).angle;
          final a1 = _sweepEnd(a0, (target - c).angle, item['dir'] as String? ?? 'short');
          // 반지름은 시작점에서 끝점까지 고르게 바꾼다(두 점이 정확히 같은 원 위에 없을 때의 틈을 없앤다).
          final r0 = cur.distanceTo(c), r1 = target.distanceTo(c);
          if ((r0 - r1).abs() < 1e-9) {
            path.arc(c, r0, a0, a1, continuing: true);
          } else {
            const steps = 48;
            for (var i = 1; i <= steps; i++) {
              final t = i / steps;
              path.lineTo(c + P.polar(r0 + (r1 - r0) * t, a0 + (a1 - a0) * t));
            }
          }
        } else if (item['controls'] != null) {
          final controls = item['controls'];
          if (controls is! List || controls.length != 2) {
            throw FigureError('베지에 곡선에는 조절점 두 개가 필요합니다', _current);
          }
          path.cubicTo(pt(controls[0]), pt(controls[1]), target);
        } else if (item['curve'] != null) {
          final curve = ent(item['curve'], '곡선');
          if (curve is! CurveEnt) throw FigureError('curve 는 곡선이어야 합니다', _current);
          final ta = _nearestParam(curve, cur), tb = _nearestParam(curve, target);
          const steps = 200;
          for (var i = 1; i < steps; i++) {
            path.lineTo(curve.at(ta + (tb - ta) * i / steps));
          }
          path.lineTo(target);
        } else {
          throw FigureError('길의 조각을 읽을 수 없습니다', _current);
        }
        cur = target;
      } else {
        final p = pt(item);
        cur == null ? path.moveTo(p) : path.lineTo(p);
        cur = p;
      }
    }
    if (close) path.close();
    return path;
  }

  // ---- 표시 ----

  void _dot(P at, String kind, dynamic size, String? source) {
    final r = (size != null ? n(size) : (kind == 'small' ? style.smallDotRadius : style.dotRadius)) / unit;
    final path = (Path2()..arc(at, r, 0, 2 * math.pi)..close()).map(mm);
    if (kind == 'open') {
      // 빈 점은 테두리의 바깥 지름이 채운 점과 같게 그린다.
      final inner = (Path2()..arc(at, r - style.openDotLine / 2 / unit, 0, 2 * math.pi)..close()).map(mm);
      items.add(PathItem(inner, fill: 1, stroke: Stroke(style.openDotLine), layer: 30, source: source));
    } else {
      items.add(PathItem(path, fill: 0, layer: 30, source: source));
    }
  }

  void _label(P anchor, Map<String, dynamic> o, {String? defaultText, String? source, String part = ''}) {
    final raw = o['tex'] as String?;
    final text = raw ?? o['text'] as String? ?? defaultText;
    if (text == null) throw FigureError('라벨의 글(text)이 없습니다', _current);
    final dir = dirDeg(o['dir']);
    final offset = o['offset'] as List?;
    var pos = mm(anchor);
    double? anchorDeg;
    if (dir != null && o['center'] != true) {
      final rad = dir * math.pi / 180;
      final dist = nOr(o['dist'], style.labelGap);
      pos = pos + P(math.cos(rad), -math.sin(rad)) * dist;
      anchorDeg = (dir + 180) % 360;
    }
    // 물건에 붙은 글자("attach": true, 카드·공 위의 숫자): 부품을 돌리면 글자도 함께 돈다.
    // 글자 크기는 부품을 키워도 그대로이고(시험지도 카드만 키우고 숫자는 따로 정한다), 통째로 커지는 부품 안에서만 함께 커진다.
    final attach = o['attach'] == true;
    if (offset != null) {
      final by = P(n(offset[0]), n(offset[1])) * _tLine;
      final turned = attach ? by.rotate(_tRot) : by;
      pos = pos + P(turned.x, -turned.y);
    }
    // 손으로(또는 원본 맞춤으로) 옮긴 만큼. 관계와 따로 적어 두어, 관계를 고쳐도 옮긴 값이 남는다.
    final key = '$_keyPrefix$_key$part';
    final nudge = (doc['label_nudge'] as Map?)?[key] as List?;
    if (nudge != null) pos = pos + P(n(nudge[0]), -n(nudge[1]));
    items.add(TextItem(pos, text,
        key: key,
        anchorDeg: anchorDeg,
        sizePt: nOr(o['size'], style.labelPt) * _tLine,
        background: o['bg'] == true,
        backgroundPad: nOr(o['bg_pad'], 0.5),
        raw: raw != null,
        gray: o['color'] == null ? null : _gray(o['color']),
        rotateDeg: nOr(o['rotate'], 0) + (attach ? _tRot * 180 / math.pi : 0),
        layer: nOr(o['layer'], 40).round(),
        source: source));
  }

  void _axes(Map<String, dynamic> o) {
    final id = o['id'] as String?;
    final origin = o['origin'] == null ? const P(0, 0) : pt(o['origin']);
    final f = frame;
    List<double> range(String k, int lo, int hi) {
      final r = o[k] as List?;
      if (r != null) return [n(r[0]), n(r[1])];
      if (f == null) throw FigureError('축의 범위($k)가 필요합니다', id);
      return [f[lo], f[hi]];
    }

    final xr = range('x', 0, 2), yr = range('y', 1, 3);
    final stroke = Stroke(style.thinLine);
    final xTip = P(xr[1], origin.y), yTip = P(origin.x, yr[1]);
    final xEnd = _arrowHead(xTip, const P(1, 0), 10, id);
    final yEnd = _arrowHead(yTip, const P(0, 1), 10, id);
    items.add(PathItem((Path2()..polyline([P(xr[0], origin.y), xEnd])).map(mm), stroke: stroke, layer: 10, source: id));
    items.add(PathItem((Path2()..polyline([P(origin.x, yr[0]), yEnd])).map(mm), stroke: stroke, layer: 10, source: id));

    final labels = (o['labels'] as Map?)?.cast<String, dynamic>() ?? const {};
    void put(String key, P at, String text, List<double> offset) {
      final spec = labels[key];
      if (spec == false) return;
      final map = spec is Map ? spec.cast<String, dynamic>() : <String, dynamic>{if (spec is String) 'text': spec};
      _label(at, {'text': text, 'offset': offset, 'center': true, ...map}, source: id, part: ':$key');
    }

    put('x', xTip, 'x', [-0.9, -2.3]);
    put('y', yTip, 'y', [-2.0, -1.2]);
    put('origin', origin, r'\mathrm{O}', [-1.9, -2.1]);
  }

  void _angle(Map<String, dynamic> o) {
    final v = pt(o['at']);
    final a0 = (pt(o['from']) - v).angle;
    final a1 = _sweepEnd(a0, (pt(o['to']) - v).angle, o['dir'] as String? ?? 'ccw');
    final r = nOr(o['radius'], style.angleRadius) / unit;
    _draw(o, Path2()..arc(v, r, a0, a1), 'thin');
    final mid = (a0 + a1) / 2;
    if (o['mark'] == 'dot') {
      _dot(v + P.polar(r * 0.62, mid), 'small', o['mark_size'] ?? 0.22, o['id'] as String?);
    }
    final label = o['label'];
    if (label != null) {
      final map = label is Map ? label.cast<String, dynamic>() : <String, dynamic>{'text': label};
      final dist = nOr(map['dist'], nOr(o['radius'], style.angleRadius) + 1.9) / unit;
      _label(v + P.polar(dist, mid), {...map, 'center': true}..remove('dist'), source: o['id'] as String?);
    }
  }

  /// 길이 표시: 두 점을 잇는 가는 점선 호와 그 가운데의 글자.
  void _dimension(Map<String, dynamic> o) {
    final a = pt(o['from']), b = pt(o['to']);
    final bulge = nOr(o['bulge'], 2.5) / unit;
    final mid = (a + b) * 0.5 + (b - a).unit.normal * bulge;
    final path = Path2();
    final c = bulge.abs() < 1e-9 ? null : circumcenter(a, mid, b);
    if (c == null) {
      path.polyline([a, b]);
    } else {
      final a0 = (a - c).angle;
      final am = _sweepEnd(a0, (mid - c).angle, 'short');
      final a1 = _sweepEnd(am, (b - c).angle, 'short');
      path.arc(c, c.distanceTo(a), a0, a1);
    }
    _draw(o, path, 'dashed');
    final label = o['label'] ?? o['text'];
    if (label != null) {
      final map = label is Map ? label.cast<String, dynamic>() : <String, dynamic>{'text': label};
      _label(mid, {'bg': true, 'center': true, ...map}, source: o['id'] as String?);
    }
  }
}

final _pointName = RegExp(r"^([A-Za-z]+)(\d+)?('?)$");

/// 점 이름을 수능 표기(곧은 글자)로 바꾼다. A → \mathrm{A}, P1 → \mathrm{P}_{1}, F' → \mathrm{F}'.
String _pointTex(String id) {
  final m = _pointName.firstMatch(id);
  if (m == null) return id;
  final sub = m.group(2);
  return '\\mathrm{${m.group(1)}}${sub == null ? '' : '_{$sub}'}${m.group(3)}';
}

double _r(double v) => (v * 1000).round() / 1000;
