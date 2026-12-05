import 'package:flutter/material.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

/// Placed above the answer canvas (and the final report) without intercepting pencil input.
class ArithmeticVerdict extends StatelessWidget {
  const ArithmeticVerdict(
      {super.key,
      required this.step,
      required this.label,
      required this.total,
      required this.delta,
      required this.finished});
  final int step, total, delta;
  final String? label;
  final bool finished;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = label == '정답'
        ? YggGlassTokens.confirmActionColor
        : label == '오답'
            ? theme.colorScheme.error
            : theme.colorScheme.onSurfaceVariant;
    return IgnorePointer(
        child: SafeArea(
            child: Stack(children: [
      if (total > 0 && (!finished || label != null))
        Align(
            alignment: const Alignment(1, -.36),
            child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TweenAnimationBuilder<double>(
                    key: ValueKey((step, finished)),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1500),
                    builder: (context, t, _) {
                      if (finished && t >= 1) return const SizedBox.shrink();
                      return Semantics(
                          liveRegion: true,
                          child: Chip(
                              avatar: const Icon(Icons.assignment_outlined,
                                  size: 18),
                              label: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('숙제 $total문항',
                                        style: theme.textTheme.labelLarge),
                                    if (delta > 0 && t < 1)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(left: 6),
                                          child: Text('+$delta',
                                              style: theme.textTheme.labelLarge
                                                  ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: theme.colorScheme
                                                          .primary))),
                                  ])));
                    }))),
      if (label != null)
        Center(
            child: TweenAnimationBuilder<double>(
                key: ValueKey(step),
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 800),
                builder: (context, t, child) {
                  if (t >= 1) return const SizedBox.shrink();
                  final opacity = (t < .15
                          ? t / .15
                          : t > .65
                              ? (1 - t) / .35
                              : 1.0)
                      .clamp(0.0, 1.0);
                  return Opacity(
                      opacity: opacity,
                      child: Transform.scale(
                          scale: .88 +
                              .12 *
                                  Curves.easeOut
                                      .transform((t / .22).clamp(0.0, 1.0)),
                          child: child));
                },
                child: Semantics(
                    liveRegion: true,
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: theme.colorScheme.surface,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                                color: accent.withValues(alpha: .32))),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 12),
                            child:
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(
                                  label == '정답'
                                      ? Icons.check_circle_rounded
                                      : label == '오답'
                                          ? Icons.cancel_rounded
                                          : Icons.timelapse_rounded,
                                  color: accent),
                              const SizedBox(width: 8),
                              Text(label!,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: accent))
                            ])))))),
    ])));
  }
}
