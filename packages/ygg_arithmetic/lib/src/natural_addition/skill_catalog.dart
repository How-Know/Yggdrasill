import 'addition_engine.dart';
import 'addition_training.dart';

/// 자연수 덧셈 능력. 연산 비용 모델과 별개이며 교육과정 학년을 의미하지 않는다.
class AdditionSkill {
  const AdditionSkill({
    required this.id,
    required this.studentLabel,
    required this.teacherLabel,
    required this.prerequisites,
    required this.kind,
  });

  final String id;
  final String studentLabel;
  final String teacherLabel;
  final List<String> prerequisites;
  final String kind;
}

const additionSkillVersion = 'addition.skills.v1';

const additionSkills = <AdditionSkill>[
  AdditionSkill(id: 'addition.basic.no_carry', studentLabel: '한 자리 덧셈(받아올림 없음)', teacherLabel: '한 자리, 받아올림 없음', prerequisites: [], kind: 'performance'),
  AdditionSkill(id: 'addition.basic.carry', studentLabel: '한 자리 덧셈(받아올림 있음)', teacherLabel: '한 자리, 받아올림 있음', prerequisites: ['addition.basic.no_carry'], kind: 'performance'),
  AdditionSkill(id: 'addition.place.two.no_carry', studentLabel: '두 자리 수 덧셈', teacherLabel: '두 자리, 받아올림 없음', prerequisites: ['addition.basic.no_carry'], kind: 'performance'),
  AdditionSkill(id: 'addition.place.multi.no_carry', studentLabel: '세 자리 이상의 덧셈', teacherLabel: '세 자리 이상, 받아올림 없음', prerequisites: ['addition.place.two.no_carry'], kind: 'performance'),
  AdditionSkill(id: 'addition.carry.single', studentLabel: '받아올림 한 번', teacherLabel: '여러 자리, 받아올림 한 번', prerequisites: ['addition.basic.carry', 'addition.place.two.no_carry'], kind: 'performance'),
  AdditionSkill(id: 'addition.carry.multiple_independent', studentLabel: '여러 번의 독립 받아올림', teacherLabel: '받아올림 두 번 이상, 연쇄 없음', prerequisites: ['addition.carry.single'], kind: 'performance'),
  AdditionSkill(id: 'addition.carry.chain', studentLabel: '연쇄 받아올림', teacherLabel: '받아올림이 다음 자리로 이어짐', prerequisites: ['addition.carry.single'], kind: 'performance'),
  AdditionSkill(id: 'addition.multi_operand', studentLabel: '여러 수의 덧셈', teacherLabel: '세 수 이상', prerequisites: [], kind: 'performance'),
  AdditionSkill(id: 'addition.zero_operand', studentLabel: '0과의 덧셈', teacherLabel: '한 수가 0', prerequisites: [], kind: 'performance'),
  AdditionSkill(id: 'addition.pattern.complement', studentLabel: '합이 기준수가 되는 연산', teacherLabel: '합이 10의 거듭제곱', prerequisites: [], kind: 'strategy_opportunity'),
  AdditionSkill(id: 'addition.pattern.near_round', studentLabel: '기준수에 가까운 수가 있는 연산', teacherLabel: '두 자리 이상이 10의 거듭제곱과 거리 3 이내', prerequisites: [], kind: 'strategy_opportunity'),
  AdditionSkill(id: 'addition.pattern.tie', studentLabel: '같은 수의 덧셈', teacherLabel: '두 수가 같고 0이 아님', prerequisites: [], kind: 'strategy_opportunity'),
];

class SkillHit {
  const SkillHit({required this.skillId, required this.direct});

  final String skillId;
  final bool direct;
}

/// 한 식의 직접 관측과, 하위 단계에서만 보이는 간접 관측을 나눈다.
List<SkillHit> matchAdditionSkills(CompositeAddition item) {
  if (item.operands.length >= 3) {
    final hits = <SkillHit>[const SkillHit(skillId: 'addition.multi_operand', direct: true)];
    final seen = <String>{'addition.multi_operand'};
    for (final step in item.steps) {
      for (final id in binaryAdditionSkillIds(step.analysis)) {
        if (seen.add(id)) hits.add(SkillHit(skillId: id, direct: false));
      }
    }
    return hits;
  }
  final analysis = item.steps.single.analysis;
  return [for (final id in binaryAdditionSkillIds(analysis)) SkillHit(skillId: id, direct: true)];
}

List<String> binaryAdditionSkillIds(AdditionAnalysis analysis) {
  final a = analysis.a;
  final b = analysis.b;
  final digitsA = a == BigInt.zero ? 1 : a.toString().length;
  final digitsB = b == BigInt.zero ? 1 : b.toString().length;
  final maxDigits = digitsA > digitsB ? digitsA : digitsB;
  final carry = analysis.features.carryCount;
  final chain = analysis.features.carryChainMax;
  final ids = <String>[];
  final positive = a > BigInt.zero && b > BigInt.zero;
  if (digitsA == 1 && digitsB == 1 && positive && carry == 0) ids.add('addition.basic.no_carry');
  if (digitsA == 1 && digitsB == 1 && positive && carry >= 1) ids.add('addition.basic.carry');
  if (maxDigits == 2 && carry == 0) ids.add('addition.place.two.no_carry');
  if (maxDigits >= 3 && carry == 0) ids.add('addition.place.multi.no_carry');
  if (maxDigits >= 2 && carry == 1) ids.add('addition.carry.single');
  if (maxDigits >= 2 && carry >= 2 && chain <= 1) ids.add('addition.carry.multiple_independent');
  if (maxDigits >= 2 && chain >= 2) ids.add('addition.carry.chain');
  if (a == BigInt.zero || b == BigInt.zero) ids.add('addition.zero_operand');
  if (analysis.features.isRoundResult) ids.add('addition.pattern.complement');
  if (_nearRound(a) || _nearRound(b)) ids.add('addition.pattern.near_round');
  if (a == b && a > BigInt.zero) ids.add('addition.pattern.tie');
  return ids;
}

/// 두 자리 이상인 수가 같은 자리의 기준수(100, 200, 300…)와 3 이내면 가깝다.
bool _nearRound(BigInt value) {
  if (value < BigInt.from(10)) return false;
  final unit = BigInt.from(10).pow(value.toString().length - 1);
  final remainder = value % unit;
  final other = unit - remainder;
  final gap = remainder < other ? remainder : other;
  return gap <= BigInt.from(3);
}

String? additionSkillCycle() {
  final byId = {for (final skill in additionSkills) skill.id: skill};
  final seen = <String>{};
  final stack = <String>{};
  String? visit(String id) {
    if (stack.contains(id)) return id;
    if (!seen.add(id)) return null;
    stack.add(id);
    for (final next in byId[id]?.prerequisites ?? const <String>[]) {
      final found = visit(next);
      if (found != null) return found;
    }
    stack.remove(id);
    return null;
  }

  for (final skill in additionSkills) {
    final found = visit(skill.id);
    if (found != null) return found;
  }
  return null;
}
