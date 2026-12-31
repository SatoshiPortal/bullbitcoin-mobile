import '../generated/l10n/send_localizations.dart' show SendLocalizations;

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
    final copy = SendLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.bull.background,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(
          title: isSweep ? copy.coinsSweepTitle : copy.sendTitle,
          color: context.bull.background,
          onBack: onBack,
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            BullFadingLinearProgress(trigger: loading),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.page,
                  32,
                  BullSpacing.page,
                  16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [recipient, additionalRecipients, errors],
                ),
              ),
            ),
            Padding(
              // As the redesigned Send page's footer, so Advanced settings
              // sits identically on every Send screen.
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                0,
                BullSpacing.page,
                BullSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (onSettings case final settings?
                      when MediaQuery.viewInsetsOf(context).bottom == 0) ...[
                    BullSettingsEntryTile(
                      label: copy.sendAdvancedSettings,
                      summary: copy.sendAdvancedSettingsSummary,
                      onPressed: settings,
                    ),
                    const Gap(BullSpacing.xs),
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
  final String value;
  final bool enabled;
  final ValueChanged<String> onInput;
  final VoidCallback onScan;
  final bool recognised;
  final String? recognisedDisplayValue;
  final List<BullValueAction> valueActions;
  final SendDestinationError? error;
  final SendDestinationKind kind;
  final int? amountSat;
  final String? uriLabel;

  const SendAddressInput({
    super.key,
    required this.value,
    required this.enabled,
    required this.onInput,
    required this.onScan,
    required this.recognised,
    this.recognisedDisplayValue,
    this.valueActions = const [],
    required this.error,
    required this.kind,
    required this.amountSat,
    this.uriLabel,
  });

  @override
  Widget build(BuildContext context) {
    final copy = SendLocalizations.of(context);
    final kindLabel = switch (kind) {
      .bitcoin => copy.exchangeDcaAddressLabelBitcoin,
      .liquid => copy.exchangeDcaAddressLabelLiquid,
      .lightningAddress => copy.exchangeDcaAddressLabelLightning,
      .lightningInvoice => copy.sendLightningInvoice,
      .silentPayment => copy.sendSilentPaymentAddress,
      .psbt => copy.sendPsbtRequest,
    };
    final amount = amountSat;
    final details = [
      if (amount != null && amount > 0)
        kind == .lightningInvoice
            ? copy.sendLightningInvoiceAmount(amount)
            : copy.destinationAmountFromQr(kindLabel, amount),
      if (uriLabel?.trim() case final label? when label.isNotEmpty) label,
    ];
    return BullPaymentDestinationInput(
      label: copy.sendRecipientAddress,
      value: value,
      enabled: enabled,
      hint: copy.sendPasteAddressOrInvoice,
      onChanged: onInput,
      onCommitted: onInput,
      scanLabel: copy.silentScan,
      clearLabel: copy.silentClearButton,
      onScan: onScan,
      recognised: recognised,
      recognisedDisplayValue: recognisedDisplayValue,
      valueActions: valueActions,
      error: switch (error) {
        .invalid => copy.sendErrorInvalidAddressOrInvoice,
        .unsupportedQr => copy.sendErrorUnsupportedQrCodeFormat,
        null => null,
      },
      kind: details.isEmpty ? null : details.join(' · '),
    );
  }
}

class SendAddressContinue extends StatelessWidget {
  final VoidCallback? onContinue;

  const SendAddressContinue({super.key, required this.onContinue});

  @override
  Widget build(BuildContext context) => BullButton.primary(
    label: SendLocalizations.of(context).sendContinue,
    uppercase: true,
    onPressed: onContinue,
  );
}
