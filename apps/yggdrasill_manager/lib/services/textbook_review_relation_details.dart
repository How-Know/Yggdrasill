import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

typedef _Box = ({int x, int y, int right, int bottom});
int _width(_Box b) => b.right - b.x;

// Measure connected ink, independently of the stored TeX or the model's previous verdict.
List<_Box> _horizontalStrokes(img.Image image) {
  final w = image.width, h = image.height;
  final ink = Uint8List(w * h);
  for (final p in image) {
    if (p.luminanceNormalized < 0.57 && p.aNormalized > 0.5) {
      ink[p.y * w + p.x] = 1;
    }
  }
  final queue = Int32List(ink.length);
  final strokes = <_Box>[];
  for (var pos = 0; pos < ink.length; pos++) {
    if (ink[pos] == 0) continue;
    var left = pos % w, top = pos ~/ w, right = left, bottom = top;
    var end = 1;
    queue[0] = pos;
    ink[pos] = 0;
    for (var head = 0; head < end; head++) {
      final i = queue[head], x = i % w, y = i ~/ w;
      left = math.min(left, x);
      right = math.max(right, x);
      bottom = math.max(bottom, y);
      for (var row = math.max(0, y - 1); row <= math.min(h - 1, y + 1); row++) {
        for (var col = math.max(0, x - 1);
            col <= math.min(w - 1, x + 1);
            col++) {
          final k = row * w + col;
          if (ink[k] == 0) continue;
          ink[k] = 0;
          queue[end++] = k;
        }
      }
    }
    final width = right - left + 1, height = bottom - top + 1;
    if (width >= 7 && width >= 4 * height && end >= width * height * 0.74) {
      strokes.add((x: left, y: top, right: right + 1, bottom: bottom + 1));
    }
  }
  return strokes;
}

List<List<_Box>> _relationRows(img.Image image) {
  final strokes = _horizontalStrokes(image);
  final pairs = <_Box>[];
  for (var i = 0; i < strokes.length; i++) {
    final a = strokes[i], w = _width(a);
    for (var j = i + 1; j < strokes.length; j++) {
      final b = strokes[j], gap = b.y - a.bottom;
      if (gap > w * 0.48) break;
      if (gap > 0 &&
          (b.x - a.x).abs() <= math.max(1, w * 0.12) &&
          (b.right - a.right).abs() <= math.max(1, w * 0.12)) {
        pairs.add((
          x: math.min(a.x, b.x),
          y: a.y,
          right: math.max(a.right, b.right),
          bottom: b.bottom
        ));
        break;
      }
    }
  }
  final rows = <List<_Box>>[];
  for (final pair in pairs) {
    if (rows.isEmpty || pair.y - rows.last.first.y > 3) rows.add([]);
    rows.last.add(pair);
  }
  for (final row in rows) {
    row.sort((a, b) => a.x.compareTo(b.x));
  }
  return rows;
}

img.Image _operandStrip(img.Image image, _Box box) {
  final w = _width(box);
  final center = (box.x + box.right) / 2;
  final x = math.max(0, box.x - (4.5 * w).round());
  final right = math.min(image.width, box.right + (6 * w).round());
  final y = math.max(0, box.y - (1.45 * w).round());
  final bottom = math.min(image.height, box.bottom + (1.55 * w).round());
  final crop =
      img.copyCrop(image, x: x, y: y, width: right - x, height: bottom - y);
  final strip = img.copyResize(crop,
      width: math.min(536, crop.width * 3),
      interpolation: img.Interpolation.linear);
  final out = img.Image(width: strip.width, height: strip.height + 10);
  img.fill(out, color: img.ColorRgb8(255, 255, 255));
  img.compositeImage(out, strip, dstY: 10);
  // The location tick is in the added margin. Preserve every source pixel in the operand strip.
  final tick = ((center - x) * strip.width / crop.width)
      .round()
      .clamp(0, strip.width - 1);
  img.drawLine(out,
      x1: tick,
      y1: 1,
      x2: tick,
      y2: 8,
      color: img.ColorRgb8(20, 94, 170),
      thickness: 2);
  return out;
}

/// One contact sheet per line. The same image processing is applied independently to both editions.
/// Counts are candidate counts; the surrounding operands identify corresponding expressions.
Map<String, dynamic> equalityWitnesses(Uint8List png) {
  final decoder = img.PngDecoder();
  final info = decoder.startDecode(png);
  if (info == null ||
      info.width <= 0 ||
      info.height <= 0 ||
      info.height > info.width * 2 ||
      info.width * info.height > 2500000) {
    return {};
  }
  final image = decoder.decodeFrame(0);
  if (image == null) return {};
  final rows =
      _relationRows(image).where((r) => r.isNotEmpty && r.length <= 8).take(3);
  final result = <Map<String, dynamic>>[];
  for (final row in rows) {
    final strips = row.map((b) => _operandStrip(image, b)).toList();
    final width = strips.map((s) => s.width).reduce(math.max);
    final height = strips.fold<int>(0, (h, s) => h + s.height + 5);
    if (height * width > 1500000) continue;
    final sheet = img.Image(width: width, height: height);
    img.fill(sheet, color: img.ColorRgb8(255, 255, 255));
    var y = 0;
    for (final strip in strips) {
      img.compositeImage(sheet, strip, dstY: y);
      y += strip.height + 5;
    }
    final jpeg = base64Encode(img.encodeJpg(sheet, quality: 95));
    if (jpeg.length <= 450000) {
      result.add({
        'boxes': [
          for (final b in row) [b.x, b.y, b.right, b.bottom]
        ],
        'jpeg': jpeg
      });
    }
  }
  return {'width': image.width, 'height': image.height, 'rows': result};
}
