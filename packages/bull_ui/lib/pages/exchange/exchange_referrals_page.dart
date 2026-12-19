import 'package:bull_ui/bull_ui.dart';

import 'exchange_explainer_page.dart';

class ExchangeReferralsPage extends StatelessWidget {
  final String title;
  final String joinMissionTitle;
  final String contactSupportMessage;
  final String applyToJoinMessage;
  final String missionLink;
  final VoidCallback onBack;
  final VoidCallback onMission;

  const ExchangeReferralsPage({
    required this.title,
    required this.joinMissionTitle,
    required this.contactSupportMessage,
    required this.applyToJoinMessage,
    required this.missionLink,
    required this.onBack,
    required this.onMission,
    super.key,
  });

  @override
  Widget build(BuildContext context) => ExchangeExplainerPage(
    title: title,
    headline: joinMissionTitle,
    lines: [contactSupportMessage, applyToJoinMessage],
    onBack: onBack,
    action: BullStackAction(label: missionLink, onPressed: onMission),
  );
}
