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
  });

  final VoidCallback onBack;

  /// The map surface, a platform view the caller owns.
  final Widget map;
  final bool syncing;

  /// The panel over the bottom of the map, owned by the caller.
  final Widget merchantList;

  /// The translated message of a failure that leaves nothing to show.
  final MerchantMapFailureData? failure;

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: loc.merchantMapTitle, onBack: onBack),
      ),
      body: Stack(
        children: [
          map,
          Align(
            alignment: Alignment.topCenter,
            child: BullFadingLinearProgress(
              trigger: syncing,
              backgroundColor: context.bull.surface,
              foregroundColor: context.bull.primary,
            ),
          ),
          if (failure case final blocking?)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BullInfoCard(
                      description: blocking.message,
                      tagColor: context.bull.error,
                      bgColor: context.bull.errorContainer,
                    ),
                    const Gap(16),
                    BullButton.primary(
                      size: BullButtonSize.small,
                      key: const ValueKey('merchant-map-retry'),
                      label: loc.merchantMapRetry,
                      onPressed: blocking.onRetry,
                    ),
                  ],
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
