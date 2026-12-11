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
  });

  final String title;
  final VoidCallback onBack;
  final Widget map;
  final bool syncing;
  final Widget merchantList;
  final String? blockingFailure;
  final String? retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => BullScaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(title: title, onBack: onBack),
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
        if (blockingFailure case final message?)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BullInfoCard(
                    description: message,
                    tagColor: context.bull.error,
                    bgColor: context.bull.errorContainer,
                  ),
                  const Gap(16),
                  if (retryLabel case final label?)
                    BullButton.primary(
                      size: BullButtonSize.small,
                      key: const ValueKey('merchant-map-retry'),
                      label: label,
                      onPressed: onRetry,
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
