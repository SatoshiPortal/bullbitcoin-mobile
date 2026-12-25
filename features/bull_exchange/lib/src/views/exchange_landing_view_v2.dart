import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeWebsiteOnlyData, ExchangeWebsiteOnlyPage;
import 'package:url_launcher/url_launcher.dart';

import '../exchange_landing_copy.dart';

/// The exchange where the app offers no exchange services (`x-web`).
class ExchangeLandingViewV2 extends StatelessWidget {
  static final Uri _website = Uri.parse('https://app.bullbitcoin.com');

  final ExchangeLandingCopy copy;
  final VoidCallback onExit;

  const ExchangeLandingViewV2({
    required this.copy,
    required this.onExit,
    super.key,
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onExit();
    },
    child: ExchangeWebsiteOnlyPage(
      data: ExchangeWebsiteOnlyData(
        headline: copy.websiteOnlyHeadline,
        body: copy.unavailableDisclaimer,
        caption: copy.websiteOnlyCaption,
        openWebsiteLabel: copy.openWebsite,
      ),
      onOpenWebsite: () async {
        if (await canLaunchUrl(_website)) {
          await launchUrl(_website, mode: LaunchMode.externalApplication);
        }
      },
      onExit: onExit,
    ),
  );
}
