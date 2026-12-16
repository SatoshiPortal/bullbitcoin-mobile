import 'package:mempool/mempool.dart';

import '../../network_l10n.dart';
import '../presentation/mempool_settings_cubit.dart';
import '../presentation/mempool_settings_failure_l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, BullShapesX, Gap, BullTypographyX;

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
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  final _focusNode = FocusNode();
  bool _isValidating = false;
  String? _errorMessage;
  bool _enableSsl = true;
  bool _sslAutoDetected = false;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController();
    _urlController.addListener(_onUrlChanged);
  }

  void _onUrlChanged() {
    final input = _urlController.text.trim();
    if (input.isEmpty) return;

    final suggestedSsl = MempoolServer.suggestedSsl(input);
    if (suggestedSsl != null) {
      setState(() {
        _enableSsl = suggestedSsl;
        _sslAutoDetected = true;
      });
    }
  }

  @override
  void dispose() {
    _urlController.removeListener(_onUrlChanged);
    _urlController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _saveServer() async {
    setState(() => _errorMessage = null);

    if (_formKey.currentState?.validate() != true) {
      return;
    }

    final url = _urlController.text.trim();

    setState(() => _isValidating = true);

    final success = await context.read<MempoolSettingsCubit>().setCustomServer(
      url,
      enableSsl: _enableSsl,
    );

    if (!mounted) return;

    setState(() => _isValidating = false);

    if (success) {
      Navigator.of(context).pop(true);
    } else {
      final failure = context.read<MempoolSettingsCubit>().state.failure;
      setState(() {
        _errorMessage =
            failure?.toTranslated(context) ??
            context.loc.mempoolCustomServerSaveFailed;
      });
      context.read<MempoolSettingsCubit>().clearError();
    }
  }

  @override
  Widget build(BuildContext context) {
    return NetworkServerForm(
      formKey: _formKey,
      header: NetworkServerSheetHeader(
        title: context.loc.mempoolCustomServerAdd,
        closeLabel: context.loc.cancel,
        onClose: _isValidating ? null : () => Navigator.of(context).pop(),
      ),
      submit: NetworkServerSubmitButton(
        label: context.loc.save,
        onSubmit: _saveServer,
        loading: _isValidating,
      ),
      children: [
        NetworkServerIntroduction(
          description: context.loc.mempoolCustomServerBottomSheetDescription,
          info: context.loc.mempoolCustomServerInfoDescription,
        ),
        NetworkServerUrlField(
          controller: _urlController,
          focusNode: _focusNode,
          label: context.loc.networkServerUrl,
          hint: 'https://mempool.space',
          errorMaxLines: 3,
          onSubmit: _saveServer,
          validate: (v) {
            final input = v?.trim() ?? '';
            if (input.isEmpty) {
              return context.loc.mempoolCustomServerUrlEmpty;
            }
            return null;
          },
        ),
        const Gap(8),
        NetworkServerEncryptionOption(
          label: context.loc.mempoolCustomServerUseSsl,
          autoDetected: _sslAutoDetected
              ? context.loc.mempoolCustomServerSslAutoDetected
              : null,
          value: _enableSsl,
          onChanged: (value) {
            setState(() {
              _enableSsl = value;
              _sslAutoDetected = false;
            });
          },
        ),
        const Gap(8),
        NetworkServerHelp(message: context.loc.mempoolCustomServerSslHelpText),
        if (_errorMessage case final errorMessage?) ...[
          const Gap(16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.bull.errorContainer,
              borderRadius: BorderRadius.circular(context.bullShapes.card),
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline, color: context.bull.error, size: 20),
                const Gap(8),
                Expanded(
                  child: Text(
                    errorMessage,
                    style: context.bullType.label
                        .copyWith(fontWeight: FontWeight.w400)
                        .copyWith(color: context.bull.error),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
