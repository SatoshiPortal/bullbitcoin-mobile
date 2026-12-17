import 'package:bull_ui/bull_ui.dart' show BullThemeX;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/domain/entities/sp_address_kind.dart';
import 'package:material_ui/material_ui.dart';

/// The badge label and tint for an SP address kind, so the recipient badge
/// reads its wording and colour from one place.
(String, Color) spAddressKindBadge(
  BuildContext context,
  SilentAddressKind kind,
) => switch (kind) {
  SilentAddressKind.silentPaymentMainnet ||
  SilentAddressKind.silentPaymentTestnet ||
  SilentAddressKind.silentPaymentRegtest => (
    context.silentLoc.silentAddressTypeSilentPayment,
    context.bull.success,
  ),
  SilentAddressKind.bitcoinMainnet ||
  SilentAddressKind.bitcoinTestnet ||
  SilentAddressKind.bitcoinRegtest ||
  SilentAddressKind.bitcoinLegacyNonMainnet => (
    context.silentLoc.silentAddressTypeBitcoin,
    context.bull.primary,
  ),
  SilentAddressKind.unrecognized => (
    context.silentLoc.silentAddressTypeUnrecognized,
    context.bull.error,
  ),
};
