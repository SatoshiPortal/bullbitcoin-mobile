// The states of the framed Tor settings.
//
// A state is the composition of independent dimensions: whether the external
// proxy is selected, its port, the connection method and the open sheet. A
// state is named by its values (see `id`) and the frame holds no state of its
// own: every control asks the current state for the state it leads to and
// selects it. Any port the app accepts is a port of the fixture: the port sheet
// refuses the others itself, so a state never holds one.

import 'package:network_pages/network_pages.dart';
import 'package:flutter/foundation.dart' show VoidCallback;

enum TorSheet {
  closed('closed'),
  transport('connection method sheet'),
  proxy('proxy sheet'),
  port('port sheet');

  final String describe;

  const TorSheet(this.describe);

  /// Whether the sheet holds a draft of the proxy port.
  bool get editsProxy => this == proxy || this == port;
}

Never _unknown(String id) =>
    throw StateError('Unknown Tor settings variant: $id');

int _port(String id, String text) {
  final port = TorProxyPort.read(text);
  if (port == null || !TorProxyPort.accepts(port)) _unknown(id);
  return port;
}

/// One state of the framed Tor settings.
final class TorSettingsState {
  static const defaultPort = 9050;

  final bool external;
  final int port;
  final TorTransportChoice mode;
  final TorSheet sheet;

  /// The port the proxy sheet is editing, before it is saved.
  final int draft;

  const TorSettingsState({
    this.external = false,
    this.port = defaultPort,
    this.mode = TorTransportChoice.automatic,
    this.sheet = TorSheet.closed,
    this.draft = defaultPort,
  });

  /// The state a variant id names. An id that names no valid state is an error.
  factory TorSettingsState.fromId(String id) {
    final parts = id.split('.');
    if (parts.length != 4) _unknown(id);
    final sheetPart = parts[3].split('-');
    if (sheetPart.length > 2) _unknown(id);
    final state = TorSettingsState(
      external: switch (parts[0]) {
        'external' => true,
        'embedded' => false,
        _ => _unknown(id),
      },
      port: _port(id, parts[1]),
      mode: TorTransportChoice.values.asNameMap()[parts[2]] ?? _unknown(id),
      sheet: TorSheet.values.asNameMap()[sheetPart.first] ?? _unknown(id),
      draft: sheetPart.length == 2 ? _port(id, sheetPart[1]) : defaultPort,
    );
    if (!state.isValid || state.id != id) _unknown(id);
    return state;
  }

  String get id => [
    external ? 'external' : 'embedded',
    port,
    mode.name,
    sheet.editsProxy ? '${sheet.name}-$draft' : sheet.name,
  ].join('.');

  String get label => [
    external ? 'External proxy' : 'Embedded Tor',
    'port $port',
    '${mode.name} connection method',
    if (sheet != TorSheet.closed) sheet.describe,
    if (sheet.editsProxy) 'port $draft drafted',
  ].join(', ');

  bool get isValid =>
      (sheet != TorSheet.transport || !external) &&
      (sheet.editsProxy || draft == defaultPort);

  /// The transport the embedded Tor reports once it connected: it falls back
  /// to Snowflake only when asked for it.
  TorTransportChoice get activeTransport => mode == TorTransportChoice.snowflake
      ? TorTransportChoice.snowflake
      : TorTransportChoice.direct;

  /// The status the page shows. The embedded Tor is ready and the external
  /// proxy was not checked yet.
  TorStatusData status({required VoidCallback onVerify}) => external
      ? (
          visual: TorStatusVisual.unknown,
          reason: TorStatusReason.proxyNotChecked,
          progress: null,
          showDescription: false,
          route: TorStatusOrbotRoute(port),
          snowflakeAdvice: false,
          attempt: null,
          showProgress: false,
          action: (kind: TorStatusAction.verify, onPressed: onVerify),
        )
      : (
          visual: TorStatusVisual.online,
          reason: TorStatusReason.ready,
          progress: null,
          showDescription: false,
          route: TorStatusEmbeddedRoute(activeTransport),
          snowflakeAdvice: false,
          attempt: null,
          showProgress: false,
          action: null,
        );

  TorSettingsState _with({
    bool? external,
    int? port,
    TorTransportChoice? mode,
    TorSheet sheet = TorSheet.closed,
    int? draft,
  }) => TorSettingsState(
    external: external ?? this.external,
    port: port ?? this.port,
    mode: mode ?? this.mode,
    sheet: sheet,
    draft: sheet.editsProxy ? draft ?? this.draft : defaultPort,
  );

  TorSettingsState openProxy() => _with(sheet: TorSheet.proxy, draft: port);

  TorSettingsState openPort() => _with(sheet: TorSheet.port);

  TorSettingsState openTransport() =>
      external ? this : _with(sheet: TorSheet.transport);

  TorSettingsState close() => _with();

  /// Leaves the port sheet for the proxy sheet it was opened from.
  TorSettingsState backToProxy() =>
      sheet == TorSheet.port ? _with(sheet: TorSheet.proxy) : this;

  /// Drafts the port the user saved, which the port sheet only offers once the
  /// app accepts it. A port the app refuses leaves the state as it is.
  TorSettingsState savePort(int number) => TorProxyPort.accepts(number)
      ? _with(sheet: TorSheet.proxy, draft: number)
      : this;

  /// Saves the proxy choice with the port that was drafted.
  TorSettingsState saveProxy({required bool external}) =>
      _with(external: external, port: draft);

  TorSettingsState chooseMode(TorTransportChoice choice) => _with(mode: choice);
}
