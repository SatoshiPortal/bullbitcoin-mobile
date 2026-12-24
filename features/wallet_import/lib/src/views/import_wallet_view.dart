import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportHomePage;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, NetworkCapabilities, NetworkCapability, NetworkEnv;
import 'package:wallet_import/src/import_navigation.dart';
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
      onBack: context.pop,
      onRecoveryPhrase: () =>
          context.pushNamed(ImportMnemonicRoute.importMnemonicHome.name),
      onHardware: showHardware
          ? () => ImportNavigation.openHardware(context)
          : null,
      onWatchOnly: () => ImportNavigation.openWatchOnly(context),
    );
  }
}
