import 'package:flutter/widgets.dart';

import 'exchange_l10n.dart';

/// Localized copy for the signed-out and website-only exchange.
final class ExchangeLandingCopy {
  final String headline;
  final String subline;
  final String legalDisclaimer;
  final String signIn;
  final String createAccount;
  final String websiteOnlyHeadline;
  final String unavailableDisclaimer;
  final String websiteOnlyCaption;
  final String openWebsite;

  const ExchangeLandingCopy({
    required this.headline,
    required this.subline,
    required this.legalDisclaimer,
    required this.signIn,
    required this.createAccount,
    required this.websiteOnlyHeadline,
    required this.unavailableDisclaimer,
    required this.websiteOnlyCaption,
    required this.openWebsite,
  });

  factory ExchangeLandingCopy.of(BuildContext context) {
    final loc = context.loc;
    return ExchangeLandingCopy(
      headline: loc.exchangeLandingHeadline,
      subline: loc.exchangeLandingSubline,
      legalDisclaimer: loc.exchangeLandingDisclaimerLegal,
      signIn: loc.exchangeLandingSignIn,
      createAccount: loc.exchangeLandingCreateAccount,
      websiteOnlyHeadline: loc.exchangeWebsiteOnlyHeadline,
      unavailableDisclaimer: loc.exchangeLandingDisclaimerNotAvailable,
      websiteOnlyCaption: loc.exchangeWebsiteOnlyCaption,
      openWebsite: loc.exchangeWebsiteOnlyButton,
    );
  }
}
