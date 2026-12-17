import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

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
    required this.amountLocale,
    required this.status,
    required this.onBack,
    required this.review,
    required this.onSubmit,
  });

  final String amountLocale;
  final ConsolidationPageStatus status;
  final VoidCallback onBack;
  final ConsolidationReviewData? review;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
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
            height: 3,
            trigger: status == ConsolidationPageStatus.broadcasting,
            backgroundColor: context.appColors.background,
            foregroundColor: context.appColors.primary,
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
    BullUiLocalizations copy,
  ) {
    final amount = FormatAmount.sats(data.amountSat, locale: amountLocale);
    final fee = data.feeSat;
    final before = data.outputs;
    final after = data.transactions;
    const dash = '—';
    return SingleChildScrollView(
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
          _header(context, amount, copy),
          const Gap(16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: BullText(
              copy.consolidationScreenDescription,
              style: context.bullType.body,
              color: context.appColors.onSurfaceVariant,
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
                              color: context.appColors.onSurfaceVariant,
                            ),
                            const Gap(8),
                            _valueText(context, '$after'),
                          ],
                        ),
                ),
                _divider(context),
                _InfoRow(
                  title: copy.consolidationRowAmount,
                  details: _valueText(context, amount),
                ),
                _divider(context),
                _InfoRow(
                  title: copy.consolidationRowNetworkFees,
                  details: _valueText(
                    context,
                    fee == null
                        ? dash
                        : FormatAmount.sats(fee, locale: amountLocale),
                  ),
                ),
                _divider(context),
                _InfoRow(
                  title: copy.consolidationRowTransactions,
                  details: _valueText(context, after == null ? dash : '$after'),
                ),
              ],
            ),
          ),
          const Gap(40),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: BullButton.primary(
              label: copy.consolidationScreenTitle,
              onPressed: onSubmit,
            ),
          ),
        ],
      ),
    );
  }

  Widget _valueText(BuildContext context, String value) => BullText(
    value,
    style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
    color: context.appColors.secondary,
    textAlign: TextAlign.end,
  );

  Widget _divider(BuildContext context) =>
      Container(height: 1, color: context.appColors.secondaryFixedDim);

  Widget _header(
    BuildContext context,
    String amount,
    BullUiLocalizations copy,
  ) => Column(
    children: [
      Container(
        alignment: Alignment.center,
        height: 72,
        width: 72,
        decoration: BoxDecoration(
          color: context.appColors.secondaryFixedDim,
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.sync, size: 32, color: context.appColors.secondary),
      ),
      const Gap(16),
      BullText(
        copy.consolidationScreenTitle,
        style: context.bullType.body,
        color: context.appColors.secondary,
      ),
      const Gap(4),
      BullText(
        amount,
        style: context.bullType.headline,
        color: context.appColors.secondary,
      ),
    ],
  );

  Widget _broadcasting(BuildContext context, BullUiLocalizations copy) =>
      Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BullText(
              copy.consolidationInProgress,
              style: context.bullType.subtitle.copyWith(
                fontWeight: FontWeight.w700,
              ),
              color: context.appColors.secondary,
            ),
          ],
        ),
      );

  Widget _success(BuildContext context, BullUiLocalizations copy) => Center(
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
            color: context.appColors.secondary,
            textAlign: TextAlign.center,
          ),
          const Gap(8),
          BullText(
            copy.consolidationSuccessBody,
            style: context.bullType.body,
            color: context.appColors.onSurfaceVariant,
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
          color: context.appColors.onSurfaceVariant,
        ),
        const Gap(24),
        Expanded(child: details),
      ],
    ),
  );
}
