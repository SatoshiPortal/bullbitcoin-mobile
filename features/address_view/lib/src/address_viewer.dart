import 'package:address_view_pages/address_view_pages.dart'
    show AddressViewLocalizations, ReceiveAddressText;
import 'package:bull_ui/bull_ui.dart'
    show BullIdentifierSheet, copyWithFeedback;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart' as primitives show Network;
import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;
import 'package:satoshifier/satoshifier.dart';

import 'address_identifier_sheet.dart';

/// Displays a blockchain address; resolves explorer and clipboard actions.
class AddressViewer extends StatelessWidget {
  const AddressViewer(
    this.data, {
    super.key,
    this.style,
    this.color,
    this.clipboardText,
    this.textAlign,
    this.wrap = false,
  });

  final String data;
  final TextStyle? style;
  final Color? color;
  final String? clipboardText;
  final TextAlign? textAlign;

  /// Shows the address whole, wrapped, instead of shortened to one line.
  final bool wrap;

  @override
  Widget build(BuildContext context) => ReceiveAddressText(
    data,
    style: style,
    color: color,
    textAlign: textAlign,
    wrap: wrap,
    onOpen: () => showDetail(context, data: data, clipboardText: clipboardText),
    onCopy: () => copyWithFeedback(
      context,
      clipboardText ?? data,
      AddressViewLocalizations.of(context).copiedToClipboard,
    ),
  );

  /// The address and network an explorer can open, or null for anything else.
  static Future<(String, primitives.Network)?> _onChain(String data) async {
    final parsed = await Satoshifier.tryParse(data);
    final (address, network) = switch (parsed) {
      BitcoinAddress(:final address, :final network) ||
      LiquidAddress(:final address, :final network) ||
      Bip21(:final address, :final network) => (address, network),
      _ => (null, null),
    };
    final primitives.Network? concrete = switch (network) {
      Network.bitcoinMainnet => BitcoinNetwork.mainnet,
      Network.bitcoinTestnet => BitcoinNetwork.testnet,
      Network.bitcoinSignet => BitcoinNetwork.signet,
      Network.bitcoinRegtest => BitcoinNetwork.regtest,
      Network.liquidMainnet => LiquidNetwork.mainnet,
      Network.liquidTestnet => LiquidNetwork.testnet,
      Network.liquidRegtest => LiquidNetwork.regtest,
      null => null,
    };
    return address == null || concrete == null ? null : (address, concrete);
  }

  static bool _opening = false;

  /// Opens the full value and its actions from any tappable address region.
  ///
  /// The sheet shows and copies [clipboardText] when given, so what is read is what is copied; the explorer always opens the address in [data].
  static Future<void> showDetail(
    BuildContext context, {
    required String data,
    String? clipboardText,
  }) async {
    // Parsing is asynchronous: a second tap in that gap must not stack a second sheet.
    if (_opening) return;
    _opening = true;
    final (String, primitives.Network)? onChain;
    try {
      onChain = await _onChain(data);
    } finally {
      _opening = false;
    }
    if (!context.mounted) return;
    final loc = AddressViewLocalizations.of(context);
    final value = clipboardText ?? data;
    final onExplorer = onChain == null
        ? null
        : AddressIdentifierSheet.explorerAction(
            context,
            address: onChain.$1,
            network: onChain.$2,
            // Read now: this widget may be gone when the sheet's button is tapped.
            links: context.read<MempoolLinks>(),
            failureMessage: loc.oopsSomethingWentWrong,
          );
    return BullIdentifierSheet.show(
      context,
      title: loc.addressViewerTitle,
      value: value,
      copyLabel: loc.copyDialogButton,
      copiedMessage: loc.copiedToClipboard,
      shareLabel: loc.detailsShare,
      onShare: AddressIdentifierSheet.shareAction(
        context,
        address: value,
        failureMessage: loc.oopsSomethingWentWrong,
      ),
      explorerLabel: onExplorer == null ? null : loc.viewerViewInExplorer,
      onExplorer: onExplorer,
    );
  }
}
