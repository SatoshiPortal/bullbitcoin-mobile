import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeLandingData, ExchangeLandingPage;

import '../exchange_landing_copy.dart';

/// The signed-out exchange (`x-landing`). Both ways in open the account
/// website, which offers sign-up next to login.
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
        headline: copy.headline,
        subline: copy.subline,
        disclaimer: copy.legalDisclaimer,
        signInLabel: copy.signIn,
      ),
      onSignIn: onSignIn,
      onCreateAccount: onSignIn,
      onExit: onExit,
    ),
  );
}
