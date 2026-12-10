import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Image;

class ExchangeLandingFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeLandingFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeLandingView(
      data: const ExchangeLandingData(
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
      logo: Image.asset(
        'assets/logos/bb-logo-small.png',
        width: 120,
        height: 120,
      ),
      wordmark: BullText(
        'BULL BITCOIN',
        style: context.bullType.display.copyWith(
          fontFamily: BullTypography.brandFamily,
          color: context.bull.primary,
        ),
      ),
      onSignIn: () => AtlasLink.open(context, 'exchange-auth'),
      onExit: () => AtlasLink.back(context, fallbackEntryId: 'home-wallet'),
    ),
  );
}
