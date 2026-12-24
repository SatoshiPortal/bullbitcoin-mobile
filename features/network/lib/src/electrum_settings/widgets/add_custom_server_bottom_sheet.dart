import 'package:primitives/primitives.dart';

import '../presentation/electrum_settings_bloc.dart';
import '../../tor_settings/public/tor_settings_scope.dart';
import '../../tor_settings/public/tor_settings_bottom_sheet.dart';

import 'package:material_ui/material_ui.dart';
import 'package:network_pages/network_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class CustomServerInput {
  final String url;
  final bool enableSsl;

  CustomServerInput({required this.url, required this.enableSsl});
}

class AddCustomServerBottomSheet extends StatefulWidget {
  const AddCustomServerBottomSheet({super.key});

  static Future<CustomServerInput?> show(BuildContext context) {
    final bloc = context.read<ElectrumSettingsBloc>();

    return showNetworkServerSheet<CustomServerInput>(
      context,
      TorSettingsScope.provideFrom(
        context: context,
        child: BlocProvider.value(
          value: bloc,
          child: const AddCustomServerBottomSheet(),
        ),
      ),
    );
  }

  @override
  State<AddCustomServerBottomSheet> createState() =>
      _AddCustomServerBottomSheetState();
}

class _AddCustomServerBottomSheetState
    extends State<AddCustomServerBottomSheet> {
  String _value = '';
  ElectrumUrlValidationError? _error;

  void _submit(bool enableSsl) {
    final input = _value.trim();
    try {
      ElectrumUrlParser.parse(input);
    } on ElectrumUrlValidationError catch (error) {
      setState(() => _error = error);
      return;
    }
    setState(() => _error = null);
    // Unfocus to close keyboard before popping (optional, just looks nicer)
    FocusScope.of(context).unfocus();
    Navigator.of(context)
        .pop(CustomServerInput(url: input, enableSsl: enableSsl));
  }

  @override
  Widget build(BuildContext context) {
    final isLiquid = context.select(
      (ElectrumSettingsBloc bloc) => bloc.state.isLiquid,
    );
    return ElectrumAddServerSheet(
      isLiquid: isLiquid,
      value: _value,
      onChanged: (value) => _value = value,
      error: _error,
      onSubmit: _submit,
      onClose: () => Navigator.of(context).pop(),
      onOpenTor: () => TorSettingsBottomSheet.show(context),
    );
  }
}
