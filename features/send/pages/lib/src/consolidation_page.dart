import '../generated/l10n/send_localizations.dart' show SendLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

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
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: copy.consolidationScreenTitle,
          onBack: onBack,
        ),
      ),
      body: Column(
        children: [
          BullFadingLinearProgress(
            trigger: status == ConsolidationPageStatus.broadcasting,
          ),
          Expanded(
            child: switch (status) {
              ConsolidationPageStatus.broadcasting => _broadcasting(
                context,
                copy,
              ),
              ConsolidationPageStatus.success => _success(context, copy),
              ConsolidationPageStatus.review ||
              ConsolidationPageStatus.failed => switch (review) {
                final data? => _review(context, data, copy),
                null => Text(copy.walletLoadFailed),
              },
            },
          ),
        ],
      ),
    );
  }

  Widget _review(
    BuildContext context,
    ConsolidationReviewData data,
    SendLocalizations copy,
  ) {
    final fee = data.feeSat;
    final before = data.outputs;
    final after = data.transactions;
    const dash = '—';
    return BullPinnedActions(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (status == ConsolidationPageStatus.failed) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: BullAlertCard(
                  title: copy.consolidationFailedTitle,
                  body: copy.consolidationFailedBody,
                ),
              ),
              const Gap(24),
            ],
            _header(context, data.amountSat, copy),
            const Gap(16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: BullText(
                copy.consolidationScreenDescription,
                style: context.bullType.body,
                color: context.bull.onSurfaceVariant,
                textAlign: TextAlign.center,
                maxLines: 5,
              ),
            ),
            const Gap(40),
            Padding(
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
                    details: _amountValue(context, data.amountSat),
                  ),
                  _divider(context),
                  _InfoRow(
                    title: copy.consolidationRowNetworkFees,
                    details: fee == null
                        ? _valueText(context, dash)
                        : _amountValue(context, fee),
                  ),
                  _divider(context),
                  _InfoRow(
                    title: copy.consolidationRowTransactions,
                    details: _valueText(
                      context,
                      after == null ? dash : '$after',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: BullButton.primary(
        label: copy.consolidationScreenTitle,
        onPressed: onSubmit,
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

  Widget _header(BuildContext context, int amount, SendLocalizations copy) =>
      Column(
        children: [
          Container(
            alignment: Alignment.center,
            height: 72,
            width: 72,
            decoration: BoxDecoration(
              color: context.bull.secondaryFixedDim,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.sync, size: 32, color: context.bull.secondary),
          ),
          const Gap(16),
          BullText(
            copy.consolidationScreenTitle,
            style: context.bullType.body,
            color: context.bull.secondary,
          ),
          const Gap(4),
          BullAmountText.sats(
            amount,
            style: context.bullType.headline,
            color: context.bull.secondary,
          ),
        ],
      );

  Widget _broadcasting(BuildContext context, SendLocalizations copy) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        BullText(
          copy.consolidationInProgress,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w700,
          ),
          color: context.bull.secondary,
        ),
      ],
    ),
  );

  Widget _success(BuildContext context, SendLocalizations copy) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BullText(
            copy.consolidationSuccessTitle,
            style: context.bullType.subtitle.copyWith(
              fontWeight: FontWeight.w700,
            ),
            color: context.bull.secondary,
            textAlign: TextAlign.center,
          ),
          const Gap(8),
          BullText(
            copy.consolidationSuccessBody,
            style: context.bullType.body,
            color: context.bull.onSurfaceVariant,
            textAlign: TextAlign.center,
            maxLines: 4,
          ),
          const Gap(24),
          BullButton.secondary(
            label: copy.consolidationDone,
            onPressed: onBack,
          ),
        ],
      ),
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
