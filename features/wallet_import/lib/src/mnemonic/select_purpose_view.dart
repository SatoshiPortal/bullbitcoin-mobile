import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportScriptScanIssue, ImportScriptTypeData, ImportScriptTypePage;
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show ScriptType;
import 'package:wallet_import/src/domain/import_failure.dart';
import 'package:wallet_import/src/presentation/mnemonic/cubit.dart';
import 'package:wallet_import/src/presentation/mnemonic/import_mnemonic_failure_l10n.dart';
import 'package:wallet_import/src/presentation/mnemonic/state.dart';

class SelectScriptTypeView extends StatelessWidget {
  final void Function(BuildContext) onExit;

  const SelectScriptTypeView({super.key, required this.onExit});

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<ImportMnemonicCubit, ImportMnemonicState>(
        listener: (context, state) {
          if (state.failure case final failure?) {
            BullSnackBar.show(context, message: failure.toTranslated(context));
          }
        },
        builder: (context, state) {
          final cubit = context.read<ImportMnemonicCubit>();
          return ImportScriptTypePage(
            onBack: () => onExit(context),
            onContinue:
                state.isLoading || _unsupported(state.scanOf(state.scriptType))
                ? null
                : cubit.import,
            scripts: [
              for (final type in ScriptType.values)
                _scriptData(cubit, state, type, state.scanOf(type)),
            ],
          );
        },
      );

  bool _unsupported(ScriptTypeScan scan) => switch (scan) {
    ScriptTypeScanFailed(failure: ImportMnemonicScanUnsupportedFailure()) =>
      true,
    _ => false,
  };

  ImportScriptTypeData _scriptData(
    ImportMnemonicCubit cubit,
    ImportMnemonicState state,
    ScriptType type,
    ScriptTypeScan scan,
  ) {
    final balance = switch (scan) {
      ScriptTypeScanFound(:final satoshis, :final transactions) => (
        satoshis: satoshis,
        transactions: transactions,
      ),
      ScriptTypeScanEmpty() => (satoshis: BigInt.zero, transactions: 0),
      _ => null,
    };
    final unsupported = _unsupported(scan);
    return (
      type: type,
      balance: balance,
      issue: switch (scan) {
        ScriptTypeScanFailed(:final failure) => switch (failure) {
          ImportMnemonicScanServerUnavailableFailure() =>
            ImportScriptScanIssue.serverUnavailable,
          ImportMnemonicScanTimeoutFailure() => ImportScriptScanIssue.timeout,
          ImportMnemonicScanInvalidMnemonicFailure() =>
            ImportScriptScanIssue.invalidMnemonic,
          ImportMnemonicScanUnsupportedFailure() =>
            ImportScriptScanIssue.unsupported,
          ImportMnemonicScanUnexpectedFailure() =>
            ImportScriptScanIssue.unexpected,
        },
        _ => null,
      },
      isLoading: scan is ScriptTypeScanLoading,
      isSelected: state.scriptType == type,
      onSelect: unsupported ? null : () => cubit.updateBip39Purpose(type),
      onRetry: scan is ScriptTypeScanFailed && !unsupported
          ? () => cubit.retryScan(type)
          : null,
    );
  }
}
