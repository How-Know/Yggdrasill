// 삽화 원본(흑백 그림)을 본떠 부품으로 만든다.
//
//   dart run tool/trace_part.dart <원본.png> --ppi <해상도> --name <부품 이름> --out <부품 파일.json>
//       [--library csat-illust] [--source <원본 id>] [--drop-below 0.35] [--tolerance 0.3] [--levels 248,236,…]
//
// 주머니·상자처럼 손으로 다시 그리기 어려운 삽화는 원본의 밝기 경계선을 그대로 따라 그린 조각(shape)들로 바꾼다.
// 밝은 단계부터 어두운 단계까지 차례로 덧칠하므로 원본과 같은 모양·같은 밝기가 되고, 벡터라서 키워도 깨지지 않는다.
//
//   --drop-below : 그림 높이의 이 비율보다 아래에서 시작하는, 본체와 떨어진 덩어리(주머니 속의 카드·공·숫자)는
//                  부품에 넣지 않는다. 뺀 덩어리의 자리는 화면에 적어 주므로 내용물을 놓을 자리를 재는 데 쓴다.
//   --tolerance  : 경계선을 줄일 때 허용하는 어긋남(원본 픽셀 단위).
//   --min-area   : 이보다 작은 고리(픽셀 넓이)는 버린다. 원본에 잡티가 많을 때 키운다(기본 1.5).
//   --levels     : 밝기 단계(0~255)의 경계. 적지 않으면 원본에 쓰인 밝기들 사이사이로 정한다.
//
//   --erase x,y,w,h[:밝기] : 본뜨기 전에 원본의 그 네모(픽셀)를 한 밝기(기본 흰색)로 덮는다. 숫자·글자를 지울 때 쓴다.
//                  쉼표 대신 여러 번 적으려면 "x,y,w,h;x,y,w,h" 처럼 ; 로 잇는다.
//   --only-at x,y : 그 픽셀이 든 덩어리만 남기고 나머지는 지운다(겹치지 않게 놓인 물건 하나만 본뜰 때).
//   --crop x,y,w,h : 원본의 그 네모(픽셀)만 본뜬다.
//   --origin x,y : 부품의 (0,0) 이 될 자리(원본 픽셀, 소수 가능). 물건의 가운데를 적으면 놓고 돌리기 쉽다.
//   --unrotate 도 : 원본에서 물건이 그만큼(반시계 +) 기울어 있을 때, 바로 선 모양으로 되돌려 적는다.
//
// 부품 좌표는 mm 이고, 원점은 따로 적지 않으면 본뜬 네모의 왼쪽 아래, y 는 위로 자란다.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ygg_figure/src/raster/gray_map.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('사용법: dart run tool/trace_part.dart <원본.png> --ppi <해상도> --name <부품 이름> --out <부품 파일.json>');
    exit(64);
  }
  final ppi = double.parse(_arg(args, '--ppi') ?? '600');
  final name = _arg(args, '--name') ?? 'part';
  final out = _arg(args, '--out');
  final dropBelow = double.parse(_arg(args, '--drop-below') ?? '2');
  final tolerance = double.parse(_arg(args, '--tolerance') ?? '0.3');
  final minArea = double.parse(_arg(args, '--min-area') ?? '1.5');
  var map = GrayMap.readPng(args[0]);
  final mmPerPx = 25.4 / ppi;

  // 0) 지울 곳을 덮고, 한 덩어리만 남기고, 본뜰 네모만 잘라 낸다.
  for (final spec in (_arg(args, '--erase') ?? '').split(';').where((s) => s.trim().isNotEmpty)) {
    final halves = spec.split(':');
    final r = halves[0].split(',').map((v) => double.parse(v).round()).toList();
    final value = halves.length > 1 ? int.parse(halves[1]) : 255;
    for (var y = math.max(0, r[1]); y < math.min(map.height, r[1] + r[3]); y++) {
      for (var x = math.max(0, r[0]); x < math.min(map.width, r[0] + r[2]); x++) {
        map.data[y * map.width + x] = value;
      }
    }
  }
  final onlyAt = _arg(args, '--only-at')?.split(',').map((v) => double.parse(v).round()).toList();
  if (onlyAt != null) _keepBlobAt(map, onlyAt[0], onlyAt[1]);
  var cropX = 0, cropY = 0;
  final crop = _arg(args, '--crop')?.split(',').map((v) => double.parse(v).round()).toList();
  if (crop != null) {
    cropX = crop[0];
    cropY = crop[1];
    final cut = GrayMap(crop[2], crop[3]);
    for (var y = 0; y < crop[3]; y++) {
      for (var x = 0; x < crop[2]; x++) {
        final sx = cropX + x, sy = cropY + y;
        cut.data[y * crop[2] + x] = sx < 0 || sy < 0 || sx >= map.width || sy >= map.height ? 255 : map.data[sy * map.width + sx];
      }
    }
    map = cut;
  }
  final w = map.width, h = map.height;
  final origin = _arg(args, '--origin')?.split(',').map(double.parse).toList();
  final ox = origin == null ? 0.0 : origin[0] - cropX, oy = origin == null ? h.toDouble() : origin[1] - cropY;
  final turn = -double.parse(_arg(args, '--unrotate') ?? '0') * math.pi / 180;
  final cosT = math.cos(turn), sinT = math.sin(turn);
  var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  math.Point<double> place(math.Point<double> p) {
    final x = (p.x - ox) * mmPerPx, y = (oy - p.y) * mmPerPx;
    final q = math.Point(x * cosT - y * sinT, x * sinT + y * cosT);
    minX = math.min(minX, q.x);
    maxX = math.max(maxX, q.x);
    minY = math.min(minY, q.y);
    maxY = math.max(maxY, q.y);
    return q;
  }

  // 1) 본체와 떨어진 덩어리 가운데 아래쪽 것(내용물)을 지운다.
  final dropped = _dropLooseBlobs(map, dropBelow);

  // 2) 밝기 단계의 경계.
  final levels = _arg(args, '--levels')?.split(',').map(double.parse).toList() ?? _autoLevels(map);
  levels.sort((a, b) => b.compareTo(a));

  // 3) 단계마다 경계선을 따라 조각을 만든다(밝은 단계부터).
  final objects = <Map<String, dynamic>>[];
  var points = 0;
  for (var k = 0; k < levels.length; k++) {
    final hi = levels[k], lo = k + 1 < levels.length ? levels[k + 1] : -1.0;
    var sum = 0, count = 0;
    for (final v in map.data) {
      if (v < hi && v >= lo) {
        sum += v;
        count++;
      }
    }
    if (count == 0) continue;
    final loops = [
      for (final loop in _contours(map, hi))
        if (_area(loop).abs() >= minArea) _simplify(loop, tolerance),
    ].where((l) => l.length >= 3).toList();
    if (loops.isEmpty) continue;
    points += loops.fold(0, (s, l) => s + l.length);
    objects.add({
      'type': 'shape',
      'fill': ((sum / count / 255) * 1000).round() / 1000,
      'd': loops.map((l) => _pathData(l, place)).join(''),
    });
  }

  final part = {
    'format': 'ygg-figure-parts/1',
    'library': _arg(args, '--library') ?? 'csat-illust',
    'parts': {
      name: {
        'note': '원본을 본뜬 부품(tool/trace_part.dart). 손으로 고치지 말고 다시 본뜬다.',
        if (_arg(args, '--source') != null) 'source': _arg(args, '--source'),
        'size': origin == null ? [_r3(w * mmPerPx), _r3(h * mmPerPx)] : [_r3(maxX - minX), _r3(maxY - minY)],
        if (origin != null) 'box': [_r3(minX), _r3(minY), _r3(maxX), _r3(maxY)],
        'objects': objects,
      },
    },
  };
  if (out != null) {
    final b = StringBuffer('{\n');
    b.writeln('  "format": ${jsonEncode(part['format'])},');
    b.writeln('  "library": ${jsonEncode(part['library'])},');
    b.writeln('  "parts": {');
    final body = (part['parts'] as Map)[name] as Map;
    b.writeln('    ${jsonEncode(name)}: {');
    for (final key in body.keys.where((k) => k != 'objects')) {
      b.writeln('      ${jsonEncode(key)}: ${jsonEncode(body[key])},');
    }
    b.writeln('      "objects": [');
    b.writeln(objects.map((o) => '        ${jsonEncode(o)}').join(',\n'));
    b.writeln('      ]');
    b.writeln('    }');
    b.writeln('  }');
    b.writeln('}');
    File(out).parent.createSync(recursive: true);
    File(out).writeAsStringSync(b.toString());
  }
  stdout.writeln(jsonEncode({
    'size_px': [w, h],
    'size_mm': [_r3(w * mmPerPx), _r3(h * mmPerPx)],
    if (origin != null) 'box_mm': [_r3(minX), _r3(minY), _r3(maxX), _r3(maxY)],
    'levels': levels,
    'fills': [for (final o in objects) o['fill']],
    'points': points,
    'dropped': [
      for (final d in dropped)
        {
          'px': [d.x0, d.y0, d.x1, d.y1],
          // 부품 좌표(mm, 왼쪽 아래 기준)로 본 가운데와 크기.
          'center_mm': [_r3((d.x0 + d.x1 + 1) / 2 * mmPerPx), _r3((h - (d.y0 + d.y1 + 1) / 2) * mmPerPx)],
          'size_mm': [_r3((d.x1 - d.x0 + 1) * mmPerPx), _r3((d.y1 - d.y0 + 1) * mmPerPx)],
          'area_px': d.area,
          'mean': _r3(d.sum / d.area / 255),
        },
    ],
  }));
}

class _Blob {
  int x0 = 1 << 30, y0 = 1 << 30, x1 = -1, y1 = -1, area = 0, sum = 0;
}

/// 잉크(밝기 250 미만)가 이어진 덩어리를 찾아, 가장 큰 덩어리(본체)가 아니면서 그림 높이의 [below] 비율보다
/// 아래에서 시작하는 덩어리를 흰색으로 지운다. 지운 덩어리들을 돌려준다.
List<_Blob> _dropLooseBlobs(GrayMap map, double below) {
  final w = map.width, h = map.height;
  final label = Int32List(w * h);
  final blobs = <_Blob>[];
  final stack = <int>[];
  for (var start = 0; start < w * h; start++) {
    if (label[start] != 0 || map.data[start] >= 250) continue;
    final blob = _Blob();
    blobs.add(blob);
    final id = blobs.length;
    label[start] = id;
    stack.add(start);
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final x = i % w, y = i ~/ w;
      blob
        ..area += 1
        ..sum += map.data[i]
        ..x0 = math.min(blob.x0, x)
        ..x1 = math.max(blob.x1, x)
        ..y0 = math.min(blob.y0, y)
        ..y1 = math.max(blob.y1, y);
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final nx = x + dx, ny = y + dy;
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
          final j = ny * w + nx;
          if (label[j] == 0 && map.data[j] < 250) {
            label[j] = id;
            stack.add(j);
          }
        }
      }
    }
  }
  if (blobs.isEmpty) return const [];
  var main = 0;
  for (var i = 1; i < blobs.length; i++) {
    if (blobs[i].area > blobs[main].area) main = i;
  }
  final drop = <int>{
    for (var i = 0; i < blobs.length; i++)
      if (i != main && blobs[i].y0 >= below * h) i + 1,
  };
  for (var i = 0; i < w * h; i++) {
    if (drop.contains(label[i])) map.data[i] = 255;
  }
  return [for (final id in drop) blobs[id - 1]]..sort((a, b) => a.y0 != b.y0 ? a.y0.compareTo(b.y0) : a.x0.compareTo(b.x0));
}

/// 픽셀 (x, y) 가 든 잉크 덩어리(밝기 250 미만이 이어진 곳)만 남기고 나머지를 흰색으로 지운다.
void _keepBlobAt(GrayMap map, int x0, int y0) {
  final w = map.width, h = map.height;
  final keep = Uint8List(w * h);
  if (map.data[y0 * w + x0] >= 250) throw StateError('--only-at ($x0, $y0) 는 빈 곳입니다');
  final stack = <int>[y0 * w + x0];
  keep[y0 * w + x0] = 1;
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final x = i % w, y = i ~/ w;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final nx = x + dx, ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        final j = ny * w + nx;
        if (keep[j] == 0 && map.data[j] < 250) {
          keep[j] = 1;
          stack.add(j);
        }
      }
    }
  }
  for (var i = 0; i < w * h; i++) {
    if (keep[i] == 0) map.data[i] = 255;
  }
}

/// 원본에 쓰인 밝기들을 묶어, 묶음과 묶음 사이를 단계의 경계로 삼는다.
/// 색 수가 적은 그림(시험지 삽화)은 쓰인 밝기가 몇 가지뿐이라 이렇게 나누면 원본의 밝기가 그대로 남는다.
List<double> _autoLevels(GrayMap map) {
  final hist = List<int>.filled(256, 0);
  var ink = 0;
  for (final v in map.data) {
    if (v <= 250) {
      hist[v]++;
      ink++;
    }
  }
  final used = [
    for (var v = 0; v <= 250; v++)
      if (hist[v] > ink * 0.002) v,
  ];
  // 4단계 안쪽으로 붙은 밝기는 한 묶음으로 본다.
  final groups = <List<int>>[];
  for (final v in used) {
    if (groups.isNotEmpty && v - groups.last.last <= 4) {
      groups.last.add(v);
    } else {
      groups.add([v]);
    }
  }
  if (groups.length < 2 || groups.length > 24) {
    // 밝기가 고르게 퍼진 그림은 같은 간격으로 나눈다.
    return [for (var k = 0; k < 12; k++) 250 - k * 20.0];
  }
  return [
    for (var i = 0; i < groups.length; i++)
      i + 1 < groups.length ? (groups[i].last + groups[i + 1].first) / 2 : (groups[i].last + 255) / 2,
  ];
}

/// 밝기가 [level] 보다 어두운 곳의 경계선(닫힌 고리들). 좌표는 원본 픽셀 단위이고 픽셀의 가운데가 (x+0.5, y+0.5) 다.
List<List<math.Point<double>>> _contours(GrayMap map, double level) {
  final w = map.width + 2, h = map.height + 2;
  // 둘레에 흰 칸을 한 줄 둘러 모든 경계선이 닫히게 한다.
  double at(int x, int y) => (x == 0 || y == 0 || x == w - 1 || y == h - 1) ? 255 : map.data[(y - 1) * map.width + (x - 1)].toDouble();
  // 칸의 변마다 번호를 준다: 가로 변 (x,y)-(x+1,y) → 2·(y·w+x), 세로 변 (x,y)-(x,y+1) → 2·(y·w+x)+1.
  final link = <int, List<int>>{};
  final where = <int, math.Point<double>>{};
  math.Point<double> cross(int x0, int y0, int x1, int y1) {
    final a = at(x0, y0), b = at(x1, y1);
    final t = (level - a) / (b - a);
    // 넣은 테두리 한 칸과 픽셀 가운데까지의 반 칸을 되돌린다.
    return math.Point(x0 + (x1 - x0) * t - 0.5, y0 + (y1 - y0) * t - 0.5);
  }

  void join(int e1, int e2) {
    (link[e1] ??= []).add(e2);
    (link[e2] ??= []).add(e1);
  }

  for (var y = 0; y < h - 1; y++) {
    for (var x = 0; x < w - 1; x++) {
      final a = at(x, y) < level, b = at(x + 1, y) < level, c = at(x + 1, y + 1) < level, d = at(x, y + 1) < level;
      final code = (a ? 8 : 0) | (b ? 4 : 0) | (c ? 2 : 0) | (d ? 1 : 0);
      if (code == 0 || code == 15) continue;
      final top = 2 * (y * w + x), bottom = 2 * ((y + 1) * w + x), left = 2 * (y * w + x) + 1, right = 2 * (y * w + x + 1) + 1;
      if (a != b) where[top] ??= cross(x, y, x + 1, y);
      if (d != c) where[bottom] ??= cross(x, y + 1, x + 1, y + 1);
      if (a != d) where[left] ??= cross(x, y, x, y + 1);
      if (b != c) where[right] ??= cross(x + 1, y, x + 1, y + 1);
      switch (code) {
        case 1 || 14:
          join(left, bottom);
        case 2 || 13:
          join(bottom, right);
        case 3 || 12:
          join(left, right);
        case 4 || 11:
          join(top, right);
        case 6 || 9:
          join(top, bottom);
        case 7 || 8:
          join(top, left);
        case 5 || 10:
          // 맞모금끼리만 어두운 칸: 가운데 밝기로 이어지는 쪽을 정한다.
          final centerDark = (at(x, y) + at(x + 1, y) + at(x + 1, y + 1) + at(x, y + 1)) / 4 < level;
          if ((code == 5) == centerDark) {
            join(top, left);
            join(bottom, right);
          } else {
            join(top, right);
            join(left, bottom);
          }
      }
    }
  }

  final loops = <List<math.Point<double>>>[];
  final seen = <int>{};
  for (final start in link.keys) {
    if (seen.contains(start)) continue;
    final loop = <math.Point<double>>[];
    var prev = -1, cur = start;
    while (true) {
      seen.add(cur);
      loop.add(where[cur]!);
      final next = link[cur]!;
      // 맞모금 칸에서는 한 변에 선이 둘 닿을 수 없으므로 이웃은 언제나 둘이다.
      final to = next[0] != prev ? next[0] : next[1];
      if (to == start || (seen.contains(to) && to != start)) break;
      prev = cur;
      cur = to;
    }
    if (loop.length >= 3) loops.add(loop);
  }
  return loops;
}

double _area(List<math.Point<double>> loop) {
  var s = 0.0;
  for (var i = 0; i < loop.length; i++) {
    final a = loop[i], b = loop[(i + 1) % loop.length];
    s += a.x * b.y - b.x * a.y;
  }
  return s / 2;
}

/// 닫힌 고리의 점을 줄인다(더글러스-포이커). [tolerance] 는 허용하는 어긋남(픽셀).
List<math.Point<double>> _simplify(List<math.Point<double>> loop, double tolerance) {
  if (loop.length < 8) return loop;
  // 첫 점에서 가장 먼 점을 찾아 고리를 두 토막으로 나눈다.
  var far = 0;
  var best = -1.0;
  for (var i = 1; i < loop.length; i++) {
    final d = loop[i].distanceTo(loop[0]);
    if (d > best) {
      best = d;
      far = i;
    }
  }
  final keep = List<bool>.filled(loop.length + 1, false);
  final ring = [...loop, loop[0]];
  keep[0] = keep[far] = keep[loop.length] = true;
  final stack = <(int, int)>[(0, far), (far, loop.length)];
  while (stack.isNotEmpty) {
    final (a, b) = stack.removeLast();
    if (b - a < 2) continue;
    final p = ring[a], q = ring[b];
    final dx = q.x - p.x, dy = q.y - p.y;
    final len = math.sqrt(dx * dx + dy * dy);
    var worst = -1.0;
    var at = -1;
    for (var i = a + 1; i < b; i++) {
      final r = ring[i];
      final d = len == 0 ? r.distanceTo(p) : ((r.x - p.x) * dy - (r.y - p.y) * dx).abs() / len;
      if (d > worst) {
        worst = d;
        at = i;
      }
    }
    if (worst > tolerance) {
      keep[at] = true;
      stack
        ..add((a, at))
        ..add((at, b));
    }
  }
  return [
    for (var i = 0; i < loop.length; i++)
      if (keep[i]) loop[i],
  ];
}

/// 고리 하나를 길 글자열로 적는다. 첫 점은 자리 그대로, 나머지는 앞 점에서 옮긴 양(0.001mm 단위로 반올림)이다.
String _pathData(List<math.Point<double>> loop, math.Point<double> Function(math.Point<double>) place) {
  loop = [for (final p in loop) place(p)];
  int x(math.Point<double> p) => (p.x * 1000).round();
  int y(math.Point<double> p) => (p.y * 1000).round();
  String num(int v) {
    final neg = v < 0;
    final a = v.abs();
    var s = (a / 1000).toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    if (s.startsWith('0.')) s = s.substring(1);
    return neg ? '-$s' : s;
  }

  final b = StringBuffer('M${num(x(loop[0]))} ${num(y(loop[0]))}l');
  var px = x(loop[0]), py = y(loop[0]);
  var first = true;
  for (var i = 1; i < loop.length; i++) {
    final nx = x(loop[i]), ny = y(loop[i]);
    if (nx == px && ny == py) continue;
    final dx = num(nx - px), dy = num(ny - py);
    b.write('${first || dx.startsWith('-') ? '' : ' '}$dx${dy.startsWith('-') ? '' : ' '}$dy');
    first = false;
    px = nx;
    py = ny;
  }
  b.write('z');
  return b.toString();
}

double _r3(double v) => (v * 1000).round() / 1000;

String? _arg(List<String> args, String name) {
  final i = args.indexOf(name);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}
