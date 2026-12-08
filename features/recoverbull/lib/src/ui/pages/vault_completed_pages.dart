import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/vault_completion.dart';
import '../../domain/entities/vault_recovery.dart';
import '../../l10n/context_localizations.dart';
import '../../presentation/recoverbull_failure_l10n.dart';
import '../../presentation/vault_flow_cubit.dart';
import '../recoverbull_flow_navigator.dart';
import '../widgets/recoverbull_widgets.dart';

/// Warnings a finished vault operation leaves for the user.
List<Widget> vaultCompletionNotices(
  BuildContext context,
  VaultCompletion completion,
) => [
  if (completion.recovery case VaultRecoveryNeedsWallets(:final failure))
    _Notice(failure.toTranslated(context)),
  if (completion.warning case final warning?)
    _Notice(warning.toTranslated(context)),
];

class _Notice extends StatelessWidget {
  final String message;

  const _Notice(this.message);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: BullInfoCard(
      description: message,
      tagColor: context.bull.warning,
      bgColor: context.bull.warningContainer,
    ),
  );
}

/// A test, or a recovery that still needs attention, finished.
class VaultVerifiedPage extends StatelessWidget {
  final VaultCompletion completion;

  const VaultVerifiedPage({super.key, required this.completion});

  @override
  Widget build(BuildContext context) {
    // A retry replaces the completion; the latest one decides the screen.
    return BlocBuilder<VaultFlowCubit, VaultFlowState>(
      buildWhen: (previous, current) =>
          current.completion != null || previous.busy != current.busy,
      builder: (context, state) =>
          _screen(context, state.completion ?? completion, busy: state.busy),
    );
  }

  Widget _screen(
    BuildContext context,
    VaultCompletion completion, {
    required bool busy,
  }) {
    final scope = RecoverBullFlowScope.of(context);
    // The seed is imported but its wallets are missing: finishing here would
    // land on a home screen without them, so the only way on is to retry.
    if (completion.recovery is VaultRecoveryNeedsWallets) {
      return RecoverBullStatusScreen(
        title: context.loc.recoverbullRecoveryIncompleteTitle,
        description: context.loc.recoverbullRecoveryIncompleteDescription,
        buttonText: context.loc.recoverbullRetry,
        onTap: busy
            ? () {}
            : () => context.read<VaultFlowCubit>().retryWallets(completion),
        extras: vaultCompletionNotices(context, completion),
      );
    }
    final recovered = completion.recovery != null;
    return RecoverBullStatusScreen(
      title: recovered
          ? context.loc.recoverbullVaultImportedSuccess
          : context.loc.recoverbullTestCompletedTitle,
      description: recovered
          ? ''
          : context.loc.recoverbullTestSuccessDescription,
      buttonText: context.loc.recoverbullGotIt,
      onTap: () => recovered
          ? (scope.onRecovered ?? scope.onFinished)()
          : scope.onFinished(),
      extras: vaultCompletionNotices(context, completion),
    );
  }
}
