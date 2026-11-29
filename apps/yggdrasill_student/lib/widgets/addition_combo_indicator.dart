import 'package:flutter/material.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

enum AdditionComboTier {
  good(3),
  great(5),
  superTier(10),
  expert(15),
  perfect(20);

  const AdditionComboTier(this.threshold);
  final int threshold;

  String get label => this == superTier ? 'SUPER' : name.toUpperCase();

  static AdditionComboTier? reached(int streak) =>
      values.where((tier) => streak >= tier.threshold).lastOrNull;

  static AdditionComboTier? next(int streak) =>
      values.where((tier) => streak < tier.threshold).firstOrNull;
}

/// Lives beside the submit action, leaving the writing surface interactive.
class AdditionComboIndicator extends StatelessWidget {
  const AdditionComboIndicator({
    super.key,
    required this.streak,
    required this.feedback,
  });

  final int streak;
  final String feedback;

  @override
  Widget build(BuildContext context) {
    final tier = AdditionComboTier.reached(streak);
    final next = AdditionComboTier.next(streak);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final duration =
        reducedMotion ? Duration.zero : const Duration(milliseconds: 220);
    const ink = Color(0xFF17201F);
    const secondary = Color(0xFF60706D);
    const accent = YggGlassTokens.confirmActionColor;
    final rank = tier?.label ?? '콤보';
    final oneAway = next != null && next.threshold == streak + 1;
    final detail = oneAway ? '정답 · 다음 ${next.label}' : feedback;

    return Semantics(
      liveRegion: true,
      label: [
        feedback,
        '$streak연속 정답',
        if (tier != null) tier.label,
        if (oneAway) '다음 정답이면 ${next.label}',
      ].join(', '),
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 184),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .96),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('$streak',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            height: 1,
                            color: ink,
                            fontFeatures: [FontFeature.tabularFigures()],
                          )),
                      const SizedBox(width: 8),
                      Flexible(
                        child: AnimatedSwitcher(
                          duration: duration,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(
                              scale: Tween(begin: .94, end: 1.0)
                                  .animate(animation),
                              child: child,
                            ),
                          ),
                          child: Text(rank,
                              key: ValueKey(rank),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                color: tier == null ? secondary : ink,
                              )),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: 112,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: streak.toDouble()),
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => Row(children: [
                        for (final segment in AdditionComboTier.values) ...[
                          if (segment.index > 0) const SizedBox(width: 4),
                          Expanded(child: _segment(segment, value, accent)),
                        ],
                      ]),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(detail,
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: secondary,
                      )),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _segment(AdditionComboTier tier, double streak, Color accent) {
    final start = tier.index == 0
        ? 0
        : AdditionComboTier.values[tier.index - 1].threshold;
    return LinearProgressIndicator(
      value: ((streak - start) / (tier.threshold - start)).clamp(0.0, 1.0),
      minHeight: 3,
      color: accent,
      backgroundColor: accent.withValues(alpha: .16),
      borderRadius: BorderRadius.circular(2),
      stopIndicatorRadius: 0,
      trackGap: 0,
    );
  }
}
