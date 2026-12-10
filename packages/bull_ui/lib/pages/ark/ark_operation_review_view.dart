import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages/ark/ark_information_view.dart'
    show ArkInformationRowData;

final class ArkOperationReviewData {
  final bool loading;
  final bool unavailable;
  final bool canConfirm;
  final String? failure;
  final List<ArkInformationRowData> rows;

  const ArkOperationReviewData({
    required this.loading,
    required this.unavailable,
    required this.canConfirm,
    required this.failure,
    required this.rows,
  });
}

final class ArkOperationReviewCopy {
  final String confirm;
  final String title;
  final String review;
  final String unavailable;

  const ArkOperationReviewCopy({
    required this.confirm,
    required this.title,
    required this.review,
    required this.unavailable,
  });
}

class ArkOperationReviewView extends StatelessWidget {
  final ArkOperationReviewData data;
  final ArkOperationReviewCopy copy;
  final List<Widget> header;
  final VoidCallback onBack;
  final VoidCallback? onRetry;
  final VoidCallback? onConfirm;

  const ArkOperationReviewView({
    super.key,
    required this.data,
    required this.copy,
    required this.header,
    required this.onBack,
    required this.onRetry,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                top: BullSpacing.lg,
                bottom: BullSpacing.sm,
              ),
              child: BullTopBar(
                title: copy.title,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(copy.title, role: BullTextRole.subtitle),
                ),
                onBack: onBack,
              ),
            ),
            Expanded(
              // Loading or submitting: Bull's cubes in the middle.
              child: data.loading
                  ? const Center(child: BullLoader.large())
                  : SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: BullSpacing.md,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (data.failure case final failure?) ...[
                            BullText(
                              failure,
                              role: BullTextRole.body,
                              fontWeight: FontWeight.w500,
                              color: context.bull.error,
                              textAlign: TextAlign.center,
                              maxLines: 5,
                            ),
                            if (onRetry case final retry?)
                              _button(context, copy.review, retry),
                          ],
                          if (data.unavailable)
                            BullText(
                              copy.unavailable,
                              role: BullTextRole.body,
                              fontWeight: FontWeight.w500,
                              color: context.bull.error,
                              textAlign: TextAlign.center,
                            ),
                          ...header,
                          if (data.rows.isNotEmpty)
                            BullDetailsTable(
                              items: [
                                for (final row in data.rows)
                                  BullDetailsTableItem(
                                    label: row.label,
                                    displayValue: row.displayValue,
                                  ),
                              ],
                            ),
                          // Sent or unclear: the screen is closing.
                          const Gap(BullSpacing.md),
                        ],
                      ),
                    ),
            ),
            if (onConfirm case final confirm?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.md,
                  BullSpacing.sm,
                  BullSpacing.md,
                  BullSpacing.lg,
                ),
                child: _button(
                  context,
                  copy.confirm,
                  confirm,
                  primary: true,
                  disabled: !data.canConfirm,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(
    BuildContext context,
    String label,
    VoidCallback action, {
    bool primary = false,
    bool disabled = false,
  }) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md),
    child: BullButton.big(
      label: label,
      onPressed: action,
      disabled: disabled,
      bgColor: primary ? context.bull.inverseSurface : context.bull.surface,
      textColor: primary ? context.bull.surface : context.bull.text,
    ),
  );
}
