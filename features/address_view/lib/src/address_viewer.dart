import 'package:address_view_pages/address_view_pages.dart'
    show AddressViewLocalizations, lookupAddressViewLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show BullTypographyX, BullValueAction, BullValueLink, BullValueSheet;
import 'package:material_ui/material_ui.dart';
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
    this.clipboardText,
    this.textAlign,
    this.wrap = false,
  });

  final String data;
  final TextStyle? style;
  final String? clipboardText;
  final TextAlign? textAlign;

  /// Shows the address whole, wrapped, instead of shortened to one line.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final loc = _localizations(context);
    final value = clipboardText ?? data;
    return BullValueLink(
      value: value,
      displayValue: data,
      semanticsLabel: loc.addressViewerTitle,
      copyLabel: loc.copyDialogButton,
      copiedMessage: loc.copiedToClipboard,
      textStyle:
          style ?? context.bullType.body.copyWith(fontWeight: FontWeight.w500),
      textAlign: textAlign ?? TextAlign.start,
      wrap: wrap,
      loadActions: () => resolveActions(context, data: data, value: value),
    );
  }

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

  /// Share and explorer actions for a recognised address shown by the kit.
  /// The caller knows whether the destination is on-chain; the explorer
  /// resolves its precise network only when invoked.
  static List<BullValueAction> valueActions(
    BuildContext context, {
    required String address,
    required String value,
    required bool onChain,
  }) {
    final loc = _localizations(context);
    return [
      BullValueAction(
        label: loc.detailsShare,
        onPressed: AddressIdentifierSheet.shareAction(
          context,
          address: value,
          failureMessage: loc.oopsSomethingWentWrong,
        ),
      ),
      if (onChain)
        BullValueAction(
          label: loc.viewerViewInExplorer,
          onPressed: () async {
            final parsed = await _onChain(address);
            if (!context.mounted || parsed == null) return;
            AddressIdentifierSheet.explorerAction(
              context,
              address: parsed.$1,
              network: parsed.$2,
              failureMessage: loc.oopsSomethingWentWrong,
            )?.call();
          },
        ),
    ];
  }

  /// Opens the full value and its actions from any tappable address region.
  ///
  /// The sheet shows and copies [clipboardText] when given, so what is read is what is copied; the explorer always opens the address in [data].
  static Future<void> showDetail(
    BuildContext context, {
    required String data,
    String? clipboardText,
  }) async {
    final value = clipboardText ?? data;
    final actions = await resolveActions(context, data: data, value: value);
    if (!context.mounted) return;
    final loc = _localizations(context);
    await BullValueSheet.show(
      context,
      title: loc.addressViewerTitle,
      value: value,
      copyLabel: loc.copyDialogButton,
      copiedMessage: loc.copiedToClipboard,
      actions: actions,
    );
  }

  /// Resolves the available sheet actions for the displayed address.
  static Future<List<BullValueAction>> resolveActions(
    BuildContext context, {
    required String data,
    required String value,
  }) async {
    final onChain = await _onChain(data);
    if (!context.mounted) return const [];
    final loc = _localizations(context);
    final onExplorer = onChain == null
        ? null
        : AddressIdentifierSheet.explorerAction(
            context,
            address: onChain.$1,
            network: onChain.$2,
            failureMessage: loc.oopsSomethingWentWrong,
          );
    return [
      if (onExplorer != null)
        BullValueAction(label: loc.viewerViewInExplorer, onPressed: onExplorer),
      BullValueAction(
        label: loc.detailsShare,
        onPressed: AddressIdentifierSheet.shareAction(
          context,
          address: value,
          failureMessage: loc.oopsSomethingWentWrong,
        ),
      ),
    ];
  }

  static AddressViewLocalizations _localizations(BuildContext context) {
    final inherited = Localizations.of<AddressViewLocalizations>(
      context,
      AddressViewLocalizations,
    );
    if (inherited != null) return inherited;
    final locale = Localizations.localeOf(context);
    return lookupAddressViewLocalizations(
      AddressViewLocalizations.delegate.isSupported(locale)
          ? locale
          : const Locale('en'),
    );
  }
}
