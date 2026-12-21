import 'dart:async';

import 'package:bip85/generated/l10n/bip85_localizations.dart';
import 'package:bip85/src/domain/bip85_failure.dart';
import 'package:bip85/src/presentation/bip85_clipboard.dart';
import 'package:bip85/src/presentation/bip85_failure_l10n.dart';
import 'package:bip85/src/presentation/bip85_l10n.dart';
import 'package:primitives/primitives.dart' show Err, Ok, Result;
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullBadge,
        BullBottomSheet,
        BullConfirmSheet,
        BullDetailsTable,
        BullDetailsTableItem,
        BullIcon,
        BullIcons,
        BullInputText,
        BullScreenPrivacyGate,
        BullSheetCloseAction,
        BullSheetContent,
        BullSizes,
        BullSnackBar,
        BullSpacing,
        BullStackAction,
        BullText,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/bip85.dart';

String bip85ApplicationLabel(
  Bip85Localizations loc,
  Bip85Application application,
) => switch (application) {
  Bip85Application.bip39 => 'BIP39',
  Bip85Application.wif => 'WIF',
  Bip85Application.xprv => 'XPRV',
  Bip85Application.hex => 'HEX',
  Bip85Application.pwdBase64 => 'Base64',
  Bip85Application.pwdBase85 => 'Base85',
  Bip85Application.rsa => 'RSA',
  Bip85Application.dice => loc.bip85TypeDice,
  Bip85Application.backupMoney => loc.bip85TypeBackupMoney,
  Bip85Application.backupData => loc.bip85TypeBackupData,
};

final class Bip85StatusBadge extends StatelessWidget {
  final Bip85Status status;

  const Bip85StatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = context.bip85Loc;
    final (label, background, foreground) = switch (status) {
      Bip85Status.active => (
        loc.bip85StatusActive,
        colors.successContainer,
        colors.success,
      ),
      Bip85Status.inactive => (
        loc.bip85StatusInactive,
        colors.surfaceContainerHighest,
        colors.textMuted,
      ),
      Bip85Status.revoked => (
        loc.bip85StatusRevoked,
        colors.errorContainer,
        colors.error,
      ),
    };
    return BullBadge(
      label: label,
      background: background,
      foreground: foreground,
    );
  }
}

/// Modal detail sheet for a single BIP85 derivation.
///
/// The sheet opens on its own modal route above `Bip85HomeView`, so it wraps
/// its own content in [BullScreenPrivacyGate] and acquires [PrivacyScreen]
/// protection for the lifetime of the route.
final class Bip85DerivationSheet extends StatefulWidget {
  final Bip85Derivation derivation;
  final String entropy;
  final bool Function() canCopy;
  final Future<Result<void, Bip85Failure>> Function(Bip85Derivation, String)?
  onAliasChanged;
  final Future<void> Function(Bip85Derivation)? onDerivationRevoked;
  final Future<void> Function(Bip85Derivation)? onDerivationActivated;
  final Stream<void>? dismissOn;

  const Bip85DerivationSheet({
    super.key,
    required this.derivation,
    required this.entropy,
    required this.canCopy,
    this.onAliasChanged,
    this.onDerivationRevoked,
    this.onDerivationActivated,
    this.dismissOn,
  });

  static Future<void> show({
    required BuildContext context,
    required Bip85Derivation derivation,
    required String entropy,
    required bool Function() canCopy,
    Future<Result<void, Bip85Failure>> Function(Bip85Derivation, String)?
    onAliasChanged,
    Future<void> Function(Bip85Derivation)? onDerivationRevoked,
    Future<void> Function(Bip85Derivation)? onDerivationActivated,
    Stream<void>? dismissOn,
  }) => BullBottomSheet.show<void>(
    context: context,
    avoidKeyboard: true,
    child: Bip85DerivationSheet(
      derivation: derivation,
      entropy: entropy,
      canCopy: canCopy,
      onAliasChanged: onAliasChanged,
      onDerivationRevoked: onDerivationRevoked,
      onDerivationActivated: onDerivationActivated,
      dismissOn: dismissOn,
    ),
  );

  @override
  State<Bip85DerivationSheet> createState() => _Bip85DerivationSheetState();
}

class _Bip85DerivationSheetState extends State<Bip85DerivationSheet>
    with PrivacyScreen {
  late Future<bool> _privacyFuture = enableScreenPrivacy();
  StreamSubscription<bool>? _privacySub;
  StreamSubscription<void>? _dismissSub;
  bool _wasPermitted = false;
  bool _closing = false;

  bool _mayCopy() => widget.canCopy() && screenPrivacyPermitted;

  void _closeSheetRoute() {
    if (!mounted || _closing) return;
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (route == null || !route.isActive) return;
    _closing = true;
    navigator.popUntil((r) => identical(r, route));
    if (navigator.canPop()) navigator.pop();
  }

  @override
  void initState() {
    super.initState();
    unawaited(
      _privacyFuture.then((permitted) {
        if (permitted) _wasPermitted = true;
      }),
    );
    _privacySub = screenPrivacyChanges.listen((permitted) {
      if (permitted) {
        _wasPermitted = true;
      } else if (_wasPermitted) {
        _closeSheetRoute();
      }
    });
    _dismissSub = widget.dismissOn?.listen((_) => _closeSheetRoute());
  }

  @override
  void dispose() {
    unawaited(_privacySub?.cancel());
    unawaited(_dismissSub?.cancel());
    unawaited(disableScreenPrivacy());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.bip85Loc;
    return BullScreenPrivacyGate(
      unavailableMessage: loc.screenPrivacyUnavailable,
      retryLabel: loc.retry,
      protection: _privacyFuture,
      protectionGranted: screenPrivacyPermitted,
      protectionChanges: screenPrivacyChanges,
      onRetry: () => setState(() {
        _privacyFuture = enableScreenPrivacy();
      }),
      unavailableBuilder: (context) => BullSheetContent(
        title: loc.bip85DetailsTitle,
        namesRoute: true,
        body: Padding(
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
          child: BullText(
            loc.screenPrivacyUnavailable,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(
              fontWeight: FontWeight.w500,
              color: context.bull.error,
            ),
          ),
        ),
        footer: BullActionStack(
          primary: BullStackAction(
            label: loc.retry,
            onPressed: () => setState(() {
              _privacyFuture = enableScreenPrivacy();
            }),
          ),
        ),
      ),
      builder: (context) => _Bip85DerivationSheetBody(
        derivation: widget.derivation,
        entropy: widget.entropy,
        canCopy: _mayCopy,
        onAliasChanged: widget.onAliasChanged,
        onDerivationRevoked: widget.onDerivationRevoked,
        onDerivationActivated: widget.onDerivationActivated,
      ),
    );
  }
}

final class _Bip85DerivationSheetBody extends StatefulWidget {
  final Bip85Derivation derivation;
  final String entropy;
  final bool Function() canCopy;
  final Future<Result<void, Bip85Failure>> Function(Bip85Derivation, String)?
  onAliasChanged;
  final Future<void> Function(Bip85Derivation)? onDerivationRevoked;
  final Future<void> Function(Bip85Derivation)? onDerivationActivated;

  const _Bip85DerivationSheetBody({
    required this.derivation,
    required this.entropy,
    required this.canCopy,
    this.onAliasChanged,
    this.onDerivationRevoked,
    this.onDerivationActivated,
  });

  @override
  State<_Bip85DerivationSheetBody> createState() =>
      _Bip85DerivationSheetBodyState();
}

class _Bip85DerivationSheetBodyState extends State<_Bip85DerivationSheetBody> {
  static const _obscuredPlaceholder = '••••••••••••';

  bool _isObscured = true;
  bool _isEditingAlias = false;
  bool _isBusy = false;
  late String _alias;
  late final TextEditingController _aliasController;
  final FocusNode _aliasFocus = FocusNode(debugLabel: 'bip85 alias');

  @override
  void initState() {
    super.initState();
    _alias = widget.derivation.alias?.trim() ?? '';
    _aliasController = TextEditingController(text: _alias);
  }

  @override
  void dispose() {
    _aliasController.dispose();
    _aliasFocus.dispose();
    super.dispose();
  }

  void _startEditingAlias() {
    setState(() {
      _aliasController.text = _alias;
      _isEditingAlias = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _aliasFocus.requestFocus();
    });
  }

  void _cancelEditingAlias() {
    _aliasFocus.unfocus();
    setState(() {
      _aliasController.text = _alias;
      _isEditingAlias = false;
    });
  }

  Future<void> _saveAlias() async {
    final onChanged = widget.onAliasChanged;
    if (onChanged == null || _isBusy) return;
    _aliasFocus.unfocus();
    final nextAlias = _aliasController.text.trim();
    setState(() => _isBusy = true);
    try {
      final result = await onChanged(widget.derivation, nextAlias);
      if (!mounted) return;
      switch (result) {
        case Ok():
          setState(() {
            _alias = nextAlias;
            _isEditingAlias = false;
          });
        case Err(:final failure):
          BullSnackBar.show(context, message: failure.toTranslated(context));
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _copyEntropy(BuildContext context) async {
    final copied = await Bip85Clipboard.copy(
      widget.entropy,
      mayCopy: widget.canCopy,
    );
    // A refused copy must not claim the secret reached the clipboard.
    if (!copied || !context.mounted) return;
    BullSnackBar.show(context, message: context.bip85Loc.copiedToClipboard);
  }

  Future<void> _revokeDerivation() async {
    final onRevoked = widget.onDerivationRevoked;
    if (onRevoked == null || _isBusy) return;
    final loc = context.bip85Loc;
    final confirmed = await BullConfirmSheet.show(
      context: context,
      title: loc.bip85RevokeTitle,
      message: loc.bip85RevokeMessage,
      cancelLabel: loc.bip85CancelButton,
      confirmLabel: loc.bip85RevokeButton,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isBusy = true);
    try {
      await onRevoked(widget.derivation);
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _activateDerivation() async {
    final onActivated = widget.onDerivationActivated;
    if (onActivated == null || _isBusy) return;
    setState(() => _isBusy = true);
    try {
      await onActivated(widget.derivation);
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _close() {
    _aliasFocus.unfocus();
    Navigator.of(context).pop();
  }

  Widget? _buildFooter(BuildContext context) {
    final loc = context.bip85Loc;
    final isRevoked = widget.derivation.status == Bip85Status.revoked;
    if (_isEditingAlias) {
      return BullActionStack(
        primary: BullStackAction(
          label: loc.bip85SaveAliasTooltip,
          icon: BullIcons.check,
          onPressed: _isBusy ? null : () => unawaited(_saveAlias()),
        ),
        secondary: [
          BullStackAction(
            label: loc.bip85CancelButton,
            onPressed: _isBusy ? null : _cancelEditingAlias,
          ),
        ],
      );
    }
    if (isRevoked) {
      if (widget.onDerivationActivated == null) return null;
      return BullActionStack(
        primary: BullStackAction(
          label: loc.bip85ActivateButton,
          icon: BullIcons.sync,
          onPressed: _isBusy ? null : () => unawaited(_activateDerivation()),
        ),
      );
    }
    final allowCopy = widget.canCopy();
    return BullActionStack(
      primary: BullStackAction(
        label: loc.bip85CopySemanticLabel,
        icon: BullIcons.contentCopy,
        onPressed: allowCopy && !_isBusy
            ? () => unawaited(_copyEntropy(context))
            : null,
      ),
      secondary: [
        if (widget.onDerivationRevoked != null)
          BullStackAction(
            label: loc.bip85RevokeButton,
            icon: BullIcons.removeCircleOutline,
            onPressed: _isBusy ? null : () => unawaited(_revokeDerivation()),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.bip85Loc;
    final colors = context.bull;
    final typography = context.bullType;
    final isRevoked = widget.derivation.status == Bip85Status.revoked;
    final sheetTitle = _alias.isNotEmpty ? _alias : loc.bip85DetailsTitle;

    return BullSheetContent(
      title: sheetTitle,
      namesRoute: true,
      close: BullSheetCloseAction(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: _close,
      ),
      headerAction:
          !isRevoked && !_isEditingAlias && widget.onAliasChanged != null
          ? SizedBox.square(
              dimension: BullSizes.touchTarget,
              child: IconButton(
                tooltip: loc.bip85EditAliasTooltip,
                onPressed: _isBusy ? null : _startEditingAlias,
                icon: BullIcon(BullIcons.editOutlined, color: colors.onSurface),
              ),
            )
          : null,
      body: Padding(
        padding: const EdgeInsets.only(
          top: BullSpacing.xs,
          bottom: BullSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isEditingAlias) ...[
              BullInputText(
                controller: _aliasController,
                focusNode: _aliasFocus,
                value: _aliasController.text,
                onChanged: (_) {},
                semanticLabel: loc.bip85AliasLabel,
                hint: loc.bip85AliasHint,
                maxLines: 1,
                disabled: _isBusy,
                onDone: (_) => unawaited(_saveAlias()),
              ),
              const Gap(BullSpacing.md),
            ],
            BullDetailsTable(
              items: [
                if (!_isEditingAlias)
                  BullDetailsTableItem(
                    label: loc.bip85AliasLabel,
                    mutedLabel: true,
                    displayValue: _alias.isNotEmpty ? _alias : loc.bip85NoAlias,
                  ),
                BullDetailsTableItem(
                  label: loc.bip85PathLabel,
                  mutedLabel: true,
                  displayWidget: Text(
                    widget.derivation.path,
                    textAlign: TextAlign.end,
                    style: typography.identifierCompact.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
                BullDetailsTableItem(
                  label: loc.bip85TypeLabel,
                  mutedLabel: true,
                  displayValue: bip85ApplicationLabel(
                    loc,
                    widget.derivation.application,
                  ),
                ),
                BullDetailsTableItem(
                  label: loc.bip85IndexLabel,
                  mutedLabel: true,
                  displayValue: '#${widget.derivation.index}',
                ),
                BullDetailsTableItem(
                  label: loc.bip85StatusLabel,
                  mutedLabel: true,
                  displayWidget: Bip85StatusBadge(
                    status: widget.derivation.status,
                  ),
                ),
                if (!isRevoked)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: BullSpacing.xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                loc.bip85EntropyLabel,
                                style: typography.body.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _isObscured
                                  ? loc.bip85ShowEntropyTooltip
                                  : loc.bip85HideEntropyTooltip,
                              icon: BullIcon(
                                _isObscured
                                    ? BullIcons.visibility
                                    : BullIcons.visibilityOff,
                                color: colors.onSurface,
                              ),
                              onPressed: () =>
                                  setState(() => _isObscured = !_isObscured),
                            ),
                          ],
                        ),
                        Semantics(
                          excludeSemantics: true,
                          child: Text(
                            _isObscured ? _obscuredPlaceholder : widget.entropy,
                            style: typography.identifierCompact.copyWith(
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      footer: _buildFooter(context),
    );
  }
}
