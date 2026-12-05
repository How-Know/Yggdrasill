import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart';
import 'package:yggdrasill_ui/yggdrasill_ui.dart';

import 'student_score_card_surface.dart';

const _families = [
  [ArithmeticOp.add, ArithmeticOp.integerAdd, ArithmeticOp.rationalAdd],
  [ArithmeticOp.sub, ArithmeticOp.integerSub, ArithmeticOp.rationalSub],
  [ArithmeticOp.mul, ArithmeticOp.integerMul, ArithmeticOp.rationalMul],
  [ArithmeticOp.div, ArithmeticOp.integerDiv, ArithmeticOp.rationalDiv],
];

class ArithmeticOperationBoard extends StatelessWidget {
  const ArithmeticOperationBoard({
    super.key,
    required this.measured,
    required this.previous,
    required this.total,
    this.compact = false,
  });

  final Set<ArithmeticOp> measured, previous;
  final int total;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final counts = [
      for (final family in _families) family.where(measured.contains).length
    ];
    final prior = [
      for (final family in _families)
        family
            .where((op) => measured.contains(op) && previous.contains(op))
            .length
    ];
    final hasHistory = prior.any((n) => n > 0);
    final hasNew = !listEquals(counts, prior);
    const title = '연산 실력을 알아가고 있어요';
    final size = compact ? (hasNew ? 56.0 : 40.0) : 108.0;
    final finalCount = '$total개 연산 중 ${measured.length}개 확인';
    final label = compact ? '사칙연산 측정 완료. $finalCount' : '$title. $finalCount';
    const hint = '자연수·정수·유리수에서 확인한 만큼 기호가 채워져요.';

    return Semantics(
      container: true,
      image: compact,
      label: label,
      hint: compact ? null : hint,
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 1850),
        builder: (context, t, _) {
          final progress = reduceMotion ? 1.0 : t;
          final levels = <double>[];
          for (var i = 0; i < counts.length; i++) {
            final delay = i * .025;
            final history = Interval(.06 + delay, (hasNew ? .40 : .84) + delay,
                    curve: Curves.easeOutCubic)
                .transform(progress);
            final gain = Interval((hasHistory ? .46 : .12) + delay, .92 + delay,
                    curve: Curves.easeInOutCubic)
                .transform(progress);
            levels.add((prior[i] * history + (counts[i] - prior[i]) * gain) /
                _families[i].length);
          }
          final glyph = SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: _OperationBoardPainter(
                    levels: levels,
                    entrance: progress,
                    track: StudentScoreCardSurface.trackColor(theme),
                    ink: colors.onSurface.withValues(alpha: .74),
                    fill: YggGlassTokens.confirmActionColor),
              ));
          if (compact) return glyph;
          // Count completed thirds, so the number advances with the ink.
          final shown = [
            for (final (i, level) in levels.indexed)
              (level * _families[i].length + .0001).floor()
          ].fold(0, (a, b) => a + b);
          final count = '$total개 연산 중 $shown개 확인';
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: LayoutBuilder(builder: (context, c) {
              final stacked = c.maxWidth < 360 ||
                  MediaQuery.textScalerOf(context).scale(16) > 22;
              final caption = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: stacked
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Text(title,
                      textAlign: stacked ? TextAlign.center : TextAlign.start,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(count,
                      style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(height: 4),
                  Text(hint,
                      textAlign: stacked ? TextAlign.center : TextAlign.start,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant)),
                ],
              );
              if (stacked) {
                return Column(
                    children: [glyph, const SizedBox(height: 12), caption]);
              }
              return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    glyph,
                    const SizedBox(width: 24),
                    Flexible(child: caption),
                  ]);
            }),
          );
        },
      ),
    );
  }
}

class _OperationBoardPainter extends CustomPainter {
  const _OperationBoardPainter(
      {required this.levels,
      required this.entrance,
      required this.track,
      required this.ink,
      required this.fill});

  final List<double> levels;
  final double entrance;
  final Color track, ink, fill;

  @override
  void paint(Canvas canvas, Size size) {
    // Draw in a fixed 108-unit grid so the compact score mark uses the same glyphs.
    final scale = math.min(size.width, size.height) / 108;
    canvas.save();
    canvas.scale(scale);
    for (var i = 0; i < levels.length; i++) {
      final rect = Rect.fromLTWH((i % 2) * 56.0, (i ~/ 2) * 56.0, 52, 52);
      final tile = RRect.fromRectAndRadius(rect, const Radius.circular(10));
      canvas.drawRRect(tile, Paint()..color = track);
      final appear = Interval(i * .025, .24 + i * .025, curve: Curves.easeOut)
          .transform(entrance);
      _drawSign(canvas, i, rect.center,
          ink.withValues(alpha: ink.a * (.35 + .65 * appear)));
      if (levels[i] <= 0) continue;
      // Clip the sign with the ink too: its submerged part reverses to white.
      canvas.save();
      canvas.clipRRect(tile);
      canvas.clipRect(Rect.fromLTRB(rect.left,
          rect.bottom - rect.height * levels[i], rect.right, rect.bottom));
      canvas.drawRect(rect, Paint()..color = fill);
      _drawSign(canvas, i, rect.center, Colors.white);
      canvas.restore();
    }
    canvas.restore();
  }

  void _drawSign(Canvas canvas, int index, Offset center, Color color) {
    final stroke = Paint()
      ..color = color
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round;
    void line(double dx, double dy) => canvas.drawLine(
        center - Offset(dx, dy), center + Offset(dx, dy), stroke);
    switch (index) {
      case 0:
        line(8.5, 0);
        line(0, 8.5);
      case 1:
        line(8.5, 0);
      case 2:
        line(6.5, 6.5);
        line(6.5, -6.5);
      case 3:
        line(8.5, 0);
        canvas.drawCircle(center - const Offset(0, 7), 2, stroke);
        canvas.drawCircle(center + const Offset(0, 7), 2, stroke);
    }
  }

  @override
  bool shouldRepaint(_OperationBoardPainter old) =>
      !listEquals(levels, old.levels) ||
      entrance != old.entrance ||
      track != old.track ||
      ink != old.ink ||
      fill != old.fill;
}
