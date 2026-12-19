import 'package:bull_ui/bull_ui.dart';

import 'exchange_explainer_page.dart';

final class ExchangeSecurityPage extends StatelessWidget {
  final String title;
  final String description;
  final String accessSettingsLabel;
  final VoidCallback onBack;
  final VoidCallback? onAccessSettings;

  const ExchangeSecurityPage({
    required this.title,
    required this.description,
    required this.accessSettingsLabel,
    required this.onBack,
    required this.onAccessSettings,
    super.key,
  });

  @override
  Widget build(BuildContext context) => ExchangeExplainerPage(
    title: title,
    headline: description,
    onBack: onBack,
    action: BullStackAction(
      label: accessSettingsLabel,
      onPressed: onAccessSettings,
    ),
  );
}
