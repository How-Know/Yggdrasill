import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

import '../../think/think_style.dart';

class NaturalSubtractionLab extends StatefulWidget {
  const NaturalSubtractionLab(
      {super.key, required this.onClose, this.operation = ArithmeticOp.sub});
  final ArithmeticOp operation;
  final VoidCallback onClose;

  @override
  State<NaturalSubtractionLab> createState() => _NaturalSubtractionLabState();
}

class _NaturalSubtractionLabState extends State<NaturalSubtractionLab> {
  late final _expression = TextEditingController(
      text: widget.operation == ArithmeticOp.sub ? '52−38' : examples.first);
  int _grade = 4;
  List<String> get examples => switch (widget.operation) {
        ArithmeticOp.integerAdd => const [
          '(-7)+(-3)', '(-7)+3', '3+(-7)', '7+(-3)', '(-3)+7', '(-7)+7', '0+(-7)'
        ],
        ArithmeticOp.rationalAdd => const ['1/6 + 1/4','(-1/3) + 0.75','1 3/4 + 2 1/2','0.8 + 0.35'],
        ArithmeticOp.rationalSub => const ['1/3 - 1/2','2 1/4 - 1 2/3','0.6 - 0.29','1/3 - (-1/3)'],
        ArithmeticOp.rationalMul => const ['2/3 × 9/4','(-1/2) × (-2)','2 1/4 × 1/3','0.24 × 0.5'],
        ArithmeticOp.rationalDiv => const ['(-7) ÷ 2','2/3 ÷ 4/9','0.45 ÷ 0.3','2 ÷ (-3/5)'],
        ArithmeticOp.integerMul => const ['(-7)×8','7×(-8)','(-7)×(-8)','(-23)×4','(-87)×(-96)','0×(-7)'],
        ArithmeticOp.integerDiv => const ['(-56)÷7','56÷(-7)','(-56)÷(-7)','(-408)÷4','936÷(-24)','0÷(-7)'],
        ArithmeticOp.integerSub => const [
          '3-7', '3-(-7)', '(-7)-3', '(-3)-(-7)', '(-7)-(-3)', '(-7)-(-7)', '0-(-7)'
        ],
        ArithmeticOp.mul => const [
            '7×8',
            '23×100',
            '21×3',
            '87×6',
            '12×13',
            '87×96',
            '234×567'
          ],
        ArithmeticOp.div => const [
            '56÷7',
            '29÷4',
            '84÷4',
            '74÷3',
            '408÷4',
            '936÷24',
            '3÷8'
          ],
        _ => const [
            '8−3',
            '13−8',
            '57−23',
            '52−38',
            '63−59',
            '100−1',
            '403−27',
            '84−27−16'
          ]
      };

  @override
  void dispose() {
    _expression.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = parseTrainingCalculation(widget.operation, _expression.text);
    return ColoredBox(
        color: kThinkBg,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            IconButton(
                tooltip: '연산 목록',
                onPressed: widget.onClose,
                icon: const Icon(Icons.arrow_back, color: kThinkSub, size: 18)),
            Text('${widget.operation.naturalLabel} 모델',
                style:
                    TextStyle(color: kThinkText, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 12),
          TextField(
              controller: _expression,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(color: kThinkText),
              decoration: InputDecoration(
                  labelText: '분석할 ${widget.operation.shortLabel}식')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final expr in examples)
              ThinkToggleChip(
                  icon: widget.operation == ArithmeticOp.sub || widget.operation == ArithmeticOp.integerSub
                      ? Icons.remove
                      : Icons.calculate_outlined,
                  label: expr,
                  selected: _expression.text == expr,
                  onChanged: (_) => setState(() => _expression.text = expr))
          ]),
          const SizedBox(height: 16),
          Wrap(spacing: 8, children: [
            for (final grade in [1, 2, 3, 4])
              ThinkToggleChip(
                  icon: Icons.flag_outlined,
                  label: '목표 $grade등급',
                  selected: grade == _grade,
                  onChanged: (_) => setState(() => _grade = grade))
          ]),
          const SizedBox(height: 16),
          if (item == null)
            Text(
                widget.operation.isRational
                    ? '정수·분수·소수로 두 항을 입력하세요. 분모와 나누는 수는 0이 될 수 없어요.'
                    : widget.operation == ArithmeticOp.integerAdd
                    ? '두 정수의 덧셈식을 입력하세요.'
                    : widget.operation == ArithmeticOp.integerSub
                    ? '두 정수의 뺄셈식을 입력하세요.'
                    : widget.operation == ArithmeticOp.integerMul
                    ? '두 정수의 곱셈식을 입력하세요.'
                    : widget.operation == ArithmeticOp.integerDiv
                    ? '몫이 정수인 나눗셈식을 입력하세요. 0으로 나눌 수 없어요.'
                    : widget.operation == ArithmeticOp.sub
                    ? '각 수를 빼고 남은 값이 0 이상인 식을 입력하세요.'
                    : widget.operation == ArithmeticOp.div
                        ? '두 자연수의 나눗셈식을 입력하세요. 나누는 수는 1 이상입니다.'
                        : '두 자연수의 곱셈식을 입력하세요.',
                style: TextStyle(color: kThinkSub))
          else ...[
            Text(
                '${item.display.replaceAll('-', item is SkillCalculation ? '−' : ' − ')} = ${item is ProductCalculation ? item.answerLabel : item.answer}',
                style: const TextStyle(
                    color: kThinkText,
                    fontSize: 24,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
                switch (item) {
                  SkillCalculation s => s.skillLabel,
                  SubtractionCalculation s =>
                    '${s.skill.label} · 표준 절차의 받아내림 ${s.borrows}회 · 0 경유 ${s.zeroCrossings}회',
                  ProductCalculation p => p.skillLabel,
                  _ => ''
                },
                style: const TextStyle(color: kThinkSub)),
            const SizedBox(height: 8),
            if (item is RationalCalculation && item.steps.isNotEmpty)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(item.steps.join(' · '), style: const TextStyle(color: kThinkSub))),
            if (item is RationalCalculation && item.naturalSteps.isNotEmpty)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(
                item.naturalSteps.map((step) => '${step.role} ${step.expression}').join(' · '),
                style: const TextStyle(color: kThinkSub))),
            Text(
                '비용 ${(item.costMilli / 1000).toStringAsFixed(3)}점 · 예상 ${(item.timeMs / 1000).toStringAsFixed(2)}초 · 과락선 ${(item.cutoffMs(targetGrade: _grade) / 1000).toStringAsFixed(2)}초',
                style: const TextStyle(color: kThinkText)),
          ],
        ]));
  }
}
