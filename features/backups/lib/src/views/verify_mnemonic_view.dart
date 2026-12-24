import 'package:backups/src/backups_l10n.dart';
import 'package:backups/src/domain/test_wallet_backup_failure.dart';
import 'package:backups/src/presentation/bloc/test_wallet_backup_bloc.dart';
import 'package:backups/src/presentation/test_wallet_backup_failure_l10n.dart';
import 'package:backups/src/app_bar_widget.dart';
import 'package:backups/src/views/backup_test_success.dart';
import 'package:backups_pages/backups_pages.dart' show PhysicalBackupPage;
import 'package:bull_ui/bull_ui.dart'
    show
        BullMnemonicWordsShimmer,
        BullSnackBar,
        BullSpacing,
        BullText,
        BullThemeX,
        BullTypographyX;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:physical_backup_verification/physical_backup_verification.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show Secret;

class VerifyMnemonicView extends StatelessWidget {
  final void Function(BuildContext) onTestSucceeded;
  final ImageProvider successImage;

  const VerifyMnemonicView({
    super.key,
    required this.onTestSucceeded,
    required this.successImage,
  });

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<TestWalletBackupBloc, TestWalletBackupState>(
      listenWhen: (previous, current) =>
          previous.verificationStatus != current.verificationStatus ||
          previous.failure != current.failure,
      listener: (context, state) {
        final bloc = context.read<TestWalletBackupBloc>();
        if (state.failure case final failure?) {
          // Keep the initial load failure available to the body; there is no
          // selected secret whose result would otherwise end the loading line.
          if (state.selectedWallet == null) return;
          bloc.add(const ClearFailure());
          BullSnackBar.show(context, message: failure.toTranslated(context));
        } else if (state.verificationStatus ==
            BackupVerificationStatus.success) {
          bloc.add(const ClearFailure());
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => BackupTestSuccessView(
                onContinue: () => onTestSucceeded(context),
                successImage: successImage,
              ),
            ),
          );
        }
      },
      builder: (context, state) {
        final wallet = state.selectedWallet;
        final walletName = wallet == null
            ? ''
            : context.backupWalletName(wallet);
        return PhysicalBackupPage(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: AppBarWidget(
              title: context.loc.testBackupWalletTitle(walletName),
            ),
          ),
          body: switch (wallet) {
            null => switch (state.failure) {
              final failure? => Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: BullSpacing.md,
                  ),
                  child: BullText(
                    failure.toTranslated(context),
                    textAlign: .center,
                    style: context.bullType.body.copyWith(
                      fontWeight: .w500,
                      color: context.bull.error,
                    ),
                  ),
                ),
              ),
              null => _loadingWords(context),
            },
            _ => _SelectedChallenge(
              key: ValueKey<String?>(wallet.fingerprint?.hex),
            ),
          },
        );
      },
    );
  }
}

class _SelectedChallenge extends StatefulWidget {
  const _SelectedChallenge({super.key});

  @override
  State<_SelectedChallenge> createState() => _SelectedChallengeState();
}

class _SelectedChallengeState extends State<_SelectedChallenge> {
  late final Future<Result<Secret, TestWalletBackupFailure>> _secret = context
      .read<TestWalletBackupBloc>()
      .loadSelectedWalletSecret();
  int _attempt = 0;

  @override
  Widget build(BuildContext context) {
    return BlocListener<TestWalletBackupBloc, TestWalletBackupState>(
      listenWhen: (previous, current) =>
          previous.failure != current.failure &&
          current.failure is TestWalletBackupCompletionFailure,
      listener: (_, _) => setState(() => _attempt++),
      child: _buildChallenge(),
    );
  }

  Widget _buildChallenge() {
    return FutureBuilder<Result<Secret, TestWalletBackupFailure>>(
      future: _secret,
      builder: (context, snapshot) {
        final failure = switch (snapshot.data) {
          Err(:final failure) => failure,
          _ when snapshot.hasError => const TestWalletBackupUnexpectedFailure(),
          _ => null,
        };
        if (failure != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
              child: BullText(
                failure.toTranslated(context),
                textAlign: .center,
                style: context.bullType.body.copyWith(
                  fontWeight: .w500,
                  color: context.bull.error,
                ),
              ),
            ),
          );
        }
        if (snapshot.data case Ok(:final value)) {
          final loc = context.loc;
          return PhysicalBackupChallenge(
            key: ValueKey(_attempt),
            secret: value,
            labels: (
              privacyUnavailable: loc.screenPrivacyUnavailable,
              retry: loc.retry,
              instruction: loc.testBackupTapWordsInOrder,
              wordNumber: loc.testBackupWhatIsWordNumber,
              allWordsSelected: loc.testBackupAllWordsSelected,
              incorrectOrder: loc.testBackupErrorIncorrectOrder,
              unavailable: loc.testBackupErrorSeedUnavailable,
              passphrasePrompt: loc.passphraseBackupPrompt,
              passphraseLabel: loc.passphraseLabel,
              showPassphrase: loc.passphraseShow,
              hidePassphrase: loc.passphraseHide,
              whitespaceWarning: loc.passphraseWhitespaceWarning,
              incorrectPassphrase: loc.passphraseIncorrect,
              continueLabel: loc.continueButton,
            ),
            onVerified: (proof) => context.read<TestWalletBackupBloc>().add(
              VerifyPhysicalBackup(proof),
            ),
          );
        }
        return _loadingWords(context);
      },
    );
  }
}

Widget _loadingWords(BuildContext context) => SingleChildScrollView(
  padding: const EdgeInsets.only(bottom: BullSpacing.lg),
  child: PhysicalBackupPage.instructions(
    heading: context.loc.testBackupTapWordsInOrder,
    warning: context.loc.testBackupWhatIsWordNumber(1),
    sealedContent: const BullMnemonicWordsShimmer(
      itemHeight: 40,
      bottomSpacing: 8,
    ),
  ),
);
