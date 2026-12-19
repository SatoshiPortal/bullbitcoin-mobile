import 'dart:io' show Platform;

import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:bull_ui/pages.dart' show ImportHardwareListPage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show Err, NetworkEnv, Ok;
import 'package:signers/signers.dart';
import 'package:wallet_import/src/coldcard_routes.dart';
import 'package:wallet_import/src/domain/import_failure.dart';
import 'package:wallet_import/src/domain/watch_only_input.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_failure_l10n.dart';

class ImportHardwareListView extends StatelessWidget {
  final NetworkEnv? Function(BuildContext) networkOf;

  const ImportHardwareListView({super.key, required this.networkOf});

  @override
  Widget build(BuildContext context) {
    final network = networkOf(context);
    final loc = context.loc;
    return ImportHardwareListPage(
      title: loc.importWalletHardware,
      description: loc.importHardwareDescription,
      onBack: context.pop,
      devices: [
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
        if (network != null) ...[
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
