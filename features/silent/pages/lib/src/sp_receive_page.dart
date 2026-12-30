import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Silent Payments receive (prototypes `sp-receive` and `sp-taproot`): the
/// reusable address, or a fresh Taproot address made on demand.
class SpReceivePage extends StatefulWidget {
  final String reusableAddress;
  final String taprootAddress;
  final bool isAutoScanEnabled;
  final bool isLoading;
  final VoidCallback? onGenerate;
  final ValueChanged<String>? onShare;
  final VoidCallback? onClose;

  const SpReceivePage({
    super.key,
    required this.reusableAddress,
    required this.taprootAddress,
    required this.isAutoScanEnabled,
    required this.isLoading,
    required this.onGenerate,
    this.onShare,
    this.onClose,
  });

  @override
  State<SpReceivePage> createState() => _SpReceivePageState();
}

class _SpReceivePageState extends State<SpReceivePage> {
  bool _taproot = false;

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    final reusableTab = loc.silentAddressTypeSilentPayment;
    final taprootTab = loc.silentReceiveTabTaproot;
    final address = _taproot ? widget.taprootAddress : widget.reusableAddress;
    return BullPageShell(
      title: loc.silentReceive,
      onAction: widget.onClose ?? () => Navigator.maybePop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullTabs(
            items: [reusableTab, taprootTab],
            selected: _taproot ? taprootTab : reusableTab,
            onSelected: (tab) => setState(() => _taproot = tab == taprootTab),
          ),
          if (_taproot)
            _taprootBody(context, loc)
          else
            _reusableBody(context, loc),
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: _footer(loc, address),
    );
  }

  Widget _reusableBody(BuildContext context, SilentLocalizations loc) {
    if (widget.isLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: BullSpacing.xl),
        child: Center(child: BullShimmerBox(width: 236, height: 236)),
      );
    }
    if (widget.reusableAddress.isEmpty) {
      return _note(context, loc.silentReceiveReusableUnavailable);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _address(context, loc, widget.reusableAddress),
        const Gap(BullSpacing.xs),
        _note(context, loc.silentReceiveReusableInfo, top: 0),
        const Gap(BullSpacing.xxs),
        Center(
          child: Text(
            widget.isAutoScanEnabled
                ? loc.silentScanAutoScanOn
                : loc.silentReceiveManualScanRequired,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _taprootBody(BuildContext context, SilentLocalizations loc) {
    if (widget.taprootAddress.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.xl),
          Semantics(
            header: true,
            child: Text(
              loc.silentReceiveTaprootHeadline,
              style: context.bullType.pageTitle.copyWith(
                color: context.bull.text,
              ),
            ),
          ),
          const Gap(BullSpacing.xs),
          Text(
            loc.silentReceiveTaprootInfo,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _address(context, loc, widget.taprootAddress),
        const Gap(BullSpacing.xs),
        _note(context, loc.silentReceiveTaprootInfo, top: 0),
      ],
    );
  }

  Widget? _footer(SilentLocalizations loc, String address) {
    if (address.isEmpty) {
      // Only Taproot has an action without an address: make the first one.
      return _taproot
          ? BullButton.ink(
              label: loc.silentReceiveGenerateAddress,
              uppercase: true,
              onPressed: widget.onGenerate,
            )
          : null;
    }
    final generate = _taproot
        ? BullButton.secondary(
            label: loc.silentReceiveGenerateNewAddress,
            uppercase: true,
            onPressed: widget.onGenerate,
          )
        : null;
    final share = widget.onShare;
    if (generate == null && share == null) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: BullSpacing.xs,
      children: [
        ?generate,
        if (share != null)
          BullButton.ink(
            label: loc.silentShare,
            iconData: Icons.ios_share,
            iconFirst: true,
            uppercase: true,
            onPressed: () => share(address),
          ),
      ],
    );
  }

  Widget _note(BuildContext context, String text, {double top = 24}) => Padding(
    padding: EdgeInsets.only(top: top),
    child: Text(
      text,
      style: context.bullType.walletDetailNote.copyWith(
        color: context.bull.textMuted,
      ),
      textAlign: TextAlign.center,
    ),
  );

  Widget _address(
    BuildContext context,
    SilentLocalizations loc,
    String address,
  ) {
    const size = 236.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(BullSpacing.xl),
        Center(
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: BullQrCode.cardColor(context),
              borderRadius: BorderRadius.circular(context.bullShapes.card),
              border: Border.all(color: context.bull.outline),
            ),
            // The white card is the quiet zone: the code keeps two modules.
            child: BullQrCode(
              data: address,
              size: size - 2,
              quietZone: 2,
              backgroundColor: BullQrCode.cardColor(context),
              fill: true,
              semanticsLabel: loc.receiveQRCode,
            ),
          ),
        ),
        const Gap(BullSpacing.md),
        // One line under the QR; a tap opens the whole address, a long press copies it.
        BullTextLink(
          oneLine: true,
          textAlign: TextAlign.center,
          text: address,
          copyValue: address,
          copiedMessage: loc.copiedToClipboard,
          onLongPressHint: loc.copyDialogButton,
          onTap: () => BullIdentifierSheet.show(
            context,
            title: _taproot
                ? loc.silentReceiveTabTaproot
                : loc.silentAddressTypeSilentPayment,
            value: address,
            copyLabel: loc.copyDialogButton,
            copiedMessage: loc.copiedToClipboard,
          ),
        ),
      ],
    );
  }
}
