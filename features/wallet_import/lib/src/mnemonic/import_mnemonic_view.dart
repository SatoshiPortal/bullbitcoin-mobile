import 'dart:async';

import 'package:screen_privacy/screen_privacy.dart';
import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportMnemonicPage;
import 'package:mnemonic_entry/mnemonic_entry.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:wallet_import/src/presentation/mnemonic/cubit.dart';
import 'package:wallet_import/src/presentation/mnemonic/import_mnemonic_failure_l10n.dart';
import 'package:wallet_import/src/presentation/mnemonic/state.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// Stateful only to own the screen-capture lifecycle: the user types their
/// recovery phrase here, so the screen must be excluded from screenshots and
/// the recents thumbnail for as long as it is mounted.
class ImportMnemonicView extends StatefulWidget {
  const ImportMnemonicView({super.key});

  @override
  State<ImportMnemonicView> createState() => _ImportMnemonicViewState();
}

class _ImportMnemonicViewState extends State<ImportMnemonicView>
    with PrivacyScreen {
  @override
  void initState() {
    super.initState();
    // Not in build: this is a platform channel call, and this page rebuilds on
    // every cubit emission.
    unawaited(enableScreenPrivacy());
  }

  @override
  void dispose() {
    unawaited(disableScreenPrivacy());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<ImportMnemonicCubit, ImportMnemonicState>(
        builder: (context, state) => ImportMnemonicPage(
          isLoading: state.isLoading,
          onBack: context.pop,
          entry: MnemonicWidget(
            initialLength: bip39.MnemonicLength.words12,
            onSubmit: context.read<ImportMnemonicCubit>().updateMnemonic,
            submitLabel: BullUiLocalizations.of(context).importWatchOnlyImport,
            labelTitle: context.loc.importMnemonicWalletName,
            externalError: state.failure?.toTranslated(context),
          ),
        ),
      );
}
