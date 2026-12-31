import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, ConvertAmount, FormatAmount;

import '../generated/l10n/send_localizations.dart' show SendLocalizations;
import 'send_page_heading.dart';

typedef ConsolidationReviewData = ({
  int amountSat,
  int? feeSat,
  int? outputs,
  int? transactions,
});

enum ConsolidationPageStatus { review, failed, broadcasting, success }

/// The review and progress of a Liquid consolidation; the caller submits it.
class ConsolidationPage extends StatelessWidget {
  const ConsolidationPage({
    super.key,
    required this.status,
    required this.onBack,
    required this.review,
    required this.onSubmit,
  });

  final ConsolidationPageStatus status;
  final VoidCallback onBack;
  final ConsolidationReviewData? review;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
    if (status == ConsolidationPageStatus.success) {
      return _success(context, copy);
    }
    final broadcasting = status == ConsolidationPageStatus.broadcasting;
    final data = review;
    return BullPageShell(
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: broadcasting),
      bodyPadding: const EdgeInsetsDirectional.fromSTEB(
        0,
        BullSpacing.sm,
        0,
        BullSpacing.lg,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _inPageGutter(
            SendPageHeading(
              title: copy.consolidationScreenTitle,
              description: copy.consolidationScreenDescription,
            ),
          ),
          const Gap(BullSpacing.lg),
          if (status == ConsolidationPageStatus.failed) ...[
            _inPageGutter(
              BullAlertCard(
                title: copy.consolidationFailedTitle,
                body: copy.consolidationFailedBody,
              ),
            ),
            const Gap(BullSpacing.lg),
          ],
          if (broadcasting) ...[
            _inPageGutter(
              Semantics(
                liveRegion: true,
                child: BullText(
                  copy.consolidationInProgress,
                  style: context.bullType.body,
                  color: context.bull.textMuted,
                ),
              ),
            ),
            const Gap(BullSpacing.md),
          ],
          if (data != null)
            ..._review(context, data, copy)
          else if (!broadcasting)
            _inPageGutter(Text(copy.walletLoadFailed)),
        ],
      ),
      footer: data != null || broadcasting
          ? BullButton.primary(
              label: copy.consolidationScreenTitle,
              onPressed: broadcasting ? null : onSubmit,
              loading: broadcasting,
            )
          : null,
    );
  }

  Widget _inPageGutter(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
    child: child,
  );

  List<Widget> _review(
    BuildContext context,
    ConsolidationReviewData data,
    SendLocalizations copy,
  ) {
    final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
    final visible =
        snapshot == null || (snapshot.isReady && !snapshot.hideAmounts);
    final unit = snapshot?.unit ?? BitcoinUnit.sats;
    final magnitude = visible
        ? _magnitude(data.amountSat, unit)
        : copy.amountHidden;
    return [
      _inPageGutter(
        Semantics(
          label: visible ? '$magnitude ${unit.code}' : magnitude,
          excludeSemantics: true,
          child: BullAmountHero(
            amount: magnitude,
            unit: visible ? unit.code.toUpperCase() : null,
            compact: true,
          ),
        ),
      ),
      const Gap(BullSpacing.lg),
      _details(context, data, copy, visible: visible),
    ];
  }

  Widget _details(
    BuildContext context,
    ConsolidationReviewData data,
    SendLocalizations copy, {
    required bool visible,
  }) {
    final fee = data.feeSat;
    final before = data.outputs;
    final after = data.transactions;
    const dash = '—';
    Widget amount(int sats) => visible
        ? _amountValue(context, sats)
        : _valueText(context, copy.amountHidden);

    // Keep the original rows and their gutter, independent of the new header.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InfoRow(
              title: copy.consolidationRowOutputs,
              details: before == null || after == null
                  ? _valueText(context, dash)
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _valueText(context, '$before'),
                        const Gap(8),
                        Icon(
                          Icons.arrow_forward,
                          size: 16,
                          color: context.bull.onSurfaceVariant,
                        ),
                        const Gap(8),
                        _valueText(context, '$after'),
                      ],
                    ),
            ),
            _divider(context),
            _InfoRow(
              title: copy.consolidationRowAmount,
              details: amount(data.amountSat),
            ),
            _divider(context),
            _InfoRow(
              title: copy.consolidationRowNetworkFees,
              details: fee == null ? _valueText(context, dash) : amount(fee),
            ),
            _divider(context),
            _InfoRow(
              title: copy.consolidationRowTransactions,
              details: _valueText(context, after == null ? dash : '$after'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _valueText(BuildContext context, String value) => BullText(
    value,
    style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
    color: context.bull.secondary,
    textAlign: TextAlign.end,
  );

  Widget _divider(BuildContext context) =>
      Container(height: 1, color: context.bull.secondaryFixedDim);

  Widget _amountValue(BuildContext context, int sats) => BullAmountText.sats(
    sats,
    style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
    color: context.bull.secondary,
    textAlign: TextAlign.end,
  );

  String _magnitude(int sats, BitcoinUnit unit) => switch (unit) {
    BitcoinUnit.sats => FormatAmount.satsMagnitude(sats),
    BitcoinUnit.btc => FormatAmount.btcMagnitude(ConvertAmount.satsToBtc(sats)),
  };

  Widget _success(BuildContext context, SendLocalizations copy) =>
      BullPageShell(
        body: Column(
          children: [
            const Gap(BullSpacing.lg),
            const Gap(BullSpacing.xxl),
            const Gap(BullSpacing.xxl),
            const BullSuccessIcon(BullIcons.check),
            const Gap(BullSpacing.lg),
            Semantics(
              header: true,
              child: Text(
                copy.consolidationSuccessTitle,
                style: context.bullType.pageTitle.copyWith(
                  color: context.bull.text,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const Gap(BullSpacing.sm),
            BullText(
              copy.consolidationSuccessBody,
              style: context.bullType.body,
              color: context.bull.textMuted,
              textAlign: TextAlign.center,
            ),
          ],
        ),
        footer: BullButton.primary(
          label: copy.consolidationDone,
          onPressed: onBack,
        ),
      );
}

/// Label/value row matching the Send confirm screen's `InfoRow`.
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.title, required this.details});

  final String title;
  final Widget details;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        BullText(
          title,
          style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
          color: context.bull.onSurfaceVariant,
        ),
        const Gap(24),
        Expanded(child: details),
      ],
    ),
  );
}
