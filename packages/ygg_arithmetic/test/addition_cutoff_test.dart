import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

void main() {
  test('v0.2 공통 과락선은 두 자리끼리 더할 때와 중간합을 이어 쓸 때 여유를 준다', () {
    for (final row in {
      '2+3': 2000,
      '8+3': 3000,
      '7+8': 3000,
      '23+45': 5250,
      '260+32': 5500,
      '72+48': 7000,
      '297+8': 5000,
      '19+18+51': 10750,
    }.entries) {
      expect(additionCutoffMs(parseAdditionList(row.key)!), row.value);
    }
  });
  test('서버 목표 등급은 복합식의 추가 작업량에만 적용', () {
    final carry = parseAdditionList('72+48')!;
    expect([
      for (final grade in [1, 2, 3, 4, 9])
        additionCutoffMs(carry, targetGrade: grade)
    ], [
      6250,
      6250,
      6500,
      7000,
      7000
    ]);
    expect(additionCutoffMs(parseAdditionList('7+8')!, targetGrade: 1), 3000);
  });
}
