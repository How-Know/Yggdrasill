import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';

import '../widgets/student_back_button.dart';
import '../widgets/math_latex_view.dart';

List<String> _practiceSet(({String expression, int seed}) input) {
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
      });
      _focus.requestFocus();
      return;
    }
    final total = parseAdditionList(questions[_index])!.sum;
    final correct = BigInt.tryParse(_answer.text) == total;
    setState(() {
      _correct = correct;
      _error = correct ? null : '합을 다시 확인해 보세요.';
    });
    if (correct) _focus.unfocus();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            leading: StudentBackButton(onPressed: () => Navigator.pop(context)),
            title: const Text('덧셈 연습')),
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
                  final item = questions[_index].replaceAll('+', ' + ');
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
                                          textInputAction: TextInputAction.done,
                                          onSubmitted: (_) =>
                                              _submit(questions),
                                          decoration: InputDecoration(
                                              labelText: '내 답',
                                              errorText: _error,
                                              border:
                                                  const OutlineInputBorder())),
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
