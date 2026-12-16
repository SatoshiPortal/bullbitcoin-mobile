import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/ports/mempool_server_validator_port.dart';
import 'package:mempool/src/domain/ports/mempool_tor_session_port.dart';
import 'package:mempool/src/domain/services/mempool_url_parser.dart';
import 'package:mempool/src/domain/value_objects/normalized_mempool_url.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:bull_tor/tor.dart';

final class HttpMempoolServerValidator implements MempoolServerValidatorPort {
  final MempoolTorSessionPort _torSessionPort;
  final TorHttpClientFactory _torHttpClientFactory;

  HttpMempoolServerValidator({
    required this._torSessionPort,
    required this._torHttpClientFactory,
  });
  static const _clearnetTimeout = Duration(seconds: 5);
  static const _maxTipBytes = 32;
  static const _maxGenesisBlockBytes = 4096;
  static const _maxGenesisHashBytes = 128;

  /// An onion server gets Tor's connect deadline, so Tor's budget expires first; a clearnet one keeps a short validation timeout.
  @visibleForTesting
  static Duration timeoutFor(Uri uri) =>
      uri.host.toLowerCase().endsWith('.onion')
      ? torConnectDeadline
      : _clearnetTimeout;

  /// Genesis block hash per network — the chain's own, checksum-protected
  /// identity. Used to prove a custom server really serves the network the
  /// user picked. Keyed by [Network]: the two chains' `mainnet`/`testnet`
  /// names collide, so the chain must qualify the key.
  static const _knownGenesisHashes = <Network, String>{
    BitcoinNetwork.mainnet:
        '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f',
    // SHRINCSnet prototype runs on the signet genesis.
    BitcoinNetwork.testnet:
        '00000008819873e925422c1ff0f99f7cc9bbb232af63a077a480a3633bee1ef6',
  };

  static Future<Result<void, MempoolFailure>> probeClearnet({
    required String address,
    required bool enableSsl,
    required BitcoinNetwork network,
    required Duration timeout,
  }) async {
    final parsed = MempoolUrlParser.tryParse(address);
    if (parsed == null) return const Err(MempoolInvalidUrlFailure());
    final uri = Uri.parse(
      NormalizedMempoolUrl.fromNormalized(
        parsed.cleanUrl,
        enableSsl: enableSsl,
      ).fullUrl,
    );
    if (uri.host.endsWith('.onion')) {
      return const Err(MempoolValidationTorNotRunningFailure());
    }
    if (!NetworkCapabilities.supports(
      network,
      NetworkCapability.publicExplorer,
    )) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }

    final dio = _client(uri.toString(), timeout, followRedirects: false);
    (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () =>
        HttpClient()..findProxy = (_) => 'DIRECT';
    final cancel = CancelToken();
    try {
      return await _check(dio, network, cancel: cancel).timeout(timeout);
    } on TimeoutException {
      return const Err(MempoolValidationTimeoutFailure());
    } on FormatException {
      return const Err(MempoolValidationInvalidResponseFailure());
    } on DioException catch (error) {
      return Err(_dioFailure(error, uri.host));
    } finally {
      cancel.cancel();
      dio.close(force: true);
    }
  }

  static Dio _client(
    String url,
    Duration timeout, {
    required bool followRedirects,
  }) => Dio(
    BaseOptions(
      baseUrl: url,
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
      followRedirects: followRedirects,
      receiveDataWhenStatusError: false,
    ),
  );

  @override
  Future<Result<void, MempoolFailure>> validateServer({
    required String url,
    required Network network,
    bool enableSsl = true,
  }) async {
    // Refuse a network with no public explorer before touching the network
    // stack: no Tor session, no DNS lookup, no request.
    if (!NetworkCapabilities.supports(
      network,
      NetworkCapability.publicExplorer,
    )) {
      return Err(MempoolUnsupportedNetworkFailure(network));
    }
    MempoolTorRoute? route;
    HttpClient? torClient;
    Dio? client;
    final cancel = CancelToken();
    var expired = false;

    Future<Result<void, MempoolFailure>> check(Uri uri, bool onion) async {
      if (onion) {
        final MempoolTorRoute? opened;
        try {
          opened = await _torSessionPort.open(serverUrl: uri.toString());
        } on Exception {
          log.warning('Mempool Tor route unavailable');
          return const Err(MempoolValidationTorNotRunningFailure());
        }
        if (expired) {
          // Route allocation may finish after the deadline. Do not start an
          // HTTP request, but still release the newly opened Tor session.
          await opened?.close();
          return const Err(MempoolValidationTimeoutFailure());
        }
        if (opened == null) {
          return const Err(MempoolValidationTorNotRunningFailure());
        }
        route = opened;
        torClient = _torHttpClientFactory.create(opened.endpoint);
      }

      final dio = client = _client(
        uri.toString(),
        timeoutFor(uri),
        followRedirects: !onion,
      );
      if (torClient case final proxied?) {
        (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () =>
            proxied;
      }
      return _check(dio, network, cancel: cancel);
    }

    try {
      final normalized = NormalizedMempoolUrl(url, enableSsl: enableSsl);
      final uri = Uri.parse(normalized.fullUrl);
      final onion = uri.host.toLowerCase().endsWith('.onion');
      log.fine('Validating mempool server');
      final operation = check(uri, onion);
      final result = onion
          ? await operation.timeout(
              timeoutFor(uri),
              onTimeout: () {
                expired = true;
                cancel.cancel();
                return const Err(MempoolValidationTimeoutFailure());
              },
            )
          : await operation;
      if (result is Ok<void, MempoolFailure>) {
        log.fine('Mempool server validation successful');
      }
      return result;
    } on FormatException {
      return const Err(MempoolValidationInvalidResponseFailure());
    } on DioException catch (e) {
      // An unreachable or non-mempool server is an expected answer, not an
      // app error: keep it in the support log without reporting it, and
      // without the exception text, which can carry the server URL.
      log.warning(
        'Validation failed: ${e.type.name}, status ${e.response?.statusCode}',
      );
      return Err(_dioFailure(e, url));
    } catch (e, st) {
      log.severe(
        message: 'Validation failed with unexpected exception',
        error: e,
        trace: st,
      );
      return const Err(
        MempoolUnexpectedFailure('Unexpected validation failure'),
      );
    } finally {
      // The validator owns both resources for an onion attempt. Clearnet
      // validation leaves both null and never opens a Tor session.
      if (!cancel.isCancelled) cancel.cancel();
      client?.close(force: true);
      try {
        torClient?.close(force: true);
      } catch (_) {}
      try {
        await route?.close();
      } catch (_) {}
    }
  }

  static Future<Result<void, MempoolFailure>> _check(
    Dio dio,
    Network network, {
    CancelToken? cancel,
  }) async {
    const path = '/api/v1/blocks/tip/height';
    final tip = await _boundedText(dio, path, _maxTipBytes, cancel: cancel);
    final blockHeight = int.tryParse(tip?.trim() ?? '');
    if (blockHeight == null || blockHeight <= 0) {
      return const Err(MempoolValidationInvalidResponseFailure());
    }

    final expected = _knownGenesisHashes[network];
    if (expected != null) {
      // Esplora serves the expected genesis block on the selected chain;
      // another chain answers 404.
      final genesis = await _boundedText(
        dio,
        '/api/block/$expected',
        _maxGenesisBlockBytes,
        allowMissing: true,
        cancel: cancel,
      );
      if (genesis == null) {
        return const Err(MempoolValidationNetworkMismatchFailure());
      }
      final body = jsonDecode(genesis);
      if (body is! Map || body['id'] is! String) {
        return const Err(MempoolValidationInvalidResponseFailure());
      }
      if (body['id'] != expected) {
        return const Err(MempoolValidationNetworkMismatchFailure());
      }
    } else {
      // TODO(mempool): pin the Liquid mainnet/testnet genesis hashes.
      final genesis = await _boundedText(
        dio,
        '/api/block-height/0',
        _maxGenesisHashBytes,
        cancel: cancel,
      );
      final reported = genesis?.trim();
      if (reported == null ||
          reported.isEmpty ||
          _knownGenesisHashes.values.contains(reported)) {
        return const Err(MempoolValidationNetworkMismatchFailure());
      }
    }
    return const Ok(null);
  }

  /// Bounds both declared and streamed bodies before UTF-8 or JSON decoding.
  static Future<String?> _boundedText(
    Dio dio,
    String path,
    int limit, {
    required CancelToken? cancel,
    bool allowMissing = false,
  }) async {
    final response = await dio.get<ResponseBody>(
      path,
      options: Options(
        responseType: ResponseType.stream,
        validateStatus: allowMissing ? (s) => s == 200 || s == 404 : null,
      ),
      cancelToken: cancel,
    );
    if (allowMissing && response.statusCode == 404) return null;
    final length = int.tryParse(
      response.headers.value(Headers.contentLengthHeader) ?? '',
    );
    final body = response.data;
    if ((length != null && length > limit) || body == null) {
      throw const FormatException('Invalid Mempool probe length');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in body.stream) {
      if (chunk.length > limit - bytes.length) {
        throw const FormatException('Mempool probe response is too large');
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }

  static MempoolFailure _dioFailure(DioException e, String url) =>
      switch (e.type) {
        DioExceptionType.badCertificate =>
          const MempoolValidationConnectionErrorFailure.tls(),
        _ when e.error is TlsException =>
          const MempoolValidationConnectionErrorFailure.tls(),
        _ when e.error is FormatException =>
          const MempoolValidationInvalidResponseFailure(),
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => MempoolValidationTimeoutFailure(
          'Validation timed out',
        ),
        DioExceptionType.connectionError => switch (e.message?.contains(
          'Failed host lookup',
        )) {
          true when url.contains('.onion') =>
            MempoolValidationTorNotRunningFailure('Tor is not running'),
          true => const MempoolValidationHostNotFoundFailure(),
          _ => const MempoolValidationConnectionErrorFailure(),
        },
        _ => switch (e.response?.statusCode) {
          404 => const MempoolValidationNotMempoolServerFailure(),
          500 => const MempoolValidationServerErrorFailure(),
          502 || 503 => const MempoolValidationServerUnavailableFailure(),
          final int s when s >= 400 && s < 500 =>
            const MempoolValidationNotMempoolServerFailure(),
          final int s when s >= 300 && s < 400 =>
            const MempoolValidationNotMempoolServerFailure(),
          _ => const MempoolValidationConnectionErrorFailure(),
        },
      };
}
