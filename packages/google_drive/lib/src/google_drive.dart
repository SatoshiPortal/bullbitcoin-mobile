import 'dart:async';

import 'package:bull_logger/bull_logger.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as auth;
import 'package:http/http.dart' as http;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'google_drive_failure.dart';
import 'google_drive_file_metadata.dart';

class GoogleDrive {
  static const _fileFields =
      'id,name,createdTime,modifiedTime,size,md5Checksum';
  static const _metadataFields = 'nextPageToken,files($_fileFields)';
  static const _metadataPageSize = 1000;
  static const _scopes = ['https://www.googleapis.com/auth/drive.appdata'];
  static const _defaultServerClientId = String.fromEnvironment(
    'GOOGLE_DRIVE_SERVER_CLIENT_ID',
    defaultValue: '97584343569-rtf2iuamd08squfedcgie1h016lj0fop.apps.googleusercontent.com',
  );
  static final _initializations = Expando<Future<void>>();
  static final _knownAccounts = Expando<GoogleSignInAccount>();
  static final _pendingLightweightSignIns =
      Expando<Future<GoogleSignInAccount?>>();
  static final _pendingSignIns = Expando<int>();
  static final _clientReferences = Expando<int>();

  final GoogleSignIn _google;
  final String? _serverClientId;
  final Future<http.Client?> Function()? _authenticatedClient;
  final http.Client Function() _httpClient;

  drive.DriveApi? _driveApi;
  http.Client? _client;
  String? _authenticatedAccount;
  String? _accessToken;
  GoogleSignInAccount? _currentAccount;
  int _authenticationEpoch = 0;
  late final StreamSubscription<GoogleSignInAuthenticationEvent>
  _authentication;
  bool _disposed = false;

  /// Opens a Drive transport bound to the shared [GoogleSignIn] singleton.
  ///
  /// [serverClientId] is applied on the first process-wide initialization;
  /// subsequent calls reuse the already-initialized singleton configuration.
  GoogleDrive.open({String? serverClientId})
    : this._(
        GoogleSignIn.instance,
        serverClientId: serverClientId ?? _defaultServerClientId,
      );

  GoogleDrive._(
    this._google, {
    this._serverClientId,
    this._authenticatedClient,
    http.Client Function()? httpClient,
  }) : _httpClient = httpClient ?? http.Client.new {
    _currentAccount = _knownAccounts[_google];
    _authentication = _google.authenticationEvents.listen(
      _onAuthenticationEvent,
      onError: (Object error, StackTrace stack) {
        // Authentication attempt errors are also mirrored on this stream in
        // google_sign_in v7; do not invalidate an active foreground client on a
        // transient discovery failure.
        log.warning('google_drive.authentication.unavailable');
      },
    );
  }

  /// Prompts for sign-in if necessary and opens the account's app folder.
  @useResult
  Future<Result<void, GoogleDriveFailure>> connect() => _run(_connect);

  /// The currently bound account, without probing or refreshing its grant.
  String? get account =>
      _currentAccount?.email == _authenticatedAccount &&
          _knownAccounts[_google]?.email == _authenticatedAccount
      ? _authenticatedAccount
      : null;

  /// Returns the authenticated account, or null when silent sign-in is
  /// unavailable. Silent sign-in avoids interactive authorization prompts.
  @useResult
  Future<Result<String?, GoogleDriveFailure>> connectSilently() =>
      _run(_connectSilently);

  /// Revokes the user's grant. Use [dispose] to only release local resources.
  @useResult
  Future<Result<void, GoogleDriveFailure>> revokeAccess() =>
      _run(_revokeAccess);

  @useResult
  Future<Result<List<GoogleDriveFileMetadata>, GoogleDriveFailure>> listFiles({
    String? mimeType,
  }) => _run(() => _fetchAllMetadata(mimeType));

  @useResult
  Future<Result<GoogleDriveMetadataPage, GoogleDriveFailure>> listPage({
    String? pageToken,
    String? mimeType,
    int pageSize = _metadataPageSize,
  }) => _run(() => _listPageFromApi(pageToken, mimeType, pageSize));

  @useResult
  Future<Result<List<int>, GoogleDriveFailure>> readFile({
    required String fileId,
    required int maxBytes,
  }) => _run(() => _read(fileId, maxBytes));

  @useResult
  Future<Result<void, GoogleDriveFailure>> writeFile({
    required String filename,
    required List<int> bytes,
    required String mimeType,
  }) => _run(() async {
    await _write(filename, bytes, mimeType, returnMetadata: false);
  });

  @useResult
  Future<Result<GoogleDriveFileMetadata, GoogleDriveFailure>> createFile({
    required String filename,
    required List<int> bytes,
    required String mimeType,
  }) => _run(
    () async => decodeDriveFile(
      await _write(filename, bytes, mimeType, returnMetadata: true),
    ),
  );

  @useResult
  Future<Result<void, GoogleDriveFailure>> deleteFile(String fileId) =>
      _run(() => _delete(fileId));

  void _onAuthenticationEvent(GoogleSignInAuthenticationEvent event) {
    final account = switch (event) {
      GoogleSignInAuthenticationEventSignIn(:final user) => user,
      GoogleSignInAuthenticationEventSignOut() => null,
    };
    _knownAccounts[_google] = account;
    if (_currentAccount?.email != account?.email) {
      _authenticationEpoch++;
    }
    _currentAccount = account;
    if (account == null ||
        (_authenticatedAccount != null &&
            _authenticatedAccount != account.email)) {
      _clearClient();
    }
  }

  Future<void> _ensureInitialized() {
    final existing = _initializations[_google];
    if (existing != null) return existing;
    final initialization = _google.initialize(serverClientId: _serverClientId);
    _initializations[_google] = initialization;
    return initialization.catchError((Object error, StackTrace stack) {
      if (identical(_initializations[_google], initialization)) {
        _initializations[_google] = null;
      }
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<Result<T, GoogleDriveFailure>> _run<T>(
    Future<T> Function() action,
  ) async {
    if (_disposed) {
      return const Err(GoogleDriveDisposedFailure());
    }
    try {
      return Ok(await action());
    } on _DriveAuthenticationCancelledException {
      return Err(
        _disposed
            ? const GoogleDriveDisposedFailure()
            : const GoogleDriveAuthorizationRequiredFailure(),
      );
    } on _DriveSignInCancelledException {
      return const Err(GoogleDriveCancelledFailure());
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.clientConfigurationError) {
        log.warning('google_drive.configuration.invalid');
      }
      return Err(switch (error.code) {
        GoogleSignInExceptionCode.canceled =>
          const GoogleDriveCancelledFailure(),
        GoogleSignInExceptionCode.userMismatch =>
          const GoogleDriveAuthorizationRequiredFailure(),
        _ => const GoogleDriveUnavailableFailure(),
      });
    } on drive.DetailedApiRequestError catch (error) {
      final reasons = error.errors.map((item) => item.reason).toSet();
      if (error.status == 401) {
        await _clearInvalidAccessToken();
        return const Err(GoogleDriveAuthorizationRequiredFailure());
      }
      return Err(switch (error.status) {
        404 => const GoogleDriveNotFoundFailure(),
        403
            when reasons.contains('insufficientPermissions') ||
                reasons.contains('appNotAuthorizedToFile') =>
          const GoogleDrivePermissionRevokedFailure(),
        403
            when reasons.contains('storageQuotaExceeded') ||
                reasons.contains('quotaExceeded') =>
          const GoogleDriveQuotaExceededFailure(),
        403
            when !reasons.contains('rateLimitExceeded') &&
                !reasons.contains('userRateLimitExceeded') =>
          const GoogleDriveInvalidResponseFailure(),
        _ => const GoogleDriveUnavailableFailure(),
      });
    } on _DriveFileTooLargeException {
      return const Err(GoogleDriveTooLargeFailure());
    } on FormatException {
      return const Err(GoogleDriveInvalidResponseFailure());
    } on Exception {
      return Err(
        _disposed
            ? const GoogleDriveDisposedFailure()
            : const GoogleDriveUnavailableFailure(),
      );
    }
  }

  Future<void> _clearInvalidAccessToken() async {
    final token = _accessToken;
    final authClient =
        _currentAccount?.authorizationClient ?? _google.authorizationClient;
    _clearClient();
    if (token == null) return;
    try {
      await authClient.clearAuthorizationToken(accessToken: token);
    } on Exception {
      log.warning('google_drive.token.clear_failed');
    }
  }

  static String _escapeQueryValue(String value) =>
      value.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

  Future<({http.Client client, String? accessToken})?> _clientFor(
    GoogleSignInAccount account, {
    required bool interactive,
    required int epoch,
  }) async {
    final authenticate = _authenticatedClient;
    if (authenticate != null) {
      final client = await authenticate();
      if (client == null) return null;
      // Test transports can be reused during account replacement.
      if (_client case final _DriveClientLease lease
          when identical(lease.client, client)) {
        return (client: lease, accessToken: null);
      }
      _clientReferences[client] = (_clientReferences[client] ?? 0) + 1;
      return (
        client: _DriveClientLease(client, () {
          final remaining = (_clientReferences[client] ?? 1) - 1;
          _clientReferences[client] = remaining == 0 ? null : remaining;
          if (remaining == 0) client.close();
        }),
        accessToken: null,
      );
    }

    final authClient = account.authorizationClient;
    var authorization = await authClient.authorizationForScopes(_scopes);
    _checkAccount(account.email, epoch);
    if (authorization == null && interactive) {
      authorization = await authClient.authorizeScopes(_scopes);
      _checkAccount(account.email, epoch);
    }
    if (authorization == null) return null;

    final accessToken = authorization.accessToken;
    // Platform client authorizations expose no expiry or refresh token. Each
    // connection requests its token from the platform and clears it on 401.
    final credentials = auth.AccessCredentials(
      auth.AccessToken(
        'Bearer',
        accessToken,
        DateTime.now().toUtc().add(const Duration(days: 365)),
      ),
      null,
      _scopes,
    );
    return (
      client: auth.authenticatedClient(
        _httpClient(),
        credentials,
        closeUnderlyingClient: true,
      ),
      accessToken: accessToken,
    );
  }

  void _acceptAccount(GoogleSignInAccount account, int beforeAuthentication) {
    if (_disposed) throw const _DriveAuthenticationCancelledException();
    if (_authenticationEpoch == beforeAuthentication) {
      if (_currentAccount?.email != account.email) {
        _authenticationEpoch++;
        _clearClient();
      }
      _currentAccount = account;
      _knownAccounts[_google] = account;
    } else if (_authenticationEpoch != beforeAuthentication + 1 ||
        _currentAccount?.email != account.email) {
      throw const _DriveAuthenticationCancelledException();
    }
  }

  void _checkAccount(String account, int epoch) {
    if (_disposed ||
        _authenticationEpoch != epoch ||
        _currentAccount?.email != account ||
        _knownAccounts[_google]?.email != account) {
      throw const _DriveAuthenticationCancelledException();
    }
  }

  ({drive.DriveApi api, String account, int epoch}) _connection() {
    final api = _driveApi;
    final account = _authenticatedAccount;
    if (_disposed || api == null || account == null) {
      throw const _DriveAuthenticationCancelledException();
    }
    _checkAccount(account, _authenticationEpoch);
    return (api: api, account: account, epoch: _authenticationEpoch);
  }

  Future<void> _connect() async {
    if (_disposed) throw const _DriveAuthenticationCancelledException();
    try {
      await _ensureInitialized();
      if (_disposed) throw const _DriveAuthenticationCancelledException();
      final beforeAuthentication = _authenticationEpoch;
      final account = await _signIn(interactive: true);
      if (account == null) throw const _DriveSignInCancelledException();
      _acceptAccount(account, beforeAuthentication);
      final epoch = _authenticationEpoch;

      final transport = await _clientFor(
        account,
        interactive: true,
        epoch: epoch,
      );
      if (transport == null) {
        throw Exception('Drive authenticated client unavailable');
      }

      _replaceClient(
        transport.client,
        account.email,
        epoch,
        accessToken: transport.accessToken,
      );
    } on Exception {
      log.warning('google_drive.operation.failed');
      // Only forget the cached client: disconnecting would revoke the user's
      // Drive grant over what may be a transient network or Play Services
      // failure.
      _clearClient();
      rethrow;
    }
  }

  Future<String?> _connectSilently() async {
    if (_disposed) throw const _DriveAuthenticationCancelledException();
    try {
      await _ensureInitialized();
      if (_disposed) throw const _DriveAuthenticationCancelledException();
      final beforeAuthentication = _authenticationEpoch;
      final knownAccount = _knownAccounts[_google];
      final GoogleSignInAccount? account;
      if (knownAccount != null) {
        // Reuse the process-wide signed-in account without invoking Credential
        // Manager again; authorizationForScopes below validates the Drive grant
        // silently without launching an activity.
        account = knownAccount;
      } else {
        if (_authenticatedClient == null) {
          // Probe Drive authorization silently before calling
          // attemptLightweightAuthentication: on Android, Credential Manager's
          // lightweight flow launches an activity when no account is
          // auto-selected, which can also trigger an onResume retry loop.
          final probe = await _google.authorizationClient
              .authorizationForScopes(_scopes);
          if (_disposed || _authenticationEpoch != beforeAuthentication) {
            throw const _DriveAuthenticationCancelledException();
          }
          if (probe == null) {
            _clearClient();
            return null;
          }
        }
        account = await _signIn(interactive: false);
      }
      if (account == null) {
        // A null lightweight probe does not prove a global sign-out: fence
        // against concurrent account changes and clear only this instance's
        // transport without invalidating other live sessions.
        if (_disposed || _authenticationEpoch != beforeAuthentication) {
          throw const _DriveAuthenticationCancelledException();
        }
        _clearClient();
        return null;
      }
      _acceptAccount(account, beforeAuthentication);
      final epoch = _authenticationEpoch;
      if (_authenticatedAccount != null &&
          _authenticatedAccount != account.email) {
        // Never let an authenticated operation reuse the previous account.
        _clearClient();
      }
      final transport = await _clientFor(
        account,
        interactive: false,
        epoch: epoch,
      );
      if (transport == null) return null;
      _replaceClient(
        transport.client,
        account.email,
        epoch,
        accessToken: transport.accessToken,
      );
      return account.email;
    } on Exception {
      log.warning('google_drive.discovery.unavailable');
      final currentAccount = _currentAccount;
      if (currentAccount == null ||
          currentAccount.email != _authenticatedAccount) {
        _clearClient();
      }
      // Discovery failed to authenticate. Preserve any foreground client for
      // the same account; the discovery session still receives no capability.
      rethrow;
    }
  }

  Future<void> _revokeAccess() async {
    final connection = _connection();
    _checkAccount(connection.account, connection.epoch);
    if (_knownAccounts[_google]?.email != connection.account) {
      throw const _DriveAuthenticationCancelledException();
    }
    if ((_pendingSignIns[_google] ?? 0) > 0) {
      throw const _DriveBusyException();
    }
    await _ensureInitialized();
    _checkAccount(connection.account, connection.epoch);
    if ((_pendingSignIns[_google] ?? 0) > 0) {
      throw const _DriveBusyException();
    }
    try {
      await _google.disconnect();
      _currentAccount = null;
      _knownAccounts[_google] = null;
      _authenticationEpoch++;
    } finally {
      _clearClient();
    }
  }

  Future<GoogleSignInAccount?> _signIn({required bool interactive}) async {
    if (!interactive) {
      final existing = _pendingLightweightSignIns[_google];
      if (existing != null) return existing;
    }
    _pendingSignIns[_google] = (_pendingSignIns[_google] ?? 0) + 1;
    Future<GoogleSignInAccount?> run() async {
      try {
        if (interactive) {
          return await _google.authenticate(scopeHint: _scopes);
        }
        final attempt = _google.attemptLightweightAuthentication(
          reportAllExceptions: true,
        );
        return attempt == null ? null : await attempt;
      } finally {
        final remaining = (_pendingSignIns[_google] ?? 1) - 1;
        _pendingSignIns[_google] = remaining == 0 ? null : remaining;
      }
    }

    if (interactive) return run();
    final future = run();
    _pendingLightweightSignIns[_google] = future;
    try {
      return await future;
    } finally {
      if (identical(_pendingLightweightSignIns[_google], future)) {
        _pendingLightweightSignIns[_google] = null;
      }
    }
  }

  void _replaceClient(
    http.Client client,
    String account,
    int epoch, {
    required String? accessToken,
  }) {
    if (_disposed ||
        _authenticationEpoch != epoch ||
        _currentAccount?.email != account ||
        _knownAccounts[_google]?.email != account) {
      if (!identical(_client, client)) _closeClient(client);
      _clearClient();
      throw const _DriveAuthenticationCancelledException();
    }
    final previous = _client;
    _client = client;
    _authenticatedAccount = account;
    _accessToken = accessToken;
    _driveApi = drive.DriveApi(client);
    if (previous != null && !identical(previous, client)) {
      _closeClient(previous);
    }
  }

  void _clearClient() {
    final previous = _client;
    _client = null;
    _driveApi = null;
    _authenticatedAccount = null;
    _accessToken = null;
    if (previous != null) _closeClient(previous);
  }

  void _closeClient(http.Client client) {
    try {
      client.close();
    } on Exception {
      log.warning('google_drive.client.close_failed');
    }
  }

  /// Releases transport resources without revoking the user's Drive grant.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_authentication.cancel());
    _clearClient();
  }

  Future<List<GoogleDriveFileMetadata>> _fetchAllMetadata(
    String? mimeType,
  ) async {
    final connection = _connection();
    final result = <GoogleDriveFileMetadata>[];
    final seenTokens = <String>{};
    String? token;
    while (true) {
      final page = await _listPageFromApi(token, mimeType);
      _checkAccount(connection.account, connection.epoch);
      result.addAll(page.files);
      final next = page.nextPageToken;
      if (next == null || next.isEmpty) return result;
      if (!seenTokens.add(next)) {
        throw const FormatException('Drive pagination repeated a page token');
      }
      token = next;
    }
  }

  Future<GoogleDriveMetadataPage> _listPageFromApi(
    String? pageToken,
    String? mimeType, [
    int pageSize = _metadataPageSize,
  ]) async {
    RangeError.checkValueInInterval(pageSize, 1, _metadataPageSize, 'pageSize');
    final filter = mimeType == null
        ? 'trashed=false'
        : "mimeType='${_escapeQueryValue(mimeType)}' and trashed=false";
    final connection = _connection();
    final response = await connection.api.files.list(
      spaces: 'appDataFolder',
      q: filter,
      $fields: _metadataFields,
      orderBy: 'createdTime desc',
      pageToken: pageToken,
      pageSize: pageSize,
    );
    _checkAccount(connection.account, connection.epoch);
    return GoogleDriveMetadataPage(
      files: response.files?.map(decodeDriveFile).toList() ?? const [],
      nextPageToken: response.nextPageToken,
    );
  }

  Future<List<int>> _read(String fileId, int maxBytes) async {
    final connection = _connection();
    final response = await connection.api.files.get(
      fileId,
      downloadOptions: drive.DownloadOptions.fullMedia,
    );
    if (response is! drive.Media) {
      throw const FormatException('Invalid Drive media');
    }
    final media = response;

    final bytes = await media.stream.fold<List<int>>(<int>[], (
      previous,
      element,
    ) {
      _checkAccount(connection.account, connection.epoch);
      if (previous.length + element.length > maxBytes) {
        throw const _DriveFileTooLargeException();
      }
      return previous..addAll(element);
    });
    _checkAccount(connection.account, connection.epoch);
    return bytes;
  }

  Future<void> _delete(String fileId) async {
    final connection = _connection();
    await connection.api.files.delete(fileId);
    _checkAccount(connection.account, connection.epoch);
  }

  Future<drive.File> _write(
    String filename,
    List<int> bytes,
    String mimeType, {
    required bool returnMetadata,
  }) async {
    final file = drive.File()
      ..name = filename
      ..mimeType = mimeType
      ..parents = ['appDataFolder'];

    final connection = _connection();
    final created = await connection.api.files.create(
      file,
      uploadMedia: drive.Media(Stream.value(bytes), bytes.length),
      $fields: returnMetadata ? _fileFields : null,
    );
    _checkAccount(connection.account, connection.epoch);
    return created;
  }
}

final class GoogleDriveMetadataPage {
  final List<GoogleDriveFileMetadata> files;
  final String? nextPageToken;

  const GoogleDriveMetadataPage({required this.files, this.nextPageToken});
}

final class _DriveAuthenticationCancelledException implements Exception {
  const _DriveAuthenticationCancelledException();
}

final class _DriveSignInCancelledException implements Exception {
  const _DriveSignInCancelledException();
}

final class _DriveBusyException implements Exception {
  const _DriveBusyException();
}

final class _DriveClientLease extends http.BaseClient {
  final http.Client client;
  final void Function() _release;
  bool _closed = false;

  _DriveClientLease(this.client, this._release);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      client.send(request);

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _release();
  }
}

final class _DriveFileTooLargeException implements Exception {
  const _DriveFileTooLargeException();
}

/// Opens a Drive transport with substitutes for platform authentication and HTTP.
@visibleForTesting
GoogleDrive openGoogleDriveForTesting({
  required GoogleSignIn googleSignIn,
  Future<http.Client?> Function()? authenticatedClient,
  http.Client Function()? httpClient,
  String? serverClientId,
}) => GoogleDrive._(
  googleSignIn,
  serverClientId: serverClientId,
  authenticatedClient: authenticatedClient,
  httpClient: httpClient,
);
