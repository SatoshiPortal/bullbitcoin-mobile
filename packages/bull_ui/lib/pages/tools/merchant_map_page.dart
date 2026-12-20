import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class MerchantMapPage extends StatelessWidget {
  const MerchantMapPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.map,
    required this.syncing,
    required this.merchantList,
    this.blockingFailure,
    this.retryLabel,
    this.onRetry,
    this.onFilter,
    this.filterTooltip,
    this.filterActive = false,
  });

  final String title;
  final VoidCallback onBack;
  final Widget map;
  final bool syncing;
  final Widget merchantList;
  final String? blockingFailure;
  final String? retryLabel;
  final VoidCallback? onRetry;
  final VoidCallback? onFilter;
  final String? filterTooltip;
  final bool filterActive;

  @override
  Widget build(BuildContext context) {
    final retry = retryLabel;
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: title,
          onBack: onBack,
          trailing: syncing && onFilter == null
              ? const BullLoader.small()
              : null,
          onAction: onFilter,
          actionIcon: onFilter == null ? null : BullIcons.tune,
          actionTooltip: onFilter == null ? null : (filterTooltip ?? title),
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
          if (blockingFailure case final message?)
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(BullSpacing.page),
                  child: BullNotice(
                    body: message,
                    tone: BullNoticeTone.ink,
                    action: retry == null
                        ? null
                        : BullButton.primary(
                            size: BullButtonSize.small,
                            uppercase: true,
                            key: const ValueKey('merchant-map-retry'),
                            label: retry,
                            onPressed: onRetry,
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
