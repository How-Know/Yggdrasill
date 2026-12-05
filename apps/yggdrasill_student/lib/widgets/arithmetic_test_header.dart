import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';
import 'math_latex_view.dart';
import 'student_back_button.dart';

class ArithmeticTestHeader extends StatelessWidget {
  const ArithmeticTestHeader(
      {super.key,
      required this.step,
      required this.expression,
      required this.elapsed,
      required this.lives,
      required this.onBack,
      this.timeLeft,
      this.counter,
      this.caption})
      : assert(timeLeft != null || counter != null);
  final int step, lives;
  final String expression;
  final String? timeLeft, counter, caption;
  final VoidCallback onBack;
  final Animation<double> elapsed;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return Stack(children: [
      Positioned(
        top: top + 76,
        left: 24,
        right: 24,
        child: IgnorePointer(
            child: Column(children: [
          Text('제 $step문제',
              style: theme.textTheme.titleMedium?.copyWith(
                color: const Color(0xFF17201F),
                fontWeight: FontWeight.w700,
              )),
          const SizedBox(height: 12),
          FractionallySizedBox(
            widthFactor: .72,
            child: Center(
                child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: AnimatedBuilder(
                animation: elapsed,
                builder: (context, _) => LinearProgressIndicator(
                  value: 1 - elapsed.value,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(999),
                  stopIndicatorRadius: 0,
                  trackGap: 0,
                  color: elapsed.value < .75
                      ? YggGlassTokens.confirmActionColor
                      : Colors.orange.shade700,
                  backgroundColor: const Color(0xFFF0F3F2),
                  semanticsLabel: '문항 남은 시간',
                ),
              ),
            )),
          ),
          const SizedBox(height: 24),
          MathLatexView(
            latex: arithmeticLatex(expression),
            fontSize: 40,
            color: Colors.black87,
          ),
          if (caption != null) ...[
            const SizedBox(height: 8),
            Text(caption!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: const Color(0xFF60706D)))
          ],
        ])),
      ),
      Positioned(
        top: top + 8,
        left: MediaQuery.paddingOf(context).left + 20,
        right: MediaQuery.paddingOf(context).right + 20,
        child: Row(
          children: [
            StudentBackButton(
              onPressed: onBack,
            ),
            const Spacer(),
            if (timeLeft != null)
              const Icon(Icons.timer_outlined,
                  size: 16, color: Color(0xFF60706D)),
            if (timeLeft != null) const SizedBox(width: 4),
            Text(timeLeft ?? counter!,
                semanticsLabel: timeLeft == null ? null : '전체 남은 시간 $timeLeft',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: const Color(0xFF17201F),
                  fontWeight: FontWeight.w700,
                )),
          ],
        ),
      ),
      Positioned(
        top: top + 76,
        right: MediaQuery.paddingOf(context).right + 20,
        child: IgnorePointer(
            child: Semantics(
          label: '남은 생명력 $lives / 3',
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(height: 2),
              Icon(
                  i < lives
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 16,
                  color: i < lives
                      ? YggGlassTokens.confirmActionColor
                      : Colors.black26),
            ],
          ]),
        )),
      ),
    ]);
  }
}
