import 'package:flutter/material.dart';

/// An independently expandable row on the student's training result sheet.
class TrainingReportSection extends StatefulWidget {
  const TrainingReportSection(
      {super.key,
      required this.title,
      required this.summary,
      required this.builder});
  final String title, summary;
  final WidgetBuilder builder;

  @override
  State<TrainingReportSection> createState() => _TrainingReportSectionState();
}

class _TrainingReportSectionState extends State<TrainingReportSection> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Divider(height: 1, color: theme.dividerColor),
      Semantics(
          button: true,
          expanded: expanded,
          child: Material(
              color: Colors.transparent,
              child: InkWell(
                  onTap: () => setState(() => expanded = !expanded),
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 52),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(children: [
                            Expanded(
                                child: Text(widget.title,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                            fontWeight: FontWeight.w700))),
                            Text(widget.summary,
                                style: theme.textTheme.bodyMedium
                                    ?.copyWith(color: muted)),
                            const SizedBox(width: 8),
                            AnimatedRotation(
                                turns: expanded ? 0.5 : 0,
                                duration: const Duration(milliseconds: 180),
                                child: Icon(Icons.keyboard_arrow_down_rounded,
                                    size: 20, color: muted)),
                          ])))))),
      AnimatedSize(
          alignment: Alignment.topCenter,
          curve: Curves.easeOut,
          duration: const Duration(milliseconds: 180),
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: widget.builder(context))
              : const SizedBox.shrink()),
    ]);
  }
}
