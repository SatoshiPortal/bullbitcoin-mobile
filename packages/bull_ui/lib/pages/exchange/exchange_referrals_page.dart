import 'package:bull_ui/bull_ui.dart';

import 'exchange_explainer_page.dart';

class ExchangeReferralsPage extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onMission;

  const ExchangeReferralsPage({
    required this.onBack,
    required this.onMission,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return ExchangeExplainerPage(
      title: loc.exchangeReferralsTitle,
      headline: loc.exchangeReferralsJoinMissionTitle,
      lines: [
        loc.exchangeReferralsContactSupportMessage,
        loc.exchangeReferralsApplyToJoinMessage,
      ],
      onBack: onBack,
      action: BullStackAction(
        label: loc.exchangeReferralsMissionLink,
        onPressed: onMission,
      ),
    );
  }
}
