import '../generated/l10n/exchange_localizations.dart'
    show ExchangeLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Icon, Icons, IconButton, MaterialLocalizations, Offset, Transform;

/// Resolved, translated content for the signed-out exchange (`x-landing`).
final class ExchangeLandingData {
  /// The wordmark; a line break keeps words together ("Pay bills").
  final String headline;
  final String subline;
  final String disclaimer;
  final String signInLabel;

  const ExchangeLandingData({
    required this.headline,
    required this.subline,
    required this.disclaimer,
    required this.signInLabel,
  });
}

/// The signed-out exchange (`x-landing`) on the brand launch layout, without
/// the app's exit policy or authentication route.
class ExchangeLandingPage extends StatelessWidget {
  final ExchangeLandingData? data;
  final VoidCallback onSignIn;
  final VoidCallback onCreateAccount;
  final VoidCallback onExit;

  const ExchangeLandingPage({
    this.data,
    required this.onSignIn,
    required this.onCreateAccount,
    required this.onExit,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = ExchangeLocalizations.of(context);
    final data = this.data;
    return BullLaunchShell(
      logo: _LaunchBack(onExit: onExit),
      headline: data?.headline ?? loc.exchangeLandingHeadline,
      headlineSize: BullLaunchHeadlineSize.large,
      subline: Text(data?.subline ?? loc.exchangeLandingSubline),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullButton.primary(
            label: data?.signInLabel ?? loc.exchangeLandingSignIn,
            uppercase: true,
            onPressed: onSignIn,
          ),
          const Gap(BullSpacing.sm),
          BullButton.onDark(
            label: loc.exchangeLandingCreateAccount,
            uppercase: true,
            onPressed: onCreateAccount,
          ),
          const Gap(BullSpacing.sm),
          Text(
            data?.disclaimer ?? loc.exchangeLandingDisclaimerLegal,
            textAlign: TextAlign.center,
            style: context.bullType.caption.copyWith(
              color: colors.onPrimaryFixed.withValues(alpha: 0.65),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Resolved, translated content for the website-only exchange (`x-web`).
final class ExchangeWebsiteOnlyData {
  final String headline;
  final String body;
  final String caption;
  final String openWebsiteLabel;

  const ExchangeWebsiteOnlyData({
    required this.headline,
    required this.body,
    required this.caption,
    required this.openWebsiteLabel,
  });
}

/// The exchange where the app offers no exchange services (`x-web`): the way
/// to the website, and back to the wallet.
class ExchangeWebsiteOnlyPage extends StatelessWidget {
  final ExchangeWebsiteOnlyData data;
  final VoidCallback onOpenWebsite;
  final VoidCallback onExit;

  const ExchangeWebsiteOnlyPage({
    required this.data,
    required this.onOpenWebsite,
    required this.onExit,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullLaunchShell(
      logo: _LaunchBack(onExit: onExit),
      headline: data.headline,
      headlineSize: BullLaunchHeadlineSize.medium,
      subline: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(data.body),
          const Gap(BullSpacing.sm),
          Text(
            data.caption,
            style: context.bullType.caption.copyWith(
              color: colors.onPrimaryFixed.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
      footer: BullButton.primary(
        label: data.openWebsiteLabel,
        uppercase: true,
        iconData: Icons.open_in_new,
        onPressed: onOpenWebsite,
      ),
    );
  }
}

/// The way back to the wallet, light on the red pattern, with a 48 dp target.
class _LaunchBack extends StatelessWidget {
  final VoidCallback onExit;

  const _LaunchBack({required this.onExit});

  @override
  Widget build(BuildContext context) => Transform.translate(
    // The icon lines up with the wordmark; the target reaches past the edge.
    offset: const Offset(-BullSpacing.sm, 0),
    child: IconButton(
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      icon: Icon(Icons.arrow_back, color: context.bull.onPrimaryFixed),
      onPressed: onExit,
    ),
  );
}
