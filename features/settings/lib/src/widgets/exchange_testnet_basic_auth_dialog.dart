import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullDialog,
        BullInputAction,
        BullSpacing,
        BullTextFormField,
        BullTypographyX,
        Gap;
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;

Future<void> showExchangeTestnetBasicAuthDialog(BuildContext context) =>
    _show(context, NetworkEnv.testnet);

Future<void> showRegtestBasicAuthDialog(BuildContext context) =>
    _show(context, NetworkEnv.regtest);

Future<void> _show(BuildContext context, NetworkEnv network) {
  final cubit = context.read<SettingsCubit>();
  if (cubit.state.isSuperuser != true ||
      cubit.state.storedSettings?.activeNetwork != network) {
    return Future.value();
  }
  return BullDialog.show<void>(
    context: context,
    builder: (_) =>
        BlocProvider.value(value: cubit, child: _BasicAuthDialog(network)),
  );
}

class _BasicAuthDialog extends StatefulWidget {
  final NetworkEnv network;

  const _BasicAuthDialog(this.network);

  bool get isRegtest => network == NetworkEnv.regtest;

  @override
  State<_BasicAuthDialog> createState() => _BasicAuthDialogState();
}

class _BasicAuthDialogState extends State<_BasicAuthDialog> {
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    final state = context.read<SettingsCubit>().state;
    _usernameController = TextEditingController(
      text:
          (widget.isRegtest
              ? state.regtestBasicAuthUsername
              : state.exchangeTestnetBasicAuthUsername) ??
          '',
    );
    _passwordController = TextEditingController(
      text:
          (widget.isRegtest
              ? state.regtestBasicAuthPassword
              : state.exchangeTestnetBasicAuthPassword) ??
          '',
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _save({String? username, String? password}) async {
    final cubit = context.read<SettingsCubit>();
    await (widget.isRegtest
        ? cubit.setRegtestBasicAuth(username: username, password: password)
        : cubit.setExchangeTestnetBasicAuth(
            username: username,
            password: password,
          ));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<SettingsCubit, SettingsState>(
      listenWhen: (_, state) =>
          state.isSuperuser != true ||
          state.storedSettings?.activeNetwork != widget.network,
      listener: (context, _) {
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
      },
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              namesRoute: true,
              header: true,
              child: Text(
                widget.isRegtest
                    ? context.loc.exchangeRegtestBasicAuthTitle
                    : context.loc.exchangeTestnetBasicAuthTitle,
                style: context.bullType.subtitle,
              ),
            ),
            const Gap(BullSpacing.sm),
            Text(
              widget.isRegtest
                  ? context.loc.exchangeRegtestBasicAuthDescription
                  : context.loc.exchangeTestnetBasicAuthDescription,
            ),
            const Gap(BullSpacing.md),
            BullTextFormField(
              labelText: context.loc.exchangeTestnetBasicAuthUsernameLabel,
              controller: _usernameController,
              autocorrect: false,
              enableSuggestions: false,
            ),
            const Gap(BullSpacing.sm),
            BullTextFormField(
              labelText: context.loc.exchangeTestnetBasicAuthPasswordLabel,
              controller: _passwordController,
              obscureText: _obscurePassword,
              protectValue: true,
              autocorrect: false,
              enableSuggestions: false,
              action: BullInputAction(
                icon: _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                tooltip: _obscurePassword
                    ? context.loc.exchangeTestnetBasicAuthShowPasswordTooltip
                    : context.loc.exchangeTestnetBasicAuthHidePasswordTooltip,
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
            const Gap(BullSpacing.md),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: BullSpacing.sm,
              overflowSpacing: BullSpacing.sm,
              children: [
                BullButton.secondary(
                  label: context.loc.exchangeTestnetBasicAuthClearButton,
                  onPressed: () => _save(),
                  size: BullButtonSize.small,
                  compact: true,
                ),
                BullButton.primary(
                  label: context.loc.exchangeTestnetBasicAuthSaveButton,
                  onPressed: () => _save(
                    username: _usernameController.text,
                    password: _passwordController.text,
                  ),
                  size: BullButtonSize.small,
                  compact: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
