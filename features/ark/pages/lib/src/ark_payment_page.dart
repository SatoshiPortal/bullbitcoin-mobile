import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../generated/l10n/ark_localizations.dart';
import 'ark_amount_text.dart';
import 'ark_fiat.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;
import 'ark_request_failure.dart';

final class ArkPaymentData {
  final ArkPaymentPageStep step;
  final bool editable;
  final bool unavailable;
  final bool scanFailed;
  final ArkRequestFailure? failure;
  final String input;
  final String destination;
  final BigInt? balanceSats;
  final bool hidden;

  const ArkPaymentData({
    required this.step,
    required this.editable,
    required this.unavailable,
    required this.scanFailed,
    required this.failure,
    required this.input,
    required this.destination,
    required this.balanceSats,
    required this.hidden,
  });
}

class ArkPaymentPage extends StatelessWidget {
  final ArkPaymentData data;
  final ArkFiat? fiat;
  final List<Widget> review;
  final VoidCallback onBack;
  final VoidCallback onRetry;
  final VoidCallback onScan;
  final VoidCallback? onContinue;
  final ValueChanged<String> onAddress;
  final ValueChanged<String> onAmount;

  const ArkPaymentPage({
    super.key,
    required this.data,
    required this.fiat,
    required this.review,
    required this.onBack,
    required this.onRetry,
    required this.onScan,
    required this.onContinue,
    required this.onAddress,
    required this.onAmount,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    if (data.step == ArkPaymentPageStep.submitting) {
      return BullPageShell(
        title: loc.arkSend,
        onBack: onBack,
        scrollable: false,
        body: BullDetailsSkeleton(loadingLabel: loc.arkLoading, actionCount: 1),
      );
    }
    if (data.step == ArkPaymentPageStep.review) {
      return BullPageShell(
        title: loc.arkSend,
        onBack: onBack,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (data.unavailable)
              BullNotice(
                body: loc.arkUnavailable,
                tone: BullNoticeTone.error,
                tinted: true,
              ),
            ...review,
          ],
        ),
        footer: switch ((data.unavailable, review.isNotEmpty)) {
          (true, _) => BullActionStack(
            primary: BullStackAction(label: loc.arkRetry, onPressed: onRetry),
          ),
          (false, true) => BullActionStack(
            primary: BullStackAction(
              label: loc.arkConfirm,
              onPressed: onContinue,
            ),
          ),
          _ => null,
        },
      );
    }
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: data.step == ArkPaymentPageStep.amount
          ? _footer(
              BullButton.primary(
                label: loc.arkContinueAction,
                onPressed: onContinue,
              ),
            )
          : null,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: loc.arkSend, onBack: onBack),
            Expanded(
              child: data.step == ArkPaymentPageStep.address
                  ? _addressForm(context, loc)
                  : _amountForm(context, loc),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addressForm(BuildContext context, ArkLocalizations loc) {
    // The destination editor supports native paste and a named scan action.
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
              label: loc.arkRecipientAddress,
              value: data.destination,
              hint: loc.arkPaymentAddressHint,
              enabled: data.editable,
              onChanged: onAddress,
              scanLabel: loc.arkPaymentScan,
              onScan: onScan,
              error: data.failure?.text(context),
              helper: data.scanFailed ? loc.arkCameraUnavailable : null,
            ),
          ),
        ),
        _footer(
          BullButton.primary(
            label: loc.arkContinueAction,
            onPressed: onContinue,
          ),
        ),
      ],
    );
  }

  Widget _amountForm(BuildContext context, ArkLocalizations loc) {
    final equivalent = fiat?.text(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ark pays only from its own balance: the source is stated, not picked.
          BullCopyField(
            label: loc.arkFromLabel,
            text: loc.arkTitle,
            clipboardText: '',
            copiedMessage: '',
          ),
          const Gap(BullSpacing.xl),
          _ArkPaymentDraftField(
            input: data.input,
            equivalent: equivalent == null ? null : '≈ $equivalent',
            readOnly: !data.editable,
            onChanged: onAmount,
          ),
          if (data.failure case final failure?) ...[
            const Gap(BullSpacing.xs),
            // Refused: why, in red, as the app shows it.
            BullText(
              failure.text(context),
              role: BullTextRole.body,
              fontWeight: FontWeight.w500,
              color: context.bull.error,
              maxLines: 5,
            ),
          ],
          const Gap(BullSpacing.xl),
          Container(height: 1, color: context.bull.outline),
          const Gap(BullSpacing.md),
          _labelled(
            context,
            loc.arkBalanceLabel,
            arkObservedSatsText(context, data.balanceSats, hidden: data.hidden),
          ),
          const Gap(BullSpacing.xs),
          BullText(
            loc.arkMaxPaymentUnavailable,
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

final class _ArkPaymentDraftField extends StatefulWidget {
  final String input;
  final String? equivalent;
  final bool readOnly;
  final ValueChanged<String> onChanged;

  const _ArkPaymentDraftField({
    required this.input,
    required this.equivalent,
    required this.readOnly,
    required this.onChanged,
  });

  @override
  State<_ArkPaymentDraftField> createState() => _ArkPaymentDraftFieldState();
}

final class _ArkPaymentDraftFieldState extends State<_ArkPaymentDraftField> {
  late final _controller = TextEditingController(text: widget.input);

  @override
  void didUpdateWidget(_ArkPaymentDraftField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.input != widget.input && _controller.text != widget.input) {
      _controller.text = widget.input;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = arkLocalizationsOf(context);
    return BullAmountInput.quoted(
      key: const ValueKey('ark-payment-amount'),
      amountController: _controller,
      label: copy.arkAmountLabel,
      code: BitcoinUnit.sats.code,
      decimals: 0,
      equivalent: widget.equivalent,
      readOnly: widget.readOnly,
      onRawChanged: widget.onChanged,
      // The observed balance cannot bound MAX before a current fee quote.
      trailingAction: BullFieldAction(
        label: copy.arkMaxAmount,
        onPressed: null,
      ),
    );
  }
}

enum ArkPaymentPageStep { address, amount, review, submitting }
