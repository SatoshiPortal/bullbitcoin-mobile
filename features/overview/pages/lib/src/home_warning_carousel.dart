import 'package:bull_ui/bull_ui.dart'
    show BullCarousel, BullInfoCard, BullSizes, BullThemeX;
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/overview_localizations.dart';

enum HomeWarningDestination { electrum, tor, swap }

enum HomeElectrumWarning { bitcoin, liquid, both }

typedef HomeWarningCopy = ({String title, String description});
typedef HomeNetworkWarning = ({
  HomeWarningCopy copy,
  HomeWarningDestination destination,
});

/// Home's notices, one at a time and swipeable, in priority order: an
/// emergency exit that needs the user, service errors, exits and swaps in progress, then the backup reminder.
class HomeWarningCarousel extends StatelessWidget {
  final Widget? exit;
  final List<HomeNetworkWarning> network;
  final HomeWarningCopy? swap;
  final HomeWarningCopy? load;
  final List<Widget> activity;
  final Widget? backup;
  final ValueChanged<HomeWarningDestination> onOpen;

  const HomeWarningCarousel({
    super.key,
    this.exit,
    required this.network,
    required this.swap,
    required this.load,
    this.activity = const [],
    required this.backup,
    required this.onOpen,
  });

  static HomeNetworkWarning electrumWarning(
    BuildContext context,
    HomeElectrumWarning warning,
  ) {
    final copy = OverviewLocalizations.of(context);
    return (
      copy: (
        title: switch (warning) {
          HomeElectrumWarning.bitcoin => copy.walletWarningElectrumBitcoinDown,
          HomeElectrumWarning.liquid => copy.walletWarningElectrumLiquidDown,
          HomeElectrumWarning.both => copy.walletWarningElectrumBothDown,
        },
        description: copy.walletWarningElectrumAction,
      ),
      destination: HomeWarningDestination.electrum,
    );
  }

  static HomeWarningCopy walletLoadWarning(BuildContext context) {
    final copy = OverviewLocalizations.of(context);
    return (
      title: copy.walletLoadFailed,
      description: copy.walletLoadFailedRetryHint,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = [
      if (exit case final card?) _sized(card),
      for (final warning in network)
        _card(context, warning.copy, warning.destination),
      if (swap case final warning?)
        _card(context, warning, HomeWarningDestination.swap),
      if (load case final warning?) _card(context, warning),
      for (final notice in activity) _sized(notice),
      if (backup case final card?) _sized(card),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(
        left: 13,
        right: 13,
        top: BullSizes.homeCardGap,
      ),
      child: BullCarousel(children: cards),
    );
  }

  Widget _sized(Widget card) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: BullSizes.homeCard),
    child: card,
  );

  Widget _card(
    BuildContext context,
    HomeWarningCopy copy, [
    HomeWarningDestination? destination,
  ]) => _sized(
    BullInfoCard(
      title: copy.title,
      description: copy.description,
      tagColor: context.bull.error,
      bgColor: context.bull.errorContainer,
      onTap: destination == null ? null : () => onOpen(destination),
    ),
  );
}
