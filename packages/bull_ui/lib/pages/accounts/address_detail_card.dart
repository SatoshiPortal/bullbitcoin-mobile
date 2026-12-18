import 'package:bull_ui/bull_ui.dart'
    show BullAmount, BullThemeX, BullTypographyX, Gap;
import 'package:material_ui/material_ui.dart';

class AddressDetailCard extends StatelessWidget {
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
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          Text(
            usageLabel,
            style: context.bullType.body.copyWith(
              color: context.bull.onSurface,
            ),
          ),
          const Gap(8),
          address,
          const Gap(8),
          Text(
            indexLabel,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(8),
          Row(
            children: [
              Text(
                balanceLabel,
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                ),
              ),
              balance,
            ],
          ),
          if (labels case final tags?) ...[const Gap(8), tags],
        ],
      ),
    ),
  );
}

class AddressDetailBalance extends StatelessWidget {
  const AddressDetailBalance({super.key, required this.balanceSat});

  final int balanceSat;

  @override
  Widget build(BuildContext context) => BullAmount.signedSats(
    balanceSat,
    style: context.bullType.body.copyWith(color: context.bull.textMuted),
    interactive: false,
  );
}
