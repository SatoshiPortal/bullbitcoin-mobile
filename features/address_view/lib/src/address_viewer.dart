import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:address_view_pages/address_view_pages.dart'
    show ReceiveAddressDetailDialog, ReceiveAddressText;
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart' as primitives show Network;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, NetworkCapabilities, NetworkCapability;
import 'package:satoshifier/satoshifier.dart';
import 'package:url_launcher/url_launcher.dart';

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
    onCopy: () {
      Clipboard.setData(ClipboardData(text: clipboardText ?? data));
      BullSnackBar.show(
        context,
        message: ReceiveAddressDetailDialog.copiedMessage(context),
      );
    },
  );

  static Future<String?> _getExplorerUrlFor(
    String data,
    MempoolLinks links,
  ) async {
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
    if (address == null ||
        concrete == null ||
        !NetworkCapabilities.supports(
          concrete,
          NetworkCapability.publicExplorer,
        )) {
      return null;
    }
    final link = await links.address(address, network: concrete);
    return link.fold((uri) => uri.toString(), (_) => null);
  }

  /// Opens the detail dialog from any tappable address region.
  static Future<void> showDetail(
    BuildContext context, {
    required String data,
    String? clipboardText,
  }) {
    final links = context.read<MempoolLinks>();
    final copy = ReceiveAddressDetailDialog.localizedCopy(context);
    final copiedMessage = ReceiveAddressDetailDialog.copiedMessage(context);
    return ReceiveAddressDetailDialog.show(
      context,
      builder: (dialogContext) {
        void copyAndClose(String text, {bool checkMounted = false}) {
          Clipboard.setData(ClipboardData(text: text));
          if (checkMounted && !dialogContext.mounted) return;
          Navigator.of(dialogContext).pop();
          BullSnackBar.show(dialogContext, message: copiedMessage);
        }

        return ReceiveAddressDetailDialog(
          data: data,
          clipboardText: clipboardText ?? data,
          copy: copy,
          getExplorerUrl: () => _getExplorerUrlFor(data, links),
          onCopy: copyAndClose,
          onCopyLink: (url) => copyAndClose(url, checkMounted: true),
          onOpenLink: (url) async {
            if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            await launchUrl(
              Uri.parse(url),
              mode: LaunchMode.externalApplication,
            );
          },
        );
      },
    );
  }
}
