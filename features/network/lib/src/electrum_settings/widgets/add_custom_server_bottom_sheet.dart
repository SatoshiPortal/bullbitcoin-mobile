import 'package:electrum/electrum.dart';

import '../../network_l10n.dart';
import '../presentation/electrum_settings_bloc.dart';
import '../../tor_settings/public/tor_settings_scope.dart';
import '../../tor_settings/public/tor_settings_bottom_sheet.dart';

import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, BullInfoCard, BullSettingsEntryItem, Gap;

class CustomServerInput {
  final String url;
  final bool enableSsl;

  CustomServerInput({required this.url, required this.enableSsl});
}

bool isOnionCustomServerInput(String input) {
  final parsed = ElectrumUrlParser.tryParse(input);
  return parsed != null && ElectrumServerUrl(parsed.cleanUrl).isOnion;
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
  bool _enableSsl = true;
  bool _sslAutoDetected = false;
  bool _isOnion = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onUrlChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onUrlChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onUrlChanged() {
    final input = _controller.text.trim();
    final result = ElectrumUrlParser.tryParse(input);
    final isOnion = isOnionCustomServerInput(input);
    // Only override the toggle when the URL carries an unambiguous SSL signal
    // (explicit :s/:t suffix or .onion host). Plain clearnet host:port is just
    // the default — don't override a manual user choice.
    setState(() {
      _isOnion = isOnion;
      if (isOnion) {
        _enableSsl = false;
        _sslAutoDetected = true;
      } else if (result != null && result.sslExplicit) {
        _enableSsl = result.enableSsl;
        _sslAutoDetected = true;
      } else if (_sslAutoDetected) {
        _enableSsl = true;
        _sslAutoDetected = false;
      }
    });
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      // Unfocus to close keyboard before popping (optional, just looks nicer)
      FocusScope.of(context).unfocus();

      Navigator.of(context).pop(
        CustomServerInput(url: _controller.text.trim(), enableSsl: _enableSsl),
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
      children: [
        NetworkServerUrlField(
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
        const Gap(8),
        if (!isLiquid) ...[
          NetworkServerEncryptionOption(
            label: context.loc.electrumEnableSsl,
            autoDetected: _sslAutoDetected
                ? context.loc.networkSslAutoDetected
                : null,
            value: _enableSsl,
            onChanged: _isOnion
                ? null
                : (value) {
                    setState(() {
                      _enableSsl = value;
                      _sslAutoDetected = false;
                    });
                  },
          ),
          const Gap(8),
        ],
        if (!isLiquid && _isOnion) ...[
          BullSettingsEntryItem(
            icon: Icons.vpn_lock,
            title: context.loc.torTitle,
            onTap: _openTorSettings,
          ),
          const Gap(8),
          BullInfoCard(
            description: context.loc.electrumOnionUsesTorDescription,
            tagColor: context.bull.primary,
            bgColor: context.bull.surfaceContainer,
          ),
          const Gap(8),
        ],
        NetworkServerHelp(
          message: isLiquid
              ? context.loc.electrumLiquidSslInfo
              : context.loc.electrumBitcoinServerInfo,
        ),
      ],
    );
  }
}
