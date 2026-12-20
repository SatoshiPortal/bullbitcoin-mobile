import 'dart:io' show Platform;

import 'package:bull_ui/pages.dart' show ImportHomeOption, ImportHomePage;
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
import 'package:wallet_import/src/coldcard_routes.dart';
import 'package:wallet_import/src/mnemonic/mnemonic_routes.dart';

class ImportWalletView extends StatelessWidget {
  final NetworkEnv? Function(BuildContext) networkOf;

  const ImportWalletView({super.key, required this.networkOf});

  @override
  Widget build(BuildContext context) {
    final network = networkOf(context);
    final showHardware =
        network != null &&
        NetworkCapabilities.supports(
          BitcoinNetwork.fromName(network.name),
          NetworkCapability.hardwareWallet,
        );
    return ImportHomePage(
      genericActions: [
        (
          option: ImportHomeOption.mnemonic,
          onTap: () =>
              context.pushNamed(ImportMnemonicRoute.importMnemonicHome.name),
        ),
        (
          option: ImportHomeOption.watchOnly,
          onTap: () => ImportNavigation.openWatchOnly(context),
        ),
      ],
      hardwareActions: [
        if (showHardware) ...[
          (
            option: ImportHomeOption.coldcardQ,
            onTap: () =>
                context.pushNamed(ImportColdcardRoute.importColdcardQ.name),
          ),
          (
            option: ImportHomeOption.coldcardMk4,
            onTap: () =>
                context.pushNamed(ImportColdcardRoute.importColdcardMk4.name),
          ),
          for (final (option, device) in const [
            (ImportHomeOption.seedSigner, QrImportDevice.seedsigner),
            (ImportHomeOption.specter, QrImportDevice.specter),
            (ImportHomeOption.krux, QrImportDevice.krux),
            (ImportHomeOption.jade, QrImportDevice.jade),
            (ImportHomeOption.passport, QrImportDevice.passport),
            (ImportHomeOption.keystone, QrImportDevice.keystone),
          ])
            (
              option: option,
              onTap: () => ImportNavigation.openQrInstructions(context, device),
            ),
          (
            option: ImportHomeOption.ledger,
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
            option: Platform.isAndroid
                ? ImportHomeOption.bitBox
                : ImportHomeOption.bitBoxNova,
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
