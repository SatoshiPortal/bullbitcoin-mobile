import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';

Widget bitcoinReceive(BuildContext context) => const _BitcoinReceiveStory();

class _BitcoinReceiveStory extends StatefulWidget {
  const _BitcoinReceiveStory();

  @override
  State<_BitcoinReceiveStory> createState() => _BitcoinReceiveStoryState();
}

class _BitcoinReceiveStoryState extends State<_BitcoinReceiveStory> {
  static const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 390, maxHeight: 844),
      child: ReceiveScaffoldView(
        title: 'Receive',
        onBack: () {},
        loading: false,
        networkSelection: ReceiveNetworkView(
          labels: const {'Bitcoin', 'Lightning'},
          selectedLabel: 'Bitcoin',
          onSelected: (_) {},
        ),
        child: ReceiveQrView(
          isLightning: false,
          qrPayload: _address,
          enlargeLabel: 'Enlarge the QR code',
          addressLabel: 'Address',
          addressText: _address,
          copyAddressLabel: 'Copy',
          address: BullInvoiceViewer(
            _address,
            title: 'Address',
            copyLabel: 'Tap to copy',
            copiedMessage: 'Copied to clipboard',
            style: context.bullType.body.copyWith(decorationThickness: 1.5),
          ),
          onOpenAddress: () => BullInvoiceViewer.showDetail(
            context,
            data: _address,
            title: 'Address',
            copyLabel: 'Tap to copy',
            copiedMessage: 'Copied to clipboard',
          ),
          onCopyAddress: () {
            Clipboard.setData(const ClipboardData(text: _address));
            BullSnackBar.show(context, message: 'Copied to clipboard');
          },
          onEnlarge: () => BullDialog.show<void>(
            context: context,
            fullscreen: true,
            padding: EdgeInsets.zero,
            barrierColor: context.bull.scrim.withValues(alpha: 0.88),
            builder: (context) => ReceiveEnlargedQrView(
              data: _address,
              caption: 'Bitcoin wallet · bc1qar0s…mdq',
              closeLabel: 'Close',
              onClose: () => Navigator.of(context).pop(),
            ),
          ),
          amountLabel: 'Amount',
          amountInput: BullAmountInput(
            canonicalUnit: .sats,
            amountController: _amount,
            emptyEquivalent: 'Optional',
            framed: true,
          ),
          advancedSettings: const BullSettingsEntryTile(
            label: 'Advanced settings',
            summary: 'Bitcoin wallet',
            onPressed: null,
          ),
        ),
      ),
    ),
  );
}
