import 'package:bull_ui/pages.dart'
    show ImportScriptTypeData, ImportScriptTypePage;
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show ScriptType;
import 'package:wallet_import/src/domain/import_failure.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:wallet_import/src/presentation/mnemonic/cubit.dart';
import 'package:wallet_import/src/presentation/mnemonic/import_mnemonic_failure_l10n.dart';
import 'package:wallet_import/src/presentation/mnemonic/state.dart';
import 'package:wallet_import/src/presentation/mnemonic_scan_failure_l10n.dart';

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
          final loc = context.loc;
          return ImportScriptTypePage(
            title: loc.importMnemonicSelectScriptType,
            description: loc.importMnemonicSyncMessage,
            retryLabel: loc.retry,
            continueLabel: loc.importMnemonicContinue,
            onBack: () => onExit(context),
            onContinue:
                state.isLoading || _unsupported(state.scanOf(state.scriptType))
                ? null
                : cubit.import,
            scripts: [
              for (final (type, title, scan) in [
                (ScriptType.bip84, loc.importMnemonicSegwit, state.bip84Scan),
                (
                  ScriptType.bip49,
                  loc.importMnemonicNestedSegwit,
                  state.bip49Scan,
                ),
                (ScriptType.bip44, loc.importMnemonicLegacy, state.bip44Scan),
              ])
                _scriptData(context, cubit, state, type, title, scan),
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
    BuildContext context,
    ImportMnemonicCubit cubit,
    ImportMnemonicState state,
    ScriptType type,
    String title,
    ScriptTypeScan scan,
  ) {
    final loc = context.loc;
    final balance = switch (scan) {
      ScriptTypeScanFound(:final satoshis, :final transactions) => (
        satoshis,
        transactions,
      ),
      ScriptTypeScanEmpty() => (BigInt.zero, 0),
      _ => null,
    };
    final unsupported = _unsupported(scan);
    return (
      title: title,
      summary: [
        if (balance case (final sats, final count)) ...[
          loc.importMnemonicBalanceLabel(sats.toString()),
          loc.importMnemonicTransactionsLabel(count.toString()),
        ],
        if (scan case ScriptTypeScanFailed(:final failure))
          failure.toTranslated(context),
      ],
      isLoading: scan is ScriptTypeScanLoading,
      isSelected: state.scriptType == type,
      onSelect: unsupported ? null : () => cubit.updateBip39Purpose(type),
      onRetry: scan is ScriptTypeScanFailed && !unsupported
          ? () => cubit.retryScan(type)
          : null,
    );
  }
}
