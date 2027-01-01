import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show DefaultTextStyle;
import 'package:primitives/primitives.dart' show BitcoinUnit;

typedef CoinSelectionAmount = ({int sats, BitcoinUnit unit});

typedef CoinSelectionRowData = ({
  ({String txId, int vout}) id,
  CoinSelectionAmount? amount,
  String? fiat,
  String address,
  String? addressType,
  bool selected,
  Widget? status,
  Widget? labels,
  VoidCallback onToggle,
});

typedef CoinSelectionCopy = ({
  String title,
  String close,
  String requested,
  String insufficient,
  String address,
  String type,
  String done,
});

/// Presents a selection controlled by the calling feature.
class CoinSelectionContent extends StatelessWidget {
  static const hiddenAmount = '••••••';

  final CoinSelectionAmount? total;
  final String? totalFiat;
  final List<CoinSelectionRowData> coins;
  final CoinSelectionCopy copy;
  final VoidCallback? onDone;
  final VoidCallback onClose;
  final bool showInsufficient;

  /// Renders the displayed address, including any accessible actions it offers.
  final Widget Function(String address, TextStyle style, Color color)?
  addressBuilder;

  const CoinSelectionContent({
    super.key,
    required this.total,
    required this.totalFiat,
    required this.coins,
    required this.copy,
    required this.onDone,
    required this.onClose,
    this.addressBuilder,
    required this.showInsufficient,
  });

  @override
  Widget build(BuildContext context) {
    final totalFiat = this.totalFiat;
    final type = context.bullType;
    final colors = context.bull;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SizedBox(width: 48),
              Expanded(
                child: Semantics(
                  header: true,
                  child: BullText(
                    copy.title,
                    textAlign: TextAlign.center,
                    style: type.subtitle.copyWith(color: colors.secondary),
                  ),
                ),
              ),
              BullInlineIconButton(
                tooltip: copy.close,
                icon: const BullIcon(BullIcons.close),
                onPressed: onClose,
              ),
            ],
          ),
          const Gap(32),
          DefaultTextStyle.merge(
            style: type.headline.copyWith(color: colors.secondary),
            child: switch (total) {
              (:final sats, :final unit) => BullAmountText.bitcoin(sats, unit),
              null => const Text(hiddenAmount),
            },
          ),
          if (totalFiat != null) ...[
            const Gap(4),
            BullText(
              '~$totalFiat',
              style: type.body.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
          const Gap(8),
          BullText(
            copy.requested,
            style: type.label.copyWith(color: colors.onSurfaceVariant),
          ),
          if (showInsufficient) ...[
            const Gap(8),
            BullText(
              copy.insufficient,
              style: type.label.copyWith(color: colors.error),
            ),
          ],
          const Gap(24),
          ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: coins.length,
            shrinkWrap: true,
            separatorBuilder: (_, _) => const Gap(24),
            itemBuilder: (_, index) {
              final coin = coins[index];
              final amount = switch (coin.amount) {
                (:final sats, :final unit) => BullAmountText.bitcoin(
                  sats,
                  unit,
                ),
                null => null,
              };
              final fiat = coin.fiat;
              final status = coin.status;
              final addressType = coin.addressType;
              final coinLabels = coin.labels;
              return BullBorderedTile(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      key: ValueKey(coin.id),
                      container: true,
                      label: amount == null
                          ? coin.address
                          : '${amount.label}, ${coin.address}',
                      checked: coin.selected,
                      button: true,
                      onTap: coin.onToggle,
                      child: ExcludeSemantics(
                        child: GestureDetector(
                          onTap: coin.onToggle,
                          behavior: HitTestBehavior.opaque,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: DefaultTextStyle.merge(
                                    style: type.headline,
                                    child: amount ?? const Text(hiddenAmount),
                                  ),
                                ),
                                BullCheckbox(
                                  checked: coin.selected,
                                  onChanged: null,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (fiat != null)
                      BullText(
                        '~$fiat',
                        style: type.caption.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    if (status != null) ...[const Gap(4), status],
                    const Gap(12),
                    Container(height: 1, color: colors.secondaryFixedDim),
                    Row(
                      children: [
                        BullText(copy.address, style: type.caption),
                        const Gap(4),
                        Expanded(
                          child:
                              addressBuilder?.call(
                                coin.address,
                                type.label,
                                colors.primaryText,
                              ) ??
                              BullText(coin.address, style: type.label),
                        ),
                        if (addressType != null) ...[
                          const Gap(8),
                          BullText(copy.type, style: type.caption),
                          const Gap(4),
                          BullText(addressType, style: type.label),
                        ],
                      ],
                    ),
                    if (coinLabels != null) ...[const Gap(8), coinLabels],
                  ],
                ),
              );
            },
          ),
          const Gap(24),
          BullButton.secondary(label: copy.done, onPressed: onDone),
          const Gap(24),
        ],
      ),
    );
  }
}
