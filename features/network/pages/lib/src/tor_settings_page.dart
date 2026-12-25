import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'
    show Form, FormState, Icons, InputDecoration, TextFormField;

import '../generated/l10n/network_localizations.dart';

/// Uses the same modal chrome for both Tor settings sheets.
Future<T?> showTorSettingsSheet<T>(BuildContext context, Widget content) =>
    BullBottomSheet.show<T>(context: context, child: content);

class TorSettingsSheet extends StatelessWidget {
  final Widget panel;

  const TorSettingsSheet({super.key, required this.panel});

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: NetworkLocalizations.of(context).torSettingsTitle,
    body: panel,
  );
}

/// The SOCKS5 ports the proxy accepts, read from what the user typed.
abstract final class TorProxyPort {
  static const min = 1;
  static const max = 65535;

  /// The port [text] spells, or null when it is not a whole number.
  static int? read(String text) => int.tryParse(text);

  static bool accepts(int port) => port >= min && port <= max;
}

final class TorPortInputSheet extends StatefulWidget {
  final int currentPort;
  final ValueChanged<int> onSave;

  const TorPortInputSheet({
    super.key,
    required this.currentPort,
    required this.onSave,
  });

  @override
  State<TorPortInputSheet> createState() => _TorPortInputSheetState();
}

final class _TorPortInputSheetState extends State<TorPortInputSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _controller = TextEditingController(
    text: widget.currentPort.toString(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    final copy = NetworkLocalizations.of(context);
    if (value == null || value.isEmpty) {
      return copy.torSettingsPortValidationEmpty;
    }
    final port = TorProxyPort.read(value);
    if (port == null) return copy.torSettingsPortValidationInvalid;
    if (!TorProxyPort.accepts(port)) return copy.torSettingsPortValidationRange;
    return null;
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true) return;
    if (TorProxyPort.read(_controller.text) case final port?) {
      widget.onSave(port);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    return BullSheetContent(
      title: copy.torSettingsProxyPort,
      body: BullKeyboardActions(
        doneText: copy.doneButton,
        disableScroll: true,
        onDone: _submit,
        child: Form(
          key: _formKey,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: BullSpacing.md),
            child: TextFormField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: copy.torSettingsPortNumber,
                hintText: copy.torSettingsPortHint,
                helperText: copy.torSettingsLocalProxyPortHelper,
              ),
              validator: _validate,
              onFieldSubmitted: (_) => _submit(),
            ),
          ),
        ),
      ),
      footer: BullButton.primary(
        label: copy.torSettingsSaveButton,
        uppercase: true,
        onPressed: _submit,
      ),
    );
  }
}

final class TorSettingsPage extends StatelessWidget {
  final Widget panel;
  final VoidCallback onBack;

  const TorSettingsPage({super.key, required this.panel, required this.onBack});

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: NetworkLocalizations.of(context).torSettingsTitle,
    onBack: onBack,
    resizeToAvoidBottomInset: false,
    body: panel,
  );
}

/// Tor settings content shared by the full page, modal, and web atlas.
///
/// The content words its sections, its rows and the routing note, and shows the
/// connection method row only while the embedded Tor is in use.
final class TorSettingsContent extends StatelessWidget {
  final Widget status;
  final bool external;
  final int port;
  final TorTransportChoice mode;
  final VoidCallback onEditProxy;
  final VoidCallback onPickTransport;

  const TorSettingsContent({
    super.key,
    required this.status,
    required this.external,
    required this.port,
    required this.mode,
    required this.onEditProxy,
    required this.onPickTransport,
  });

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullSectionHeader(
          title: copy.torSettingsConnectionStatus,
          padding: const EdgeInsets.only(bottom: BullSpacing.xs),
          showDivider: true,
        ),
        const Gap(BullSpacing.md),
        status,
        const Gap(BullSpacing.sm),
        BullSectionHeader(title: copy.torSettingsOptions, showDivider: true),
        BullListGroup(
          children: [
            BullListRow(
              title: copy.torSettingsExternalProxyTitle,
              value:
                  '${external ? copy.torSettingsProxySelected : copy.torSettingsProxyNotSelected} · ${copy.torSettingsPortDisplay(port)}',
              onTap: onEditProxy,
            ),
            if (!external)
              BullListRow(
                title: copy.torSettingsTransportMode,
                value: switch (mode) {
                  TorTransportChoice.automatic => copy.torSettingsModeAutomatic,
                  TorTransportChoice.direct => copy.torSettingsModeDirect,
                  TorTransportChoice.snowflake => copy.torSettingsModeSnowflake,
                },
                onTap: onPickTransport,
              ),
          ],
        ),
        const Gap(BullSpacing.md),
        Text(
          copy.torSettingsEmbeddedDescription,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
        ),
      ],
    );
  }
}

/// Whether Tor is working, as the status icon and tone show it.
enum TorStatusVisual { online, connecting, offline, unknown }

/// Why the status says what it says: the title and the explanation both come
/// from this one reason, so they cannot disagree.
enum TorStatusReason {
  ready,
  connecting,
  notConnectedYet,
  censored,
  noInternetOrBlocked,
  offline,
  clockWrong,
  timedOut,
  cantStart,
  notConnected,
  proxyReachable,
  proxyChecking,
  proxyUnavailable,
  proxyNotChecked,
}

/// The route Tor takes, in the words of the line under the status.
sealed class TorStatusRoute {
  const TorStatusRoute();
}

/// The embedded Tor, through [transport].
final class TorStatusEmbeddedRoute extends TorStatusRoute {
  final TorTransportChoice transport;

  const TorStatusEmbeddedRoute(this.transport);
}

/// Orbot on [port].
final class TorStatusOrbotRoute extends TorStatusRoute {
  final int port;

  const TorStatusOrbotRoute(this.port);
}

/// A port that was tried while another one is active.
final class TorStatusAttemptedRoute extends TorStatusRoute {
  final int attempted;
  final int active;

  const TorStatusAttemptedRoute({
    required this.attempted,
    required this.active,
  });
}

/// A port that was tried while the saved one is kept.
final class TorStatusKeptRoute extends TorStatusRoute {
  final int attempted;
  final int kept;

  const TorStatusKeptRoute({required this.attempted, required this.kept});
}

/// The state of an Orbot port the user tried while the embedded Tor is used.
enum TorProxyAttemptState { unavailable, checking }

typedef TorProxyAttempt = ({TorProxyAttemptState state, int port});

/// The action the status offers.
enum TorStatusAction { verify, connect, retry, retryOrbot }

typedef TorStatusActionData = ({TorStatusAction kind, VoidCallback onPressed});

typedef TorStatusData = ({
  TorStatusVisual visual,
  TorStatusReason reason,
  int? progress,
  bool showDescription,
  TorStatusRoute? route,
  bool snowflakeAdvice,
  TorProxyAttempt? attempt,
  TorStatusActionData? action,
  bool showProgress,
});

final class TorConnectionStatus extends StatelessWidget {
  final TorStatusData data;

  const TorConnectionStatus({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    final (icon, tone) = switch (data.visual) {
      TorStatusVisual.online => (
        Icons.check_circle_outline,
        BullStatusTone.success,
      ),
      TorStatusVisual.connecting => (
        Icons.hourglass_empty,
        BullStatusTone.warning,
      ),
      TorStatusVisual.offline => (Icons.error_outline, BullStatusTone.error),
      TorStatusVisual.unknown => (Icons.info_outline, BullStatusTone.neutral),
    };
    final title = switch (data.reason) {
      TorStatusReason.connecting when data.progress != null =>
        copy.torSettingsBootstrapProgress(data.progress ?? 0),
      TorStatusReason.ready => copy.torSettingsStatusConnected,
      TorStatusReason.connecting => copy.torSettingsStatusConnecting,
      TorStatusReason.notConnectedYet => copy.torSettingsStatusUnknown,
      TorStatusReason.censored => copy.torSettingsStatusCensored,
      TorStatusReason.noInternetOrBlocked =>
        copy.torSettingsStatusNoInternetOrBlocked,
      TorStatusReason.offline => copy.torSettingsStatusNoInternet,
      TorStatusReason.clockWrong => copy.torSettingsStatusClockWrong,
      TorStatusReason.timedOut => copy.torSettingsStatusTorTimedOut,
      TorStatusReason.cantStart => copy.torSettingsStatusTorCantStart,
      TorStatusReason.notConnected => copy.torSettingsStatusTorNotConnected,
      TorStatusReason.proxyReachable => copy.torSettingsExternalProxyReachable,
      TorStatusReason.proxyChecking => copy.torSettingsExternalProxyChecking,
      TorStatusReason.proxyUnavailable =>
        copy.torSettingsExternalProxyUnavailable,
      TorStatusReason.proxyNotChecked =>
        copy.torSettingsExternalProxyNotChecked,
    };
    final explanation = switch (data.reason) {
      TorStatusReason.ready => copy.torSettingsDescConnected,
      TorStatusReason.connecting => copy.torSettingsDescConnecting,
      TorStatusReason.censored => copy.torSettingsDescCensored,
      TorStatusReason.noInternetOrBlocked =>
        copy.torSettingsDescNoInternetOrBlocked,
      TorStatusReason.offline => copy.torSettingsDescNoInternet,
      TorStatusReason.clockWrong => copy.torSettingsDescClockWrong,
      TorStatusReason.timedOut => copy.torSettingsDescTorTimedOut,
      TorStatusReason.cantStart => copy.torSettingsDescTorCantStart,
      TorStatusReason.notConnected => copy.torSettingsDescTorNotConnected,
      TorStatusReason.proxyUnavailable =>
        copy.torSettingsExternalProxyUnavailableDescription,
      TorStatusReason.notConnectedYet ||
      TorStatusReason.proxyReachable ||
      TorStatusReason.proxyChecking ||
      TorStatusReason.proxyNotChecked => null,
    };
    String modeName(TorTransportChoice choice) => switch (choice) {
      TorTransportChoice.automatic => copy.torSettingsModeAutomatic,
      TorTransportChoice.direct => copy.torSettingsModeDirect,
      TorTransportChoice.snowflake => copy.torSettingsModeSnowflake,
    };
    final route = switch (data.route) {
      TorStatusEmbeddedRoute(:final transport) =>
        copy.torSettingsActiveTransport(modeName(transport)),
      TorStatusOrbotRoute(:final port) =>
        'Orbot · ${copy.torSettingsPortDisplay(port)}',
      TorStatusAttemptedRoute(:final attempted, :final active) =>
        copy.torSettingsProxyAttemptWithActivePort(attempted, active),
      TorStatusKeptRoute(:final attempted, :final kept) =>
        '${copy.torSettingsProxyAttemptPort(attempted)} · ${copy.torSettingsProxyKeptPort(kept)}',
      null => null,
    };
    final attempt = switch (data.attempt) {
      (state: TorProxyAttemptState.unavailable, :final port) =>
        '${copy.torSettingsExternalProxyUnavailable} · ${copy.torSettingsProxyAttemptPort(port)}',
      (state: TorProxyAttemptState.checking, :final port) =>
        '${copy.torSettingsExternalProxyChecking} · ${copy.torSettingsProxyAttemptPort(port)}',
      null => null,
    };
    final details = [
      if (data.showDescription) ?explanation,
      ?route,
      if (data.snowflakeAdvice) copy.torSettingsSnowflakeAdvice,
      ?attempt,
    ];
    return BullStatusBlock(
      icon: icon,
      tone: tone,
      title: title,
      description: details.isEmpty ? null : details.join('\n'),
      progress: data.showProgress
          ? const BullFadingLinearProgress(trigger: true)
          : null,
      action: switch (data.action) {
        final action? => BullButton.primary(
          label: switch (action.kind) {
            TorStatusAction.verify => copy.torSettingsVerify,
            TorStatusAction.connect => copy.torSettingsConnect,
            TorStatusAction.retry => copy.torSettingsRetry,
            TorStatusAction.retryOrbot => copy.torSettingsRetryOrbot,
          },
          uppercase: true,
          onPressed: action.onPressed,
        ),
        null => null,
      },
    );
  }
}

/// How Tor reaches its network.
enum TorTransportChoice { automatic, direct, snowflake }

final class TorTransportSheet extends StatelessWidget {
  final TorTransportChoice selected;
  final ValueChanged<TorTransportChoice> onSelected;
  final VoidCallback onClose;

  const TorTransportSheet({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    return BullPickerSheet<TorTransportChoice>(
      title: copy.torSettingsTransportMode,
      options: TorTransportChoice.values,
      isSelected: (option) => option == selected,
      label: (option) => switch (option) {
        TorTransportChoice.automatic => copy.torSettingsModeRecommended,
        TorTransportChoice.direct => copy.torSettingsModeDirect,
        TorTransportChoice.snowflake => copy.torSettingsModeSnowflake,
      },
      subtitle: (option) => switch (option) {
        TorTransportChoice.automatic =>
          copy.torSettingsModeAutomaticDescription,
        TorTransportChoice.direct => copy.torSettingsModeDirectDescription,
        TorTransportChoice.snowflake =>
          copy.torSettingsModeSnowflakeDescription,
      },
      onSelected: (_, option) => onSelected(option),
      onClose: onClose,
    );
  }
}

/// Bottom sheet for choosing between embedded Tor and an external proxy.
final class TorProxySheet extends StatefulWidget {
  final int port;
  final VoidCallback onEditPort;
  final VoidCallback onLearnAboutOrbot;
  final bool initialExternal;
  final ValueChanged<bool> onSave;

  const TorProxySheet({
    super.key,
    required this.port,
    required this.onEditPort,
    required this.onLearnAboutOrbot,
    required this.initialExternal,
    required this.onSave,
  });

  @override
  State<TorProxySheet> createState() => _TorProxySheetState();
}

final class _TorProxySheetState extends State<TorProxySheet> {
  late bool _external = widget.initialExternal;

  @override
  Widget build(BuildContext context) {
    final copy = NetworkLocalizations.of(context);
    return BullSheetContent(
      title: copy.torSettingsExternalProxyTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullPickerRow(
            label: copy.torSettingsEmbeddedTitle,
            selected: !_external,
            onPressed: () => setState(() => _external = false),
          ),
          BullPickerRow(
            label: 'Orbot',
            selected: _external,
            onPressed: () => setState(() => _external = true),
          ),
          BullListRow(
            title: copy.torSettingsProxyPort,
            value: widget.port.toString(),
            onTap: widget.onEditPort,
          ),
          BullSectionHeader(title: copy.torSettingsHelp),
          Text(
            copy.torSettingsOrbotVpnNote,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(BullSpacing.xs),
          BullTextLink(
            text: copy.torSettingsLearnAboutOrbot,
            bold: true,
            onTap: widget.onLearnAboutOrbot,
          ),
          const Gap(BullSpacing.md),
        ],
      ),
      footer: BullButton.primary(
        label: copy.torSettingsSaveButton,
        uppercase: true,
        onPressed: () => widget.onSave(_external),
      ),
    );
  }
}
