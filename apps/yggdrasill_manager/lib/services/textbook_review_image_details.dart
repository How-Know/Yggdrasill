import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Read both halves at a larger scale. Overlap keeps operators at the seam with their operands.
List<String> formulaReadingWindows(Uint8List png) {
  final decoder = img.PngDecoder();
  final info = decoder.startDecode(png);
  if (info == null || info.width < 2 || info.height < 1 ||
      info.height > info.width * 2 || info.width * info.height > 18000000) {
    return const [];
  }
  final image = decoder.decodeFrame(0);
  if (image == null) return const [];
  final width = (info.width * 0.62).ceil();
  final rows = info.height > width * 1.15 ? 2 : 1;
  final height = rows == 1 ? info.height : (info.height * 0.56).ceil();
  final windows = <String>[];
  for (var row = 0; row < rows; row++) {
    for (final x in [0, info.width - width]) {
      final tile = img.copyCrop(image, x: x, y: row * (info.height - height), width: width, height: height);
      final zoom = img.copyResize(tile, width: math.min(width * 2, 1152), interpolation: img.Interpolation.linear);
      final encoded = base64Encode(img.encodeJpg(zoom, quality: 94));
      if (encoded.length > 600000) return const [];
      windows.add(encoded);
    }
  }
  return windows.fold<int>(0, (n, s) => n + s.length) <= 2000000 ? windows : const [];
}

List<List<int>> renderedFigureBounds(Uint8List card) {
  final decoder = img.PngDecoder();
  if (decoder.startDecode(card) == null) return const [];
  final encoded = decoder.info.textData['ygg.figure.bounds'];
  if (encoded == null || encoded.length > 4096) return const [];
  try {
    final rows = jsonDecode(encoded);
    if (rows is! List || rows.length > 64) return const [];
    return [
      for (final row in rows)
        if (row is List && row.length == 3 && row.every((n) => n is int) &&
            row[0] > 0 && row[1] >= 0 && row[1] < row[2] && row[2] <= 1000) row.cast<int>(),
    ];
  } on FormatException {
    return const [];
  }
}

/// Overlapping reading windows. The original and the card have different line breaks.
List<String> solutionReadingWindows(Uint8List png) {
  final decoder = img.PngDecoder();
  final info = decoder.startDecode(png);
  if (info == null || info.width <= 0 || info.height <= info.width * 2 ||
      info.width * info.height > 18000000) {
    return const [];
  }
  final decoded = decoder.decodeFrame(0);
  if (decoded == null) return const [];
  final width = math.min(decoded.width, 800);
  final page = width == decoded.width ? decoded : img.copyResize(decoded, width: width);
  final count = (page.height / (width * 1.55)).ceil().clamp(2, 6);
  final stride = (page.height / count).ceil();
  final overlap = (width * 0.13).ceil();
  return [
    for (int row = 0; row < page.height; row += stride)
      base64Encode(img.encodeJpg(img.copyCrop(page, x: 0, y: math.max(0, row - overlap),
        width: width, height: math.min(page.height, row + stride + overlap) - math.max(0, row - overlap)), quality: 85)),
  ];
}
