import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef SpReceiveCopy = ({
  String title,
  String reusableTab,
  String taprootTab,
  String reusableStatus,
  String reusableInfo,
  String reusableUnavailable,
  String taprootHeadline,
  String taprootInfo,
  String generate,
  String generateNew,
  String qrLabel,
  String shareLabel,
  String copyLabel,
  String copiedMessage,
});

/// Silent Payments receive (prototypes `sp-receive` and `sp-taproot`): the
/// reusable address, or a fresh Taproot address made on demand.
class SpReceivePage extends StatefulWidget {
  final SpReceiveCopy copy;
  final String reusableAddress;
  final String taprootAddress;
  final bool isLoading;
  final VoidCallback? onGenerate;
  final ValueChanged<String>? onShare;
  final VoidCallback? onClose;

  const SpReceivePage({
    super.key,
    required this.copy,
    required this.reusableAddress,
    required this.taprootAddress,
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
    final copy = widget.copy;
    final address = _taproot ? widget.taprootAddress : widget.reusableAddress;
    return BullPageShell(
      title: copy.title,
      onAction: widget.onClose ?? () => Navigator.maybePop(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullTabs(
            items: [copy.reusableTab, copy.taprootTab],
            selected: _taproot ? copy.taprootTab : copy.reusableTab,
            onSelected: (tab) =>
                setState(() => _taproot = tab == copy.taprootTab),
          ),
          if (_taproot) _taprootBody(context) else _reusableBody(context),
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: _footer(address),
    );
  }

  Widget _reusableBody(BuildContext context) {
    if (widget.isLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: BullSpacing.xl),
        child: Center(child: BullShimmerBox(width: 236, height: 236)),
      );
    }
    if (widget.reusableAddress.isEmpty) {
      return _note(context, widget.copy.reusableUnavailable);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _address(context, widget.reusableAddress),
        const Gap(BullSpacing.xs),
        _note(context, widget.copy.reusableInfo, top: 0),
        const Gap(BullSpacing.xxs),
        Center(
          child: Text(
            widget.copy.reusableStatus,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _taprootBody(BuildContext context) {
    if (widget.taprootAddress.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.xl),
          Semantics(
            header: true,
            child: Text(
              widget.copy.taprootHeadline,
              style: context.bullType.pageTitle.copyWith(
                color: context.bull.text,
              ),
            ),
          ),
          const Gap(BullSpacing.xs),
          Text(
            widget.copy.taprootInfo,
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
        _address(context, widget.taprootAddress),
        const Gap(BullSpacing.xs),
        _note(context, widget.copy.taprootInfo, top: 0),
      ],
    );
  }

  Widget? _footer(String address) {
    final copy = widget.copy;
    if (address.isEmpty) {
      // Only Taproot has an action without an address: make the first one.
      return _taproot
          ? BullButton.ink(
              label: copy.generate,
              uppercase: true,
              onPressed: widget.onGenerate,
            )
          : null;
    }
    final generate = _taproot
        ? BullButton.secondary(
            label: copy.generateNew,
            uppercase: true,
            onPressed: widget.onGenerate,
          )
        : null;
    final share = widget.onShare;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (generate case final button?) ...[button, const Gap(BullSpacing.xs)],
        Row(
          children: [
            if (share != null) ...[
              Expanded(
                child: BullButton.secondary(
                  label: copy.shareLabel,
                  iconData: Icons.ios_share,
                  iconFirst: true,
                  uppercase: true,
                  onPressed: () => share(address),
                ),
              ),
              const Gap(BullSpacing.sm),
            ],
            Expanded(
              child: BullButton.ink(
                label: copy.copyLabel,
                iconData: BullIcons.contentCopy,
                iconFirst: true,
                uppercase: true,
                onPressed: () =>
                    copyWithFeedback(context, address, copy.copiedMessage),
              ),
            ),
          ],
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

  Widget _address(BuildContext context, String address) {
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
              semanticsLabel: widget.copy.qrLabel,
            ),
          ),
        ),
        const Gap(BullSpacing.md),
        BullAddressGrid(address, compact: true),
      ],
    );
  }
}
