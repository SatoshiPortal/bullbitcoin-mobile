import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart'
    show PaymentDestinationContent, ReceiveAddressText;
import 'package:material_ui/material_ui.dart';

/// The chain a swap destination address belongs to.
enum AtlasDestinationChain { bitcoin, liquid }

/// What the destination field shows for the typed address.
enum AtlasDestinationState { empty, recognized, invalid }

/// Stands in for the platform destination field of the app.
///
/// The app's field reads the clipboard, opens the camera scanner and validates
/// through the native payment parser, so the atlas cannot mount it. This shows
/// the same [PaymentDestinationContent] it renders, with the same copy and the
/// same recognized or invalid kind, for a fixed demo address.
class AtlasPaymentDestination extends StatelessWidget {
  final String value;
  final AtlasDestinationChain chain;
  final AtlasDestinationState state;
  final VoidCallback onClear;

  const AtlasPaymentDestination({
    super.key,
    required this.value,
    required this.chain,
    required this.state,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final copy = BullUiLocalizations.of(context);
    final kind = switch (chain) {
      AtlasDestinationChain.bitcoin => copy.exchangeDcaAddressLabelBitcoin,
      AtlasDestinationChain.liquid => copy.exchangeDcaAddressLabelLiquid,
    };
    return PaymentDestinationContent(
      value: value,
      label: null,
      attachTop: true,
      hint: copy.swapExternalAddressHint,
      enabled: true,
      keyboardType: TextInputType.text,
      onChanged: (_) {},
      pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
      scanLabel: copy.silentScan,
      clearLabel: copy.silentClearButton,
      onPaste: () {},
      onScan: () {},
      onClear: onClear,
      validAddress: state == AtlasDestinationState.recognized
          ? ReceiveAddressText(
              value,
              style: context.bullType.body,
              onOpen: () {},
              onCopy: () {},
            )
          : null,
      kind: state == AtlasDestinationState.recognized ? kind : null,
      invalidKind: state == AtlasDestinationState.invalid ? kind : null,
    );
  }
}
