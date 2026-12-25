import '../generated/l10n/address_view_localizations.dart'
    show AddressViewLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Text truncated in its middle to fit one line, or shown whole on as many
/// lines as it needs when [wrap]; the caller owns clipboard and explorer
/// operations.
class ReceiveAddressText extends StatelessWidget {
  const ReceiveAddressText(
    this.data, {
    super.key,
    this.style,
    this.color,
    this.textAlign,
    this.wrap = false,
    required this.onOpen,
    required this.onCopy,
  });

  final String data;
  final TextStyle? style;
  final Color? color;
  final TextAlign? textAlign;

  /// Shows [data] whole, wrapped, where every character has to be readable
  /// in place (an address to verify before paying to it).
  final bool wrap;
  final VoidCallback onOpen;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final textColor = color ?? context.bull.secondary;
    final textStyle =
        style ?? context.bullType.body.copyWith(fontWeight: FontWeight.w500);
    final effectiveStyle = textStyle.copyWith(
      color: textColor,
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.dotted,
      decorationColor: textColor.withAlpha(120),
    );
    return Semantics(
      button: true,
      label: data,
      excludeSemantics: true,
      onTap: onOpen,
      onLongPress: onCopy,
      child: GestureDetector(
        excludeFromSemantics: true,
        onTap: onOpen,
        onLongPress: onCopy,
        child: wrap
            ? BullText(data, style: effectiveStyle, textAlign: textAlign)
            : LayoutBuilder(
                builder: (context, constraints) {
                  final truncated = _fitToWidth(
                    data,
                    effectiveStyle,
                    constraints.maxWidth,
                  );
                  final label = BullText(
                    truncated,
                    style: effectiveStyle,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    textAlign: textAlign,
                  );
                  return constraints.minHeight == 0
                      ? label
                      : Align(alignment: Alignment.centerLeft, child: label);
                },
              ),
      ),
    );
  }

  static String _fitToWidth(String data, TextStyle style, double maxWidth) {
    if (data.isEmpty || _measure(data, style) <= maxWidth) return data;
    const separator = '…';
    const minChars = 5;
    if (data.length <= minChars * 2) return data;
    final maxSide = (data.length - 1) ~/ 2;
    for (int n = maxSide; n >= minChars; n--) {
      final truncated =
          '${data.substring(0, n)}$separator${data.substring(data.length - n)}';
      if (_measure(truncated, style) <= maxWidth) return truncated;
    }
    return '${data.substring(0, minChars)}$separator${data.substring(data.length - minChars)}';
  }

  static double _measure(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

typedef ReceiveAddressDetailCopy = ({
  String title,
  String addressTab,
  String paymentUriTab,
  String copy,
  String copyLink,
  String viewInExplorer,
});

class ReceiveAddressDetailDialog extends StatefulWidget {
  static String copiedMessage(BuildContext context) =>
      AddressViewLocalizations.of(context).copiedToClipboard;

  static ReceiveAddressDetailCopy localizedCopy(BuildContext context) {
    final copy = AddressViewLocalizations.of(context);
    return (
      title: copy.addressViewerTitle,
      addressTab: copy.viewerAddressTab,
      paymentUriTab: copy.viewerPaymentUriTab,
      copy: copy.viewerTapToCopy,
      copyLink: copy.viewerCopyLink,
      viewInExplorer: copy.viewerViewInExplorer,
    );
  }

  static Future<void> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) => BullDialog.show<void>(
    context: context,
    padding: EdgeInsets.zero,
    builder: builder,
  );

  const ReceiveAddressDetailDialog({
    super.key,
    required this.data,
    required this.clipboardText,
    required this.copy,
    required this.getExplorerUrl,
    required this.onCopy,
    required this.onCopyLink,
    required this.onOpenLink,
  });

  final String data;
  final String clipboardText;
  final ReceiveAddressDetailCopy copy;
  final Future<String?> Function() getExplorerUrl;
  final ValueChanged<String> onCopy;
  final ValueChanged<String> onCopyLink;
  final ValueChanged<String> onOpenLink;

  @override
  State<ReceiveAddressDetailDialog> createState() =>
      _ReceiveAddressDetailDialogState();
}

class _ReceiveAddressDetailDialogState
    extends State<ReceiveAddressDetailDialog> {
  late final Future<String?> _explorerUrl;
  late bool _showUri;
  late final bool _hasBip21;

  @override
  void initState() {
    super.initState();
    _explorerUrl = widget.getExplorerUrl();
    _hasBip21 = widget.clipboardText != widget.data;
    _showUri = _hasBip21;
  }

  String get _activeText => _showUri ? widget.clipboardText : widget.data;

  @override
  Widget build(BuildContext context) {
    final copy = widget.copy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_hasBip21)
            BullSegmented(
              items: {copy.addressTab, copy.paymentUriTab},
              initialValue: _showUri ? copy.paymentUriTab : copy.addressTab,
              onSelected: (selected) =>
                  setState(() => _showUri = selected == copy.paymentUriTab),
            )
          else
            BullText(
              copy.title,
              style: context.bullType.label,
              color: context.bull.onSurface,
            ),
          const Gap(16),
          _buildBody(context),
          const Gap(24),
          BullViewerActionButton(
            icon: Icons.copy,
            label: copy.copy,
            onTap: () => widget.onCopy(_activeText),
          ),
          FutureBuilder<String?>(
            future: _explorerUrl,
            builder: (context, snapshot) => _showUri || snapshot.data == null
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      const Gap(16),
                      BullViewerActionButton(
                        icon: Icons.link,
                        label: copy.copyLink,
                        onTap: () async {
                          final callback = widget.onCopyLink;
                          final url = await _explorerUrl;
                          if (url != null) callback(url);
                        },
                      ),
                      const Gap(16),
                      BullViewerActionButton(
                        icon: Icons.open_in_new,
                        label: copy.viewInExplorer,
                        onTap: () async {
                          final callback = widget.onOpenLink;
                          final url = await _explorerUrl;
                          if (url != null) callback(url);
                        },
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_showUri) {
      final uri = _activeText;
      final address = widget.data;
      final addressIdx = uri.indexOf(address);
      final baseStyle = context.bullType.body
          .copyWith(fontWeight: FontWeight.w500)
          .copyWith(color: context.bull.secondary, letterSpacing: 1.2);
      if (addressIdx == -1) {
        return SelectableText.rich(
          TextSpan(text: uri, style: baseStyle),
          textAlign: TextAlign.center,
        );
      }
      return SelectableText.rich(
        TextSpan(
          style: baseStyle,
          children: [
            if (addressIdx > 0) TextSpan(text: uri.substring(0, addressIdx)),
            TextSpan(
              text: address,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (addressIdx + address.length < uri.length)
              TextSpan(text: uri.substring(addressIdx + address.length)),
          ],
        ),
        textAlign: TextAlign.center,
      );
    }
    final text = _activeText;
    const groupSize = 4;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (int i = 0; i < text.length; i += groupSize)
          Text(
            text.substring(i, (i + groupSize).clamp(0, text.length)),
            style: context.bullType.body.copyWith(
              color: (i ~/ groupSize).isOdd
                  ? context.bull.textMuted
                  : context.bull.secondary,
              fontWeight: FontWeight.w700,
              fontFeatures: [const FontFeature.tabularFigures()],
              letterSpacing: 1.2,
            ),
          ),
      ],
    );
  }
}
