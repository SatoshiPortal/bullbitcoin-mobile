import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/feedback/bull_refresh_scope.dart';
import 'package:material_ui/material_ui.dart';

/// Shared chrome for the Electrum and Mempool server lists and service status.
class NetworkSettingsPage extends StatelessWidget {
  final String title;
  final String refreshLabel;
  final VoidCallback? onRefresh;
  final bool? busy;
  final Widget body;
  final Widget? bottom;
  final VoidCallback? onBack;

  const NetworkSettingsPage({
    super.key,
    required this.title,
    required this.refreshLabel,
    required this.onRefresh,
    required this.body,
    this.busy,
    this.bottom,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => BullRefreshScope.share(
    child: Scaffold(
      appBar: AppBar(
        leading: onBack == null ? null : BackButton(onPressed: onBack),
        title: Text(title),
        actions: [
          IconButton(
            tooltip: refreshLabel,
            icon: const Icon(Icons.refresh),
            style: IconButton.styleFrom(
              fixedSize: const Size.square(48),
              visualDensity: VisualDensity.standard,
            ),
            onPressed: onRefresh,
          ),
        ],
        bottom: busy == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: busy == true
                    ? BullFadingLinearProgress(
                        height: 3,
                        trigger: true,
                        backgroundColor: context.bull.surface,
                        foregroundColor: context.bull.primary,
                      )
                    : const SizedBox(height: 3),
              ),
      ),
      body: body,
      bottomNavigationBar: bottom,
    ),
  );
}

enum ServiceIndicator { online, offline, muted }

class ServiceStatusRow extends StatelessWidget {
  final String label;
  final String status;
  final ServiceIndicator indicator;

  const ServiceStatusRow({
    super.key,
    required this.label,
    required this.status,
    required this.indicator,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: .circle,
          color: switch (indicator) {
            ServiceIndicator.online => context.bull.success,
            ServiceIndicator.offline => context.bull.error,
            ServiceIndicator.muted => context.bull.textMuted,
          },
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: BullText(
          label,
          style: context.bullType.body,
          color: context.bull.onSurface,
        ),
      ),
      const SizedBox(width: 12),
      BullText(
        status,
        style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
        color: context.bull.onSurfaceVariant,
      ),
    ],
  );
}
