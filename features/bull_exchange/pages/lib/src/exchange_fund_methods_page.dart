import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';

typedef ExchangeFundingChoice = ({
  String title,
  String subtitle,
  VoidCallback onTap,
});

/// Deposit jurisdiction and rail selection, without reading an account.
final class ExchangeFundMethodsPage<T> extends StatelessWidget {
  final bool busy;
  final bool restricted;
  final bool picking;
  final T? jurisdiction;
  final List<({T value, String label})> jurisdictions;
  final ValueChanged<T>? onJurisdiction;
  final List<ExchangeFundingChoice> methods;
  final Widget? problem;
  final VoidCallback? onRetry;
  final VoidCallback onBack;

  const ExchangeFundMethodsPage({
    this.busy = false,
    this.restricted = false,
    this.picking = false,
    this.jurisdiction,
    this.jurisdictions = const [],
    this.onJurisdiction,
    this.methods = const [],
    this.problem,
    this.onRetry,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullPageShell(
      title: loc.exchangeDepositTitle,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: busy),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (restricted)
            BullNotice(
              title: loc.fundExchangeRestrictedTitle,
              body: loc.fundExchangeRestrictedMessage,
              tone: BullNoticeTone.error,
            ),
          if (picking) ...[
            BullDropdown<T>(
              caption: loc.exchangeSellFrom,
              sheetTitle: loc.exchangeSellFrom,
              topDivider: false,
              value: jurisdiction,
              hint: loc.fundExchangeJurisdictionHint,
              items: [
                for (final option in jurisdictions)
                  BullPickerItem(value: option.value, label: option.label),
              ],
              onChanged: onJurisdiction,
            ),
            const Gap(BullSpacing.md),
            if (methods.isNotEmpty) ...[
              BullSectionHeader(title: loc.exchangeDepositHow),
              BullListGroup(
                children: [
                  for (final rail in methods)
                    BullListRow(
                      title: rail.title,
                      subtitle: rail.subtitle,
                      density: BullListRowDensity.tall,
                      enabled: !busy,
                      onTap: rail.onTap,
                      showChevron: true,
                    ),
                ],
              ),
            ],
          ],
          if (problem case final message?)
            if (picking) ...[
              const Gap(BullSpacing.md),
              message,
              const Gap(BullSpacing.xs),
              BullButton.secondary(label: loc.retry, onPressed: onRetry),
            ] else ...[
              message,
              const Gap(BullSpacing.md),
              BullButton.primary(
                label: loc.retry,
                uppercase: true,
                onPressed: onRetry,
              ),
            ],
        ],
      ),
    );
  }
}
