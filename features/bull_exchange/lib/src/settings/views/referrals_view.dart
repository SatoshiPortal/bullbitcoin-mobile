import 'package:exchange_pages/exchange_pages.dart' show ExchangeReferralsPage;

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

class ExchangeReferralsView extends StatelessWidget {
  const ExchangeReferralsView({super.key});

  @override
  Widget build(BuildContext context) {
    return ExchangeReferralsPage(
      onBack: () => context.pop(),
      onMission: () async {
        final url = Uri.parse('https://bullbitcoin.com/mission');
        if (await canLaunchUrl(url)) await launchUrl(url);
      },
    );
  }
}
