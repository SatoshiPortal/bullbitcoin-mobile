import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ConsolidationReviewData = ({
  String amount,
  String? fee,
  int? outputs,
  int? transactions,
});

typedef ConsolidationCopy = ({
  String title,
  String description,
  String unavailable,
  String failedTitle,
  String failedBody,
  String outputs,
  String amount,
  String networkFees,
  String transactions,
  String inProgress,
  String successTitle,
  String successBody,
  String done,
});

enum ConsolidationViewStatus { review, failed, broadcasting, success }

/// The review and progress of a Liquid consolidation; the caller submits it.
class ConsolidationView extends StatelessWidget {
  const ConsolidationView({
    super.key,
    required this.copy,
    required this.status,
    required this.onBack,
    this.review,
    this.onSubmit,
  });

  final ConsolidationCopy copy;
  final ConsolidationViewStatus status;
  final VoidCallback onBack;
  final ConsolidationReviewData? review;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(title: copy.title, onBack: onBack),
    ),
    body: Column(
      children: [
        BullFadingLinearProgress(
          height: 3,
          trigger: status == ConsolidationViewStatus.broadcasting,
          backgroundColor: context.appColors.background,
          foregroundColor: context.appColors.primary,
        ),
        Expanded(
          child: switch (status) {
            ConsolidationViewStatus.broadcasting => _broadcasting(context),
            ConsolidationViewStatus.success => _success(context),
            ConsolidationViewStatus.review ||
            ConsolidationViewStatus.failed => switch (review) {
              final data? => _review(context, data),
              null => Text(copy.unavailable),
            },
          },
        ),
      ],
    ),
  );

  Widget _review(BuildContext context, ConsolidationReviewData data) {
    final before = data.outputs;
    final after = data.transactions;
    const dash = '—';
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (status == ConsolidationViewStatus.failed) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: BullAlertCard(
                title: copy.failedTitle,
                body: copy.failedBody,
              ),
            ),
            const Gap(24),
          ],
          _header(context, data.amount),
          const Gap(16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: BullText(
              copy.description,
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
                  title: copy.outputs,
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
                  title: copy.amount,
                  details: _valueText(context, data.amount),
                ),
                _divider(context),
                _InfoRow(
                  title: copy.networkFees,
                  details: _valueText(context, data.fee ?? dash),
                ),
                _divider(context),
                _InfoRow(
                  title: copy.transactions,
                  details: _valueText(context, after == null ? dash : '$after'),
                ),
              ],
            ),
          ),
          const Gap(40),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: BullButton.primary(label: copy.title, onPressed: onSubmit),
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

  Widget _header(BuildContext context, String amount) => Column(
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
        copy.title,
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

  Widget _broadcasting(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        BullText(
          copy.inProgress,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w700,
          ),
          color: context.appColors.secondary,
        ),
      ],
    ),
  );

  Widget _success(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BullText(
            copy.successTitle,
            style: context.bullType.subtitle.copyWith(
              fontWeight: FontWeight.w700,
            ),
            color: context.appColors.secondary,
            textAlign: TextAlign.center,
          ),
          const Gap(8),
          BullText(
            copy.successBody,
            style: context.bullType.body,
            color: context.appColors.onSurfaceVariant,
            textAlign: TextAlign.center,
            maxLines: 4,
          ),
          const Gap(24),
          BullButton.secondary(label: copy.done, onPressed: onBack),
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
