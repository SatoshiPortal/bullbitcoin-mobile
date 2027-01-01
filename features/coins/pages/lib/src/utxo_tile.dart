import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;

import '../generated/l10n/coins_localizations.dart';
import 'coins_fiat_line.dart';
import 'coins_page.dart';

/// The derivation branch of a Bitcoin coin; a Liquid coin has none.
enum CoinKeychain { receive, change }

typedef CoinRowData = ({
  String id,
  BigInt amountSat,
  String address,
  List<String> labels,
  CoinKeychain? keychain,
  bool isLiquid,
  int confirmations,
  bool isConfirmed,
  bool isFrozen,
  bool selected,
});

/// A single coin (UTXO) row, built from resolved display data.
///
/// Layout (§14):
/// - L1: amount (tabular) + keychain badge.
/// - L2: fiat (when available).
/// - L3: shortened address, opened by a tap or copied by a long press · conf pill.
/// - L4: Frozen pill + label chips.
/// A frozen tile is dimmed with an info-blue left accent; a selected tile shows
/// only its ticked box. In selection mode a compact box
/// marks the row; the whole row is its tap target, so the box draws state only.
class UtxoTile extends StatelessWidget {
  const UtxoTile({
    super.key,
    required this.data,
    required this.display,
    required this.fiat,
    required this.selecting,
    this.onOpen,
    required this.onLongPress,
    required this.onToggle,
  });

  final CoinRowData data;
  final CoinsAmountDisplay display;
  final CoinsFiatRate? fiat;
  final bool selecting;
  final VoidCallback? onOpen;

  /// Long-press → enter selection (seeded with this coin).
  final VoidCallback onLongPress;

  /// Toggle this coin's checkbox (selection mode only).
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = CoinsLocalizations.of(context);
    final amountText = _amountText;
    final status = _status(loc);

    final selected = data.selected;
    // Selection shows only in the box; the accent marks a frozen coin.
    final accent = data.isFrozen ? colors.info : colors.transparent;

    final tile = Container(
      decoration: BoxDecoration(
        color: colors.background,
        border: Border(
          left: BorderSide(color: accent, width: 3),
          bottom: BorderSide(color: colors.outlineVariant),
        ),
      ),
      child: Opacity(
        opacity: data.isFrozen && !selected ? 0.62 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selecting) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: _box(context),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(child: _line1(context)),
                    CoinsFiatLine(
                      sats: data.amountSat,
                      rate: fiat,
                      summary: false,
                      hidden: display.hideAmounts,
                    ),
                    // The address keeps its 48dp copy target, which also
                    // spaces it from the amount above.
                    _line3(context),
                    if (_hasLine4) ...[
                      const SizedBox(height: 2),
                      ExcludeSemantics(child: _line4(context)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // Frozen coins are selectable too: the bar then offers Unfreeze.
    final tap = selecting ? onToggle : onOpen;
    final keychainLabel = _keychainLabel(loc);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: [
        amountText,
        data.address,
        status,
        if (data.isFrozen) loc.coinsFrozen,
        ?keychainLabel,
        ...data.labels,
      ].join(', '),
      button: !selecting && tap != null ? true : null,
      checked: selecting ? data.selected : null,
      enabled: tap == null ? null : true,
      onTap: tap,
      customSemanticsActions: {
        if (!selecting)
          CustomSemanticsAction(label: loc.coinsSelectCoins): onLongPress,
      },
      child: GestureDetector(
        onTap: tap,
        onLongPress: selecting ? tap : onLongPress,
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        child: tile,
      ),
    );
  }

  /// The selection mark: smaller than [BullCheckbox], whose own 48dp target
  /// the row already provides.
  Widget _box(BuildContext context) {
    final colors = context.bull;
    final checked = data.selected;
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        // Ink, as the prototype's `.ck`: black, white on the dark theme.
        color: checked ? colors.text : null,
        borderRadius: BorderRadius.circular(context.bullShapes.checkbox),
        border: Border.all(
          color: checked ? colors.text : colors.textMuted,
          width: 1.5,
        ),
      ),
      child: checked
          ? BullIcon(BullIcons.check, size: 14, color: colors.background)
          : null,
    );
  }

  String get _amountText =>
      display.hideAmounts ? '••••••' : coinsAmountText(data.amountSat, display);

  String _status(CoinsLocalizations loc) => !data.isConfirmed
      ? loc.coinsPending
      : data.isLiquid
      ? loc.coinsStatusConfirmed
      : loc.coinsConfsCount(data.confirmations);

  String? _keychainLabel(CoinsLocalizations loc) => switch (data.keychain) {
    _ when data.isLiquid => null,
    CoinKeychain.receive => loc.coinsKeychainReceive,
    CoinKeychain.change => loc.coinsKeychainChange,
    null => null,
  };

  bool get _hasLine4 => data.isFrozen || data.labels.isNotEmpty;

  Widget _line1(BuildContext context) {
    final colors = context.bull;
    final keychainLabel = _keychainLabel(CoinsLocalizations.of(context));
    return Row(
      children: [
        Expanded(
          child: coinsAmountValue(
            data.amountSat,
            display,
            mask: '••••••',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // Prototype `.li.tall .l`: semibold, tabular.
            style: context.bullType.body.copyWith(
              fontWeight: FontWeight.w600,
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
    final isReceive = data.keychain == CoinKeychain.receive;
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
            child: BullCopyValue(
              value: data.address,
              copyLabel: MaterialLocalizations.of(context).copyButtonLabel,
              small: true,
              semanticsLabel: CoinsLocalizations.of(context).addressLabel
                  .trim()
                  .replaceFirst(RegExp(r'\s*[:：]$'), ''),
              copiedMessage: CoinsLocalizations.of(context).coinsAddressCopied,
            ),
          ),
        ),
        const SizedBox(width: 8),
        ExcludeSemantics(child: _confPill(context)),
      ],
    );
  }

  Widget _confPill(BuildContext context) {
    final colors = context.bull;
    final pending = !data.isConfirmed;
    final status = _status(CoinsLocalizations.of(context));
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
          status,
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

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (data.isFrozen)
          BullPill(
            label: CoinsLocalizations.of(context).coinsFrozen,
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
