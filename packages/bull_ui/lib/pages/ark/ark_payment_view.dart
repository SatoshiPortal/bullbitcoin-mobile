import 'package:bull_ui/bull_ui.dart';

final class ArkPaymentData {
  final ArkPaymentViewStep step;
  final bool editable;
  final bool unavailable;
  final bool scanFailed;
  final String? failure;
  final String amount;
  final String destination;
  final String balance;

  const ArkPaymentData({
    required this.step,
    required this.editable,
    required this.unavailable,
    required this.scanFailed,
    required this.failure,
    required this.amount,
    required this.destination,
    required this.balance,
  });
}

final class ArkPaymentCopy {
  final String send;
  final String continueAction;
  final String confirm;
  final String unavailable;
  final String retry;
  final String recipientAddress;
  final String paymentAddressHint;
  final String paymentPaste;
  final String paymentScan;
  final String paymentClear;
  final String cameraUnavailable;
  final String title;
  final String satsUnit;
  final String amountLabel;
  final String walletLabel;
  final String balanceLabel;
  final String maxAmount;
  final String maxPaymentUnavailable;

  const ArkPaymentCopy({
    required this.send,
    required this.continueAction,
    required this.confirm,
    required this.unavailable,
    required this.retry,
    required this.recipientAddress,
    required this.paymentAddressHint,
    required this.paymentPaste,
    required this.paymentScan,
    required this.paymentClear,
    required this.cameraUnavailable,
    required this.title,
    required this.satsUnit,
    required this.amountLabel,
    required this.walletLabel,
    required this.balanceLabel,
    required this.maxAmount,
    required this.maxPaymentUnavailable,
  });
}

class ArkPaymentView extends StatelessWidget {
  final ArkPaymentData data;
  final ArkPaymentCopy copy;
  final Widget? fiat;
  final List<Widget> review;
  final VoidCallback onBack;
  final VoidCallback onRetry;
  final VoidCallback onPaste;
  final VoidCallback onScan;
  final VoidCallback? onContinue;
  final ValueChanged<String> onAddress;
  final ValueChanged<String> onAmount;

  const ArkPaymentView({
    super.key,
    required this.data,
    required this.copy,
    required this.fiat,
    required this.review,
    required this.onBack,
    required this.onRetry,
    required this.onPaste,
    required this.onScan,
    required this.onContinue,
    required this.onAddress,
    required this.onAmount,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar:
          (data.step == ArkPaymentViewStep.review && review.isNotEmpty) ||
              data.step == ArkPaymentViewStep.amount
          ? _footer(
              BullButton.primary(
                label: data.step == ArkPaymentViewStep.review
                    ? copy.confirm
                    : copy.continueAction,
                onPressed: onContinue,
              ),
            )
          : null,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: copy.send, onBack: onBack),
            Expanded(
              child: data.step == ArkPaymentViewStep.address
                  ? _addressForm()
                  : data.step == ArkPaymentViewStep.amount
                  ? _amountForm(context)
                  : data.step == ArkPaymentViewStep.submitting
                  ? const Center(child: BullLoader.large())
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(BullSpacing.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (data.unavailable)
                            // The app's error state, retried by editing.
                            BullErrorState(
                              message: copy.unavailable,
                              retryLabel: copy.retry,
                              onRetry: onRetry,
                            ),
                          ...review,
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addressForm() {
    // The app's send address step: one destination field with paste, scan
    // and clear, and Continue pinned below.
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.md,
              BullSpacing.xl,
              BullSpacing.md,
              BullSpacing.md,
            ),
            child: BullPaymentDestinationInput(
              key: const ValueKey('ark-payment-address'),
              label: copy.recipientAddress,
              value: data.destination,
              hint: copy.paymentAddressHint,
              enabled: data.editable,
              onChanged: onAddress,
              pasteLabel: copy.paymentPaste,
              scanLabel: copy.paymentScan,
              clearLabel: copy.paymentClear,
              onClear: () => onAddress(''),
              onPaste: onPaste,
              onScan: onScan,
              error: data.failure,
              helper: data.scanFailed ? copy.cameraUnavailable : null,
            ),
          ),
        ),
        _footer(
          BullButton.primary(label: copy.continueAction, onPressed: onContinue),
        ),
      ],
    );
  }

  Widget _amountForm(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ark pays only from its own balance: the source is stated, not picked.
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
            color: context.bull.surface,
            alignment: Alignment.centerLeft,
            child: BullText(copy.title, role: BullTextRole.body),
          ),
          const Gap(BullSpacing.xl),
          BullInputText(
            key: const ValueKey('ark-payment-amount'),
            semanticLabel: copy.amountLabel,
            value: data.amount,
            hint: '0',
            suffixText: copy.satsUnit,
            digitsOnly: true,
            onlyNumbers: true,
            hideBorder: true,
            style: context.bullType.display,
            disabled: !data.editable,
            onChanged: onAmount,
          ),
          if (fiat case final value?) ...[const Gap(BullSpacing.xs), value],
          if (data.failure case final failure?) ...[
            const Gap(BullSpacing.xs),
            // Refused: why, in red, as the app shows it.
            BullText(
              failure,
              role: BullTextRole.body,
              fontWeight: FontWeight.w500,
              color: context.bull.error,
              maxLines: 5,
            ),
          ],
          const Gap(BullSpacing.xl),
          Container(height: 1, color: context.bull.outline),
          const Gap(BullSpacing.md),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _labelled(context, copy.walletLabel, copy.title),
                    const Gap(BullSpacing.xs),
                    _labelled(context, copy.balanceLabel, data.balance),
                  ],
                ),
              ),
              BullText(
                copy.maxAmount.toUpperCase(),
                role: BullTextRole.label,
                color: context.bull.textMuted,
              ),
              const Gap(BullSpacing.sm),
              // Max stays off until a current fee quote can bound it.
              Semantics(
                label: copy.maxAmount,
                child: const BullSwitch(value: false, onChanged: null),
              ),
            ],
          ),
          const Gap(BullSpacing.xs),
          BullText(
            copy.maxPaymentUnavailable,
            role: BullTextRole.caption,
            color: context.bull.textMuted,
            textAlign: TextAlign.end,
          ),
        ],
      ),
    );
  }

  Widget _labelled(BuildContext context, String label, String value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      BullText(label, role: BullTextRole.label, color: context.bull.textMuted),
      const Gap(BullSpacing.xxs),
      Flexible(child: BullText(value, role: BullTextRole.label)),
    ],
  );

  // Same insets as the app's send flow.
  Widget _footer(Widget child) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.md,
        BullSpacing.xs,
        BullSpacing.md,
        BullSpacing.md,
      ),
      child: child,
    ),
  );
}

enum ArkPaymentViewStep { address, amount, review, submitting }
