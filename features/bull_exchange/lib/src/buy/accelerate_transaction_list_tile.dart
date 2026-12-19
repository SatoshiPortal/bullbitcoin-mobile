import 'package:bull_ui/bull_ui.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:material_ui/material_ui.dart';

class AccelerateTransactionListTile extends StatelessWidget {
  const AccelerateTransactionListTile({
    super.key,
    required this.orderId,
    required this.onTap,
  });

  final String orderId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => BullListGroup(
    children: [
      BullListRow(
        leading: const BullLoader.small(),
        trailing: const Icon(Icons.fast_forward_outlined),
        title: context.loc.buyAccelerateTransaction,
        subtitle: context.loc.buyGetConfirmedFaster,
        onTap: onTap,
      ),
    ],
  );
}
