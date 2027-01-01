import 'dart:async';

import 'package:label_editor/label_editor.dart' show LabelEditor;
import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAddressNumberRow,
        ReceiveAdvancedSettingsSheet,
        ReceiveAdvancedSettingsTile,
        ReceiveLabelsField,
        ReceiveNewAddressTile,
        ReceiveNoteError,
        ReceiveNoteForbiddenCharacter,
        ReceiveNoteTooLong,
        ReceiveWalletChoice,
        ReceiveWalletField;
import 'package:receive/src/receive_localizations.dart';
import 'package:receive/receive.dart';
import 'package:labels/labels.dart'
    show NoteForbiddenCharacter, NoteTooLong, NoteValidator;
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/widgets/receive_address_verification.dart';
import 'package:receive/src/widgets/receive_payjoin_toggle_button.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sync/sync.dart' show Keychain;

class ReceiveAdvancedSettingsLink extends StatelessWidget {
  final void Function(BuildContext)? openPayjoinSettings;

  /// A settings row inside an already opened "More options" section, instead
  /// of the "More options" disclosure itself.
  final bool tile;

  const ReceiveAdvancedSettingsLink({
    super.key,
    this.openPayjoinSettings,
    this.tile = false,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ReceiveBloc>().state;
    final summary = state.advancedOptions.summary;
    return ReceiveAdvancedSettingsTile(
      walletLabel: summary.contains(ReceiveAdvancedSummaryPart.wallet)
          ? state.wallet?.displayLabel(context)
          : null,
      payjoinOn: summary.contains(ReceiveAdvancedSummaryPart.payjoin),
      hasMessage: summary.contains(ReceiveAdvancedSummaryPart.message),
      publicDescription: state.isLightning,
      link: !tile,
      onPressed: () => ReceiveAdvancedSettings.show(
        context,
        openPayjoinSettings: openPayjoinSettings,
      ),
    );
  }
}

class ReceiveAdvancedSettings extends StatefulWidget {
  final void Function(BuildContext)? openPayjoinSettings;

  /// Drawn inside the QR page's "More options" (prototype `r-btc-more`):
  /// no title, no wallet choice (it sits above the QR), and the address
  /// shown by its number with a New address action.
  final bool inline;

  /// The requested amount, drawn between the private label and the address.
  final Widget? amount;

  const ReceiveAdvancedSettings({
    super.key,
    this.openPayjoinSettings,
    this.inline = false,
    this.amount,
  });

  static Future<void> show(
    BuildContext context, {
    void Function(BuildContext)? openPayjoinSettings,
  }) async {
    final bloc = context.read<ReceiveBloc>();
    await ReceiveAdvancedSettingsSheet.show(
      context,
      child: BlocProvider.value(
        value: bloc,
        child: ReceiveAdvancedSettings(
          openPayjoinSettings: openPayjoinSettings,
        ),
      ),
    );
    if (!bloc.isClosed) bloc.add(const ReceiveNoteSaved());
  }

  @override
  State<ReceiveAdvancedSettings> createState() =>
      _ReceiveAdvancedSettingsState();
}

class _ReceiveAdvancedSettingsState extends State<ReceiveAdvancedSettings> {
  late final TextEditingController _message;
  Set<String> _suggestions = {};
  ReceiveNoteError? _messageError;
  final _messageFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    final bloc = context.read<ReceiveBloc>();
    _message = TextEditingController(text: bloc.state.note);
    bloc.fetchDistinctLabels().then((suggestions) {
      if (mounted) setState(() => _suggestions = suggestions);
    });
    _messageFocus.addListener(() {
      if (!_messageFocus.hasFocus && mounted && !widget.inline) {
        context.read<ReceiveBloc>().add(const ReceiveNoteSaved());
      }
    });
  }

  @override
  void dispose() {
    _message.dispose();
    _messageFocus.dispose();
    super.dispose();
  }

  ReceiveNoteError? _validate(String value) => switch (NoteValidator.validate(
    value,
  )) {
    NoteTooLong(:final maxLength) => ReceiveNoteTooLong(maxLength: maxLength),
    NoteForbiddenCharacter(:final character) => ReceiveNoteForbiddenCharacter(
      character,
    ),
    null => null,
  };

  void _changeMessage(String value) {
    setState(() => _messageError = _validate(value));
    if (_messageError == null) {
      context.read<ReceiveBloc>().add(ReceiveNoteChanged(value));
    }
  }

  void _submitMessage(String value) {
    final note = value.trim();
    if (_validate(note) != null) return;
    final bloc = context.read<ReceiveBloc>()
      ..add(ReceiveNoteChanged(note))
      ..add(const ReceiveNoteSaved());
    _messageFocus.unfocus();
    if (note.isEmpty || bloc.isClosed) return;
    setState(() => _suggestions = {note, ..._suggestions});
  }

  Future<void> _manageLabels(ReceiveState state) {
    final bloc = context.read<ReceiveBloc>();
    Future<bool> change(ReceiveEvent Function(void Function(bool)) event) {
      final done = Completer<bool>();
      bloc.add(event(done.complete));
      return done.future;
    }

    return LabelEditor.manage(
      context,
      labels: state.addressLabels,
      suggestionsFuture: bloc.fetchDistinctLabels(),
      onAdd: (label) => change((done) => ReceiveAddressLabelAdded(label, done)),
      onRemove: (label) =>
          change((done) => ReceiveAddressLabelRemoved(label, done)),
    );
  }

  Future<void> _pickWallet(ReceiveState state) =>
      pickReceiveWallet(context, state);

  void _newAddress() =>
      context.read<ReceiveBloc>().add(const ReceiveNewAddressGenerated());

  Widget _addressRow(ReceiveState state) {
    final address = state.shownAddress;
    final path = state.wallet?.derivationPath;
    final chain = address?.keyChain == Keychain.internal ? '1' : '0';
    return ReceiveAddressNumberRow(
      addressIndex: address?.index,
      path: address == null || path == null
          ? null
          : '$path/$chain/${address.index}',
      onNewAddress: _newAddress,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ReceiveBloc>().state;
    final wallet = state.wallet;
    final inline = widget.inline;
    return BlocListener<ReceiveBloc, ReceiveState>(
      listenWhen: (previous, current) => previous.note != current.note,
      listener: (context, next) {
        if (!_messageFocus.hasFocus && _message.text != next.note) {
          _message.text = next.note;
        }
      },
      child: ReceiveAdvancedSettingsSheet(
        inline: inline,
        onClose: () => Navigator.of(context).pop(),
        wallet: state.advancedOptions.showWalletPicker
            ? ReceiveWalletChoice(
                label: wallet?.displayLabel(context),
                signsLocally: wallet?.signsLocally == true,
                onPick: () => _pickWallet(state),
              )
            : null,
        message: _message,
        messageFocus: _messageFocus,
        messageReadOnly: state.creatingSwap,
        messageError: _messageError,
        publicDescription: state.isLightning,
        onMessageChanged: _changeMessage,
        onMessageSubmitted: _submitMessage,
        suggestions: _suggestions,
        payjoin: state.advancedOptions.showPayjoin
            ? ReceivePayjoinToggleTile(
                topGap: 0,
                onLongPress: switch (widget.openPayjoinSettings) {
                  final open? => () => open(context),
                  null => null,
                },
              )
            : null,
        amount: widget.amount,
        labels: inline
            ? ReceiveLabelsField(
                labels: state.addressLabels,
                onTap: state.shownAddress == null
                    ? null
                    : () => _manageLabels(state),
              )
            : null,
        newAddress: !state.advancedOptions.showNewAddress
            ? null
            : inline || state.shownAddress != null
            ? _addressRow(state)
            : ReceiveNewAddressTile(
                address: state.addressOrInvoiceOnly,
                onTap: _newAddress,
              ),
        verification:
            state.advancedOptions.showNewAddress &&
                state.advancedOptions.showHardwareVerification
            ? switch (wallet?.signerDevice) {
                final device? when device.isLedger =>
                  const VerifyAddressOnLedgerButton(),
                final device? when device.isBitBox =>
                  const VerifyAddressOnBitBoxButton(),
                _ => null,
              }
            : null,
      ),
    );
  }
}

/// Opens the choice of wallet that receives on Bitcoin.
Future<void> pickReceiveWallet(BuildContext context, ReceiveState state) async {
  final bloc = context.read<ReceiveBloc>();
  await BullBottomSheet.show<void>(
    context: context,
    child: BullPickerSheet(
      title: context.loc.receiveInto,
      options: state.wallets,
      isSelected: (wallet) => wallet.id == state.wallet?.id,
      label: (wallet) => wallet.displayLabel(context),
      onSelected: (sheetContext, wallet) {
        Navigator.of(sheetContext).pop();
        if (!bloc.isClosed && bloc.state.type == ReceiveType.bitcoin) {
          bloc.add(ReceiveBitcoinStarted(wallet));
        }
      },
    ),
  );
}

/// The wallet that receives, above the QR when there is a choice (prototype
/// `r-btc-multi`): a field that opens the wallet list.
class ReceiveWalletPickerField extends StatelessWidget {
  const ReceiveWalletPickerField({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ReceiveBloc>().state;
    final wallet = state.wallet;
    if (!state.advancedOptions.showWalletPicker || wallet == null) {
      return const SizedBox.shrink();
    }
    return ReceiveWalletField(
      label: wallet.displayLabel(context),
      onPick: () => pickReceiveWallet(context, state),
    );
  }
}
