import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:backups_pages/backups_pages.dart' show PhysicalBackupPage;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/secrets.dart' show Secret, SecretExtension;

typedef PhysicalBackupLabels = ({
  String privacyUnavailable,
  String retry,
  String instruction,
  String Function(int) wordNumber,
  String allWordsSelected,
  String incorrectOrder,
  String unavailable,
  String passphrasePrompt,
  String passphraseLabel,
  String showPassphrase,
  String hidePassphrase,
  String whitespaceWarning,
  String incorrectPassphrase,
  String continueLabel,
});

/// An in-process UI verdict, not a grant or a cryptographic proof of ownership.
/// The fingerprint identifies the selection without retaining recovery material.
final class PhysicalBackupProof {
  final Fingerprint fingerprint;

  const PhysicalBackupProof._(this.fingerprint);
}

/// Verifies a physical backup without displaying or returning stored material.
/// The host owns selection, navigation and any persistence of the verdict.
/// Embed it in a bounded viewport; it scrolls its own content.
class PhysicalBackupChallenge extends StatefulWidget {
  final Secret secret;
  final PhysicalBackupLabels labels;
  final void Function(PhysicalBackupProof) onVerified;

  const PhysicalBackupChallenge({
    super.key,
    required this.secret,
    required this.labels,
    required this.onVerified,
  });

  @override
  State<PhysicalBackupChallenge> createState() =>
      _PhysicalBackupChallengeState();
}

enum _PassphraseFailure { incorrect, unavailable }

class _PhysicalBackupChallengeState extends State<PhysicalBackupChallenge>
    with PrivacyScreen, WidgetsBindingObserver {
  late Future<bool> _protection = enableScreenPrivacy();
  int _placed = 0;
  int _total = 0;
  int _challengeEpoch = 0;
  int _passphraseEpoch = 0;
  bool _foreground = true;
  bool _needsPassphrase = false;
  bool _verifying = false;
  bool _reported = false;
  String _candidate = '';
  _PassphraseFailure? _failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didUpdateWidget(covariant PhysicalBackupChallenge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.secret, widget.secret)) return;
    _challengeEpoch++;
    _placed = 0;
    _total = 0;
    _needsPassphrase = false;
    _reported = false;
    _clearCandidate();
  }

  void _clearCandidate() {
    _candidate = '';
    _failure = null;
    _verifying = false;
    _passphraseEpoch++;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    setState(() {
      _foreground = foreground;
      if (!foreground) {
        _clearCandidate();
        if (!_needsPassphrase) {
          _challengeEpoch++;
          _placed = 0;
          _total = 0;
        }
      }
    });
  }

  void _wordsVerified(int epoch) {
    if (!mounted || !_foreground || epoch != _challengeEpoch || _reported) {
      return;
    }
    if (widget.secret.info.hasPassphrase) {
      setState(() => _needsPassphrase = true);
    } else {
      _report(widget.secret);
    }
  }

  Future<void> _verifyPassphrase() async {
    if (!_foreground || _verifying || _reported || !_needsPassphrase) return;
    final secret = widget.secret;
    final epoch = _passphraseEpoch;
    setState(() {
      _verifying = true;
      _failure = null;
    });
    final result = await secret.verify.passphrase(_candidate);
    if (!mounted ||
        !_foreground ||
        !identical(secret, widget.secret) ||
        epoch != _passphraseEpoch) {
      return;
    }
    setState(() {
      _verifying = false;
      _failure = switch (result) {
        Ok(value: false) => _PassphraseFailure.incorrect,
        Err() => _PassphraseFailure.unavailable,
        _ => null,
      };
    });
    if (result case Ok(value: true)) {
      setState(_clearCandidate);
      _report(secret);
    }
  }

  void _report(Secret secret) {
    _reported = true;
    widget.onVerified(PhysicalBackupProof._(secret.id));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clearCandidate();
    unawaited(disableScreenPrivacy());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    return BullScreenPrivacyGate(
      protection: _protection,
      protectionGranted: screenPrivacyPermitted,
      protectionChanges: screenPrivacyChanges,
      unavailableMessage: labels.privacyUnavailable,
      retryLabel: labels.retry,
      onRetry: () => setState(() => _protection = enableScreenPrivacy()),
      builder: (context) {
        final scrollable = SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: BullSpacing.lg),
          child: _content(context, labels),
        );
        if (!_needsPassphrase) return scrollable;
        return BullPinnedActions(
          child: scrollable,
          actions: BullButton.primary(
            size: BullButtonSize.small,
            label: labels.continueLabel,
            onPressed: _foreground && !_verifying && !_reported
                ? _verifyPassphrase
                : null,
          ),
        );
      },
    );
  }

  Widget _content(
    BuildContext context,
    PhysicalBackupLabels labels,
  ) => PhysicalBackupPage.instructions(
    heading: labels.instruction,
    warning: _total == 0 || _placed < _total
        ? labels.wordNumber(_placed + 1)
        : labels.allWordsSelected,
    sealedContent: _needsPassphrase
        ? Column(
            crossAxisAlignment: .stretch,
            children: [
              BullText(labels.passphrasePrompt, style: context.bullType.body),
              BullSecretTextInput(
                key: ValueKey(_passphraseEpoch),
                label: labels.passphraseLabel,
                showLabel: labels.showPassphrase,
                hideLabel: labels.hidePassphrase,
                onChanged: (value) => setState(() => _candidate = value),
              ),
              if (_candidate != _candidate.trim())
                BullText(
                  labels.whitespaceWarning,
                  style: context.bullType.body,
                ),
              if (_failure case final failure?)
                BullText(
                  switch (failure) {
                    _PassphraseFailure.incorrect => labels.incorrectPassphrase,
                    _PassphraseFailure.unavailable => labels.unavailable,
                  },
                  style: context.bullType.body,
                  color: context.bull.error,
                ),
            ],
          )
        : _foreground
        ? _wordsChallenge(context, _challengeEpoch)
        : const SizedBox.shrink(),
  );

  Widget _wordsChallenge(BuildContext context, int epoch) {
    final labels = widget.labels;
    return KeyedSubtree(
      key: ValueKey(epoch),
      child: widget.secret.widgets.mnemonicChallenge(
        style: context.bullType.label.copyWith(
          fontWeight: .w700,
          color: context.bull.secondary,
        ),
        placeholder: const BullMnemonicWordsShimmer(
          itemHeight: 40,
          bottomSpacing: 8,
        ),
        failureBuilder: (context, _, retry) => Column(
          mainAxisSize: .min,
          children: [
            BullText(
              labels.unavailable,
              textAlign: .center,
              style: context.bullType.body.copyWith(
                fontWeight: .w500,
                color: context.bull.error,
              ),
            ),
            const Gap(16),
            BullButton.secondary(
              size: BullButtonSize.small,
              label: labels.retry,
              onPressed: retry,
            ),
          ],
        ),
        onProgress: (placed, total) {
          if (!mounted || !_foreground || epoch != _challengeEpoch) return;
          setState(() {
            _placed = placed;
            _total = total;
          });
        },
        onSolved: () => _wordsVerified(epoch),
        onMistake: () =>
            BullSnackBar.show(context, message: labels.incorrectOrder),
        tileBuilder: (context, tile) => Expanded(
          child: PhysicalBackupChallengeTile(
            word: tile.word,
            isPlaced: tile.isPlaced,
            position: tile.position,
            onTap: tile.onTap,
          ),
        ),
        layoutBuilder: (context, tiles) => Column(
          children: [
            for (var i = 0; i < (tiles.length + 1) ~/ 2; i++)
              Row(
                children: [
                  tiles[i],
                  if (i + (tiles.length + 1) ~/ 2 < tiles.length)
                    tiles[i + (tiles.length + 1) ~/ 2]
                  else
                    const Expanded(child: SizedBox()),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

@visibleForTesting
class PhysicalBackupChallengeTile extends StatelessWidget {
  final Widget word;
  final bool isPlaced;
  final int? position;
  final VoidCallback? onTap;

  const PhysicalBackupChallengeTile({
    super.key,
    required this.word,
    required this.isPlaced,
    required this.position,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final positionText = position?.toString() ?? '—';
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isPlaced,
        enabled: onTap != null,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.xs),
          child: Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: BoxDecoration(
                color: isPlaced
                    ? colors.primaryText.withValues(alpha: 0.08)
                    : colors.transparent,
                border: Border(
                  bottom: BorderSide(
                    color: isPlaced
                        ? colors.primaryText
                        : colors.outlineVariant,
                    width: isPlaced ? 2 : BullSizes.borderHairline,
                  ),
                ),
              ),
              child: InkWell(
                onTap: onTap,
                excludeFromSemantics: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: BullSizes.touchTarget,
                    minWidth: BullSizes.touchTarget,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: BullSpacing.xs,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          child: AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            transitionBuilder: (child, animation) =>
                                ScaleTransition(scale: animation, child: child),
                            child: Align(
                              key: ValueKey(position),
                              alignment: AlignmentDirectional.centerStart,
                              child: BullText(
                                positionText,
                                style: context.bullType.compactHeading.copyWith(
                                  color: isPlaced
                                      ? colors.primaryText
                                      : colors.textMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const Gap(BullSpacing.xs),
                        Expanded(child: word),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
