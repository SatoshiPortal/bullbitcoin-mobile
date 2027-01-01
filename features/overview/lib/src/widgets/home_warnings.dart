import 'package:overview_pages/overview_pages.dart'
    show
        HomeElectrumWarning,
        HomeWarningCarousel,
        HomeWarningCopy,
        HomeWarningDestination;
import 'package:material_ui/material_ui.dart';

import '../domain/home_network_warnings.dart';
import '../domain/overview_load_failure.dart';

typedef HomeWarningsCopy = ({
  HomeWarningCopy tor,
  HomeWarningCopy swap,
  String balancesMayBeStale,
  String cannotDeleteDefaultWallet,
  String cannotDeleteWithOngoingSwaps,
  String walletNotFound,
  String unexpected,
  String retryHint,
});

class OverviewHomeWarnings extends StatelessWidget {
  final List<WalletWarning> network;
  final bool swapServerUnreachable;
  final OverviewLoadFailure? loadFailure;
  final HomeWarningsCopy copy;

  /// What is in progress: emergency exits, then swaps.
  final List<Widget> activity;
  final Widget? backup;
  final Widget? exit;
  final ValueChanged<HomeWarningDestination> onOpen;

  const OverviewHomeWarnings({
    super.key,
    required this.network,
    required this.swapServerUnreachable,
    required this.loadFailure,
    required this.copy,
    this.activity = const [],
    required this.backup,
    this.exit,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final failure = loadFailure;
    return HomeWarningCarousel(
      exit: exit,
      network: [
        for (final warning in network)
          switch (warning.action) {
            WalletWarningAction.torSettings => (
              copy: copy.tor,
              destination: HomeWarningDestination.tor,
            ),
            WalletWarningAction.electrumSettings =>
              HomeWarningCarousel.electrumWarning(
                context,
                switch (warning.reason) {
                  ElectrumServerDown.bitcoin => HomeElectrumWarning.bitcoin,
                  ElectrumServerDown.liquid => HomeElectrumWarning.liquid,
                  ElectrumServerDown.both => HomeElectrumWarning.both,
                },
              ),
          },
      ],
      swap: swapServerUnreachable ? copy.swap : null,
      load: _loadWarning(context, failure),
      activity: activity,
      backup: backup,
      onOpen: onOpen,
    );
  }

  HomeWarningCopy? _loadWarning(
    BuildContext context,
    OverviewLoadFailure? failure,
  ) {
    return switch (failure) {
      null => null,
      OverviewLoadFailure.loadFailed => HomeWarningCarousel.walletLoadWarning(
        context,
      ),
      OverviewLoadFailure.balancesMayBeStale => (
        title: copy.balancesMayBeStale,
        description: copy.retryHint,
      ),
      OverviewLoadFailure.cannotDeleteDefaultWallet => (
        title: copy.cannotDeleteDefaultWallet,
        description: copy.retryHint,
      ),
      OverviewLoadFailure.cannotDeleteWithOngoingSwaps => (
        title: copy.cannotDeleteWithOngoingSwaps,
        description: copy.retryHint,
      ),
      OverviewLoadFailure.walletNotFound => (
        title: copy.walletNotFound,
        description: copy.retryHint,
      ),
      OverviewLoadFailure.unexpected => (
        title: copy.unexpected,
        description: copy.retryHint,
      ),
    };
  }
}
