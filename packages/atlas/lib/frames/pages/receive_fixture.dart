import 'package:atlas/frames/atlas_links.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show ModalRoute;

const receiveFixtureSats = 25000;

class ReceiveFixtureScaffold extends StatelessWidget {
  const ReceiveFixtureScaffold({
    required this.selectedMethod,
    required this.backEntryId,
    required this.child,
    super.key,
  });

  final String selectedMethod;
  final String backEntryId;
  final Widget child;

  @override
  Widget build(BuildContext context) => ReceiveScaffoldView(
    title: 'Receive',
    onBack: () => AtlasLink.back(context, fallbackEntryId: backEntryId),
    loading: false,
    networkSelection: ReceiveNetworkView(
      // A pushed method leaves this route mounted; reset its selector on return.
      key: ValueKey(ModalRoute.isCurrentOf(context)),
      labels: selectedMethod == 'Liquid'
          ? const {'Lightning', 'Liquid'}
          : const {'Bitcoin', 'Lightning', 'Liquid'},
      selectedLabel: selectedMethod,
      onSelected: (label) {
        if (label == selectedMethod) return;
        AtlasLink.open(context, switch (label) {
          'Bitcoin' => 'receive-bitcoin',
          'Lightning' => 'receive-lightning',
          'Liquid' => 'receive-liquid',
          _ => throw StateError('Unknown receive fixture method: $label'),
        });
      },
    ),
    child: child,
  );
}

class ReceiveAmountFixture extends StatefulWidget {
  const ReceiveAmountFixture({
    required this.nextEntryId,
    required this.backEntryId,
    super.key,
  });

  final String nextEntryId;
  final String backEntryId;

  @override
  State<ReceiveAmountFixture> createState() => _ReceiveAmountFixtureState();
}

class _ReceiveAmountFixtureState extends State<ReceiveAmountFixture> {
  final _amount = TextEditingController(text: '$receiveFixtureSats');
  int? _sats = receiveFixtureSats;
  static const _min = 1000;
  static const _max = 1000000;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sats = _sats;
    return ReceiveFixtureScaffold(
      selectedMethod: 'Lightning',
      backEntryId: widget.backEntryId,
      child: ReceiveAmountView(
        amountLabel: 'Amount',
        amountInput: BullAmountInput(
          canonicalUnit: .sats,
          amountController: _amount,
          framed: true,
          onEntryChanged: (entry) => setState(() {
            _sats = entry.isValid && entry.text.isNotEmpty
                ? entry.sats?.toInt()
                : null;
          }),
        ),
        limits: 'Min 1,000 sats · Max 1,000,000 sats',
        limitWarning: switch (sats) {
          final int value when value < _min => 'Enter at least 1,000 sats',
          final int value when value > _max =>
            'Enter no more than 1,000,000 sats',
          _ => null,
        },
        settlement: 'Arrives as L-BTC on Liquid.',
        advancedSettings: const BullSettingsEntryTile(
          label: 'Advanced settings',
          summary: 'Instant Payments Wallet',
          onPressed: null,
        ),
        continueLabel: 'Create invoice',
        onContinue: sats != null && sats >= _min && sats <= _max
            ? () => AtlasLink.open(context, widget.nextEntryId)
            : null,
      ),
    );
  }
}

/// Uses the same QR page as the app, with deliberately invalid demo payloads.
class ReceiveQrFixture extends StatelessWidget {
  const ReceiveQrFixture({
    required this.payload,
    required this.isLightning,
    required this.caption,
    this.amountInput,
    this.advancedSettings,
    this.invoice,
    this.onEditAmount,
    this.onShowFees,
    this.disclosure,
    super.key,
  });

  final String payload;
  final bool isLightning;
  final String caption;
  final Widget? amountInput;
  final Widget? advancedSettings;
  final ReceiveInvoiceData? invoice;
  final VoidCallback? onEditAmount;
  final VoidCallback? onShowFees;
  final Widget? disclosure;

  @override
  Widget build(BuildContext context) {
    final label = isLightning ? 'Invoice' : 'Address';
    return ReceiveQrView(
      isLightning: isLightning,
      qrPayload: payload,
      enlargeLabel: 'Enlarge the QR code',
      addressLabel: label,
      addressText: payload,
      copyAddressLabel: 'Copy',
      address: BullInvoiceViewer(
        payload,
        title: label,
        copyLabel: 'Tap to copy',
        copiedMessage: 'Copied to clipboard',
        style: context.bullType.body.copyWith(decorationThickness: 1.5),
      ),
      onOpenAddress: () => BullInvoiceViewer.showDetail(
        context,
        data: payload,
        title: label,
        copyLabel: 'Tap to copy',
        copiedMessage: 'Copied to clipboard',
      ),
      onCopyAddress: () => copyReceiveFixture(context, payload),
      onEnlarge: () => BullDialog.show<void>(
        context: context,
        fullscreen: true,
        padding: EdgeInsets.zero,
        barrierColor: context.bull.scrim.withValues(alpha: 0.88),
        builder: (context) => ReceiveEnlargedQrView(
          data: payload,
          caption: caption,
          closeLabel: 'Close',
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
      amountLabel: 'Amount',
      amountInput: amountInput,
      advancedSettings: advancedSettings,
      invoice: invoice,
      onEditAmount: onEditAmount,
      onShowFees: onShowFees,
      disclosure: disclosure,
    );
  }
}

void copyReceiveFixture(BuildContext context, String value) {
  Clipboard.setData(ClipboardData(text: value));
  BullSnackBar.show(context, message: 'Copied to clipboard');
}
