import 'package:bull_ui/pages.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:swaps/swaps.dart'
    show SwapRouteOverride, SwapServer, SwapsBoltzRejectedFailure;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../presentation/swap_settings_cubit.dart';
import '../presentation/swap_settings_failure_l10n.dart';
import '../swap_l10n.dart';

class SwapSettingsView extends StatelessWidget {
  const SwapSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<SwapSettingsCubit>().state;
    final cubit = context.read<SwapSettingsCubit>();
    final canEdit = state.loaded && !state.saving;
    final copy = context.swapCopyForLocale;

    return BlocListener<SwapSettingsCubit, SwapSettingsState>(
      listenWhen: (previous, current) =>
          current.failure != null && previous.failure != current.failure,
      listener: (context, state) {
        if (state.failure case final failure?) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
        }
      },
      child: SwapSettingsPage(
        title: copy.swapSettingsTitle,
        onBack: () => context.pop(),
        fallbackLabel: copy.swapSettingsExchangeFallbackLabel,
        fallbackDescription: copy.swapSettingsExchangeFallbackDescription,
        fallbackEnabled: state.exchangeFallbackEnabled,
        onFallbackChanged: canEdit ? cubit.setExchangeFallbackEnabled : null,
        server: state.canEditSwapServer
            ? (
                title: copy.swapServerTitle,
                host: state.isDefaultSwapServer
                    ? copy.swapServerDefault
                    : state.swapServer.host,
                onEdit: canEdit ? () => _SwapServerEditor.show(context) : null,
                test: _SwapServerTest(
                  key: ValueKey(state.swapServer),
                  server: state.swapServer,
                ),
              )
            : null,
        routeOverride: state.loaded && state.devModeEnabled
            ? (
                title: copy.swapSettingsRouteOverrideTitle,
                selector: _RouteOverrideSelector(
                  key: ValueKey((state.routeOverride, state.failure)),
                  value: state.routeOverride,
                  onSelected: cubit.setRouteOverride,
                ),
              )
            : null,
      ),
    );
  }
}

enum _SwapServerTestResult { answered, refused, unreachable }

/// Tests the stored server and keeps the outcome on the page, next to the
/// server it is about, until the next test.
class _SwapServerTest extends StatefulWidget {
  const _SwapServerTest({super.key, required this.server});

  final SwapServer server;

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
    final copyForResult = switch (_result) {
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
      testing: _testing,
      onTest: _testing ? null : _test,
      outcome: switch (copyForResult) {
        (final title, final detail) => (
          answered: _result == _SwapServerTestResult.answered,
          title: title,
          detail: detail,
        ),
        null => null,
      },
    );
  }
}

class _RouteOverrideSelector extends StatelessWidget {
  const _RouteOverrideSelector({
    super.key,
    required this.value,
    required this.onSelected,
  });

  final SwapRouteOverride value;
  final ValueChanged<SwapRouteOverride> onSelected;

  String _label(BuildContext context, SwapRouteOverride override) =>
      switch (override) {
        SwapRouteOverride.auto =>
          context.swapCopyForLocale.swapSettingsRouteOverrideAuto,
        SwapRouteOverride.boltzOnly =>
          context.swapCopyForLocale.swapSettingsRouteOverrideBoltzOnly,
        SwapRouteOverride.exchangeOnly =>
          context.swapCopyForLocale.swapSettingsRouteOverrideExchangeOnly,
      };

  @override
  Widget build(BuildContext context) {
    final labels = {
      for (final override in SwapRouteOverride.values)
        _label(context, override): override,
    };
    return BullSegmented(
      items: labels.keys.toSet(),
      initialValue: _label(context, value),
      onSelected: (label) {
        final override = labels[label];
        if (override != null && override != value) onSelected(override);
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
  late String _input = widget.initial.host == widget.defaultServer.host
      ? ''
      : widget.initial.host;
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
    final saving = context.select((SwapSettingsCubit c) => c.state.saving);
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
    );
  }
}
