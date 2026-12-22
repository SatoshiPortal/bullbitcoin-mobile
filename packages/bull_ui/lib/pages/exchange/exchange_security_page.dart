import 'package:bull_ui/bull_ui.dart';

import 'exchange_explainer_page.dart';

final class ExchangeSecurityPage extends StatelessWidget {
  final VoidCallback onBack;

  /// Null when the exchange has no backend for the current environment.
  final VoidCallback? onAccessSettings;

  const ExchangeSecurityPage({
    required this.onBack,
    required this.onAccessSettings,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return ExchangeExplainerPage(
      title: loc.exchangeSettingsSecuritySettingsTitle,
      headline: loc.exchangeSecurityManage2FAPasswordLabel,
      onBack: onBack,
      action: BullStackAction(
        label: loc.exchangeSecurityAccessSettingsButton,
        onPressed: onAccessSettings,
      ),
    );
  }
}
