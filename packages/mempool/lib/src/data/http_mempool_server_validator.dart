import 'dart:io';

import 'package:meta/meta.dart';
import 'package:mempool/src/domain/mempool_failure.dart';
import 'package:mempool/src/domain/ports/mempool_server_validator_port.dart';
import 'package:mempool/src/domain/ports/mempool_tor_session_port.dart';
import 'package:mempool/src/domain/value_objects/normalized_mempool_url.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:bull_tor/tor.dart';

class HttpMempoolServerValidator implements MempoolServerValidatorPort {
  final MempoolTorSessionPort _torSessionPort;
  final TorHttpClientFactory _torHttpClientFactory;

  HttpMempoolServerValidator({
    required this._torSessionPort,
    required this._torHttpClientFactory,
  });
  static const _clearnetTimeout = Duration(seconds: 5);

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
    try {
      final normalizedUrl = NormalizedMempoolUrl(url, enableSsl: enableSsl);
      final fullUrl = normalizedUrl.fullUrl;

      final uri = Uri.parse(fullUrl);
      if (uri.host.toLowerCase().endsWith('.onion')) {
        try {
          route = await _torSessionPort.open(serverUrl: fullUrl);
          if (route == null) {
            return const Err(MempoolValidationTorNotRunningFailure());
          }
          torClient = _torHttpClientFactory.create(route.endpoint);
        } on Exception catch (error, stackTrace) {
          log.severe(
            message: 'Tor route setup failed',
            error: error,
            trace: stackTrace,
          );
          return const Err(MempoolValidationTorNotRunningFailure());
        }
      }

      final timeout = timeoutFor(uri);
      final dio = Dio(
        BaseOptions(
          baseUrl: fullUrl,
          connectTimeout: timeout,
          receiveTimeout: timeout,
          sendTimeout: timeout,
        ),
      );
      if (torClient != null) {
        (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () =>
            torClient!;
      }

      // Use a simple endpoint to verify the server is a valid mempool instance.
      // This endpoint returns the current block height and works for both
      // Bitcoin and Liquid networks.
      const path = '/api/v1/blocks/tip/height';

      log.fine('Validating mempool server');

      final response = await dio.get(path);

      final statusCode = response.statusCode;
      if (statusCode == null || statusCode < 200 || statusCode >= 300) {
        log.warning('Validation failed: Invalid status code $statusCode');
        return const Err(MempoolValidationNotMempoolServerFailure());
      }

      // response will be a number
      if (response.data == null) {
        log.warning('Validation failed: Response data is null');
        return const Err(MempoolValidationInvalidResponseFailure());
      }

      // verify it's a valid number (block height should be > 0)
      final data = response.data;
      final blockHeight = data is int ? data : int.tryParse(data.toString());

      if (blockHeight == null || blockHeight <= 0) {
        log.warning('Validation failed: Invalid block height response');
        return const Err(MempoolValidationInvalidResponseFailure());
      }

      final expected = _knownGenesisHashes[network];
      if (expected != null) {
        // Ask for the expected genesis block itself: every Esplora backend
        // serves it, unlike `/api/block-height/0`, and another chain answers 404.
        final genesis = await dio.get<Object?>(
          '/api/block/$expected',
          options: Options(validateStatus: (s) => s == 200 || s == 404),
        );
        final body = genesis.data;
        if (body is! Map || body['id'] != expected) {
          return const Err(MempoolValidationNetworkMismatchFailure());
        }
      } else {
        // No genesis hash is pinned for Liquid yet. Accepting anything would
        // let a Bitcoin server pose as a Liquid one, so refuse a chain we can
        // identify as a different one, and an unusable empty answer.
        // TODO(mempool): pin the Liquid mainnet/testnet genesis hashes.
        final genesis = await dio.get<String>('/api/block-height/0');
        final reported = genesis.data?.trim();
        if (reported == null || _knownGenesisHashes.values.contains(reported)) {
          return const Err(MempoolValidationNetworkMismatchFailure());
        }
      }

      log.fine('Mempool server validation successful');
      return const Ok(null);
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
      try {
        torClient?.close(force: true);
      } catch (_) {}
      try {
        await route?.close();
      } catch (_) {}
    }
  }

  MempoolFailure _dioFailure(DioException e, String url) => switch (e.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => MempoolValidationTimeoutFailure(
      'Validation timed out',
    ),
    DioExceptionType.connectionError => switch (e.message?.contains(
      'Failed host lookup',
    )) {
      true when url.contains('.onion') => MempoolValidationTorNotRunningFailure(
        'Tor is not running',
      ),
      true => const MempoolValidationHostNotFoundFailure(),
      _ => const MempoolValidationConnectionErrorFailure(),
    },
    _ => switch (e.response?.statusCode) {
      404 => const MempoolValidationNotMempoolServerFailure(),
      500 => const MempoolValidationServerErrorFailure(),
      502 || 503 => const MempoolValidationServerUnavailableFailure(),
      final int s when s >= 400 && s < 500 =>
        const MempoolValidationNotMempoolServerFailure(),
      _ => const MempoolValidationConnectionErrorFailure(),
    },
  };
}
