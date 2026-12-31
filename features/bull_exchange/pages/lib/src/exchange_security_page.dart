import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

/// The top bar over the web exchange's security settings.
final class ExchangeSecurityPage extends StatelessWidget {
  final VoidCallback onBack;

  /// Whether this network has web security settings.
  final bool available;

  /// The web settings; the design viewer cannot render them.
  final Widget? webView;

  const ExchangeSecurityPage({
    required this.onBack,
    required this.available,
    this.webView,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullScaffold(
      body: SafeArea(
        child: Column(
          children: [
            BullTopBar(
              title: loc.exchangeSettingsSecuritySettingsTitle,
              onBack: onBack,
            ),
            Expanded(
              child: available
                  ? webView ?? const SizedBox.shrink()
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(BullSpacing.page),
                        child: Text(
                          loc.networkFeatureUnavailable,
                          textAlign: TextAlign.center,
                          style: context.bullType.body.copyWith(
                            color: context.bull.textMuted,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
