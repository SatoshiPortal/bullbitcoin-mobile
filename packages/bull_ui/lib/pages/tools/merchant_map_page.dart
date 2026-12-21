import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef MerchantMapFailureData = ({String message, VoidCallback onRetry});

class MerchantMapPage extends StatelessWidget {
  const MerchantMapPage({
    super.key,
    required this.onBack,
    required this.map,
    required this.syncing,
    required this.merchantList,
    required this.failure,
    this.onFilter,
    this.filterActive = false,
  });

  final VoidCallback onBack;

  /// The map surface, a platform view the caller owns.
  final Widget map;
  final bool syncing;

  /// The panel over the bottom of the map, owned by the caller.
  final Widget merchantList;

  /// The translated message of a failure that leaves nothing to show.
  final MerchantMapFailureData? failure;
  final VoidCallback? onFilter;
  final bool filterActive;

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: loc.merchantMapTitle,
          onBack: onBack,
          trailing: syncing && onFilter == null
              ? const BullLoader.small()
              : null,
          onAction: onFilter,
          actionIcon: onFilter == null ? null : BullIcons.tune,
          actionTooltip: onFilter == null ? null : loc.merchantMapFilterTooltip,
          actionBadge: filterActive,
        ),
      ),
      body: Stack(
        children: [
          map,
          if (syncing && onFilter != null)
            const Positioned(
              top: BullSpacing.xs,
              left: 0,
              right: 0,
              child: Center(child: BullLoader.small()),
            ),
          if (failure case final blocking?)
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(BullSpacing.page),
                  child: BullNotice(
                    body: blocking.message,
                    tone: BullNoticeTone.ink,
                    action: BullButton.primary(
                      size: BullButtonSize.small,
                      uppercase: true,
                      key: const ValueKey('merchant-map-retry'),
                      label: loc.merchantMapRetry,
                      onPressed: blocking.onRetry,
                    ),
                  ),
                ),
              ),
            )
          else
            merchantList,
        ],
      ),
    );
  }
}
