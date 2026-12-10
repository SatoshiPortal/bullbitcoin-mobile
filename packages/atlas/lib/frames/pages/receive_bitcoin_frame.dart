import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

class ReceiveBitcoinFrame extends StatefulWidget {
  const ReceiveBitcoinFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<ReceiveBitcoinFrame> createState() => _ReceiveBitcoinFrameState();
}

class _ReceiveBitcoinFrameState extends State<ReceiveBitcoinFrame> {
  static const _address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
  final _amount = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) {
      void openAddress() => BullInvoiceViewer.showDetail(
        context,
        data: _address,
        title: 'Address',
        copyLabel: 'Tap to copy',
        copiedMessage: 'Copied to clipboard',
      );

      return ReceiveScaffoldView(
        title: 'Receive',
        onBack: () => context.go('/wallet'),
        loading: false,
        networkSelection: ReceiveNetworkView(
          labels: const {'Bitcoin', 'Lightning'},
          selectedLabel: 'Bitcoin',
          onSelected: (label) {
            if (label == 'Lightning') context.go('/receive/lightning');
          },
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
          onOpenAddress: openAddress,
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
      );
    },
  );
}
