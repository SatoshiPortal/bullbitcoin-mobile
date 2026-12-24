import '../../generated/l10n/settings_localizations.dart';
import 'presentation/wallet_details_failure_l10n.dart';
import 'presentation/wallet_discovery_cubit.dart';

import 'package:bull_ui/bull_ui.dart'
    show BuildContext, StatelessWidget, Widget;
import 'package:settings_pages/settings_pages.dart' show WalletDiscoveryControl;
import 'package:flutter_bloc/flutter_bloc.dart';

class WalletDiscoveryButton extends StatelessWidget {
  final String walletId;

  const WalletDiscoveryButton({super.key, required this.walletId});

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<WalletDiscoveryCubit, WalletDiscoveryState>(
        builder: (context, state) {
          final loc = SettingsLocalizations.of(context);
          return WalletDiscoveryControl(
            label: loc.walletDiscoveryButton,
            running: state is WalletDiscoveryRunning,
            message: switch (state) {
              WalletDiscoverySucceeded() => loc.walletDiscoverySucceeded,
              WalletDiscoveryFailed(:final failure) => failure.toTranslated(
                context,
              ),
              _ => null,
            },
            onScan: () =>
                context.read<WalletDiscoveryCubit>().discover(walletId),
          );
        },
      );
}
