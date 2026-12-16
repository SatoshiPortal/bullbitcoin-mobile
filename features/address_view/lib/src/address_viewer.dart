import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:primitives/primitives.dart' as primitives show Network;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, NetworkCapabilities, NetworkCapability;
import 'package:satoshifier/satoshifier.dart';
import 'package:url_launcher/url_launcher.dart';

import 'presentation/address_view_l10n.dart';

/// Displays a blockchain address; resolves explorer and clipboard actions.
class AddressViewer extends StatelessWidget {
  const AddressViewer(
    this.data, {
    super.key,
    this.style,
    this.color,
    this.clipboardText,
    this.textAlign,
  });

  final String data;
  final TextStyle? style;
  final Color? color;
  final String? clipboardText;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => ReceiveAddressText(
    data,
    style: style,
    color: color,
    textAlign: textAlign,
    onOpen: () => showDetail(context, data: data, clipboardText: clipboardText),
    onCopy: () {
      Clipboard.setData(ClipboardData(text: clipboardText ?? data));
      BullSnackBar.show(context, message: context.loc.copiedToClipboard);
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
    return ReceiveAddressDetailDialog.show(
      context,
      builder: (dialogContext) {
        final loc = dialogContext.loc;
        void copyAndClose(String text, {bool checkMounted = false}) {
          Clipboard.setData(ClipboardData(text: text));
          if (checkMounted && !dialogContext.mounted) return;
          Navigator.of(dialogContext).pop();
          BullSnackBar.show(
            dialogContext,
            message: dialogContext.loc.copiedToClipboard,
          );
        }

        return ReceiveAddressDetailDialog(
          data: data,
          clipboardText: clipboardText ?? data,
          copy: (
            title: loc.addressViewerTitle,
            addressTab: loc.viewerAddressTab,
            paymentUriTab: loc.viewerPaymentUriTab,
            copy: loc.viewerTapToCopy,
            copyLink: loc.viewerCopyLink,
            viewInExplorer: loc.viewerViewInExplorer,
          ),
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
