import 'package:mempool/mempool.dart';

import '../../network_l10n.dart';
import '../presentation/mempool_settings_cubit.dart';
import '../presentation/mempool_settings_failure_l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:network_pages/network_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class SetCustomServerBottomSheet extends StatefulWidget {
  const SetCustomServerBottomSheet({super.key});

  static Future<bool?> show(BuildContext context) {
    final cubit = context.read<MempoolSettingsCubit>();

    return showNetworkServerSheet<bool>(
      context,
      BlocProvider.value(
        value: cubit,
        child: const SetCustomServerBottomSheet(),
      ),
    );
  }

  @override
  State<SetCustomServerBottomSheet> createState() =>
      _SetCustomServerBottomSheetState();
}

class _SetCustomServerBottomSheetState
    extends State<SetCustomServerBottomSheet> {
  String _value = '';
  MempoolServerInputError? _error;
  bool _isValidating = false;
  String? _errorMessage;

  Future<void> _saveServer(bool enableSsl) async {
    setState(() => _errorMessage = null);

    final url = _value.trim();
    final error = url.isEmpty ? MempoolServerInputError.empty : null;
    setState(() => _error = error);
    if (error != null) {
      return;
    }

    setState(() => _isValidating = true);

    final success = await context.read<MempoolSettingsCubit>().setCustomServer(
      url,
      enableSsl: enableSsl,
    );

    if (!mounted) return;

    setState(() => _isValidating = false);

    if (success) {
      Navigator.of(context).pop(true);
    } else {
      final failure = context.read<MempoolSettingsCubit>().state.failure;
      setState(() {
        if (failure is MempoolInvalidUrlFailure) {
          _error = MempoolServerInputError.invalidUrl;
        } else {
          _errorMessage =
              failure?.toTranslated(context) ??
              context.loc.mempoolCustomServerSaveFailed;
        }
      });
      context.read<MempoolSettingsCubit>().clearError();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MempoolAddServerSheet(
      value: _value,
      onChanged: (value) => setState(() => _value = value),
      error: _error,
      suggestSsl: MempoolServer.suggestedSsl,
      failure: _errorMessage,
      validating: _isValidating,
      onSubmit: _saveServer,
      onClose: _isValidating ? null : () => Navigator.of(context).pop(),
    );
  }
}
