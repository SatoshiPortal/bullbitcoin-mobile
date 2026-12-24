import 'package:address_view_pages/address_view_pages.dart'
    show AddressDetailBalance, AddressDetailCard;
import 'package:bull_ui/bull_ui.dart' show BullThemeX, BullTypographyX;
import 'package:label_editor/label_editor.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';

import 'presentation/address_view_l10n.dart';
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
    indexLabel: AddressDetailCard.localizedIndex(context, index),
    balanceLabel: context.loc.addressCardBalanceLabel,
    address: AddressViewer(
      address,
      style: context.bullType.body.copyWith(
        fontWeight: FontWeight.w500,
        decoration: TextDecoration.underline,
        decorationStyle: TextDecorationStyle.dotted,
        decorationColor: context.bull.primaryText,
      ),
      color: context.bull.primaryText,
    ),
    balance: AddressDetailBalance(balanceSat: balanceSat),
    labels: labels.isEmpty ? null : LabelsWidget(labels: labels),
  );
}
