import '../generated/l10n/address_view_localizations.dart';

import 'package:bull_ui/bull_ui.dart'
    show BullAmount, BullSpacing, BullThemeX, BullTypographyX, Gap;
import 'package:material_ui/material_ui.dart';

class AddressDetailCard extends StatelessWidget {
  static String localizedIndex(BuildContext context, int index) =>
      '${AddressViewLocalizations.of(context).addressCardIndexLabel}$index';

  const AddressDetailCard({
    super.key,
    required this.usageLabel,
    required this.indexLabel,
    required this.balanceLabel,
    required this.address,
    required this.balance,
    this.labels,
  });

  final String usageLabel;
  final String indexLabel;
  final String balanceLabel;
  final Widget address;
  final Widget balance;
  final Widget? labels;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final metaStyle = context.bullType.caption.copyWith(
      color: colors.textMuted,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BullSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: BullSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      indexLabel,
                      style: metaStyle.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                      ),
                    ),
                    ExcludeSemantics(child: Text('·', style: metaStyle)),
                    Text(usageLabel, style: metaStyle),
                  ],
                ),
              ),
              const Gap(BullSpacing.sm),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.45,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Semantics(label: balanceLabel, child: balance),
                  ),
                ),
              ),
            ],
          ),
          const Gap(BullSpacing.xs),
          address,
          if (labels case final tags?) ...[const Gap(BullSpacing.xs), tags],
        ],
      ),
    );
  }
}

class AddressDetailBalance extends StatelessWidget {
  const AddressDetailBalance({super.key, required this.balanceSat});

  final int balanceSat;

  @override
  Widget build(BuildContext context) => BullAmount.signedSats(
    balanceSat,
    style: context.bullType.body.copyWith(
      color: context.bull.text,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
    interactive: false,
  );
}
