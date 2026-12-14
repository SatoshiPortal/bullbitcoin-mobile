import 'dart:async' show unawaited;

import 'package:address_view/address_view.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import '../../generated/l10n/settings_localizations.dart';
import 'domain/wallet_details.dart';
import 'presentation/wallet_details_cubit.dart';
import 'presentation/wallet_details_failure_l10n.dart';
import 'wallet_deletion_confirmation_sheet.dart';
import 'wallet_deletion_failed_sheet.dart';
import 'wallet_discovery_button.dart';

class WalletDetailsView extends StatelessWidget {
  const WalletDetailsView({
    super.key,
    required this.onDeleted,
    this.guardAddresses,
  });

  /// Leaves the deleted wallet's screens once its deletion is committed.
  final void Function(BuildContext context) onDeleted;

  /// Optional guard around opening this wallet's address list.
  final Future<void> Function(
    BuildContext context,
    Network network,
    VoidCallback open,
  )?
  guardAddresses;

  @override
  Widget build(BuildContext context) {
    final loc = SettingsLocalizations.of(context);
    return BlocConsumer<WalletDetailsCubit, WalletDetailsState>(
      listenWhen: (previous, current) =>
          current is WalletDetailsDeleted ||
          (current is WalletDetailsLoaded &&
              current.deletionFailure != null &&
              (previous is! WalletDetailsLoaded ||
                  previous.deletionFailure == null)),
      listener: (context, state) {
        switch (state) {
          case WalletDetailsDeleted():
            onDeleted(context);
          case WalletDetailsLoaded(deletionFailure: final failure?):
            WalletDeletionFailedSheet.show(context, failure: failure);
          case _:
            break;
        }
      },
      builder: (context, state) {
        final details = switch (state) {
          WalletDetailsLoaded(:final details) => details,
          _ => null,
        };
        final isDeleting =
            state is WalletDetailsDeleted ||
            (state is WalletDetailsLoaded && state.isDeleting);
        return WalletDetailsPage(
          title: details == null
              ? loc.walletDetailsUnnamedWalletFallback
              : _displayLabel(loc, details),
          deleteLabel: loc.walletDeletionConfirmationTitle,
          deletingMessage: loc.walletDetailsDeletingMessage,
          addressesLabel: loc.addressViewAddressesTitle,
          copiedMessage: loc.copiedToClipboard,
          copyLabel: loc.copyDialogButton,
          showDelete: details != null && !details.isDefault,
          onDelete: isDeleting
              ? null
              : () => WalletDeletionConfirmationSheet.show(
                  context,
                  onConfirm: () => context.read<WalletDetailsCubit>().delete(),
                ),
          loading: state is WalletDetailsLoading,
          deleting: isDeleting,
          errorMessage: switch (state) {
            WalletDetailsMissing(:final failure) => failure.toTranslated(
              context,
            ),
            _ => null,
          },
          fields: details == null ? null : _fields(loc, details),
          discovery: details == null
              ? null
              : WalletDiscoveryButton(walletId: details.id),
          onOpenAddresses: () {
            if (details == null) return;
            void open() =>
                AddressViewNavigation.open(context, walletId: details.id);
            final guard = guardAddresses;
            if (guard != null) {
              unawaited(guard(context, details.network, open));
            } else {
              open();
            }
          },
        );
      },
    );
  }

  static String _displayLabel(SettingsLocalizations loc, WalletDetails wallet) {
    if (!wallet.isDefault) {
      return wallet.label ?? wallet.id.replaceFirst(RegExp(r':regtest$'), '');
    }
    return switch (wallet.network) {
      BitcoinNetwork() => loc.globalDefaultBitcoinWalletLabel,
      LiquidNetwork() => loc.globalDefaultLiquidWalletLabel,
    };
  }

  static List<WalletDetailsFieldData> _fields(
    SettingsLocalizations loc,
    WalletDetails details,
  ) => [
    (
      label: loc.walletDetailsWalletFingerprintLabel,
      value: details.masterFingerprint,
      copyable: false,
    ),
    (label: loc.walletDetailsPubkeyLabel, value: details.xpub, copyable: true),
    (
      label: loc.walletDetailsDescriptorLabel,
      value: details.externalDescriptor,
      copyable: true,
    ),
    (
      label: loc.walletDetailsAddressTypeLabel,
      value: details.addressType,
      copyable: false,
    ),
    (
      label: loc.walletDetailsNetworkLabel,
      value: details.networkName,
      copyable: false,
    ),
    (
      label: loc.walletDetailsDerivationPathLabel,
      value: details.derivationPath,
      copyable: false,
    ),
    (
      label: loc.walletDetailsSignerLabel,
      value: details.signer.displayName,
      copyable: false,
    ),
    (
      label: loc.walletDetailsSignerDeviceLabel,
      value:
          details.signerDevice?.displayName ??
          loc.walletDetailsSignerDeviceNotSupported,
      copyable: false,
    ),
  ];
}
