import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/recoverbull_failure.dart';
import '../l10n/context_localizations.dart';
import '../recoverbull_flow_navigator.dart';
import 'recoverbull_widgets.dart';

typedef VaultCaption = ({String title, String description});

/// The localized rail labels and captions of a vault animation.
({List<String> steps, List<VaultCaption> captions}) vaultAnimationText(
  BuildContext context,
  BullVaultFlow flow,
) {
  final loc = context.loc;
  final create = <(String, VaultCaption)>[
    (
      loc.recoverbullStepVaultKey,
      (
        title: loc.recoverbullStepVaultKey,
        description: loc.recoverbullStepVaultKeyDescription,
      ),
    ),
    (
      loc.recoverbullStepEncryptedVault,
      (
        title: loc.recoverbullStepEncryptedVault,
        description: loc.recoverbullStepEncryptedVaultDescription,
      ),
    ),
    (
      loc.recoverbullStepVaultSaved,
      (
        title: loc.recoverbullStepSavingVault,
        description: loc.recoverbullStepVaultSavedDescription,
      ),
    ),
    (
      loc.recoverbullStepEncryptionKey,
      (
        title: loc.recoverbullStepEncryptionKey,
        description: loc.recoverbullStepEncryptionKeyDescription,
      ),
    ),
    (
      loc.recoverbullStepVaultKeyEncrypted,
      (
        title: loc.recoverbullStepVaultKeyEncrypted,
        description: loc.recoverbullStepVaultKeyEncryptedDescription,
      ),
    ),
    (
      loc.recoverbullStepVaultKeySaved,
      (
        title: loc.recoverbullStepSavingVaultKey,
        description: loc.recoverbullStepVaultKeySavedDescription,
      ),
    ),
  ];
  final key = <(String, VaultCaption)>[
    (
      loc.recoverbullStepEncryptionKey,
      (
        title: loc.recoverbullStepEncryptionKey,
        description: loc.recoverbullStepEncryptionKeyDescription,
      ),
    ),
    (
      loc.recoverbullStepVaultKeyFetched,
      (
        title: loc.recoverbullStepFetchingVaultKey,
        description: loc.recoverbullStepVaultKeyFetchedDescription,
      ),
    ),
    (
      loc.recoverbullStepVaultKeyDecrypted,
      (
        title: loc.recoverbullStepVaultKeyDecrypted,
        description: loc.recoverbullStepVaultKeyDecryptedDescription,
      ),
    ),
  ];
  final vault = <(String, VaultCaption)>[
    (
      loc.recoverbullStepVaultFetched,
      (
        title: loc.recoverbullStepFetchingVault,
        description: loc.recoverbullStepVaultFetchedDescription,
      ),
    ),
    (
      loc.recoverbullStepVaultDecrypted,
      (
        title: loc.recoverbullStepVaultDecrypted,
        description: loc.recoverbullStepVaultDecryptedDescription,
      ),
    ),
  ];
  final recovered = (
    loc.recoverbullStepWalletRecovered,
    (
      title: loc.recoverbullStepRecoveringWallet,
      description: loc.recoverbullStepWalletRecoveredDescription,
    ),
  );
  final verified = (
    loc.recoverbullStepBackupVerified,
    (
      title: loc.recoverbullStepVerifying,
      description: loc.recoverbullStepBackupVerifiedDescription,
    ),
  );
  final rows = switch (flow) {
    BullVaultFlow.create => create,
    BullVaultFlow.recover => [...key, ...vault, recovered],
    BullVaultFlow.test => [...key, ...vault, verified],
    BullVaultFlow.revealKey => key,
    BullVaultFlow.unlockWithKey => [...vault, recovered],
    BullVaultFlow.verifyWithKey => [...vault, verified],
  };
  return (
    steps: [for (final (label, _) in rows) label],
    captions: [for (final (_, caption) in rows) caption],
  );
}

/// Where the scene draws a failure of the real work.
BullVaultFailure vaultAnimationFailure(
  RecoverBullFailure failure, {
  bool storage = false,
}) {
  if (storage) return BullVaultFailure.storage;
  return switch (failure) {
    KeyServerFailure(kind: KeyServerFailureKind.credentials) =>
      BullVaultFailure.wrongPassword,
    KeyServerFailure(kind: KeyServerFailureKind.locked) =>
      BullVaultFailure.rateLimited,
    KeyServerFailure() ||
    ExternalTorProxyUnavailableFailure() => BullVaultFailure.keyServer,
    VaultDecryptionFailure() => BullVaultFailure.decrypt,
    _ => BullVaultFailure.other,
  };
}

/// The page around a vault animation, laid out like the connection page.
///
/// The scene is always dark, so the page is dark in either app theme.
class VaultAnimationScaffold extends StatelessWidget {
  final Widget child;

  /// Replaces going back, from the app bar or the system, when set.
  final VoidCallback? onBack;

  /// The action of the page, pinned under the scrolling [child] so that it is
  /// always on screen, however long the notices above it are.
  final Widget? footer;

  const VaultAnimationScaffold({
    super.key,
    required this.child,
    this.onBack,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final scope = RecoverBullFlowScope.of(context);
    final onBack = this.onBack;
    return PopScope(
      canPop: onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack?.call();
      },
      child: Theme(
        data: AppTheme.themeData(AppThemeType.dark),
        child: Scaffold(
          appBar: AppBar(
            forceMaterialTransparency: true,
            title: Text(context.loc.recoverbullTitle),
            leading: onBack == null
                ? const RecoverBullBackButton()
                : BackButton(onPressed: onBack),
          ),
          body: SafeArea(
            child: TickerMode(
              enabled: scope.routeIsCurrent,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        0,
                        24,
                        footer == null ? 24 : 8,
                      ),
                      child: child,
                    ),
                  ),
                  if (footer case final footer?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                      child: footer,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
