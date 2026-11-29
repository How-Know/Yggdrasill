import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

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
