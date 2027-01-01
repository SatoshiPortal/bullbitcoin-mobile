import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ark/ark.dart';
import 'package:crypto/crypto.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/ark_failure.dart';
import '../domain/ark_lightning_address.dart';
import '../domain/repositories/ark_repository.dart';

typedef PosReply = ({int status, Object? body});

/// One JSON request to the point-of-sale server. Throws when no reply came.
typedef PosTransport = Future<PosReply> Function(
  String method,
  Uri url, {
  Object? body,
  String? token,
});

Future<PosReply> posHttp(
  String method,
  Uri url, {
  Object? body,
  String? token,
}) async {
  const deadline = Duration(seconds: 15);
  final http = HttpClient()..connectionTimeout = deadline;
  try {
    final request = await http.openUrl(method, url).timeout(deadline);
    request.followRedirects = false;
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close().timeout(deadline);
    final bytes = <int>[];
    await for (final chunk in response.timeout(deadline)) {
      if (bytes.length + chunk.length > 65536) {
        throw const FormatException('Oversize reply');
      }
      bytes.addAll(chunk);
    }
    Object? json;
    try {
      json = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
    } on FormatException {
      // A refusal that is not the server's own, as from a proxy, has no body to read.
    }
    return (status: response.statusCode, body: json);
  } finally {
    http.close(force: true);
  }
}

/// The account's Lightning address at the point-of-sale server, where it is a store with no terminal: registered under the account's first Ark address and signed with that address's key.
final class PosArkLightningAddress implements ArkLightningAddressPort {
  final ArkRepository _ark;
  final Uri _server;
  final String _brand;

  /// The currency the store is registered in. A Lightning address never uses it, but the server asks for one it quotes.
  final Future<String> Function() _currency;
  final PosTransport _send;
  final DateTime Function() _now;
  final SharedPreferencesAsync _preferences;

  PosArkLightningAddress(
    this._ark, {
    required this._server,
    required this._brand,
    required this._currency,
    this._send = posHttp,
    this._now = DateTime.now,
    SharedPreferencesAsync? preferences,
  }) : _preferences = preferences ?? SharedPreferencesAsync();

  @override
  String get domain =>
      _server.hasPort ? '${_server.host}:${_server.port}' : _server.host;

  String _key(ArkAccountId account) =>
      'ark.lightning-address.${sha256.convert(utf8.encode(account.canonical))}';

  Uri _url(String path) => _server.replace(
    path: '${_server.path.replaceFirst(RegExp(r'/+$'), '')}/api/v1/$path',
  );

  /// The address kept on this phone; null until one was set up or found here.
  Future<Result<String?, ArkFailure>> saved(ArkAccountId account) async {
    try {
      return Ok(await _preferences.getString(_key(account)));
    } on Exception catch (_) {
      return const Err(ArkFeatureStorageFailure());
    } on TypeError catch (_) {
      return const Err(ArkFeatureStorageFailure());
    }
  }

  /// A failed write is not a failed registration: the server holds the address, and [read] asks it again.
  Future<void> _save(ArkAccountId account, String address) async {
    try {
      await _preferences.setString(_key(account), address);
    } on Exception catch (_) {}
  }

  @override
  Future<Result<String?, ArkFailure>> read(ArkAccountId account) async {
    final saved = await this.saved(account);
    if (saved case Ok(value: null)) {
      return _guarded(() => _readFromServer(account));
    }
    return saved;
  }

  Future<Result<String?, ArkFailure>> _readFromServer(
    ArkAccountId account,
  ) async {
    final String arkAddress;
    switch (await _ark.identity(account)) {
      case Ok(:final value):
        arkAddress = value.arkAddress;
      case Err(:final failure):
        return Err(failure);
    }
    final challenge = await _send(
      'POST',
      _url('owner/challenge'),
      body: {'ark_address': arkAddress},
    );
    final text = _field(challenge, 'challenge');
    if (text == null) return const Err(ArkServiceUnavailableFailure());
    final String signature;
    switch (await _ark.signMessage(account, text)) {
      case Ok(:final value):
        signature = value;
      case Err(:final failure):
        return Err(failure);
    }
    final login = await _send(
      'POST',
      _url('owner/login'),
      body: {
        'ark_address': arkAddress,
        'challenge': text,
        'signature': signature,
      },
    );
    // No store is registered for this address.
    if (login.status == HttpStatus.notFound) return const Ok(null);
    final token = _field(login, 'token');
    if (token == null) return const Err(ArkServiceUnavailableFailure());
    final store = await _send('GET', _url('owner/store'), token: token);
    if (store.status != HttpStatus.ok || store.body is! Map) {
      return const Err(ArkServiceUnavailableFailure());
    }
    final address = _field(store, 'lightning_address');
    if (address != null) await _save(account, address);
    return Ok(address);
  }

  @override
  Future<Result<ArkLightningAddressOutcome, ArkFailure>> register(
    ArkAccountId account,
    String handle,
  ) => _guarded(() async {
    if (!ArkLightningHandle.isValid(handle)) {
      return const Err(ArkInvalidRequestFailure());
    }
    final ArkIdentity identity;
    switch (await _ark.identity(account)) {
      case Ok(:final value):
        identity = value;
      case Err(:final failure):
        return Err(failure);
    }
    // The lines the server verifies, in its order. Payers see the store's name, so it is the handle.
    final registration = <String, Object>{
      'name': handle,
      'ark_address': identity.arkAddress,
      'onchain_descriptor': identity.onchainDescriptor,
      'currency': await _currency(),
      'brand': _brand,
      'lightning_address_name': handle,
      'timestamp': _now().millisecondsSinceEpoch ~/ 1000,
    };
    final String signature;
    switch (await _ark.signMessage(
      account,
      [
        'posd registration v1',
        for (final line in registration.entries) '${line.key}:${line.value}',
      ].join('\n'),
    )) {
      case Ok(:final value):
        signature = value;
      case Err(:final failure):
        return Err(failure);
    }
    final reply = await _send(
      'POST',
      _url('stores'),
      body: {'registration': registration, 'signature': signature},
    );
    switch (reply.status) {
      case HttpStatus.ok:
        final address = switch (reply.body) {
          {'store': {'lightning_address': final String address}} => address,
          _ => null,
        };
        if (address == null) return const Err(ArkServiceUnavailableFailure());
        await _save(account, address);
        return Ok(ArkLightningAddressRegistered(address));
      case HttpStatus.badRequest || HttpStatus.conflict:
        final message = _field(reply, 'error', anyStatus: true);
        if (message == null) return const Err(ArkServiceUnavailableFailure());
        final conflict = reply.status == HttpStatus.conflict;
        return Ok(
          ArkLightningAddressRefused(switch (message) {
            _ when conflict && message.contains('taken') =>
              ArkLightningAddressRefusal.taken,
            _ when conflict && message.contains('reserved') =>
              ArkLightningAddressRefusal.reserved,
            _ when !conflict && message.contains('timestamp') =>
              ArkLightningAddressRefusal.clock,
            _ => ArkLightningAddressRefusal.other,
          }, message),
        );
      default:
        return const Err(ArkServiceUnavailableFailure());
    }
  });

  static String? _field(PosReply reply, String name, {bool anyStatus = false}) {
    if (!anyStatus && reply.status != HttpStatus.ok) return null;
    return switch (reply.body) {
      final Map<Object?, Object?> body => switch (body[name]) {
        final String value when value.isNotEmpty => value,
        _ => null,
      },
      _ => null,
    };
  }

  /// No reply is not a refusal: a registration the server did take shows at the next [read].
  static Future<Result<T, ArkFailure>> _guarded<T>(
    Future<Result<T, ArkFailure>> Function() action,
  ) async {
    try {
      return await action();
    } on Exception catch (_) {
      return const Err(ArkServiceUnavailableFailure());
    }
  }
}
