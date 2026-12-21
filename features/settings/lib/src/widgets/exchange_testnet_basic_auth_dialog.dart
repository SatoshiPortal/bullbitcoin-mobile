import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullDialog,
        BullSpacing,
        BullTextFormField,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;

Future<void> showExchangeTestnetBasicAuthDialog(BuildContext context) {
  final cubit = context.read<SettingsCubit>();
  if (cubit.state.isSuperuser != true ||
      cubit.state.storedSettings?.activeNetwork != NetworkEnv.testnet) {
    return Future.value();
  }
  return BullDialog.show<void>(
    context: context,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: const _ExchangeTestnetBasicAuthDialog(),
    ),
  );
}

class _ExchangeTestnetBasicAuthDialog extends StatefulWidget {
  const _ExchangeTestnetBasicAuthDialog();

  @override
  State<_ExchangeTestnetBasicAuthDialog> createState() =>
      _ExchangeTestnetBasicAuthDialogState();
}

class _ExchangeTestnetBasicAuthDialogState
    extends State<_ExchangeTestnetBasicAuthDialog> {
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    final state = context.read<SettingsCubit>().state;
    _usernameController = TextEditingController(
      text: state.exchangeTestnetBasicAuthUsername ?? '',
    );
    _passwordController = TextEditingController(
      text: state.exchangeTestnetBasicAuthPassword ?? '',
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SettingsCubit>().state;
    if (state.isSuperuser != true ||
        state.storedSettings?.activeNetwork != NetworkEnv.testnet) {
      return const SizedBox.shrink();
    }
    final colors = context.bull;
    return Semantics(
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
              context.loc.exchangeTestnetBasicAuthTitle,
              style: context.bullType.subtitle,
            ),
          ),
          const Gap(12),
          Text(context.loc.exchangeTestnetBasicAuthDescription),
          const Gap(16),
          ExcludeSemantics(
            child: Text(
              context.loc.exchangeTestnetBasicAuthUsernameLabel,
              style: context.bullType.caption.copyWith(color: colors.textMuted),
            ),
          ),
          const Gap(BullSpacing.xs),
          Semantics(
            label: context.loc.exchangeTestnetBasicAuthUsernameLabel,
            child: BullTextFormField(
              controller: _usernameController,
              autocorrect: false,
              enableSuggestions: false,
            ),
          ),
          const Gap(12),
          ExcludeSemantics(
            child: Text(
              context.loc.exchangeTestnetBasicAuthPasswordLabel,
              style: context.bullType.caption.copyWith(color: colors.textMuted),
            ),
          ),
          const Gap(BullSpacing.xs),
          Semantics(
            label: context.loc.exchangeTestnetBasicAuthPasswordLabel,
            child: BullTextFormField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              autocorrect: false,
              enableSuggestions: false,
              suffix: IconButton(
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                tooltip: _obscurePassword
                    ? context.loc.exchangeTestnetBasicAuthShowPasswordTooltip
                    : context.loc.exchangeTestnetBasicAuthHidePasswordTooltip,
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          const Gap(16),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: BullSpacing.sm,
            overflowSpacing: BullSpacing.sm,
            children: [
              BullButton.secondary(
                label: context.loc.exchangeTestnetBasicAuthClearButton,
                onPressed: () async {
                  await context
                      .read<SettingsCubit>()
                      .setExchangeTestnetBasicAuth();
                  if (context.mounted) Navigator.of(context).pop();
                },
                size: BullButtonSize.small,
                compact: true,
              ),
              BullButton.primary(
                label: context.loc.exchangeTestnetBasicAuthSaveButton,
                onPressed: () async {
                  await context
                      .read<SettingsCubit>()
                      .setExchangeTestnetBasicAuth(
                        username: _usernameController.text,
                        password: _passwordController.text,
                      );
                  if (context.mounted) Navigator.of(context).pop();
                },
                size: BullButtonSize.small,
                compact: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
