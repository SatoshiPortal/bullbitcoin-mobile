import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/recoverbull_server_url.dart';
import '../domain/usecases/manage_backup_settings_usecase.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';

/// Bottom sheet for changing the RecoverBull key server URL during vault setup.
final class KeyServerUrlSheet extends StatefulWidget {
  final VaultFlowCubit cubit;

  const KeyServerUrlSheet({super.key, required this.cubit});

  static Future<void> show(BuildContext context) {
    final cubit = context.read<VaultFlowCubit>();
    return BullBottomSheet.show<void>(
      context: context,
      avoidKeyboard: true,
      child: KeyServerUrlSheet(cubit: cubit),
    );
  }

  @override
  State<KeyServerUrlSheet> createState() => _KeyServerUrlSheetState();
}

final class _KeyServerUrlSheetState extends State<KeyServerUrlSheet> {
  final _formKey = GlobalKey<FormState>();
  final _focusNode = FocusNode(debugLabel: 'key server url');
  late final TextEditingController _urlController;
  bool _saving = false;
  bool _showSaveFailure = false;

  @override
  void initState() {
    super.initState();
    final initial =
        widget.cubit.state.settings?.server.toString() ??
        recoverBullDefaultServerUrl;
    _urlController = TextEditingController(text: initial);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String? _validateUrl(BuildContext context, String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return context.loc.recoverbullSettingsUrlRequired;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return context.loc.recoverbullSettingsUrlInvalid;
    if (uri.scheme != 'http') {
      return context.loc.recoverbullSettingsUrlMustBeHttp;
    }
    if (!uri.host.toLowerCase().endsWith('.onion')) {
      return context.loc.recoverbullSettingsUrlMustBeOnion;
    }
    if (!isValidRecoverBullServerUrl(uri)) {
      return context.loc.recoverbullSettingsUrlInvalid;
    }
    return null;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await _saveUrl(_urlController.text.trim());
  }

  Future<void> _resetToDefault() async {
    _urlController.value = const TextEditingValue(
      text: recoverBullDefaultServerUrl,
      selection: TextSelection.collapsed(
        offset: recoverBullDefaultServerUrl.length,
      ),
    );
    _formKey.currentState?.validate();
    await _saveUrl(recoverBullDefaultServerUrl);
  }

  Future<void> _saveUrl(String url) async {
    if (_saving || widget.cubit.state.busy) return;
    final route = ModalRoute.of(context);
    _focusNode.unfocus();
    setState(() {
      _saving = true;
      _showSaveFailure = true;
    });
    await widget.cubit.settings(ChangeBackupServer(url));
    if (!mounted) return;
    setState(() => _saving = false);
    if (widget.cubit.state.failure == null && route?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  void _close() {
    _focusNode.unfocus();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    return BlocBuilder<VaultFlowCubit, VaultFlowState>(
      bloc: widget.cubit,
      builder: (context, state) {
        final busy = _saving || state.busy;
        final canEdit = state.settings?.serverEditable ?? true;
        final failure = _showSaveFailure ? state.failure : null;
        final savedServer =
            state.settings?.server.toString() ?? recoverBullDefaultServerUrl;
        final isDefault =
            _urlController.text.trim() == recoverBullDefaultServerUrl &&
            savedServer == recoverBullDefaultServerUrl;
        return BullSheetContent(
          title: loc.recoverbullSettingsKeyServerUrl,
          namesRoute: true,
          close: BullSheetCloseAction(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: _close,
          ),
          body: Padding(
            padding: const EdgeInsets.only(
              top: BullSpacing.sm,
              bottom: BullSpacing.md,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BullTextFormField(
                    labelText: loc.recoverbullServerUrl,
                    hintText: loc.recoverbullSettingsUrlHint,
                    controller: _urlController,
                    focusNode: _focusNode,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    disabled: busy || !canEdit,
                    validator: (value) => _validateUrl(context, value),
                    onChanged: (_) => setState(() {
                      if (_showSaveFailure) _showSaveFailure = false;
                    }),
                    onFieldSubmitted: (_) => unawaited(_save()),
                  ),
                  if (failure != null) ...[
                    const Gap(BullSpacing.sm),
                    BullNotice(
                      tone: BullNoticeTone.error,
                      body: failure.toTranslated(context),
                    ),
                  ],
                ],
              ),
            ),
          ),
          footer: BullActionStack(
            primary: BullStackAction(
              label: loc.recoverbullSettingsSave,
              onPressed: busy || !canEdit ? null : () => unawaited(_save()),
            ),
            secondary: [
              if (!isDefault && canEdit)
                BullStackAction(
                  label: loc.recoverbullServerDefaultValue,
                  onPressed: busy ? null : () => unawaited(_resetToDefault()),
                ),
            ],
          ),
        );
      },
    );
  }
}
