import 'package:test/test.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

void main() {
  test('직접 관측은 식 전체이고 하위 받아올림을 따로 세지 않는다', () {
    List<String> direct(String expr) => matchAdditionSkills(parseAdditionList(expr)!).where((hit) => hit.direct).map((hit) => hit.skillId).toList();
    expect(direct('7+8'), contains('addition.basic.carry'));
    expect(direct('7+8'), isNot(contains('addition.carry.chain')));
    expect(direct('297+8'), containsAll(['addition.carry.chain', 'addition.pattern.near_round']));
    expect(direct('297+8'), isNot(contains('addition.basic.carry')));
    expect(direct('234+5'), contains('addition.place.multi.no_carry'));
    final many = matchAdditionSkills(parseAdditionList('27+38+15+42')!);
    expect(many.where((hit) => hit.direct).map((hit) => hit.skillId), ['addition.multi_operand']);
    expect(many.where((hit) => !hit.direct), isNotEmpty);
    expect(additionSkillCycle(), isNull);
  });

  test('관측이 없으면 미측정이고 적은 정답은 잠정이다', () {
    final now = DateTime.utc(2026, 11, 27);
    final empty = estimateSkill(SkillEstimateInput(skillId: 'addition.basic.carry', observations: const [], nowUtc: now));
    expect(empty.status, 'unmeasured');
    expect(empty.accuracy, isNull);
    final two = estimateSkill(SkillEstimateInput(
      skillId: 'addition.basic.carry',
      nowUtc: now,
      observations: [
        SkillObservation(expression: '7+8', atUtc: now, correct: true, timeEligible: false),
        SkillObservation(expression: '6+5', atUtc: now, correct: true, timeEligible: false),
      ],
    ));
    expect(two.status, 'insufficient');
    expect(two.speed, isNull);
    expect(two.fluency, isNull);
  });

  test('효율 120이면 속도는 100이고 내부 확률은 원시 정확도와 다르다', () {
    final now = DateTime.utc(2026, 11, 27);
    final rows = <SkillObservation>[
      for (var i = 0; i < 10; i++)
        SkillObservation(
          expression: '1${i}+2${i}',
          atUtc: now.subtract(Duration(minutes: i)),
          correct: i < 8,
          timeEligible: true,
          elapsedMs: 1000,
          standardMs: 1200,
        ),
    ];
    final estimate = estimateSkill(SkillEstimateInput(skillId: 'addition.place.two.no_carry', observations: rows, nowUtc: now));
    expect(estimate.accuracy, closeTo(80, 0.2));
    expect(estimate.efficiency, closeTo(120, 0.2));
    expect(estimate.speed, 100);
    expect(estimate.fluency, closeTo(80, 0.2));
    expect(estimate.internalProbability, closeTo(0.75, 0.02));
    final old = estimateSkill(SkillEstimateInput(
      skillId: 'addition.basic.carry',
      nowUtc: now,
      observations: [
        SkillObservation(expression: '7+8', atUtc: now.subtract(const Duration(days: 60)), correct: true, timeEligible: false),
      ],
    ));
    expect(old.accuracy, 100);
    expect(old.reviewDue, isTrue);
  });

  test('범위 밖을 끄면 한 자리 범위 밖으로 나가지 않고 같은 입력은 같은 식을 고른다', () {
    const scope = AdaptiveScope(
      minArity: 2,
      maxArity: 2,
      minDigits: 1,
      maxDigits: 1,
      carry: CarryFilter.mixed,
      bands: [true, true, true, true, true],
    );
    final cursor = AdaptiveCursor(
      scope: scope,
      estimates: const {},
      presented: {},
      purposeCounts: const [0, 0, 0, 0],
      seed: 3,
      step: 1,
    );
    final first = chooseNextAdditionItem(cursor);
    final second = chooseNextAdditionItem(cursor);
    expect(first.item, isNotNull);
    expect(first.item!.expr, second.item!.expr);
    expect(first.purpose, 'EXPLORE');
    expect(first.scope, 'main');
    final digits = first.item!.expr.split('+').map(int.parse);
    expect(digits.every((value) => value >= 1 && value <= 9), isTrue);
  });
}
