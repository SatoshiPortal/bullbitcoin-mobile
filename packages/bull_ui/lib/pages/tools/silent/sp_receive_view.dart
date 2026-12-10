import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef SpReceiveCopy = ({
  String title,
  String reusableTab,
  String taprootTab,
  String reusableStatus,
  String reusableInfo,
  String reusableUnavailable,
  String taprootInfo,
  String taprootEmpty,
  String generate,
  String generateNew,
  String qrLabel,
  String addressTitle,
  String viewLabel,
  String copyLabel,
  String copiedMessage,
});

class SpReceiveView extends StatefulWidget {
  final SpReceiveCopy copy;
  final String reusableAddress;
  final String taprootAddress;
  final bool isLoading;
  final VoidCallback? onGenerate;
  final VoidCallback? onBack;

  const SpReceiveView({
    super.key,
    required this.copy,
    required this.reusableAddress,
    required this.taprootAddress,
    required this.isLoading,
    required this.onGenerate,
    this.onBack,
  });

  @override
  State<SpReceiveView> createState() => _SpReceiveViewState();
}

class _SpReceiveViewState extends State<SpReceiveView> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    return Scaffold(
      appBar: AppBar(
        leading: widget.onBack == null
            ? null
            : BackButton(onPressed: widget.onBack),
        title: Text(
          copy.title,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: BullSegmented(
                items: {copy.reusableTab, copy.taprootTab},
                initialValue: _index == 0 ? copy.reusableTab : copy.taprootTab,
                onSelected: (selected) => setState(
                  () => _index = selected == copy.reusableTab ? 0 : 1,
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _index,
                children: [_reusable(context), _taproot(context)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reusable(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Gap(24),
        if (widget.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: BullShimmerBox(height: 220),
          )
        else if (widget.reusableAddress.isNotEmpty) ...[
          _address(widget.reusableAddress),
          const Gap(16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: BullInfoCard(
              title: widget.copy.reusableStatus,
              description: widget.copy.reusableInfo,
              tagColor: context.bull.tertiary,
              bgColor: context.bull.tertiaryContainer,
            ),
          ),
        ] else
          _note(context, widget.copy.reusableUnavailable),
        const Gap(40),
      ],
    ),
  );

  Widget _taproot(BuildContext context) {
    final hasAddress = widget.taprootAddress.isNotEmpty;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(24),
          if (hasAddress) ...[
            _address(widget.taprootAddress),
            const Gap(16),
            _note(context, widget.copy.taprootInfo, isCaption: true),
          ] else
            _note(context, widget.copy.taprootEmpty),
          const Gap(24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: BullButton.secondary(
              label: hasAddress
                  ? widget.copy.generateNew
                  : widget.copy.generate,
              onPressed: widget.onGenerate,
            ),
          ),
          const Gap(40),
        ],
      ),
    );
  }

  Widget _note(BuildContext context, String text, {bool isCaption = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          text,
          style:
              (isCaption
                      ? context.bullType.label.copyWith(
                          fontWeight: FontWeight.w400,
                        )
                      : context.bullType.body)
                  .copyWith(color: context.bull.textMuted),
          textAlign: TextAlign.center,
        ),
      );

  Widget _address(String address) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 42),
          child: BullQrCode(
            data: address,
            size: 300,
            semanticsLabel: widget.copy.qrLabel,
          ),
        ),
      ),
      const Gap(16),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: BullCopyField.withView(
          text: address,
          viewTitle: widget.copy.addressTitle,
          viewLabel: widget.copy.viewLabel,
          copyLabel: widget.copy.copyLabel,
          copiedMessage: widget.copy.copiedMessage,
        ),
      ),
    ],
  );
}
