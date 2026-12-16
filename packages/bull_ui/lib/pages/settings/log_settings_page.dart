import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class LogSettingsPage extends StatelessWidget {
  final String title;
  final Widget? progress;
  final String deleteLabel;
  final String shareLabel;
  final Widget filter;
  final Widget viewer;
  final VoidCallback onDelete;
  final VoidCallback onShare;
  final VoidCallback? onBack;

  const LogSettingsPage({
    super.key,
    required this.title,
    this.progress,
    required this.deleteLabel,
    required this.shareLabel,
    required this.filter,
    required this.viewer,
    required this.onDelete,
    required this.onShare,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      backgroundColor: context.bull.background,
      foregroundColor: context.bull.onSurface,
      surfaceTintColor: context.bull.background,
      scrolledUnderElevation: 0,
      title: Text(title, style: TextStyle(color: context.bull.onSurface)),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: progress ?? const SizedBox(height: 3),
      ),
      actions: [
        IconButton(
          key: const ValueKey('logs-delete'),
          tooltip: deleteLabel,
          icon: const Icon(Icons.delete_outline),
          onPressed: onDelete,
        ),
        filter,
        IconButton(
          key: const ValueKey('logs-share'),
          tooltip: shareLabel,
          icon: const Icon(Icons.share),
          onPressed: onShare,
        ),
      ],
    ),
    body: SafeArea(child: viewer),
  );
}

typedef LogLineData = ({
  Key? key,
  String text,
  String query,
  Color severityColor,
  String expandHint,
  String collapseHint,
  VoidCallback onCopy,
});

class LogsList extends StatelessWidget {
  final String count;
  final bool expandAll;
  final String wrapLabel;
  final String collapseLabel;
  final VoidCallback onToggleWrap;
  final Widget? list;
  final List<LogLineData>? lines;
  final Future<void> Function()? onRefresh;
  final String? emptyMessage;

  const LogsList({
    super.key,
    required this.count,
    required this.expandAll,
    required this.wrapLabel,
    required this.collapseLabel,
    required this.onToggleWrap,
    required Widget this.list,
  }) : lines = null,
       onRefresh = null,
       emptyMessage = null;

  const LogsList.lines({
    super.key,
    required this.count,
    required this.expandAll,
    required this.wrapLabel,
    required this.collapseLabel,
    required this.onToggleWrap,
    required List<LogLineData> this.lines,
    this.onRefresh,
    this.emptyMessage,
  }) : list = null;

  @override
  Widget build(BuildContext context) {
    final items = lines ?? const <LogLineData>[];
    return ColoredBox(
      color: context.bull.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    count,
                    style: context.bullType.label
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(color: context.bull.textMuted),
                  ),
                ),
                BullViewerActionButton(
                  key: const ValueKey('logs-wrap-all'),
                  onTap: onToggleWrap,
                  icon: expandAll ? Icons.compress : Icons.wrap_text,
                  label: expandAll ? collapseLabel : wrapLabel,
                ),
              ],
            ),
            Expanded(
              child:
                  list ??
                  BullRefreshIndicator(
                    onRefresh: onRefresh ?? () async {},
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: items.isEmpty ? 1 : items.length,
                      itemBuilder: (context, index) {
                        if (items.isEmpty) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: Text(
                              emptyMessage ?? '',
                              style: context.bullType.body.copyWith(
                                color: context.bull.textMuted,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          );
                        }
                        final line = items[index];
                        return LogLine(
                          key: line.key,
                          text: line.text,
                          index: index,
                          query: line.query,
                          expandAll: expandAll,
                          severityColor: line.severityColor,
                          expandHint: line.expandHint,
                          collapseHint: line.collapseHint,
                          onCopy: line.onCopy,
                        );
                      },
                    ),
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class LogsFilterButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onPressed;

  const LogsFilterButton({
    super.key,
    required this.label,
    required this.active,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('logs-filter'),
    tooltip: label,
    icon: Icon(
      Icons.tune,
      color: active ? context.bull.primary : context.bull.onSurface,
    ),
    onPressed: onPressed,
  );
}

class LogLine extends StatefulWidget {
  final String text;
  final int index;
  final String query;
  final bool expandAll;
  final Color severityColor;
  final String expandHint;
  final String collapseHint;
  final VoidCallback onCopy;

  const LogLine({
    super.key,
    required this.text,
    required this.index,
    required this.query,
    required this.expandAll,
    required this.severityColor,
    required this.expandHint,
    required this.collapseHint,
    required this.onCopy,
  });

  @override
  State<LogLine> createState() => _LogLineState();
}

class _LogLineState extends State<LogLine> {
  late bool _expanded = widget.expandAll;

  @override
  void didUpdateWidget(LogLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expandAll != widget.expandAll) {
      _expanded = widget.expandAll;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.severityColor;
    final text = Text.rich(
      _highlightedText(context.bull.onSurface),
      key: ValueKey('log-text-${widget.index}'),
      maxLines: _expanded ? null : 1,
      softWrap: _expanded,
      style: context.bullType.caption.copyWith(
        fontFamily: 'monospace',
        color: context.bull.onSurface,
      ),
    );
    final line = Semantics(
      container: true,
      button: true,
      expanded: _expanded,
      label: widget.text,
      hint: _expanded ? widget.collapseHint : widget.expandHint,
      onTap: _toggleExpanded,
      onLongPress: widget.onCopy,
      child: ExcludeSemantics(
        child: GestureDetector(
          key: ValueKey('log-entry-${widget.index}'),
          behavior: HitTestBehavior.opaque,
          onTap: _toggleExpanded,
          onLongPress: widget.onCopy,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _expanded
                  ? context.bull.surface
                  : context.bull.transparent,
              border: BorderDirectional(
                start: BorderSide(
                  color: _expanded ? color : context.bull.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
              // The severity colour marks a dot, not the text: FINE green or
              // CONFIG grey text was too faint to read on the light page.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Container(
                      key: ValueKey('log-severity-${widget.index}'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Collapsed lines scroll sideways at their natural width;
                  // an expanded line wraps within the row.
                  if (_expanded) Expanded(child: text) else text,
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (_expanded) return line;
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: line);
  }

  TextSpan _highlightedText(Color color) {
    final text = widget.text;
    final query = widget.query.trim();
    if (query.isEmpty) return TextSpan(text: text);

    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (start < text.length) {
      final match = lowerText.indexOf(lowerQuery, start);
      if (match == -1) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }
      if (match > start) {
        spans.add(TextSpan(text: text.substring(start, match)));
      }
      spans.add(
        TextSpan(
          text: text.substring(match, match + query.length),
          style: TextStyle(
            color: context.bull.onPrimary,
            backgroundColor: context.bull.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      start = match + query.length;
    }
    return TextSpan(
      style: TextStyle(color: color),
      children: spans,
    );
  }

  void _toggleExpanded() => setState(() => _expanded = !_expanded);
}
