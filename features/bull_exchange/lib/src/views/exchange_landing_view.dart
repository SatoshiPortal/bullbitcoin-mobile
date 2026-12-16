import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

import '../exchange_landing_copy.dart';

class ExchangeLandingView extends StatelessWidget {
  final ExchangeLandingCopy copy;
  final VoidCallback onSignIn;
  final VoidCallback onExit;

  const ExchangeLandingView({
    required this.copy,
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
        brandName: copy.brandName,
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
      onSignIn: onSignIn,
      onExit: onExit,
    ),
  );
}
