import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

import '../widgets/student_back_button.dart';
import '../widgets/math_latex_view.dart';

List<String> _practiceSet(({String expression, int seed}) input) {
  final product = parseProduct(input.expression);
  if (product != null) {
    final op = product.features.op;
    final expressions = {product.display};
    final a = product.features.left, b = product.features.right;
    bool add(ProductCalculation? item) {
      if (item != null &&
          item.skillId == product.skillId &&
          item.needsRemainder == product.needsRemainder) {
        expressions.add(item.display);
      }
      return expressions.length >= 3;
    }

    final digits = product.operands.map(digitCount).toList();
    final bank = operationAssessmentPool(
        TrainingRequest(
            digits: digits,
            carry: op == ArithmeticOp.div
                ? (product.needsRemainder ? CarryFilter.some : CarryFilter.none)
                : CarryFilter.mixed,
            allowZero: true,
            count: 3,
            bands: List.filled(5, true),
            weights: List.filled(5, 1),
            seed: input.seed),
        op);
    for (final item in bank) {
      if (add(parseProduct(item.expr, op))) return expressions.toList();
    }
    // Nearby multiples preserve rare quotient patterns, including internal zeros.
    for (var i = 1; i <= 100; i++) {
      final delta = BigInt.from(i);
      for (final pair in [
        [a + delta, b],
        [a, b + delta],
        [a + b * delta, b],
        if (op == ArithmeticOp.div)
          [product.answer * (b + delta) + product.remainder!, b + delta]
      ]) {
        if (add(analyzeProductOperands(pair, op))) return expressions.toList();
      }
    }
    throw StateError('같은 유형의 연습 문제를 구성하지 못했습니다.');
  }
  final subtraction = parseSubtractionList(input.expression);
  if (subtraction != null) {
    final expressions = {subtraction.display};
    final fallback = switch (subtraction.skill) {
      SubtractionSkill.zeroCross ||
      SubtractionSkill.chain ||
      SubtractionSkill.multiple =>
        [4, 3],
      SubtractionSkill.sequence => [2, 1, 1],
      SubtractionSkill.previous || SubtractionSkill.subtractZero => [2, 1],
      SubtractionSkill.basic => [1, 1],
      _ => [2, 2],
    };
    for (final digits in [
      subtraction.operands.map((n) => n.toString().length).toList(),
      fallback
    ]) {
      final candidates = subtractionAssessmentPool(TrainingRequest(
          digits: digits,
          carry: CarryFilter.mixed,
          allowZero: true,
          count: 3,
          bands: const [true, true, true, true, true],
          weights: const [1, 1, 1, 1, 1],
          seed: input.seed));
      for (final candidate in candidates) {
        if (parseSubtractionList(candidate.expr)!.skill != subtraction.skill) {
          continue;
        }
        expressions.add(candidate.expr);
        if (expressions.length == 3) return expressions.toList();
      }
    }
    throw StateError('같은 유형의 뺄셈 문항을 구성하지 못했습니다.');
  }
  final item = parseAdditionList(input.expression)!;
  final expressions = {item.display};
  for (final carry in [
    item.hasCarry ? CarryFilter.some : CarryFilter.none,
    CarryFilter.mixed
  ]) {
    final set = generateAdditionSet(TrainingRequest(
      digits: item.operands.map((n) => n.toString().length).toList(),
      carry: carry,
      allowZero: item.operands.contains(BigInt.zero),
      count: 4,
      bands: const [true, true, true, true, true],
      weights: const [1, 1, 1, 1, 1],
      seed: input.seed,
    ));
    expressions.addAll(set.items.map((q) => q.expr));
    if (expressions.length >= 3) return expressions.take(3).toList();
  }
  throw StateError('연습 문항을 구성하지 못했습니다.');
}

class AdditionProfilePractice extends StatefulWidget {
  const AdditionProfilePractice({super.key, required this.expression});
  final String expression;
  @override
  State<AdditionProfilePractice> createState() =>
      _AdditionProfilePracticeState();
}

class _AdditionProfilePracticeState extends State<AdditionProfilePractice> {
  bool get _subtraction => widget.expression.contains('-');
  late final _op = parseProduct(widget.expression)?.features.op ??
      (_subtraction ? ArithmeticOp.sub : ArithmeticOp.add);
  final _remainder = TextEditingController();
  final _answer = TextEditingController();
  final _focus = FocusNode();
  late Future<List<String>> _questions = _generate();
  int _index = 0;
  bool _correct = false;
  String? _error;

  Future<List<String>> _generate() => compute(_practiceSet, (
        expression: widget.expression,
        seed: DateTime.now().microsecondsSinceEpoch & 0x7fffffff
      ));

  @override
  void dispose() {
    _answer.dispose();
    _remainder.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(List<String> questions) {
    if (_correct) {
      if (_index + 1 == questions.length) {
        Navigator.pop(context);
        return;
      }
      setState(() {
        _index++;
        _correct = false;
        _error = null;
        _answer.clear();
        _remainder.clear();
      });
      _focus.requestFocus();
      return;
    }
    final item = parseTrainingCalculation(_op, questions[_index])!;
    final correct = item is ProductCalculation
        ? item.accepts(_answer.text, _remainder.text)
        : BigInt.tryParse(_answer.text) == item.answer;
    setState(() {
      _correct = correct;
      _error = correct
          ? null
          : (_op.isProduct
              ? '답을 다시 확인해 보세요.'
              : _subtraction
                  ? '차를 다시 확인해 보세요.'
                  : '합을 다시 확인해 보세요.');
    });
    if (correct) _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            leading: StudentBackButton(onPressed: () => Navigator.pop(context)),
            title: Text('${_op.shortLabel} 연습')),
        body: SafeArea(
            child: FutureBuilder<List<String>>(
                future: _questions,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                        child: TextButton(
                            onPressed: () => setState(() {
                                  _questions = _generate();
                                }),
                            child: const Text('문제 다시 불러오기')));
                  }
                  final questions = snapshot.data;
                  if (questions == null) {
                    return const Center(
                        child: CircularProgressIndicator.adaptive());
                  }
                  final item = arithmeticLatex(questions[_index]);
                  final needsRemainder = _op == ArithmeticOp.div &&
                      parseProduct(questions[_index])!.needsRemainder;
                  return ListView(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 32),
                      children: [
                        Center(
                            child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 480),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                          '시간 제한 없는 연습 · ${_index + 1} / ${questions.length}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium),
                                      Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 36),
                                          child: Center(
                                              child: SingleChildScrollView(
                                                  scrollDirection:
                                                      Axis.horizontal,
                                                  child: MathLatexView(
                                                      latex: item,
                                                      fontSize: 34)))),
                                      TextField(
                                          controller: _answer,
                                          focusNode: _focus,
                                          readOnly: _correct,
                                          keyboardType: TextInputType.number,
                                          inputFormatters: [
                                            FilteringTextInputFormatter
                                                .digitsOnly
                                          ],
                                          textInputAction: needsRemainder
                                              ? TextInputAction.next
                                              : TextInputAction.done,
                                          onSubmitted: needsRemainder
                                              ? null
                                              : (_) => _submit(questions),
                                          decoration: InputDecoration(
                                              labelText:
                                                  needsRemainder ? '몫' : '내 답',
                                              errorText: _error,
                                              border:
                                                  const OutlineInputBorder())),
                                      if (needsRemainder)
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 12),
                                            child: TextField(
                                              controller: _remainder,
                                              readOnly: _correct,
                                              keyboardType:
                                                  TextInputType.number,
                                              inputFormatters: [
                                                FilteringTextInputFormatter
                                                    .digitsOnly
                                              ],
                                              onSubmitted: (_) =>
                                                  _submit(questions),
                                              decoration: const InputDecoration(
                                                  labelText: '나머지',
                                                  border: OutlineInputBorder()),
                                            )),
                                      if (_correct)
                                        Padding(
                                            padding:
                                                const EdgeInsets.only(top: 12),
                                            child: Semantics(
                                                liveRegion: true,
                                                child: const Text('정답이에요.'))),
                                      const SizedBox(height: 16),
                                      FilledButton(
                                          onPressed: () => _submit(questions),
                                          child: Text(_correct
                                              ? (_index + 1 == questions.length
                                                  ? '연습 마치기'
                                                  : '다음 문제')
                                              : '확인')),
                                    ]))),
                      ]);
                })),
      );
}
