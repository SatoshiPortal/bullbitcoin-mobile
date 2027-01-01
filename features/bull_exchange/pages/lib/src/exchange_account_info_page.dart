import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show AlignmentDirectional;

import '../generated/l10n/exchange_localizations.dart';

enum ExchangeVerificationLevel {
  identityVerified(BullStatusTone.success),
  light(BullStatusTone.warning),
  limited(BullStatusTone.warning),
  notVerified(BullStatusTone.neutral);

  final BullStatusTone tone;

  const ExchangeVerificationLevel(this.tone);

  String label(ExchangeLocalizations loc) => switch (this) {
    identityVerified => loc.exchangeAccountInfoVerificationIdentityVerified,
    light => loc.exchangeAccountInfoVerificationLightVerification,
    limited => loc.exchangeAccountInfoVerificationLimitedVerification,
    notVerified => loc.exchangeAccountInfoVerificationNotVerified,
  };
}

typedef ExchangeAccountInfo = ({
  String userNumber,
  ExchangeVerificationLevel verification,
  String email,
  String firstName,
  String lastName,
});

class ExchangeAccountInfoPage extends StatelessWidget {
  final ExchangeAccountInfo? info;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
  final VoidCallback onBack;

  const ExchangeAccountInfoPage({
    required this.info,
    this.loading = false,
    this.error,
    this.onRetry,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: ExchangeLocalizations.of(context).exchangeAccountInfoTitle,
    onBack: onBack,
    progress: BullFadingLinearProgress(trigger: loading),
    body: _content(context),
  );

  Widget _content(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final account = info;
    if (account == null) {
      if (loading) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.lg),
          if (error case final message?)
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: context.bullType.body.copyWith(
                  color: context.bull.error,
                ),
              ),
            ),
          if (onRetry case final retry?) ...[
            const Gap(BullSpacing.md),
            BullButton.secondary(label: loc.retry, onPressed: retry),
          ],
        ],
      );
    }
    final tone = account.verification.tone;
    return BullDetailsTable(
      framed: false,
      items: [
        BullDetailsTableItem(
          label: loc.exchangeAccountInfoUserNumberLabel,
          displayWidget: BullCopyValue(
            value: account.userNumber,
            copyLabel: loc.copyDialogButton,
            textAlign: TextAlign.end,
            semanticsLabel: loc.exchangeAccountInfoUserNumberLabel,
            copiedMessage: loc.exchangeAccountInfoUserNumberCopiedMessage,
          ),
        ),
        BullDetailsTableItem(
          label: loc.exchangeAccountInfoVerificationLevelLabel,
          displayWidget: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: BullBadge(
              label: account.verification.label(loc),
              uppercase: true,
              background: tone.textColor(context).withValues(alpha: 0.12),
              foreground: tone.textColor(context),
            ),
          ),
        ),
        BullDetailsTableItem(
          label: loc.exchangeAccountInfoEmailLabel,
          displayValue: account.email,
        ),
        BullDetailsTableItem(
          label: loc.exchangeAccountInfoFirstNameLabel,
          displayValue: account.firstName,
        ),
        BullDetailsTableItem(
          label: loc.exchangeAccountInfoLastNameLabel,
          displayValue: account.lastName,
        ),
      ],
    );
  }
}
