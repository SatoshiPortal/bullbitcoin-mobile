import 'package:bull_ui/bull_ui.dart'
    show BullBottomSheet, BullIdentifierSheet, BullPickerSheet, BullSnackBar;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportWatchOnlyDetails, ImportWatchOnlyFact, ImportWatchOnlyPage;
import 'package:flutter/services.dart' show Clipboard;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:satoshifier/satoshifier.dart' as satoshifier;
import 'package:signers/signers.dart';
import 'package:wallet_import/src/domain/watch_only/watch_only_wallet_entity.dart';
import 'package:wallet_import/src/import_navigation.dart';
import 'package:wallet_import/src/presentation/import_l10n.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_cubit.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_failure_l10n.dart';
import 'package:wallet_import/src/presentation/watch_only/import_watch_only_state.dart';

class ImportWatchOnlyView extends StatelessWidget {
  final ImportWatchOnlyCubit Function() createCubit;
  final void Function(BuildContext) onImported;

  /// True when the key came from a hardware flow that already knows its
  /// device: the signing device is then shown, not chosen.
  final bool signerDeviceLocked;

  const ImportWatchOnlyView({
    super.key,
    required this.createCubit,
    required this.onImported,
    this.signerDeviceLocked = false,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => createCubit()..init(),
      child: BlocConsumer<ImportWatchOnlyCubit, ImportWatchOnlyState>(
        listener: (context, state) {
          if (state.imported) {
            onImported(context);
          }
          if (state.failure case final failure?) {
            BullSnackBar.show(context, message: failure.toTranslated(context));
          }
        },
        builder: (context, state) {
          final cubit = context.read<ImportWatchOnlyCubit>();
          final wallet = state.watchOnlyWallet;
          return ImportWatchOnlyPage(
            input: wallet == null ? state.input : _source(wallet),
            issue: state.failure?.issue,
            details: wallet == null ? null : _details(context, cubit, wallet),
            onBack: context.pop,
            onChanged: cubit.parsePastedInput,
            onScan: () => ImportNavigation.replaceWithWatchOnlyScanner(context),
            onPaste: () => _paste(context, cubit),
            // A key from a hardware flow belongs to its device: keep it.
            onClear: signerDeviceLocked
                ? null
                : () => cubit.parsePastedInput(''),
            onSubmit: wallet == null || state.importing ? null : cubit.import,
          );
        },
      ),
    );
  }

  Future<void> _paste(BuildContext context, ImportWatchOnlyCubit cubit) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (context.mounted && text != null) {
      await cubit.parsePastedInput(text);
    }
  }

  String _source(WatchOnlyWalletEntity wallet) => switch (wallet) {
    WatchOnlyDescriptorEntity() => wallet.descriptor.combined,
    WatchOnlyXpubEntity() => wallet.pubkey,
  };

  ImportWatchOnlyDetails _details(
    BuildContext context,
    ImportWatchOnlyCubit cubit,
    WatchOnlyWalletEntity wallet,
  ) {
    final loc = context.loc;
    final network = (
      caption: loc.importWatchOnlyNetwork,
      value: switch (wallet.network) {
        BitcoinNetwork.mainnet => loc.importWatchOnlyMainnet,
        BitcoinNetwork.testnet => loc.importWatchOnlyTestnet,
        BitcoinNetwork.regtest => loc.electrumRegtest,
        BitcoinNetwork.signet => throw StateError(
          'Signet watch-only wallets must be rejected before presentation',
        ),
      },
    );
    final regtest = wallet.network == BitcoinNetwork.regtest;

    final List<ImportWatchOnlyFact> facts;
    var derivationWarning = false;
    switch (wallet) {
      case WatchOnlyDescriptorEntity():
        final device = wallet.signerDevice;
        facts = [
          ImportWatchOnlyFact(
            caption: loc.importWatchOnlyKeyType,
            value: loc.importWatchOnlyDescriptor,
            badge: loc.importWatchOnlyValid,
            trailing: network,
          ),
          ImportWatchOnlyFact(
            caption: loc.importWatchOnlyScriptType,
            value: _scriptType(wallet.descriptor.derivation),
          ),
          if (!regtest)
            ImportWatchOnlyFact(
              caption: loc.importWatchOnlySigningDevice,
              value: device?.displayName ?? loc.importWatchOnlyUnknown,
              onTap: signerDeviceLocked
                  ? null
                  : () => _pickSignerDevice(context, cubit, device),
            ),
        ];
      case WatchOnlyXpubEntity():
        final key = wallet.pubkey;
        // A plain xpub does not say which script type produced it.
        final plain = key.startsWith('xpub');
        derivationWarning = plain;
        final derivation = wallet.extendedPubkey.derivation;
        facts = [
          ImportWatchOnlyFact(
            caption: loc.importWatchOnlyKeyType,
            value: key.length < 4 ? key : key.substring(0, 4),
            badge: loc.importWatchOnlyValid,
            trailing: network,
            link: plain
                ? null
                : (
                    label: loc.importWatchOnlyShowAsXpub,
                    onTap: () => BullIdentifierSheet.show(
                      context,
                      title: loc.importWatchOnlyXpubLabel,
                      value: wallet.bip32Pubkey,
                      copyLabel: MaterialLocalizations.of(context)
                          .copyButtonLabel,
                      copiedMessage: loc.importWatchOnlyCopiedToClipboard,
                    ),
                  ),
            linkCopyValue: plain ? null : wallet.bip32Pubkey,
            linkCopiedMessage: plain
                ? null
                : loc.importWatchOnlyCopiedToClipboard,
          ),
          ImportWatchOnlyFact(
            caption: loc.importWatchOnlyScriptType,
            value: _scriptType(derivation),
            onTap: plain
                ? () => _pickDerivation(
                    context,
                    cubit,
                    derivation,
                    regtest: regtest,
                  )
                : null,
          ),
        ];
    }

    return ImportWatchOnlyDetails(
      facts: facts,
      warningTitle: derivationWarning
          ? loc.importWatchOnlyDisclaimerTitle
          : null,
      warning: derivationWarning
          ? loc.importWatchOnlyDisclaimerDescription
          : null,
      labelTitle: loc.importWatchOnlyLabel,
      labelHint: loc.importWatchOnlyRequired,
      label: wallet.label,
      onLabelChanged: cubit.updateLabel,
    );
  }

  static String _scriptType(satoshifier.Derivation derivation) =>
      '${derivation.label} (BIP${derivation.purpose.replaceAll('h', '')})';

  Future<void> _pickDerivation(
    BuildContext context,
    ImportWatchOnlyCubit cubit,
    satoshifier.Derivation selected, {
    required bool regtest,
  }) async {
    final choice = await BullBottomSheet.show<satoshifier.Derivation>(
      context: context,
      child: BullPickerSheet<satoshifier.Derivation>(
        title: context.loc.importWatchOnlySelectDerivation,
        options: [
          for (final value in satoshifier.Derivation.values)
            if (!regtest || value == satoshifier.Derivation.bip84) value,
        ],
        isSelected: (value) => value == selected,
        label: _scriptType,
        subtitle: (value) => value.acronym,
      ),
    );
    if (choice != null) cubit.onDerivationChanged(choice);
  }

  Future<void> _pickSignerDevice(
    BuildContext context,
    ImportWatchOnlyCubit cubit,
    SignerDevice? selected,
  ) async {
    final unknown = context.loc.importWatchOnlyUnknown;
    // The sheet pops null when dismissed, so "Unknown" needs its own value.
    final choice = await BullBottomSheet.show<({SignerDevice? device})>(
      context: context,
      child: BullPickerSheet<({SignerDevice? device})>(
        title: context.loc.importWatchOnlySigningDevice,
        options: [
          (device: null),
          for (final device in SignerDevice.values) (device: device),
        ],
        isSelected: (value) => value.device == selected,
        label: (value) => value.device?.displayName ?? unknown,
      ),
    );
    if (choice != null) cubit.onSignerDeviceChanged(choice.device);
  }
}
