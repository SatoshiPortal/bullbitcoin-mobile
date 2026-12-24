import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart' show ExchangeReferralsPage;
import 'package:material_ui/material_ui.dart';

class ExchangeReferralsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeReferralsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeReferralsPage(
      title: 'Referral Codes',
      joinMissionTitle: 'Join the mission',
      contactSupportMessage:
          'Contact support to learn about our referral program',
      applyToJoinMessage: 'Apply to join the program here',
      missionLink: 'bullbitcoin.com/mission',
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'exchange-access'),
      onMission: () {},
    ),
  );
}
