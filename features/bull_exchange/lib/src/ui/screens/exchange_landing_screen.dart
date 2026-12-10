import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show Image;

import '../../exchange_landing_copy.dart';

class ExchangeLandingScreen extends StatelessWidget {
  final ExchangeLandingCopy copy;
  final String brandAssetPath;
  final VoidCallback onSignIn;
  final VoidCallback onExit;

  const ExchangeLandingScreen({
    required this.copy,
    required this.brandAssetPath,
    required this.onSignIn,
    required this.onExit,
    super.key,
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onExit();
    },
    child: ExchangeLandingPage(
      data: ExchangeLandingData(
        heading: copy.connectAccount,
        benefits: [
          copy.selfCustody,
          copy.recurringOrders,
          copy.sellBitcoin,
          copy.bankTransfers,
          copy.customerSupport,
          copy.unifiedHistory,
        ],
        disclaimer: copy.legalDisclaimer,
        signInLabel: copy.signIn,
      ),
      logo: Image.asset(brandAssetPath, width: 120, height: 120),
      wordmark: BullText(
        copy.brandName,
        style: TextStyle(
          fontFamily: BullTypography.brandFamily,
          color: context.bull.primary,
          fontSize: 64, // Brand wordmark: a layout size, not a role (bull-ui-check allowlist).
        ),
      ),
      onSignIn: onSignIn,
      onExit: onExit,
    ),
  );
}
