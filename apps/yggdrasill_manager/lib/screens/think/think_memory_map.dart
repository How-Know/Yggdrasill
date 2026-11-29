import 'package:flutter/material.dart';
import '../../services/think/think_models.dart';
import 'think_style.dart';

const _colors = [kThinkAccent, kThinkBlue, kThinkLink, kThinkSub];

Set<String> _tags(ThinkMemory m) => m.tags
    .map((tag) => tag.trim().toLowerCase())
    .where((tag) => tag.isNotEmpty)
    .toSet();

String _title(ThinkMemory m) =>
    m.title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String _excerpt(ThinkMemory m) {
  final text = m.content.trim().replaceAll(RegExp(r'\s+'), ' ');
  return RegExp(r'^.*?[.!?。](?:\s|$)').stringMatch(text)?.trim() ?? text;
}

class ThinkMemoryMap extends StatefulWidget {
  const ThinkMemoryMap({
    super.key,
    required this.memories,
    required this.loading,
    required this.error,
    required this.onRefresh,
    required this.onOpenMemory,
  });

  final List<ThinkMemory> memories;
  final bool loading;
  final String? error;
  final VoidCallback onRefresh;
  final ValueChanged<String> onOpenMemory;

  @override
  State<ThinkMemoryMap> createState() => _ThinkMemoryMapState();
}

class _ThinkMemoryMapState extends State<ThinkMemoryMap> {
  ThinkMemoryKind? _kind;
  bool _past = false;
  bool _review = false;
  List<ThinkMemory>? _checked;
  List<(ThinkMemory, ThinkMemory, String)> _pairs = [];

  void _scan(List<ThinkMemory> memories) {
    final index = <String, List<ThinkMemory>>{};
    final pairs = <(String, String), (ThinkMemory, ThinkMemory, String)>{};
    for (final memory
        in memories.where((m) => m.status == ThinkMemoryStatus.active)) {
      final title = _title(memory);
      final keys = [
        if (title.isNotEmpty) '같은 제목 · $title',
        for (final tag in _tags(memory)) '공통 태그 · $tag',
      ];
      for (final key in keys) {
        final matches = index.putIfAbsent(key, () => []);
        for (final other in matches) {
          pairs.putIfAbsent((other.id, memory.id), () => (other, memory, key));
        }
        matches.add(memory);
      }
    }
    setState(() {
      _checked = memories;
      _pairs = pairs.values.toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.memories;
    final active =
        all.where((m) => m.status == ThinkMemoryStatus.active).length;
    final drafts = all.where((m) => m.status == ThinkMemoryStatus.draft).length;
    final visible = all
        .where((m) =>
            _past ||
            m.status == ThinkMemoryStatus.active ||
            m.status == ThinkMemoryStatus.draft)
        .toList();

    return ThinkPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ThinkBadge('전체 ${all.length}건', color: kThinkAccent),
                ThinkBadge('확정 $active건', color: kThinkLink),
                ThinkBadge('초안 $drafts건'),
                ThinkBadge('보관·대체 ${all.length - active - drafts}건'),
                ThinkToggleChip(
                    label: '보관·대체 포함',
                    icon: Icons.inventory_2_outlined,
                    selected: _past,
                    onChanged: (v) => setState(() {
                          _past = v;
                          _review = false;
                        })),
                ThinkToggleChip(
                    label: '충돌 검토',
                    icon: Icons.compare_arrows,
                    selected: _review,
                    onChanged: (v) => setState(() => _review = v)),
                IconButton(
                    tooltip: '새로고침',
                    icon: const Icon(Icons.refresh, color: kThinkSub),
                    onPressed: widget.loading ? null : widget.onRefresh),
              ],
            ),
          ),
          const Divider(height: 1, color: kThinkBorder),
          if (widget.error case final error?)
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(error, style: const TextStyle(color: kThinkError))),
          Expanded(
            child: widget.loading && all.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(color: kThinkAccent))
                : _review
                    ? _reviewList(all, active)
                    : _overview(visible),
          ),
        ],
      ),
    );
  }

  Widget _overview(List<ThinkMemory> memories) {
    final groups = <String, List<ThinkMemory>>{};
    final knownTags = {for (final memory in memories) ..._tags(memory)}
        .where((tag) => tag.runes.length >= 2)
        .toList()
      ..sort((a, b) {
        final length = b.length.compareTo(a.length);
        return length == 0 ? a.compareTo(b) : length;
      });
    for (final memory in memories) {
      if (_kind != null && memory.kind != _kind) continue;
      final title = _title(memory);
      final tag = _tags(memory).firstOrNull ??
          knownTags.where(title.contains).firstOrNull;
      final topic = tag ?? '${memory.kind.label} · 태그 없음';
      groups.putIfAbsent(topic, () => []).add(memory);
    }
    final topics = groups.keys.toList()..sort();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SizedBox(
          height: 256,
          child: LayoutBuilder(builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final center = size.center(Offset.zero);
            final nodes = [
              Offset(size.width * .23, size.height * .20),
              Offset(size.width * .77, size.height * .20),
              Offset(size.width * .23, size.height * .80),
              Offset(size.width * .77, size.height * .80),
            ];
            final width = (size.width * .42).clamp(0.0, 156.0).toDouble();
            Widget node(Offset point, String label, int count, Color color,
                    bool selected, VoidCallback tap) =>
                Positioned(
                  left: point.dx - width / 2,
                  top: point.dy - 28,
                  width: width,
                  height: 56,
                  child: OutlinedButton(
                    onPressed: tap,
                    style: thinkOutlineButton().copyWith(
                      foregroundColor:
                          WidgetStatePropertyAll(selected ? kThinkText : color),
                      backgroundColor: WidgetStatePropertyAll(selected
                          ? Color.alphaBlend(
                              color.withValues(alpha: .25), kThinkBg)
                          : kThinkBg),
                      side: WidgetStatePropertyAll(BorderSide(
                          color: color.withValues(alpha: selected ? 1 : .55))),
                      padding: const WidgetStatePropertyAll(EdgeInsets.all(4)),
                    ),
                    child: Text('$label\n$count건',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  ),
                );

            return Stack(
              children: [
                Positioned.fill(
                    child: CustomPaint(painter: _Branches(nodes, _kind))),
                node(center, '기억 전체', memories.length, kThinkAccent,
                    _kind == null, () => setState(() => _kind = null)),
                for (final kind in ThinkMemoryKind.values)
                  node(
                      nodes[kind.index],
                      kind.label,
                      memories.where((m) => m.kind == kind).length,
                      _colors[kind.index],
                      _kind == kind,
                      () =>
                          setState(() => _kind = _kind == kind ? null : kind)),
              ],
            );
          }),
        ),
        Text(_kind == null ? '주제별 기억' : '${_kind!.label} · 주제별 기억',
            style: const TextStyle(
                color: kThinkText, fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (topics.isEmpty)
          const Text('표시할 기억이 없습니다.', style: TextStyle(color: kThinkSub)),
        for (final topic in topics)
          ExpansionTile(
            key: PageStorageKey((_kind, topic)),
            initiallyExpanded: topics.length <= 3,
            title: Text('$topic · ${groups[topic]!.length}건',
                style: const TextStyle(color: kThinkText)),
            children: [
              for (final memory in groups[topic]!)
                ListTile(
                  title: Text(memory.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kThinkText)),
                  subtitle: Text(_excerpt(memory),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kThinkSub)),
                  leading: Icon(Icons.circle,
                      size: 10, color: _colors[memory.kind.index]),
                  trailing: ThinkBadge(memory.status.label),
                  onTap: () => widget.onOpenMemory(memory.id),
                ),
            ],
          ),
      ],
    );
  }

  Widget _reviewList(List<ThinkMemory> memories, int active) {
    final checked = identical(_checked, memories);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: 1 + (checked ? _pairs.length : 0),
      itemBuilder: (context, index) {
        if (index > 0) {
          final (left, right, reason) = _pairs[index - 1];
          return ListTile(
            title: Text('${left.title} ↔ ${right.title}',
                style: const TextStyle(color: kThinkText)),
            subtitle: Text(reason, style: const TextStyle(color: kThinkSub)),
            trailing: const Icon(Icons.chevron_right, color: kThinkSub),
            onTap: () => _compare(left, right, reason),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                    checked
                        ? '확정 $active건 · 비교 후보 ${_pairs.length}쌍'
                        : '비교 전 · 확정 $active건',
                    style: const TextStyle(color: kThinkText)),
                OutlinedButton.icon(
                  style: thinkOutlineButton(),
                  onPressed: widget.loading ? null : () => _scan(memories),
                  icon: const Icon(Icons.compare_arrows),
                  label: const Text('후보 찾기'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('동일한 제목과 공통 태그를 확인합니다. 내용상 충돌 여부는 원문을 비교해 판단하세요.',
                style: TextStyle(color: kThinkSub)),
            if (checked && _pairs.isEmpty)
              const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('제목과 태그 기준에 해당하는 쌍이 없습니다.',
                      style: TextStyle(color: kThinkSub))),
          ],
        );
      },
    );
  }

  Future<void> _compare(ThinkMemory left, ThinkMemory right, String reason) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: kThinkBg,
          title: Text(reason, style: const TextStyle(color: kThinkText)),
          content: SizedBox(
            width: 820,
            height: 400,
            child: Row(
              children: [
                for (final memory in [left, right])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(memory.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: kThinkText,
                                  fontWeight: FontWeight.bold)),
                          Text(
                              '${memory.kind.label} · ${memory.scopeLabel} · v${memory.version}',
                              style: const TextStyle(color: kThinkSub)),
                          const SizedBox(height: 8),
                          Expanded(
                              child: SingleChildScrollView(
                                  child: SelectableText(memory.content,
                                      style: const TextStyle(
                                          color: kThinkText, height: 1.5)))),
                          const SizedBox(height: 8),
                          OutlinedButton(
                            style: thinkOutlineButton(),
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onOpenMemory(memory.id);
                            },
                            child: const Text('편집·보관'),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('닫기'))
          ],
        ),
      );
}

class _Branches extends CustomPainter {
  const _Branches(this.nodes, this.selected);
  final List<Offset> nodes;
  final ThinkMemoryKind? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (final kind in ThinkMemoryKind.values) {
      final end = nodes[kind.index];
      final middle = (center.dx + end.dx) / 2;
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..cubicTo(middle, center.dy, middle, end.dy, end.dx, end.dy);
      canvas.drawPath(
          path,
          Paint()
            ..color = _colors[kind.index].withValues(
                alpha: selected == null || selected == kind ? .72 : .20)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_Branches oldDelegate) =>
      oldDelegate.selected != selected || oldDelegate.nodes != nodes;
}
