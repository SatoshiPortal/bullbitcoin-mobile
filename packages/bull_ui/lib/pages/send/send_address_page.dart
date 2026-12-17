import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SendAddressPage extends StatelessWidget {
  final bool isSweep;
  final bool loading;
  final Widget recipient;
  final Widget additionalRecipients;
  final Widget errors;
  final VoidCallback? onSettings;
  final Widget footer;
  final VoidCallback onBack;

  const SendAddressPage({
    super.key,
    required this.isSweep,
    required this.loading,
    required this.recipient,
    required this.additionalRecipients,
    required this.errors,
    required this.onSettings,
    required this.footer,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: isSweep ? copy.coinsSweepTitle : copy.sendTitle,
          color: context.appColors.background,
          onBack: onBack,
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            BullFadingLinearProgress(
              height: 3,
              trigger: loading,
              backgroundColor: context.appColors.onSecondary,
              foregroundColor: context.appColors.primary,
            ),
            BullStepBar(
              labels: [copy.sendRecipient, copy.sendAmount, copy.sendConfirm],
              currentStep: 0,
              semanticLabel: (index, label) => '${index + 1}: $label',
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [recipient, additionalRecipients, errors],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                children: [
                  if (onSettings case final settings?
                      when MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                    BullSettingsEntryTile(
                      label: copy.sendAdvancedSettings,
                      onPressed: settings,
                    ),
                    const Gap(16),
                  ],
                  footer,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum SendDestinationKind {
  bitcoin,
  liquid,
  lightningAddress,
  lightningInvoice,
  silentPayment,
  psbt,
}

enum SendDestinationError { invalid, unsupportedQr }

class SendAddressInput extends StatelessWidget {
  final bool showLabel;
  final String value;
  final bool enabled;
  final ValueChanged<String>? onInput;
  final VoidCallback onPaste;
  final VoidCallback onScan;
  final Widget? validAddress;
  final SendDestinationError? error;
  final SendDestinationKind kind;
  final int? amountSat;

  const SendAddressInput({
    super.key,
    required this.showLabel,
    required this.value,
    required this.enabled,
    required this.onInput,
    required this.onPaste,
    required this.onScan,
    required this.validAddress,
    required this.error,
    required this.kind,
    required this.amountSat,
  });

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    final kindLabel = switch (kind) {
      SendDestinationKind.bitcoin => copy.exchangeDcaAddressLabelBitcoin,
      SendDestinationKind.liquid => copy.exchangeDcaAddressLabelLiquid,
      SendDestinationKind.lightningAddress =>
        copy.exchangeDcaAddressLabelLightning,
      SendDestinationKind.lightningInvoice => copy.sendLightningInvoice,
      SendDestinationKind.silentPayment => copy.sendSilentPaymentAddress,
      SendDestinationKind.psbt => copy.sendPsbtRequest,
    };
    final amount = amountSat;
    return BullPaymentDestinationInput(
      label: showLabel ? copy.sendRecipientAddress : null,
      value: value,
      enabled: enabled,
      hint: copy.sendPasteAddressOrInvoice,
      onChanged: onInput,
      onCommitted: onInput,
      pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
      scanLabel: copy.silentScan,
      clearLabel: copy.silentClearButton,
      onClear: () => onInput?.call(''),
      onPaste: onPaste,
      onScan: onScan,
      validAddress: validAddress,
      error: switch (error) {
        SendDestinationError.invalid => copy.sendErrorInvalidAddressOrInvoice,
        SendDestinationError.unsupportedQr =>
          copy.sendErrorUnsupportedQrCodeFormat,
        null => null,
      },
      kind: amount == null
          ? kindLabel
          : kind == SendDestinationKind.lightningInvoice
          ? copy.sendLightningInvoiceAmount(amount)
          : copy.destinationAmountFromQr(kindLabel, amount),
    );
  }
}

class SendAddressContinue extends StatelessWidget {
  final VoidCallback? onContinue;

  const SendAddressContinue({super.key, required this.onContinue});

  @override
  Widget build(BuildContext context) => BullButton.primary(
    label: BullUiLocalizations.of(context).sendContinue,
    onPressed: onContinue,
  );
}
