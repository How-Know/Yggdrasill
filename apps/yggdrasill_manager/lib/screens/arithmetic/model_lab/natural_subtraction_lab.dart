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
                  icon: widget.operation == ArithmeticOp.sub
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
                widget.operation == ArithmeticOp.sub
                    ? '각 수를 빼고 남은 값이 0 이상인 식을 입력하세요.'
                    : widget.operation == ArithmeticOp.div
                        ? '두 자연수의 나눗셈식을 입력하세요. 나누는 수는 1 이상입니다.'
                        : '두 자연수의 곱셈식을 입력하세요.',
                style: TextStyle(color: kThinkSub))
          else ...[
            Text(
                '${item.display.replaceAll('-', ' − ')} = ${item is ProductCalculation ? item.answerLabel : item.answer}',
                style: const TextStyle(
                    color: kThinkText,
                    fontSize: 24,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
                switch (item) {
                  SubtractionCalculation s =>
                    '${s.skill.label} · 표준 절차의 받아내림 ${s.borrows}회 · 0 경유 ${s.zeroCrossings}회',
                  ProductCalculation p => p.skillLabel,
                  _ => ''
                },
                style: const TextStyle(color: kThinkSub)),
            const SizedBox(height: 8),
            Text(
                '비용 ${(item.costMilli / 1000).toStringAsFixed(3)}점 · 예상 ${(item.timeMs / 1000).toStringAsFixed(2)}초 · 과락선 ${(item.cutoffMs(targetGrade: _grade) / 1000).toStringAsFixed(2)}초',
                style: const TextStyle(color: kThinkText)),
          ],
        ]));
  }
}
