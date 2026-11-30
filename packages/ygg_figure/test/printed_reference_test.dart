import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:test/test.dart';
import 'package:ygg_figure/src/raster/gray_map.dart';

void main() {
  test('세로로 늘려 인쇄한 원본은 비교할 때만 인쇄 크기에 맞춘다', () {
    final directory = Directory.systemTemp.createTempSync('figure-reference-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final image = img.Image(width: 10, height: 6, numChannels: 1);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    for (var x = 0; x < image.width; x++) {
      image.setPixelRgb(x, 4, 0, 0, 0);
    }
    final file = File('${directory.path}/reference.png')
      ..writeAsBytesSync(img.encodePng(image));
    final printed = GrayMap.readPng(file.path, width: 10, height: 12);
    expect((printed.width, printed.height), (10, 12));
    expect(printed.at(3, 8), lessThan(128));
    expect(printed.at(3, 4), 255);

    final original = GrayMap.readPng(file.path);
    expect((original.width, original.height), (10, 6));
    expect(original.at(3, 4), 0);
  });
}

