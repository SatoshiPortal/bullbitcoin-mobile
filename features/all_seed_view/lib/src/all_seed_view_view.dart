import 'dart:async';

import 'package:screen_privacy/screen_privacy.dart';
import 'package:secrets/secrets.dart';
import 'package:swaps/swaps.dart';

import 'package:all_seed_view/src/localizations.dart';
import 'package:all_seed_view/src/domain/all_seed_view_failure.dart';
import 'package:all_seed_view/src/presentation/all_seed_view_cubit.dart';
import 'package:all_seed_view/src/presentation/all_seed_view_failure_l10n.dart';
import 'package:access/access.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullThemeX,
        BullButtonSize,
        BullConfirmSheet,
        BullButton,
        BullScreenPrivacyGate,
        BullShapesX,
        BullSnackBar,
        BullText,
        BullTypographyX,
        Gap;

class AllSeedViewView extends StatefulWidget {
  final Access access;
  final BoltzSwaps swaps;

  const AllSeedViewView({super.key, required this.access, required this.swaps});

  @override
  State<AllSeedViewView> createState() => _AllSeedViewViewState();
}

class _AllSeedViewViewState extends State<AllSeedViewView>
    with PrivacyScreen, WidgetsBindingObserver {
  /// Awaited before anything draws, like the show/verify screens: an
  /// un-awaited call leaves no guaranteed order between the first frame
  /// and the OS flag (Codex, 2026-09-17).
  late Future<bool> _privacyFuture = enableScreenPrivacy();
  final Set<String> _shownPassphrases = {};
  int _revealGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _revealGeneration++;
      context.read<AllSeedViewCubit>().hideSeeds();
      if (_shownPassphrases.isNotEmpty) setState(_shownPassphrases.clear);
    }
  }

  Future<void> _togglePassphrase(Secret seed) async {
    final id = seed.id.hex;
    if (_shownPassphrases.contains(id)) {
      setState(() => _shownPassphrases.remove(id));
      return;
    }
    final generation = ++_revealGeneration;
    final accepted = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (gateContext) => widget.access.buildReauthenticationGate(
          canPop: true,
          onSuccess: (_) => Navigator.of(gateContext).pop(true),
        ),
      ),
    );
    if (!mounted || accepted != true || generation != _revealGeneration) return;
    final state = context.read<AllSeedViewCubit>().state;
    if (!state.isUnlocked ||
        !state.seedsVisible ||
        !state.allSeeds.any((current) => current.id == seed.id)) {
      return;
    }
    setState(() => _shownPassphrases.add(id));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(disableScreenPrivacy());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Nothing draws before capture blocking is confirmed: the gate waits for
    // the OS flag and hides the seeds if the platform refused it.
    return BullScreenPrivacyGate(
      unavailableMessage: context.loc.screenPrivacyUnavailable,
      retryLabel: context.loc.retry,
      protection: _privacyFuture,
      protectionGranted: screenPrivacyPermitted,
      protectionChanges: screenPrivacyChanges,
      onRetry: () => setState(() {
        _privacyFuture = enableScreenPrivacy();
      }),
      builder: _body,
    );
  }

  Widget _body(BuildContext context) {
    return BlocListener<AllSeedViewCubit, AllSeedViewState>(
      listenWhen: (p, c) => p.failure != c.failure,
      listener: (context, state) {
        if (state.failure case final failure?
            when failure is! AllSeedViewFetchFailure) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
        }
      },
      child: BlocBuilder<AllSeedViewCubit, AllSeedViewState>(
        builder: (context, state) {
          // Viewing raw seed phrases exposes full custody of every wallet,
          // so it demands the same step-up re-authentication the app
          // already requires before changing the PIN. With no PIN set the
          // unlock screen succeeds immediately.
          if (!state.isUnlocked) {
            return widget.access.buildReauthenticationGate(
              canPop: true,
              onSuccess: (grant) =>
                  context.read<AllSeedViewCubit>().unlock(grant),
            );
          }
          final copy = context.loc;
          final canShowContent =
              !state.loading &&
              state.failure is! AllSeedViewFetchFailure &&
              state.allSeeds.isNotEmpty &&
              state.seedsVisible;
          return SeedViewerPage(
            title: copy.allSeedViewTitle,
            onBack: () => Navigator.of(context).maybePop(),
            loadingMessage: state.loading
                ? copy.allSeedViewLoadingMessage
                : null,
            fetchError: switch (state.failure) {
              final AllSeedViewFetchFailure failure => failure.toTranslated(
                context,
              ),
              _ => null,
            },
            // An unreadable inventory is not evidence that there are no seeds.
            emptyMessage: state.allSeeds.isNotEmpty
                ? null
                : state.unreadableEntries > 0
                ? copy.allSeedViewUnreadableEntries(state.unreadableEntries)
                : copy.allSeedViewNoSeedsFound,
            unreadable: state.unreadableEntries > 0,
            revealLabel: copy.allSeedViewShowSeedsButton,
            onReveal: () => _showWarningDialog(context),
            revealedContent: canShowContent
                ? Builder(
                    builder: (context) => ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (state.unreadableEntries > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: BullText(
                              context.loc.allSeedViewUnreadableEntries(
                                state.unreadableEntries,
                              ),
                              style: context.bullType.body,
                              color: context.bull.error,
                              textAlign: .center,
                              maxLines: 3,
                            ),
                          ),
                        if (state.existingWallets.isNotEmpty) ...[
                          BullText(
                            context.loc.allSeedViewExistingWallets(
                              state.existingWallets.length,
                            ),
                            style: context.bullType.subtitle
                                .copyWith(fontWeight: FontWeight.w400)
                                .copyWith(fontWeight: .bold),
                            color: context.bull.onSurface,
                          ),
                          const SizedBox(height: 8),
                          ...state.existingWallets.map<Widget>(
                            (seed) => _buildSeedCard(
                              context,
                              seed,
                              isOldWallet: false,
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                        if (state.oldWallets.isNotEmpty) ...[
                          BullText(
                            context.loc.allSeedViewOldWallets(
                              state.oldWallets.length,
                            ),
                            style: context.bullType.subtitle
                                .copyWith(fontWeight: FontWeight.w400)
                                .copyWith(fontWeight: .bold),
                            color: context.bull.onSurface,
                          ),
                          const SizedBox(height: 8),
                          ...state.oldWallets.map<Widget>(
                            (seed) => _buildSeedCard(
                              context,
                              seed,
                              isOldWallet: true,
                            ),
                          ),
                        ],
                        if (state.swapMasterKey case final swapMasterKey?) ...[
                          const SizedBox(height: 24),
                          BullText(
                            context.loc.allSeedViewSwapMnemonicTitle,
                            style: context.bullType.subtitle
                                .copyWith(fontWeight: FontWeight.w400)
                                .copyWith(fontWeight: .bold),
                            color: context.bull.onSurface,
                          ),
                          const SizedBox(height: 8),
                          _buildSwapKeyCard(context, swapMasterKey),
                        ],
                      ],
                    ),
                  )
                : null,
          );
        },
      ),
    );
  }

  Future<bool> _showConfirmSheet(
    BuildContext context, {
    required String title,
    required String message,
    required String cancelLabel,
    required String confirmLabel,
  }) => BullConfirmSheet.show(
    context: context,
    title: title,
    message: message,
    cancelLabel: cancelLabel,
    confirmLabel: confirmLabel,
  );

  Future<void> _showWarningDialog(BuildContext context) async {
    final confirmed = await _showConfirmSheet(
      context,
      title: context.loc.allSeedViewSecurityWarningTitle,
      message: context.loc.allSeedViewSecurityWarningMessage,
      cancelLabel: context.loc.cancel,
      confirmLabel: context.loc.allSeedViewIUnderstandButton,
    );
    if (confirmed && context.mounted) {
      context.read<AllSeedViewCubit>().showSeeds();
    }
  }

  Future<void> _showDeleteWarningDialog(
    BuildContext context,
    Secret seed,
  ) async {
    final confirmed = await _showConfirmSheet(
      context,
      title: context.loc.allSeedViewDeleteWarningTitle,
      message: context.loc.allSeedViewDeleteWarningMessage,
      cancelLabel: context.loc.cancel,
      confirmLabel: context.loc.delete,
    );
    if (confirmed && context.mounted) {
      context.read<AllSeedViewCubit>().deleteSeed(seed.id.hex);
    }
  }

  Future<void> _showDeleteSwapWarningDialog(
    BuildContext context,
    SwapMasterKeyInfo key,
  ) async {
    final confirmed = await _showConfirmSheet(
      context,
      title: context.loc.allSeedViewDeleteSwapMnemonicTitle,
      message: context.loc.allSeedViewDeleteSwapMnemonicMessage,
      cancelLabel: context.loc.cancel,
      confirmLabel: context.loc.delete,
    );
    if (confirmed && context.mounted) {
      context.read<AllSeedViewCubit>().deleteSwapMnemonic(key);
    }
  }

  Widget _buildSwapKeyCard(BuildContext context, SwapMasterKeyInfo swapKey) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(color: context.bull.outline, width: 1),
        ),
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Row(
              crossAxisAlignment: .start,
              children: [
                Expanded(
                  child: widget.swaps.masterKeyView(
                    key: swapKey,
                    style: context.bullType.body.copyWith(
                      color: context.bull.onSurface,
                    ),
                    failure: BullText(
                      context.loc.oopsSomethingWentWrong,
                      style: context.bullType.body,
                      color: context.bull.error,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: context.loc.delete,
                  icon: Icon(Icons.delete_outline, color: context.bull.error),
                  onPressed: () =>
                      _showDeleteSwapWarningDialog(context, swapKey),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            BullText(
              context.loc.allSeedViewSwapFingerprint(
                swapKey.fingerprint,
                swapKey.network,
              ),
              style: context.bullType.body,
              color: context.bull.onSurface.withValues(alpha: 0.7),
            ),
            BullText(
              context.loc.allSeedViewSwapLinkedWallet(
                swapKey.walletFingerprint,
              ),
              style: context.bullType.body,
              color: context.bull.onSurface.withValues(alpha: 0.7),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeedCard(
    BuildContext context,
    Secret seed, {
    required bool isOldWallet,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.bull.surface,
              borderRadius: BorderRadius.circular(context.bullShapes.card),
              border: Border.all(color: context.bull.outline, width: 1),
            ),
            child: Row(
              crossAxisAlignment: .start,
              children: [
                Expanded(
                  // Sealed: the words are read and rendered inside the package's widget and never reach this screen or the cubit's state.
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      seed.widgets.mnemonicView(
                        showPassphrase: _shownPassphrases.contains(seed.id.hex),
                        // Keyed by identity so a reordered list never hands one secret's state to another's card.
                        key: ValueKey(seed.id.hex),
                        style: context.bullType.body.copyWith(
                          color: context.bull.onSurface,
                        ),
                        passphraseLabel: context.loc.allSeedViewPassphraseLabel,
                        passphraseLabelStyle: context.bullType.body
                            .copyWith(fontWeight: FontWeight.w500)
                            .copyWith(color: context.bull.onSurface),
                        failureBuilder: (context, failure, retry) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            BullText(
                              AllSeedViewFetchFailure(failure.logMessage)
                                  .toTranslated(context),
                              style: context.bullType.body,
                              color: context.bull.error,
                            ),
                            const Gap(16),
                            BullButton.secondary(
                              size: BullButtonSize.small,
                              label: context.loc.retry,
                              onPressed: retry,
                            ),
                          ],
                        ),
                      ),
                      if (seed.info.hasPassphrase) ...[
                        Text(context.loc.passphraseWordsIncompleteWarning),
                        TextButton(
                          onPressed: () => _togglePassphrase(seed),
                          child: Text(
                            _shownPassphrases.contains(seed.id.hex)
                                ? context.loc.passphraseHide
                                : context.loc.passphraseShow,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isOldWallet) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: context.loc.delete,
                    icon: Icon(Icons.delete_outline, color: context.bull.error),
                    onPressed: () => _showDeleteWarningDialog(context, seed),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
