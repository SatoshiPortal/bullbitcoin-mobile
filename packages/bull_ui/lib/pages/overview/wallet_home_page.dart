import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountLocalUnitScope;
import 'package:material_ui/material_ui.dart';

import 'wallet_refresh_body.dart';

/// The wallet home layout, with a pinned header and payment actions.
///
/// The host owns view state, visibility and navigation. Native or separately
/// owned content (including announcements, consolidation and Ark) is a slot.
class WalletHomePage extends StatelessWidget {
  final Widget? empty;
  final bool isRefreshing;
  final Future<void> Function() waitForRefresh;
  final Future<void> Function() onRefresh;
  final double Function(BuildContext) headerBackgroundHeight;
  final Widget header;
  final Widget announcements;
  final Widget warnings;
  final Widget consolidation;
  final Widget wallets;
  final Widget ark;
  final Widget bottomActions;

  const WalletHomePage({
    super.key,
    this.empty,
    this.isRefreshing = false,
    required this.waitForRefresh,
    required this.onRefresh,
    required this.headerBackgroundHeight,
    required this.header,
    this.announcements = const SizedBox.shrink(),
    this.warnings = const SizedBox.shrink(),
    this.consolidation = const SizedBox.shrink(),
    required this.wallets,
    this.ark = const SizedBox.shrink(),
    required this.bottomActions,
  });

  /// Height the pinned Receive/Send bar occupies.
  static const double _bottomBarHeight = 52.0 + 16.0 * 2;

  @override
  Widget build(BuildContext context) {
    if (empty case final slot?) return slot;
    return BullAmountLocalUnitScope(
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {},
        child: Stack(
          children: [
            // Match the header backdrop during iOS top overscroll.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ColoredBox(
                color: context.appColors.homeHeaderBackground,
                child: SizedBox(height: headerBackgroundHeight(context)),
              ),
            ),
            WalletRefreshBody(
              isRefreshing: isRefreshing,
              waitForRefresh: waitForRefresh,
              onRefresh: onRefresh,
              slowPlane: header,
              pinSlowPlane: true,
              showProgress: false,
              bottomInset:
                  _bottomBarHeight + MediaQuery.paddingOf(context).bottom,
              slivers: [
                SliverToBoxAdapter(child: announcements),
                SliverToBoxAdapter(child: warnings),
                SliverToBoxAdapter(child: consolidation),
                SliverToBoxAdapter(child: wallets),
                SliverToBoxAdapter(child: ark),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13.0,
                    vertical: 16.0,
                  ),
                  child: bottomActions,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
