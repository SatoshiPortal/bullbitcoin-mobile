import 'package:bull_ui/bull_ui.dart';

import 'network_server_sheet.dart';
import '../generated/l10n/network_localizations.dart';

/// What the Mempool address check found wrong with the entered address.
enum MempoolServerInputError { empty, invalidUrl }

/// The Mempool custom-server sheet (prototype `st-mempool-add`).
///
/// The sheet owns its text controller, its focus and the encryption switch,
/// and words the form from the bull_ui catalog. The caller owns the entered
/// [value]: it passes the [error] its check found, the [failure] message of a
/// rejected save and whether the server is being [validating], and
/// [suggestSsl] answers the SSL setting its server rules derive from an
/// address. The sheet asks it on every edit, so the choice is already current
/// when the form is submitted, and hands that choice to [onSubmit].
class MempoolAddServerSheet extends StatefulWidget {
  final String value;
  final ValueChanged<String> onChanged;
  final MempoolServerInputError? error;
  final bool? Function(String address) suggestSsl;
  final String? failure;
  final bool validating;
  final ValueChanged<bool> onSubmit;
  final VoidCallback? onClose;

  const MempoolAddServerSheet({
    super.key,
    required this.value,
    required this.onChanged,
    required this.error,
    required this.suggestSsl,
    required this.failure,
    required this.validating,
    required this.onSubmit,
    required this.onClose,
  });

  @override
  State<MempoolAddServerSheet> createState() => _MempoolAddServerSheetState();
}

class _MempoolAddServerSheetState extends State<MempoolAddServerSheet> {
  late final _controller = TextEditingController(text: widget.value);
  final _focusNode = FocusNode();
  bool _enableSsl = true;
  bool _autoDetected = false;

  @override
  void initState() {
    super.initState();
    _applyDetected();
    _controller.addListener(() => setState(_applyDetected));
  }

  @override
  void didUpdateWidget(MempoolAddServerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController(oldWidget.value);
  }

  void _applyDetected() {
    final input = _controller.text.trim();
    if (input.isEmpty) return;
    final suggested = widget.suggestSsl(input);
    if (suggested == null) return;
    _enableSsl = suggested;
    _autoDetected = true;
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _syncController(String previous) {
    // A value the caller changed replaces the text; an empty value never
    // erases what the user typed beyond the value the caller last set.
    if (widget.value == previous || widget.value == _controller.text) return;
    if (widget.value.isEmpty && _controller.text != previous) return;
    _controller.text = widget.value;
  }

  void _submit() => widget.onSubmit(_enableSsl);

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    return NetworkServerForm(
      header: NetworkServerSheetHeader(
        title: copy.mempoolCustomServerAdd,
        closeLabel: copy.mempoolServerCancel,
        onClose: widget.onClose,
      ),
      submit: NetworkServerSubmitButton(
        label: copy.networkServerSave,
        onSubmit: _submit,
        loading: widget.validating,
      ),
      introduction: NetworkServerIntroduction(
        description: copy.mempoolCustomServerBottomSheetDescription,
      ),
      url: NetworkServerUrlField(
        controller: _controller,
        focusNode: _focusNode,
        label: copy.networkServerUrl,
        hint: 'mempool.example.com',
        errorMaxLines: 3,
        errorText: switch (widget.error) {
          MempoolServerInputError.empty => copy.mempoolCustomServerUrlEmpty,
          _ => null,
        },
        onSubmit: _submit,
        onChanged: widget.onChanged,
      ),
      encryption: NetworkServerEncryptionOption(
        label: copy.mempoolCustomServerUseSsl,
        autoDetected: _autoDetected
            ? copy.mempoolCustomServerSslAutoDetected
            : null,
        caption: copy.mempoolCustomServerSslHelpText,
        value: _enableSsl,
        onChanged: (value) => setState(() {
          _enableSsl = value;
          _autoDetected = false;
        }),
      ),
      children: [
        if (widget.error == MempoolServerInputError.invalidUrl)
          NetworkServerFailureNotice(message: copy.mempoolErrorInvalidUrl)
        else if (widget.failure case final message?)
          NetworkServerFailureNotice(message: message),
      ],
    );
  }
}
