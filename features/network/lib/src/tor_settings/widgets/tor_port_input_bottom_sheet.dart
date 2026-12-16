import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'
    show Form, FormState, InputDecoration, TextFormField;

import '../../network_l10n.dart';

final class TorPortInputBottomSheet extends StatefulWidget {
  final int currentPort;

  const TorPortInputBottomSheet({super.key, required this.currentPort});

  static Future<int?> show(BuildContext context, int currentPort) =>
      BullBottomSheet.show<int>(
        context: context,
        child: TorPortInputBottomSheet(currentPort: currentPort),
      );

  @override
  State<TorPortInputBottomSheet> createState() =>
      _TorPortInputBottomSheetState();
}

final class _TorPortInputBottomSheetState
    extends State<TorPortInputBottomSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _controller = TextEditingController(
    text: widget.currentPort.toString(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validatePort(String? value) {
    final loc = context.loc;
    if (value == null || value.isEmpty) {
      return loc.torSettingsPortValidationEmpty;
    }
    final port = int.tryParse(value);
    if (port == null) return loc.torSettingsPortValidationInvalid;
    if (port < 1 || port > 65535) return loc.torSettingsPortValidationRange;
    return null;
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true) return;
    if (int.tryParse(_controller.text) case final port?) {
      Navigator.pop(context, port);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    return BullSheetContent(
      title: loc.torSettingsProxyPort,
      body: BullKeyboardActions(
        doneText: loc.doneButton,
        disableScroll: true,
        onDone: _submit,
        child: Form(
          key: _formKey,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: BullSpacing.md),
            child: TextFormField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: loc.torSettingsPortNumber,
                hintText: loc.torSettingsPortHint,
                helperText: loc.torSettingsLocalProxyPortHelper,
              ),
              validator: _validatePort,
              onFieldSubmitted: (_) => _submit(),
            ),
          ),
        ),
      ),
      footer: BullButton.primary(
        label: loc.torSettingsSaveButton,
        uppercase: true,
        onPressed: _submit,
      ),
    );
  }
}
