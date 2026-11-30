import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:yggdrasill_manager/services/textbook_review_relation_details.dart';

void main() {
  test('같은 줄에서 빠진 등호 위치와 한 획만 남긴 위치를 구분한다', () {
    final page = img.Image(width: 280, height: 90);
    final ink = img.ColorRgb8(0, 0, 0);
    img.fill(page, color: img.ColorRgb8(255, 255, 255));
    void stroke(int x, int y) =>
        img.fillRect(page, x1: x, y1: y, x2: x + 14, y2: y + 1, color: ink);
    for (final x in [32, 88, 147, 199, 243]) {
      stroke(x, 40);
      stroke(x, 45);
    }
    final full = equalityWitnesses(img.encodePng(page))['rows'] as List;
    expect(full.single['boxes'].length, 5);
    expect(full.single['boxes'][2], [147, 40, 162, 47]);
    expect(img.decodeJpg(base64Decode(full.single['jpeg'])), isNotNull);
    img.fillRect(page,
        x1: 147, y1: 45, x2: 161, y2: 46, color: img.ColorRgb8(255, 255, 255));
    final missing = equalityWitnesses(img.encodePng(page))['rows'] as List;
    expect(missing.single['boxes'], [
      for (final x in [32, 88, 199, 243]) [x, 40, x + 15, 47]
    ]);
    stroke(111, 40);
    stroke(111, 45);
    final moved = equalityWitnesses(img.encodePng(page))['rows'] as List;
    expect(moved.single['boxes'].length, 5);
    expect(moved.single['boxes'], isNot(equals(full.single['boxes'])));
  });
}
