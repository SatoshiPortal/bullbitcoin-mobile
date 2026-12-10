import 'dart:io' show Platform;

import 'package:bull_ui/pages.dart' show ImportHomeView;
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        Err,
        NetworkCapabilities,
        NetworkCapability,
        NetworkEnv,
        Ok;
import 'package:signers/signers.dart';
import 'package:wallet_import/src/domain/import_failure.dart';
import 'package:wallet_import/src/domain/watch_only_input.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_failure_l10n.dart';
import 'package:wallet_import/src/ui/coldcard_routes.dart';
import 'package:wallet_import/src/ui/mnemonic/mnemonic_routes.dart';

class ImportWalletPage extends StatelessWidget {
  final NetworkEnv? Function(BuildContext) networkOf;

  const ImportWalletPage({super.key, required this.networkOf});

  @override
  Widget build(BuildContext context) {
    final network = networkOf(context);
    final showHardware =
        network != null &&
        NetworkCapabilities.supports(
          BitcoinNetwork.fromName(network.name),
          NetworkCapability.hardwareWallet,
        );
    final loc = context.loc;
    return ImportHomeView(
      title: loc.importWalletTitle,
      genericTitle: loc.importWalletSectionGeneric,
      genericActions: [
        (
          title: loc.importWalletImportMnemonic,
          onTap: () =>
              context.pushNamed(ImportMnemonicRoute.importMnemonicHome.name),
        ),
        (
          title: loc.importWalletImportWatchOnly,
          onTap: () => ImportNavigation.openWatchOnly(context),
        ),
      ],
      hardwareTitle: loc.importWalletSectionHardware,
      hardwareActions: [
        if (showHardware) ...[
          (
            title: loc.importWalletColdcardQ,
            onTap: () =>
                context.pushNamed(ImportColdcardRoute.importColdcardQ.name),
          ),
          (
            title: loc.importWalletColdcardMk4,
            onTap: () =>
                context.pushNamed(ImportColdcardRoute.importColdcardMk4.name),
          ),
          for (final (title, device) in [
            (loc.importWalletSeedSigner, QrImportDevice.seedsigner),
            (loc.importWalletSpecter, QrImportDevice.specter),
            (loc.importWalletKrux, QrImportDevice.krux),
            (loc.importWalletJade, QrImportDevice.jade),
            (loc.importWalletPassport, QrImportDevice.passport),
            (loc.importWalletKeystone, QrImportDevice.keystone),
          ])
            (
              title: title,
              onTap: () => ImportNavigation.openQrInstructions(context, device),
            ),
          (
            title: loc.importWalletLedger,
            onTap: () async {
              final account = await SignersNavigation.importLedger(
                context,
                network: network,
              );
              if (account == null || !context.mounted) return;
              await _reviewAccount(
                context,
                account,
                context.loc.ledgerDefaultWalletLabel,
              );
            },
          ),
          (
            title: Platform.isAndroid
                ? loc.importWalletBitBox
                : loc.importWalletBitBoxNova,
            onTap: () async {
              final account = await SignersNavigation.importBitBox(
                context,
                network: network,
                requestedDeviceType: SignerDevice.bitbox02,
              );
              if (account == null || !context.mounted) return;
              await _reviewAccount(
                context,
                account,
                context.loc.bitboxScreenDefaultWalletLabel,
              );
            },
          ),
        ],
      ],
    );
  }

  Future<void> _reviewAccount(
    BuildContext context,
    SignerAccount account,
    String label,
  ) async {
    switch (WatchOnlyInput.fromSignerAccount(account)) {
      case Ok(:final value):
        await ImportNavigation.openWatchOnly(
          context,
          input: value,
          label: label,
        );
      case Err(:final failure):
        final legacyFailure = failure is WatchOnlyNetworkMismatchFailure
            ? const NetworkMismatchFailure()
            : const InvalidFormatFailure();
        BullSnackBar.show(
          context,
          message: legacyFailure.toTranslated(context),
        );
    }
  }
}
