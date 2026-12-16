import 'package:electrum/electrum.dart';

import '../../network_l10n.dart';
import '../presentation/electrum_settings_bloc.dart';
import '../../tor_settings/public/tor_settings_scope.dart';
import '../../tor_settings/public/tor_settings_bottom_sheet.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullThemeX,
        BullBottomSheet,
        BullButton,
        BullInfoCard,
        BullLowerCaseTextFormatter,
        BullSettingsEntryItem,
        BullShapesX,
        Gap,
        BullTypographyX;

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

    return BullBottomSheet.show<CustomServerInput>(
      context: context,
      child: TorSettingsScope.provideFrom(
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
    // Ensures the sheet lifts above the keyboard.
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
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

    return GestureDetector(
      excludeFromSemantics: true,
      // tap outside input to close keyboard
      behavior: .opaque,
      onTap: () => FocusScope.of(context).unfocus(),
      child: SafeArea(
        child: Padding(
          // single line to keep content above keyboard
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Form(
            key: _formKey,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Column(
                crossAxisAlignment: .start,
                mainAxisSize: .min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.loc.electrumAddCustomServer,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: context.loc.electrumCloseTooltip,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Gap(8),
                  TextFormField(
                    controller: _controller,
                    focusNode: _focusNode,
                    autofocus: true,
                    textInputAction: .done,
                    inputFormatters: [
                      // No whitespace allowed
                      FilteringTextInputFormatter.deny(RegExp(r'\s')),
                      // Force lowercase
                      BullLowerCaseTextFormatter(),
                    ],
                    style: context.bullType.body.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    decoration: InputDecoration(
                      fillColor: context.bull.surface,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          context.bullShapes.input,
                        ),
                        borderSide: BorderSide(color: context.bull.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          context.bullShapes.input,
                        ),
                        borderSide: BorderSide(color: context.bull.border),
                      ),
                      disabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          context.bullShapes.input,
                        ),
                        borderSide: BorderSide(
                          color: context.bull.border.withValues(alpha: 0.5),
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16.0,
                      ),
                      labelText: context.loc.networkServerUrl,
                      hintText: context.loc.electrumServerUrlHint(
                        isLiquid
                            ? context.loc.electrumNetworkLiquid
                            : context.loc.electrumNetworkBitcoin,
                        environment,
                      ),
                      hintStyle: context.bullType.body.copyWith(
                        color: context.bull.textMuted,
                      ),
                    ),
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) {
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
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              Text(
                                context.loc.electrumEnableSsl,
                                style: context.bullType.body,
                              ),
                              if (_sslAutoDetected) ...[
                                const Gap(2),
                                Text(
                                  context.loc.networkSslAutoDetected,
                                  style: context.bullType.label
                                      .copyWith(fontWeight: FontWeight.w400)
                                      .copyWith(
                                        color: context.bull.onSurface
                                            .withValues(alpha: 0.6),
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Semantics(
                          label: context.loc.electrumEnableSsl,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            child: Switch(
                              value: _enableSsl,
                              onChanged: _isOnion
                                  ? null
                                  : (value) {
                                      setState(() {
                                        _enableSsl = value;
                                        _sslAutoDetected =
                                            false; // user override
                                      });
                                    },
                            ),
                          ),
                        ),
                      ],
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
                  Padding(
                    padding: const EdgeInsets.only(left: 4.0),
                    child: Text(
                      isLiquid
                          ? context.loc.electrumLiquidSslInfo
                          : context.loc.electrumBitcoinServerInfo,
                      style: context.bullType.label
                          .copyWith(fontWeight: FontWeight.w400)
                          .copyWith(
                            color: context.bull.onSurface.withValues(
                              alpha: 0.6,
                            ),
                          ),
                      textAlign: .start,
                    ),
                  ),
                  const Gap(24),
                  BullButton.primary(
                    label: context.loc.electrumAddServer,
                    onPressed: _submit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
