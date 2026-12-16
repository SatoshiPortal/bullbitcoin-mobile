import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

class ExchangeLandingFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeLandingFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeLandingPage(
      data: const ExchangeLandingData(
        brandName: 'BULL BITCOIN',
        heading: 'Connect your Bull Bitcoin exchange account',
        benefits: [
          '• Buy Bitcoin straight to self-custody',
          '• DCA, Limit orders and Auto-buy',
          '• Sell Bitcoin, get paid with Bitcoin',
          '• Send bank transfers and pay bills',
          '• Chat with customer support',
          '• Unified transaction history',
        ],
        disclaimer: 'Access to exchange services will be restricted to countries where Bull Bitcoin can legally operate and may require KYC.',
        signInLabel: 'Login Or Sign up',
      ),
      onSignIn: () => AtlasLink.open(context, 'exchange-auth'),
      onExit: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    ),
  );
}
