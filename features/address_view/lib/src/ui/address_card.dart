import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmount, BullThemeX, BullTypographyX;
import 'package:label_editor/label_editor.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';

import '../presentation/address_view_l10n.dart';
import 'address_viewer.dart';

class AddressCard extends StatelessWidget {
  const AddressCard({
    super.key,
    required this.isUsed,
    required this.address,
    required this.index,
    required this.balanceSat,
    required this.labels,
  });

  final bool isUsed;
  final String address;
  final int index;
  final int balanceSat;
  final List<Label> labels;

  @override
  Widget build(BuildContext context) => AddressDetailCard(
    usageLabel: isUsed
        ? context.loc.addressCardUsedLabel
        : context.loc.addressCardUnusedLabel,
    indexLabel: '${context.loc.addressCardIndexLabel}$index',
    balanceLabel: context.loc.addressCardBalanceLabel,
    address: AddressViewer(
      address,
      style: context.bullType.subtitle.copyWith(fontWeight: FontWeight.w500),
      color: context.bull.primary,
    ),
    balance: BullAmount.signedSats(
      balanceSat,
      style: context.bullType.body.copyWith(color: context.bull.textMuted),
      interactive: false,
    ),
    labels: labels.isEmpty ? null : LabelsWidget(labels: labels),
  );
}
