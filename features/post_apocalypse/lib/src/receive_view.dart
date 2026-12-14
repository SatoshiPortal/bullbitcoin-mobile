import 'dart:async';

import 'package:address_view/address_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import '../generated/l10n/post_apocalypse_localizations.dart';
import 'domain/post_apocalypse_failure.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_default_receive.dart';
import 'post_apocalypse_l10n.dart';

/// Receive screen for the Post-Apocalypse wallet, built from the kit receive pages.
class PostApocalypseReceiveView extends StatefulWidget {
  const PostApocalypseReceiveView({
    super.key,
    required this.facade,
    required this.defaultReceive,
    this.homePath,
    this.onOtherReceive,
  });

  final PostApocalypse facade;
  final PostApocalypseDefaultReceive defaultReceive;
  final String? homePath;
  final VoidCallback? onOtherReceive;

  @override
  State<PostApocalypseReceiveView> createState() =>
      _PostApocalypseReceiveViewState();
}

class _PostApocalypseReceiveViewState extends State<PostApocalypseReceiveView> {
  final _amountFocus = FocusNode();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final _updates = ValueNotifier<int>(0);
  Timer? _amountTimer;
  String? _address;
  PostApocalypseFailure? _error;
  bool _loadingAddress = false;
  bool _amountValid = true;
  BigInt? _draftSats;
  BigInt? _confirmedSats;
  String _note = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadAddress());
  }

  @override
  void dispose() {
    _amountTimer?.cancel();
    _amountController.dispose();
    _amountFocus.dispose();
    _noteController.dispose();
    _updates.dispose();
    super.dispose();
  }

  void _notify(VoidCallback fn) {
    setState(fn);
    _updates.value++;
  }

  Future<void> _loadAddress({bool reset = false}) async {
    if (_loadingAddress) return;
    if (reset) _notify(() => _address = _error = null);
    _loadingAddress = true;
    final result = await widget.facade.wallet();
    if (!mounted) return;
    switch (result) {
      case Err(:final failure):
        _notify(() {
          _loadingAddress = false;
          _error = failure;
        });
      case Ok(:final value):
        try {
          final addr = await value.nextAddress();
          if (!mounted) return;
          _notify(() {
            _loadingAddress = false;
            _address = addr;
            _error = null;
          });
        } on Exception {
          if (!mounted) return;
          _notify(() {
            _loadingAddress = false;
            _error = const PostApocalypseStorageFailure();
          });
        }
    }
  }

  void _onAmountChanged(BullAmountInputValue entry) {
    if (!entry.isEdit) {
      if (_amountValid != entry.isValid) {
        _notify(() => _amountValid = entry.isValid);
      }
      return;
    }
    final sats = entry.sats;
    _amountTimer?.cancel();
    _notify(() {
      _amountValid = entry.isValid;
      _draftSats = sats != null && sats > BigInt.zero ? sats : null;
    });
    if (entry.isValid) {
      _amountTimer = Timer(const Duration(milliseconds: 300), () {
        if (mounted) _notify(() => _confirmedSats = _draftSats);
      });
    }
  }

  String _requestFor(BigInt? sats) {
    final addr = _address;
    if (addr == null || addr.isEmpty) return '';
    if (sats == null && _note.isEmpty) return addr;
    return Uri(
      scheme: 'bitcoin',
      path: addr,
      queryParameters: {
        if (sats != null && sats > BigInt.zero)
          'amount': Sats(sats).toBitcoinText(BitcoinUnit.btc),
        if (_note.isNotEmpty) 'message': _note,
      },
    ).toString();
  }

  bool get _canEnlarge => _address != null && _amountValid;
  String get _displayQrData => !_canEnlarge || _draftSats != _confirmedSats
      ? ''
      : _requestFor(_confirmedSats);
  String get _clipboardData => _amountValid ? _requestFor(_draftSats) : '';

  Future<void> _showEnlargedQr(
    BuildContext context,
    PostApocalypseLocalizations l,
  ) => BullDialog.show<void>(
    context: context,
    fullscreen: true,
    padding: EdgeInsets.zero,
    barrierColor: context.bull.scrim.withValues(alpha: 0.88),
    builder: (dialogContext) => ValueListenableBuilder<int>(
      valueListenable: _updates,
      builder: (_, _, _) => ReceiveEnlargedQrPage(
        data: _displayQrData,
        caption:
            '${l.walletTitle} · ${StringFormatting.truncateMiddle(_address ?? '')}',
        closeLabel: l.closeButton,
        onClose: () => Navigator.of(dialogContext).pop(),
      ),
    ),
  );

  Future<void> _openAdvancedSettings(
    BuildContext context,
    PostApocalypseLocalizations l,
  ) => BullBottomSheet.show<void>(
    context: context,
    avoidKeyboard: true,
    child: Builder(
      builder: (sheetCtx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(
              title: l.advancedSettings,
              onAction: () => Navigator.of(sheetCtx).pop(),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  const BullIcon(BullIcons.chatBubbleOutline),
                  const Gap(16),
                  Text(
                    l.recipientMessage,
                    style: sheetCtx.bullType.body.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            BullInputText(
              controller: _noteController,
              value: _noteController.text,
              onChanged: (value) {
                final trimmed = value.trim();
                if (_note != trimmed) _notify(() => _note = trimmed);
              },
              maxLines: 1,
              hint: l.recipientMessageHint,
            ),
            const Gap(12),
            ValueListenableBuilder<int>(
              valueListenable: _updates,
              builder: (itemCtx, _, _) => BullSettingsEntryItem(
                icon: BullIcons.sync,
                contentPadding: EdgeInsets.zero,
                title: l.newAddress,
                trailing: const SizedBox.shrink(),
                subtitle: StringFormatting.truncateMiddle(_address ?? ''),
                onTap: () {
                  unawaited(_loadAddress(reset: true));
                  BullSnackBar.show(itemCtx, message: l.newAddress);
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.paLoc;
    final addr = _address ?? '';
    final clipboard = _clipboardData;
    final error = _error;
    final addressStyle = context.bullType.body.copyWith(
      decorationThickness: 1.5,
    );

    return ReceiveScaffoldPage(
      title: l.receiveTitle,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else if (widget.homePath case final home?) {
          context.go(home);
        }
      },
      loading: false,
      networkSelection: const SizedBox.shrink(),
      child: ReceiveQrPage(
        isLightning: false,
        qrPayload: _displayQrData,
        enlargeLabel: l.enlargeQr,
        onEnlarge: _canEnlarge ? () => _showEnlargedQr(context, l) : null,
        addressLabel: l.addressLabel,
        addressText: addr,
        copyAddressLabel: l.copyButton,
        address: IgnorePointer(
          ignoring: !_amountValid,
          child: AddressViewer(
            addr,
            clipboardText: clipboard,
            style: addressStyle,
          ),
        ),
        onOpenAddress: () {
          if (_amountValid && addr.isNotEmpty) {
            unawaited(
              AddressViewer.showDetail(
                context,
                data: addr,
                clipboardText: clipboard,
              ),
            );
          }
        },
        onCopyAddress: () {
          if (_amountValid && clipboard.isNotEmpty) {
            unawaited(Clipboard.setData(ClipboardData(text: clipboard)));
            BullSnackBar.show(context, message: l.copiedMessage);
          }
        },
        amountLabel: l.amountLabel,
        amountInput: BullAmountInput(
          canonicalUnit: BitcoinUnit.sats,
          framed: true,
          emptyEquivalent: l.optionalLabel,
          amountController: _amountController,
          focusNode: _amountFocus,
          onEntryChanged: _onAmountChanged,
        ),
        advancedSettings: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullSettingsEntryTile(
              label: l.advancedSettings,
              summary: _note.isEmpty ? null : l.messageLabel,
              onPressed: () => _openAdvancedSettings(context, l),
            ),
            if (widget.onOtherReceive case final onOther?)
              ValueListenableBuilder<bool>(
                valueListenable: widget.defaultReceive.enabled,
                builder: (_, isDefault, _) => isDefault
                    ? BullSettingsEntryTile(
                        label: l.otherWaysToReceive,
                        onPressed: onOther,
                      )
                    : const SizedBox.shrink(),
              ),
          ],
        ),
        addressFailure: error != null ? context.errText(error) : null,
        retryLabel: l.retryButton,
        onRetry: () => unawaited(_loadAddress(reset: true)),
      ),
    );
  }
}
