import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveNetworkMethod,
        ReceiveNetworkPage,
        ReceiveQrPage,
        ReceiveScaffoldPage,
        showReceiveCopiedMessage;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';

Widget bitcoinReceive(BuildContext context) => const _BitcoinReceiveStory();

Widget receiveFieldGroup(BuildContext context) => Center(
  child: SizedBox(
    width: 350,
    child: BullFieldGroup(
      rows: [
        BullAmountRequestField(
          sats: null,
          addLabel: 'Add an amount',
          editLabel: 'Edit amount',
          optionalLabel: 'Optional',
          onTap: () {},
        ),
        BullInputText(
          label: 'Private label',
          hint: 'Optional',
          value: '',
          maxLines: 1,
          onChanged: (_) {},
        ),
      ],
    ),
  ),
);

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
      child: ReceiveScaffoldPage(
        onBack: () {},
        loading: false,
        networkSelection: ReceiveNetworkPage(
          methods: const {
            ReceiveNetworkMethod.bitcoin,
            ReceiveNetworkMethod.lightning,
          },
          selected: ReceiveNetworkMethod.bitcoin,
          onSelected: (_) {},
        ),
        child: ReceiveQrPage(
          isLightning: false,
          qrPayload: _address,
          addressText: _address,
          onOpenAddress: () => BullInvoiceViewer.showDetail(
            context,
            data: _address,
            title: 'Address',
            copyLabel: 'Tap to copy',
            copiedMessage: 'Copied to clipboard',
          ),
          onCopyAddress: () {
            Clipboard.setData(const ClipboardData(text: _address));
            showReceiveCopiedMessage(context);
          },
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
