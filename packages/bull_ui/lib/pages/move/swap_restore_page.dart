import 'package:bull_ui/bull_ui.dart';

class SwapRestoreRowData {
  final String kind;
  final String shortId;
  final String detail;
  final String completedLabel;
  final VoidCallback? onRescue;

  const SwapRestoreRowData({
    required this.kind,
    required this.shortId,
    required this.detail,
    required this.completedLabel,
    this.onRescue,
  });
}

class SwapRestorePage extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final bool loading;
  final String? error;
  final String emptyLabel;
  final String actionableLabel;
  final String recoverableTitle;
  final String allTitle;
  final List<SwapRestoreRowData> recoverable;
  final List<SwapRestoreRowData> others;

  const SwapRestorePage({
    super.key,
    required this.title,
    required this.onBack,
    this.loading = false,
    this.error,
    required this.emptyLabel,
    required this.actionableLabel,
    required this.recoverableTitle,
    required this.allTitle,
    this.recoverable = const [],
    this.others = const [],
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(child: _body(context)),
        ],
      ),
    ),
  );

  Widget _body(BuildContext context) {
    if (loading) {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: 4,
        itemBuilder: (_, _) => const BullShimmerLine(height: 44),
      );
    }
    if (error case final message?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: BullText(
            message,
            style: context.bullType.body,
            color: context.bull.textMuted,
            textAlign: .center,
          ),
        ),
      );
    }
    if (recoverable.isEmpty && others.isEmpty) {
      return Center(
        child: BullText(
          emptyLabel,
          style: context.bullType.body,
          color: context.bull.textMuted,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: BullText(
            actionableLabel,
            style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
            color: context.bull.textMuted,
          ),
        ),
        if (recoverable.isNotEmpty) ...[
          _section(context, recoverableTitle),
          for (final row in recoverable) _SwapRow(row),
        ],
        if (others.isNotEmpty) ...[
          if (recoverable.isNotEmpty) _section(context, allTitle),
          for (final row in others) _SwapRow(row),
        ],
      ],
    );
  }

  Widget _section(BuildContext context, String label) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: BullText(
        label.toUpperCase(),
        style: context.bullType.caption,
        color: context.bull.textMuted,
      ),
    ),
  );
}

class _SwapRow extends StatelessWidget {
  final SwapRestoreRowData data;

  const _SwapRow(this.data);

  @override
  Widget build(BuildContext context) {
    final open = data.onRescue;
    final name = [
      data.kind,
      data.shortId,
      data.detail,
      if (open == null) data.completedLabel,
    ].join(', ');
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                BullText(
                  data.kind,
                  style: context.bullType.body,
                  color: context.bull.text,
                ),
                BullText(
                  data.shortId,
                  style: context.bullType.caption,
                  color: context.bull.textMuted,
                ),
                const Gap(2),
                BullText(
                  data.detail,
                  style: context.bullType.caption,
                  color: context.bull.textMuted,
                ),
              ],
            ),
          ),
          const Gap(8),
          if (open == null)
            BullBadge(
              label: data.completedLabel,
              background: context.bull.success.withValues(alpha: 0.15),
              foreground: context.bull.success,
            )
          else
            BullIcon(
              BullIcons.chevronRight,
              color: context.bull.textMuted,
              size: 22,
            ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: open != null ? true : null,
      label: name,
      onTap: open,
      child: ExcludeSemantics(
        child: open == null
            ? row
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: row,
              ),
      ),
    );
  }
}
