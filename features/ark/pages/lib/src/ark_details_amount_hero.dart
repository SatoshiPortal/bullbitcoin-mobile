import 'package:bull_ui/bull_ui.dart';

import 'ark_fiat.dart';

/// The signed amount of an observed Ark transaction, with resolved display data.
class ArkDetailsAmountHero extends StatelessWidget {
  final String amount;
  final String unit;
  final BullAmountSign sign;
  final ArkFiat? fiat;
  final String? status;

  const ArkDetailsAmountHero({
    super.key,
    required this.amount,
    required this.unit,
    required this.sign,
    required this.fiat,
    this.status,
  });

  @override
  Widget build(BuildContext context) => BullAmountHero(
    amount: amount,
    unit: unit,
    sign: sign,
    fiat: fiat?.text(context),
    status: status,
  );
}
