import 'package:flutter/material.dart';

/// The card used for the student's scores and arithmetic results.
class StudentScoreCardSurface extends StatelessWidget {
  const StudentScoreCardSurface({super.key, this.padding, required this.child});

  final EdgeInsetsGeometry? padding;
  final Widget child;

  static final radius = BorderRadius.circular(22);
  static Color trackColor(ThemeData theme) =>
      theme.brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.12)
          : const Color(0xFFE5E5EA);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: dark
            ? null
            : const [
                BoxShadow(
                    color: Color(0x14000000),
                    blurRadius: 18,
                    offset: Offset(0, 6)),
              ],
      ),
      child: Material(
        color: dark ? theme.colorScheme.surfaceContainerHigh : Colors.white,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child:
            padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
  }
}
