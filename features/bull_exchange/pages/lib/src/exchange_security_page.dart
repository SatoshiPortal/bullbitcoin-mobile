import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_explainer_page.dart';

final class ExchangeSecurityPage extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback? onAccessSettings;

  const ExchangeSecurityPage({
    required this.onBack,
    required this.onAccessSettings,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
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
