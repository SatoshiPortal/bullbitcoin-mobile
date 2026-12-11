import 'package:bull_ui/bull_ui.dart';

typedef CoinRowData = ({
  String id,
  BigInt amountSat,
  String amountText,
  Widget? fiat,
  String address,
  List<String> labels,
  String? keychainLabel,
  bool isReceive,
  int confirmations,
  bool isPending,
  String status,
  bool isFrozen,
  bool selected,
});

/// A single coin (UTXO) row, built from resolved display data.
///
/// Layout (§14):
/// - L1: amount (tabular) + keychain badge.
/// - L2: fiat (when available).
/// - L3: truncated address + copy · conf pill.
/// - L4: Frozen pill + label chips.
/// A frozen tile is dimmed with an info-blue left accent; a selected tile gets a
/// red left accent and a tinted background. In selection mode a [BullCheckbox]
/// is shown; otherwise the row reveals a Freeze/Unfreeze swipe action.
class UtxoTile extends StatelessWidget {
  const UtxoTile({
    super.key,
    required this.data,
    required this.selecting,
    required this.selectLabel,
    required this.freezeLabel,
    required this.unfreezeLabel,
    required this.frozenLabel,
    this.onOpen,
    required this.onLongPress,
    required this.onToggle,
    required this.onSwipeAction,
    required this.onCopied,
  });

  final CoinRowData data;
  final bool selecting;
  final String selectLabel;
  final String freezeLabel;
  final String unfreezeLabel;
  final String frozenLabel;
  final VoidCallback? onOpen;

  /// Long-press → enter selection (seeded with this coin).
  final VoidCallback onLongPress;

  /// Toggle this coin's checkbox (selection mode only).
  final VoidCallback onToggle;

  /// Swipe action committed (freeze if unfrozen, unfreeze if frozen).
  final VoidCallback onSwipeAction;

  /// Address was copied to the clipboard.
  final VoidCallback onCopied;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;

    final selected = data.selected;
    final accent = selected
        ? colors.primary
        : data.isFrozen
        ? colors.info
        : colors.transparent;

    final tile = Container(
      decoration: BoxDecoration(
        color: selected
            ? colors.primary.withValues(alpha: 0.09)
            : colors.cardBackground,
        border: Border(
          left: BorderSide(color: accent, width: 3),
          bottom: BorderSide(color: colors.outlineVariant),
        ),
      ),
      child: Opacity(
        opacity: data.isFrozen && !selected ? 0.62 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selecting) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: ExcludeSemantics(
                    child: BullCheckbox(
                      checked: selected,
                      disabled: data.isFrozen,
                      onChanged: (_) => onToggle(),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
              ] else if (data.isFrozen) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: BullIcon(
                    BullIcons.acUnit,
                    size: 20,
                    color: colors.info,
                  ),
                ),
                const SizedBox(width: 11),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(child: _line1(context)),
                    ?data.fiat,
                    const SizedBox(height: 7),
                    _line3(context),
                    const SizedBox(height: 8),
                    ExcludeSemantics(child: _line4(context)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final freezeAction = data.isFrozen ? unfreezeLabel : freezeLabel;
    final tap = selecting ? onToggle : onOpen;
    final keychainLabel = data.keychainLabel;
    final tappable = Semantics(
      container: true,
      explicitChildNodes: true,
      label: [
        data.amountText,
        data.address,
        data.status,
        if (data.isFrozen) frozenLabel,
        ?keychainLabel,
        ...data.labels,
      ].join(', '),
      button: !selecting && tap != null ? true : null,
      checked: selecting ? data.selected : null,
      enabled: tap == null ? null : true,
      onTap: tap,
      customSemanticsActions: selecting
          ? null
          : {
              CustomSemanticsAction(label: selectLabel): onLongPress,
              CustomSemanticsAction(label: freezeAction): onSwipeAction,
            },
      child: GestureDetector(
        onTap: tap,
        onLongPress: selecting ? null : onLongPress,
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        child: tile,
      ),
    );

    return BullSwipeAction(
      enabled: !selecting,
      actionLabel: freezeAction,
      actionIcon: data.isFrozen ? BullIcons.lockOpen : BullIcons.acUnit,
      actionColor: data.isFrozen ? colors.textMuted : colors.info,
      actionForeground: colors.onPrimary,
      onAction: onSwipeAction,
      child: tappable,
    );
  }

  Widget _line1(BuildContext context) {
    final colors = context.bull;
    final keychainLabel = data.keychainLabel;
    return Row(
      children: [
        Expanded(
          child: Text(
            data.amountText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.bullType.body.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.text,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (keychainLabel != null) ...[
          const SizedBox(width: 8),
          _keychainBadge(context, keychainLabel),
        ],
      ],
    );
  }

  Widget _keychainBadge(BuildContext context, String label) {
    final colors = context.bull;
    final isReceive = data.isReceive;
    // Receive = bitcoin-orange text on orange@14%; Change = muted on muted@16%.
    final accent = isReceive ? colors.bitcoinOrange : colors.textMuted;
    return BullBadge(
      label: label,
      uppercase: true,
      background: accent.withValues(alpha: isReceive ? 0.14 : 0.16),
      foreground: accent,
    );
  }

  Widget _line3(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: BullAddressText(address: data.address, onCopied: onCopied),
          ),
        ),
        const SizedBox(width: 8),
        ExcludeSemantics(child: _confPill(context)),
      ],
    );
  }

  Widget _confPill(BuildContext context) {
    final colors = context.bull;
    final pending = data.isPending;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BullIcon(
          pending ? BullIcons.schedule : BullIcons.checkCircle,
          size: 13,
          color: pending ? colors.warning : colors.success,
        ),
        const SizedBox(width: 4),
        Text(
          data.status,
          style: context.bullType.caption.copyWith(
            fontWeight: pending ? FontWeight.w500 : FontWeight.w400,
            color: pending ? colors.warning : colors.textMuted,
          ),
        ),
      ],
    );
  }

  Widget _line4(BuildContext context) {
    final colors = context.bull;
    final labels = data.labels;

    if (!data.isFrozen && labels.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (data.isFrozen)
          BullPill(
            label: frozenLabel,
            icon: BullIcons.acUnit,
            iconSize: 11,
            background: colors.info.withValues(alpha: 0.14),
            foreground: colors.info,
          ),
        for (final label in labels) BullLabelChip(label: label),
      ],
    );
  }
}
