import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

import 'network_server_sheet.dart';
import '../generated/l10n/network_localizations.dart';

/// The Electrum custom-server sheet (prototype `st-electrum-add`).
///
/// The sheet owns its text controller, its focus and the encryption switch,
/// and words the form from the bull_ui catalog. The caller owns the entered
/// [value] and its validation: it passes the [error] its validator found, and
/// receives the encryption choice when the form is submitted.
class ElectrumAddServerSheet extends StatefulWidget {
  final bool isLiquid;
  final String value;
  final ValueChanged<String> onChanged;
  final ElectrumUrlValidationError? error;
  final ValueChanged<bool> onSubmit;
  final VoidCallback onClose;
  final VoidCallback onOpenTor;

  const ElectrumAddServerSheet({
    super.key,
    required this.isLiquid,
    required this.value,
    required this.onChanged,
    required this.error,
    required this.onSubmit,
    required this.onClose,
    required this.onOpenTor,
  });

  @override
  State<ElectrumAddServerSheet> createState() => _ElectrumAddServerSheetState();
}

class _ElectrumAddServerSheetState extends State<ElectrumAddServerSheet> {
  final _focusNode = FocusNode();
  late final _controller = TextEditingController(text: widget.value);
  ElectrumEncryptionDraft _ssl = (enabled: true, detected: false, onion: false);

  @override
  void initState() {
    super.initState();
    _ssl = updateElectrumEncryption(_ssl, widget.value);
  }

  @override
  void didUpdateWidget(ElectrumAddServerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A value the caller changed replaces the text; an empty value never
    // erases what the user typed beyond the value the caller last set.
    if (widget.value == oldWidget.value || widget.value == _controller.text) {
      return;
    }
    if (widget.value.isEmpty && _controller.text != oldWidget.value) return;
    _controller.text = widget.value;
    _ssl = updateElectrumEncryption(_ssl, widget.value);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() => _ssl = updateElectrumEncryption(_ssl, value));
    widget.onChanged(value);
  }

  void _submit() => widget.onSubmit(_ssl.enabled);

  void _openTor() {
    // Android Back may hide the keyboard while leaving the field focused.
    // Don't let the Navigator restore that stale focus when Tor closes.
    if (MediaQuery.viewInsetsOf(context).bottom == 0) {
      _focusNode.unfocus();
    }
    widget.onOpenTor();
  }

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    final error = switch (widget.error) {
      null => null,
      ElectrumUrlValidationError.empty => copy.electrumEmptyFieldError,
      ElectrumUrlValidationError.hasProtocol => copy.electrumProtocolError,
      ElectrumUrlValidationError.invalidFormat => copy.electrumFormatError,
    };
    return NetworkServerForm(
      header: NetworkServerSheetHeader(
        title: copy.electrumAddCustomServer,
        closeLabel: copy.electrumCloseTooltip,
        onClose: widget.onClose,
      ),
      submit: NetworkServerSubmitButton(
        label: copy.electrumAddServer,
        onSubmit: _submit,
      ),
      url: NetworkServerUrlField(
        controller: _controller,
        focusNode: _focusNode,
        label: copy.networkServerUrl,
        hint: copy.electrumServerAddressHint,
        errorText: error,
        onSubmit: _submit,
        onChanged: _onChanged,
      ),
      encryption: widget.isLiquid
          ? null
          : NetworkServerEncryptionOption(
              label: copy.electrumEnableSsl,
              autoDetected: _ssl.detected ? copy.networkSslAutoDetected : null,
              value: _ssl.enabled,
              onChanged: _ssl.onion
                  ? null
                  : (value) => setState(
                      () => _ssl = (
                        enabled: value,
                        detected: false,
                        onion: false,
                      ),
                    ),
            ),
      children: [
        if (!widget.isLiquid && _ssl.onion)
          NetworkOnionHint(onOpenTor: _openTor),
        if (widget.isLiquid)
          NetworkServerHelp(message: copy.electrumLiquidSslInfo),
      ],
    );
  }
}
