import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:send_pages/send_pages.dart';

import 'ark_l10n.dart' show arkLocalizationsOf;
import 'ark_request_failure.dart';

final class ArkPaymentData {
  final ArkPaymentPageStep step;
  final bool editable;
  final bool unavailable;
  final bool scanFailed;
  final ArkRequestFailure? failure;

  /// The typed amount in sats, empty while there is none.
  final TextEditingController amount;

  /// The invoice names its amount: shown, not typed.
  final bool amountFixed;
  final BitcoinUnit unit;
  final BullAmountCurrency? currency;
  final String destination;
  final BigInt? balanceSats;
  final bool hidden;

  const ArkPaymentData({
    required this.step,
    required this.editable,
    required this.unavailable,
    required this.scanFailed,
    required this.failure,
    required this.amount,
    this.amountFixed = false,
    this.unit = BitcoinUnit.sats,
    this.currency,
    required this.destination,
    required this.balanceSats,
    required this.hidden,
  });
}

class ArkPaymentPage extends StatelessWidget {
  final ArkPaymentData data;
  final List<Widget> review;
  final VoidCallback onBack;
  final VoidCallback onRetry;
  final VoidCallback onPaste;
  final VoidCallback onScan;
  final VoidCallback? onContinue;
  final ValueChanged<String> onAddress;
  final ValueChanged<BigInt?> onAmount;
  final ValueChanged<BitcoinUnit> onUnit;

  const ArkPaymentPage({
    super.key,
    required this.data,
    required this.review,
    required this.onBack,
    required this.onRetry,
    required this.onPaste,
    required this.onScan,
    required this.onContinue,
    required this.onAddress,
    required this.onAmount,
    required this.onUnit,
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
    // Address and amount are the app's own Send page, paid from Ark.
    return SendPaymentPage(
      recipientReady: data.step == ArkPaymentPageStep.amount,
      recipient: BullPaymentDestinationInput(
        key: const ValueKey('ark-payment-address'),
        value: data.destination,
        hint: loc.arkPaymentAddressHint,
        enabled: data.editable,
        onChanged: onAddress,
        pasteLabel: loc.arkPaymentPaste,
        scanLabel: loc.arkPaymentScan,
        clearLabel: loc.arkPaymentClear,
        onClear: () => onAddress(''),
        onPaste: onPaste,
        onScan: onScan,
        error: data.failure?.text(context),
        helper: data.scanFailed ? loc.arkCameraUnavailable : null,
      ),
      recipientAddress: data.destination,
      amount: (
        canonicalUnit: BitcoinUnit.sats,
        controller: data.amount,
        currencyCode: data.currency?.code,
        currencies: [?data.currency],
        isLiquid: false,
        fixedByRequest: data.amountFixed,
        issue: switch (data.failure) {
          final failure? => SendPaymentIssue.translated(failure.text(context)),
          null => null,
        },
        focusNode: null,
        onEntryChanged: data.amountFixed
            ? null
            : (entry) {
                // Showing the amount in another unit is not an edit.
                if (entry.isEdit) onAmount(entry.sats);
              },
        isMax: false,
        maxLoading: false,
        maxAmountSat: null,
      ),
      unit: data.unit,
      onUnitChanged: onUnit,
      balanceSat: data.hidden ? null : data.balanceSats?.toInt(),
      walletId: _ark,
      wallets: [
        (id: _ark, label: loc.arkTitle, badge: BullWalletBadgeKind.ark),
      ],
      onWalletChanged: null,
      isBusy: !data.editable,
      showMax: false,
      showSettings: false,
      onBack: onBack,
      onSettings: () {},
      onMax: null,
      onContinue: onContinue,
    );
  }
}

/// Ark pays only from its own balance.
const _ark = 'ark';

enum ArkPaymentPageStep { address, amount, review, submitting }
