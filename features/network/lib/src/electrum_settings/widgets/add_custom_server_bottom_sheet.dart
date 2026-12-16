import 'package:electrum/electrum.dart' show ElectrumEnvironment;
import 'package:primitives/primitives.dart';

import '../../network_l10n.dart';
import '../presentation/electrum_settings_bloc.dart';
import '../../tor_settings/public/tor_settings_scope.dart';
import '../../tor_settings/public/tor_settings_bottom_sheet.dart';

import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/pages.dart';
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
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  ElectrumEncryptionDraft _ssl = (enabled: true, detected: false, onion: false);

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onUrlChanged(String value) {
    setState(() => _ssl = updateElectrumEncryption(_ssl, value));
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      // Unfocus to close keyboard before popping (optional, just looks nicer)
      FocusScope.of(context).unfocus();

      Navigator.of(context).pop(
        CustomServerInput(
          url: _controller.text.trim(),
          enableSsl: _ssl.enabled,
        ),
      );
    }
  }

  Future<void> _openTorSettings() {
    // Android Back may hide the keyboard while leaving the field focused.
    // Don't let the Navigator restore that stale focus when Tor closes.
    if (MediaQuery.viewInsetsOf(context).bottom == 0) {
      _focusNode.unfocus();
    }
    return TorSettingsBottomSheet.show(context);
  }

  @override
  Widget build(BuildContext context) {
    final isLiquid = context.select(
      (ElectrumSettingsBloc bloc) => bloc.state.isLiquid,
    );
    final environment = context.select(
      (ElectrumSettingsBloc bloc) => switch (bloc.state.environment) {
        ElectrumEnvironment.mainnet => context.loc.electrumMainnet,
        ElectrumEnvironment.testnet => context.loc.electrumTestnet,
        ElectrumEnvironment.regtest => context.loc.electrumRegtest,
        null => context.loc.oopsSomethingWentWrong,
      },
    );

    return NetworkServerForm(
      formKey: _formKey,
      header: NetworkServerSheetHeader(
        title: context.loc.electrumAddCustomServer,
        closeLabel: context.loc.electrumCloseTooltip,
        onClose: () => Navigator.of(context).pop(),
      ),
      submit: NetworkServerSubmitButton(
        label: context.loc.electrumAddServer,
        onSubmit: _submit,
      ),
      url: NetworkServerUrlField(
        controller: _controller,
        focusNode: _focusNode,
        label: context.loc.networkServerUrl,
        hint: context.loc.electrumServerUrlHint(
          isLiquid
              ? context.loc.electrumNetworkLiquid
              : context.loc.electrumNetworkBitcoin,
          environment,
        ),
        onSubmit: _submit,
        onChanged: _onUrlChanged,
        validate: (v) {
          final input = v?.trim() ?? '';
          try {
            ElectrumUrlParser.parse(input);
            return null;
          } on ElectrumUrlValidationError catch (error) {
            return switch (error) {
              ElectrumUrlValidationError.empty =>
                context.loc.electrumEmptyFieldError,
              ElectrumUrlValidationError.hasProtocol =>
                context.loc.electrumProtocolError,
              ElectrumUrlValidationError.invalidFormat =>
                context.loc.electrumFormatError,
            };
          }
        },
      ),
      encryption: isLiquid
          ? null
          : NetworkServerEncryptionOption(
              label: context.loc.electrumEnableSsl,
              autoDetected: _ssl.detected
                  ? context.loc.networkSslAutoDetected
                  : null,
              value: _ssl.enabled,
              onChanged: _ssl.onion
                  ? null
                  : (value) {
                      setState(() {
                        _ssl = (enabled: value, detected: false, onion: false);
                      });
                    },
            ),
      children: [
        if (!isLiquid && _ssl.onion)
          NetworkOnionHint(
            title: context.loc.torTitle,
            onOpenTor: _openTorSettings,
            description: context.loc.electrumOnionUsesTorDescription,
          ),
        NetworkServerHelp(
          message: isLiquid
              ? context.loc.electrumLiquidSslInfo
              : context.loc.electrumBitcoinServerInfo,
        ),
      ],
    );
  }
}
