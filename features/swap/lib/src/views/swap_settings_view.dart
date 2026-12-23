import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart' show FormatAmount, NetworkEnv;
import 'package:swaps/swaps.dart'
    show
        AutoswapRecipientWalletRequiredFailure,
        AutoswapUnsupportedNetworkFailure,
        SwapRouteOverride,
        SwapServer,
        SwapServerCredentials,
        SwapsBoltzRejectedFailure,
        ZeroConfPolicy;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../autoswap/presentation/autoswap_failure_l10n.dart';
import '../autoswap/presentation/autoswap_settings_cubit.dart';
import '../presentation/swap_settings_cubit.dart';
import '../presentation/swap_settings_failure_l10n.dart';
import '../swap_feature.dart';
import '../swap_l10n.dart';

class SwapSettingsView extends StatelessWidget {
  const SwapSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SwapSettingsCubit>().state;
    final cubit = context.read<SwapSettingsCubit>();
    final canEdit = state.loaded && !state.saving;
    final autoSwapCubit = context.watch<AutoSwapSettingsCubit>();
    final autoSwap = autoSwapCubit.state;
    final saved = autoSwap.settings;
    final enabled = saved?.hasConsent ?? false;
    final autoSwapFailure =
        autoSwap.failure ??
        autoSwap.amountThresholdFailure ??
        autoSwap.triggerBalanceFailure ??
        autoSwap.feeThresholdFailure;
    final copy = context.swapCopyForLocale;
    Future<void> openEditor() async {
      await SwapNavigation.openAutoSwapEditor(context);
      if (!autoSwapCubit.isClosed) await autoSwapCubit.loadSettings();
    }

    final canRepair =
        saved != null &&
        !enabled &&
        (autoSwapFailure is AutoswapRecipientWalletRequiredFailure ||
            autoSwap.amountThresholdFailure != null ||
            autoSwap.triggerBalanceFailure != null ||
            autoSwap.feeThresholdFailure != null);

    return BlocListener<SwapSettingsCubit, SwapSettingsState>(
      listenWhen: (previous, current) =>
          current.failure != null && previous.failure != current.failure,
      listener: (context, state) {
        if (state.failure case final failure?) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
        }
      },
      child: SwapsSettingsPage(
        title: copy.swapSettingsTitle,
        onBack: () => context.pop(),
        autoSwapHeading: copy.swapSettingsAutoSwap,
        autoSwap: saved == null
            ? null
            : (
                title: copy.swapSettingsAutoSwap,
                detail: copy.swapSettingsAutoSwapDescription,
                value: enabled,
                onChanged: autoSwap.loading || autoSwap.saving
                    ? null
                    : (value) {
                        autoSwapCubit.onEnabledToggleChanged(value);
                        if (value) autoSwapCubit.updateSettings();
                      },
              ),
        autoSwapStatus:
            autoSwapFailure == null ||
                autoSwapFailure is AutoswapUnsupportedNetworkFailure
            ? null
            : Column(
                crossAxisAlignment: .stretch,
                children: [
                  BullInfoCard(
                    description: autoSwapFailure.toTranslated(
                      context,
                      unit: autoSwap.bitcoinUnit,
                    ),
                    tagColor: context.bull.error,
                    bgColor: context.bull.errorContainer,
                  ),
                  if (canRepair)
                    BullButton.secondary(
                      label: copy.autoswapSettingsTitle,
                      onPressed: openEditor,
                    ),
                ],
              ),
        autoSwapEditor: enabled && saved != null
            ? (
                title: copy.autoswapSettingsTitle,
                detail: copy.swapSettingsAutoSwapSummary(
                  FormatAmount.sats(saved.triggerBalanceSats),
                  FormatAmount.sats(saved.balanceThresholdSats),
                  (NumberFormat.percentPattern(copy.localeName)
                        ..maximumFractionDigits = 2)
                      .format(saved.feeThresholdPercent / 100),
                  autoSwap.availableBitcoinWallets
                          .where(
                            (wallet) =>
                                wallet.id == autoSwap.selectedBitcoinWalletId,
                          )
                          .firstOrNull
                          ?.swapWalletLabel(context) ??
                      copy.autoswapRecipientWalletPlaceholder,
                ),
                onTap: autoSwap.loading || autoSwap.saving ? null : openEditor,
              )
            : null,
        routingHeading: copy.swapSettingsRouting,
        fallback: (
          title: copy.swapSettingsExchangeFallbackLabel,
          detail: copy.swapSettingsExchangeFallbackDescription,
          value: state.exchangeFallbackEnabled,
          onChanged: canEdit ? cubit.setExchangeFallbackEnabled : null,
        ),
        server: state.canEditSwapServer
            ? (
                title: copy.swapServerTitle,
                detail: state.isDefaultSwapServer
                    ? copy.swapServerDefault
                    : state.swapServer.host,
                onTap: canEdit ? () => _SwapServerEditor.show(context) : null,
              )
            : null,
        providerOverride: state.loaded && state.devModeEnabled
            ? (
                title: copy.swapSettingsProviderOverride,
                options: [
                  for (final override in SwapRouteOverride.values)
                    _overrideLabel(context, override),
                ],
                selectedIndex: state.routeOverride.index,
                onChanged: canEdit
                    ? (index) => cubit.setRouteOverride(
                        SwapRouteOverride.values[index],
                      )
                    : null,
              )
            : null,
        zeroConfHeading: copy.swapSettingsZeroConfHeading,
        zeroConf: [
          (
            title: copy.swapSettingsZeroConfLiquidLabel,
            detail: copy.swapSettingsZeroConfLiquidDescription,
            value: state.zeroConf.liquid,
            onChanged: canEdit
                ? (accept) => _setZeroConf(
                    context,
                    state.zeroConf.copyWith(liquid: accept),
                    turnedOn: accept,
                  )
                : null,
          ),
          (
            title: copy.swapSettingsZeroConfBitcoinLabel,
            detail: copy.swapSettingsZeroConfBitcoinDescription,
            value: state.zeroConf.bitcoin,
            onChanged: canEdit
                ? (accept) => _setZeroConf(
                    context,
                    state.zeroConf.copyWith(bitcoin: accept),
                    turnedOn: accept,
                  )
                : null,
          ),
        ],
        recoveryHeading: copy.swapSettingsRecovery,
        recovery: (
          title: copy.swapSettingsRecover,
          // Recoverability needs the provider's rescue-key lookup, not only the
          // local swaps. Leave that network request to the recovery screen.
          detail: null,
          onTap: () => SwapNavigation.openRestore(context),
        ),
      ),
    );
  }

  /// Turning a chain on asks for the user's consent first; turning it off
  /// never does.
  Future<void> _setZeroConf(
    BuildContext context,
    ZeroConfPolicy policy, {
    required bool turnedOn,
  }) async {
    final cubit = context.read<SwapSettingsCubit>();
    if (turnedOn) {
      final copy = context.swapCopyForLocale;
      final accepted = await BullConfirmSheet.show(
        context: context,
        title: copy.swapSettingsZeroConfWarningTitle,
        message: copy.swapSettingsZeroConfWarningMessage,
        cancelLabel: copy.swapSettingsZeroConfWarningCancel,
        confirmLabel: copy.swapSettingsZeroConfWarningConfirm,
      );
      if (!accepted) return;
    }
    await cubit.setZeroConf(policy);
  }

  String _overrideLabel(BuildContext context, SwapRouteOverride override) =>
      switch (override) {
        SwapRouteOverride.auto =>
          context.swapCopyForLocale.swapSettingsRouteOverrideAuto,
        SwapRouteOverride.boltzOnly =>
          context.swapCopyForLocale.swapSettingsRouteOverrideBoltzOnly,
        SwapRouteOverride.exchangeOnly =>
          context.swapCopyForLocale.swapSettingsRouteOverrideExchangeOnly,
      };
}

enum _SwapServerTestResult { answered, refused, unreachable }

/// Tests the stored server and keeps the outcome on the page, next to the
/// server it is about, until the next test.
class _SwapServerTest extends StatefulWidget {
  const _SwapServerTest({required this.server, required this.canTest});

  final SwapServer server;
  final bool canTest;

  @override
  State<_SwapServerTest> createState() => _SwapServerTestState();
}

class _SwapServerTestState extends State<_SwapServerTest> {
  bool _testing = false;
  _SwapServerTestResult? _result;

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _result = null;
    });
    final failure = await context.read<SwapSettingsCubit>().checkSwapServer();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = switch (failure) {
        null => _SwapServerTestResult.answered,
        SwapsBoltzRejectedFailure() => _SwapServerTestResult.refused,
        _ => _SwapServerTestResult.unreachable,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.swapCopyForLocale;
    final result = widget.canTest ? _result : null;
    final copyForResult = switch (result) {
      null => null,
      _SwapServerTestResult.answered => (
        copy.swapServerTestOkTitle,
        copy.swapServerTestOk,
      ),
      _SwapServerTestResult.refused => (
        copy.swapServerTestRejectedTitle,
        copy.swapServerTestRejected,
      ),
      _SwapServerTestResult.unreachable => (
        copy.swapServerTestUnreachableTitle,
        copy.swapServerTestUnreachable,
      ),
    };
    return SwapServerTestContent(
      label: _testing ? copy.swapServerTesting : copy.swapServerTest,
      host: widget.server.host,
      testing: _testing && widget.canTest,
      onTest: _testing || !widget.canTest ? null : _test,
      outcome: switch (copyForResult) {
        (final title, final detail) => (
          answered: result == _SwapServerTestResult.answered,
          title: title,
          detail: detail,
        ),
        null => null,
      },
    );
  }
}

class _SwapServerEditor extends StatefulWidget {
  const _SwapServerEditor({required this.initial, required this.environment});

  final SwapServer initial;
  final NetworkEnv environment;

  SwapServer get defaultServer => switch (environment) {
    NetworkEnv.mainnet => SwapServer.mainnetDefault,
    NetworkEnv.testnet => SwapServer.testnetDefault,
    _ => throw StateError('Custom swap server requires a historical network'),
  };

  static Future<void> show(BuildContext context) {
    final cubit = context.read<SwapSettingsCubit>();
    final environment = cubit.state.swapServerEnvironment;
    if (environment == null ||
        (environment != NetworkEnv.mainnet &&
            environment != NetworkEnv.testnet)) {
      return Future<void>.value();
    }
    return SwapServerEditorContent.show(
      context,
      (_) => BlocProvider.value(
        value: cubit,
        child: _SwapServerEditor(
          initial: cubit.state.swapServer,
          environment: environment,
        ),
      ),
    );
  }

  @override
  State<_SwapServerEditor> createState() => _SwapServerEditorState();
}

class _SwapServerEditorState extends State<_SwapServerEditor> {
  String get _savedInput => widget.initial.host == widget.defaultServer.host
      ? ''
      : widget.initial.host;
  late String _input = _savedInput;
  late String _username = widget.initial.credentials?.username ?? '';
  late String _password = widget.initial.credentials?.password ?? '';
  late bool _credentialsAreStored = widget.initial.credentials != null;
  bool _invalid = false;

  Future<void> _save(
    String input, {
    String username = '',
    String password = '',
  }) async {
    final cubit = context.read<SwapSettingsCubit>();
    final invalid = await cubit.setSwapServer(
      input,
      username: username,
      password: password,
    );
    if (!mounted) return;
    if (invalid != null) {
      setState(() => _invalid = true);
      return;
    }
    if (cubit.state.swapServer != widget.initial &&
        cubit.state.failure == null) {
      BullSnackBar.show(
        context,
        message: context.swapCopyForLocale.swapServerChangedNotice,
      );
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SwapSettingsCubit>().state;
    final saving = state.saving;
    final canTest =
        !saving &&
        state.swapServerEnvironment == widget.environment &&
        state.swapServer == widget.initial &&
        _input == _savedInput &&
        SwapServerCredentials.of(username: _username, password: _password) ==
            widget.initial.credentials;
    final copy = context.swapCopyForLocale;
    return SwapServerEditorContent(
      title: copy.swapServerTitle,
      subtitle: copy.swapServerSubtitle,
      address: (
        value: _input,
        hint: widget.defaultServer.host,
        onChanged: (value) => setState(() {
          _input = value;
          _invalid = false;
          // Credentials stored for one server are not sent to another.
          if (_credentialsAreStored) {
            _username = '';
            _password = '';
            _credentialsAreStored = false;
          }
        }),
      ),
      error: _invalid ? copy.swapServerInvalid : null,
      authSubtitle: copy.swapServerBasicAuthSubtitle,
      username: (
        value: _username,
        hint: copy.swapServerBasicAuthUsernameHint,
        onChanged: (value) => setState(() {
          _username = value;
          _credentialsAreStored = false;
          _invalid = false;
        }),
      ),
      password: (
        value: _password,
        hint: copy.swapServerBasicAuthPasswordHint,
        onChanged: (value) => setState(() {
          _password = value;
          _credentialsAreStored = false;
          _invalid = false;
        }),
      ),
      saveLabel: copy.save,
      onSave: saving
          ? null
          : () => _save(_input, username: _username, password: _password),
      resetLabel: copy.swapServerReset,
      onReset: saving ? null : () => _save(''),
      connectionTest: _SwapServerTest(server: widget.initial, canTest: canTest),
    );
  }
}
