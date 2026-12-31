import 'dart:async';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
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
  static final _authentications = Expando<_DriveAuthentication>();
  static final _pendingLightweightSignIns =
      Expando<Future<GoogleSignInAccount?>>();
  static final _pendingSignIns = Expando<int>();
  static final _clientReferences = Expando<int>();

  final GoogleSignIn _google;
  final String? _serverClientId;
  final Future<http.Client?> Function()? _authenticatedClient;
  final http.Client Function() _httpClient;
  final bool _useProbeIdentity;
  final _DriveAuthentication _authentication;

  drive.DriveApi? _driveApi;
  http.Client? _client;
  http.Client? _probeClient;
  String? _authenticatedAccount;
  String? _accessToken;
  int? _clientEpoch;
  int _requestGeneration = 0;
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
    bool? useProbeIdentity,
  }) : _httpClient = httpClient ?? http.Client.new,
       _useProbeIdentity =
           useProbeIdentity ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       _authentication = _authentications[_google] ??= _DriveAuthentication(
         _google,
       ) {
    _authentication.invalidations.add(_invalidateClients);
  }

  /// Prompts for sign-in if necessary and opens the account's app folder.
  @useResult
  Future<Result<void, GoogleDriveFailure>> connect() => _run(_connect);

  /// The currently bound account, without probing or refreshing its grant.
  String? get account {
    final email = _authenticatedAccount;
    return email != null && _matchesIdentity(email, _clientEpoch)
        ? email
        : null;
  }

  /// Returns the authenticated account, or null when silent sign-in is
  /// unavailable. Silent sign-in avoids interactive authorization prompts.
  @useResult
  Future<Result<String?, GoogleDriveFailure>> connectSilently() =>
      _run(_connectSilently);

  /// Revokes the user's grant. Use [dispose] to only release local resources.
  ///
  /// On Android, a probe-only silent session with no SDK account cached in
  /// this process fails closed with [GoogleDriveAuthorizationRequiredFailure]
  /// until an interactive [connect] establishes the same account.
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
  }) => _run(
    () => _listPageFromApi(_connection(), pageToken, mimeType, pageSize),
  );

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
    final api = _driveApi;
    final token = _accessToken;
    final sdkAccount = _authentication.knownAccount;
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
        if (api != null && identical(_driveApi, api)) _clearClient();
        if (token != null) {
          await _clearInvalidAccessToken(
            sdkAccount?.authorizationClient ?? _google.authorizationClient,
            token,
          );
        }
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

  Future<void> _clearInvalidAccessToken(
    GoogleSignInAuthorizationClient authorization,
    String token,
  ) async {
    _authentication.verifiedEmails.remove(token);
    try {
      await authorization.clearAuthorizationToken(accessToken: token);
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
    required int generation,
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
    _checkRequest(generation, epoch);
    if (authorization == null && interactive) {
      authorization = await authClient.authorizeScopes(_scopes);
      _checkRequest(generation, epoch);
    }
    if (authorization == null) return null;

    final accessToken = authorization.accessToken;
    return (client: _tokenClient(accessToken), accessToken: accessToken);
  }

  http.Client _tokenClient(String accessToken) {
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
    return auth.authenticatedClient(
      _httpClient(),
      credentials,
      closeUnderlyingClient: true,
    );
  }

  void _acceptAccount(
    GoogleSignInAccount account,
    int beforeAuthentication,
    int generation,
  ) {
    _checkRequest(generation);
    if (_authentication.epoch == beforeAuthentication) {
      _authentication.acceptAccount(account);
    } else if (_authentication.epoch != beforeAuthentication + 1 ||
        _authentication.knownAccount?.email != account.email) {
      throw const _DriveAuthenticationCancelledException();
    }
  }

  bool _matchesIdentity(String email, int? sessionEpoch) {
    final knownEmail = _authentication.knownAccount?.email;
    return !_disposed &&
        _authentication.sessionEpoch == sessionEpoch &&
        (knownEmail == null || knownEmail == email);
  }

  void _checkAccount(String account, int sessionEpoch) {
    if (_authenticatedAccount != account ||
        !_matchesIdentity(account, sessionEpoch)) {
      throw const _DriveAuthenticationCancelledException();
    }
  }

  int _beginRequest() {
    _closeProbeClient();
    return ++_requestGeneration;
  }

  bool _isCurrentRequest(int generation, [int? epoch]) =>
      !_disposed &&
      !_authentication.revoking &&
      _requestGeneration == generation &&
      (epoch == null || _authentication.epoch == epoch);

  void _checkRequest(int generation, [int? epoch]) {
    if (!_isCurrentRequest(generation, epoch)) {
      throw const _DriveAuthenticationCancelledException();
    }
  }

  _DriveConnection _connection() {
    final api = _driveApi;
    final account = _authenticatedAccount;
    final sessionEpoch = _clientEpoch;
    if (api == null || account == null || sessionEpoch == null) {
      throw const _DriveAuthenticationCancelledException();
    }
    _checkAccount(account, sessionEpoch);
    return (api: api, account: account, sessionEpoch: sessionEpoch);
  }

  Future<void> _connect() async {
    final generation = _beginRequest();
    var epoch = _authentication.epoch;
    try {
      await _ensureInitialized();
      _checkRequest(generation, epoch);
      final account = await _signIn(interactive: true);
      _checkRequest(generation);
      if (account == null) throw const _DriveSignInCancelledException();
      _acceptAccount(account, epoch, generation);
      epoch = _authentication.epoch;

      final transport = await _clientFor(
        account,
        interactive: true,
        epoch: epoch,
        generation: generation,
      );
      if (transport == null) {
        throw Exception('Drive authenticated client unavailable');
      }

      _replaceClient(
        transport.client,
        account.email,
        epoch,
        generation,
        accessToken: transport.accessToken,
      );
    } on Exception {
      log.warning('google_drive.operation.failed');
      // Only forget the cached client: disconnecting would revoke the user's
      // Drive grant over what may be a transient network or Play Services
      // failure.
      if (_isCurrentRequest(generation, epoch)) _clearClient();
      rethrow;
    }
  }

  Future<String?> _connectSilently() async {
    final generation = _beginRequest();
    final beforeAuthentication = _authentication.epoch;
    try {
      await _ensureInitialized();
      _checkRequest(generation, beforeAuthentication);
      var account = _authentication.knownAccount;
      if (account == null) {
        // Android's lightweight authentication can launch Credential Manager.
        // A Drive grant identifies its user without starting the sign-in flow.
        if (_useProbeIdentity) {
          return await _connectWithProbe(generation, beforeAuthentication);
        }
        if (_authenticatedClient == null) {
          final probe = await _google.authorizationClient
              .authorizationForScopes(_scopes);
          _checkRequest(generation, beforeAuthentication);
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
        _checkRequest(generation, beforeAuthentication);
        _clearClient();
        return null;
      }
      _acceptAccount(account, beforeAuthentication, generation);
      final epoch = _authentication.epoch;
      final transport = await _clientFor(
        account,
        interactive: false,
        epoch: epoch,
        generation: generation,
      );
      if (transport == null) return null;
      _replaceClient(
        transport.client,
        account.email,
        epoch,
        generation,
        accessToken: transport.accessToken,
      );
      return account.email;
    } on Exception {
      log.warning('google_drive.discovery.unavailable');
      rethrow;
    }
  }

  Future<String?> _connectWithProbe(int generation, int epoch) async {
    final authorization = _google.authorizationClient;
    final probe = await authorization.authorizationForScopes(_scopes);
    _checkRequest(generation, epoch);
    if (probe == null) {
      _clearClient();
      return null;
    }

    final token = probe.accessToken;
    final cachedEmail = _authentication.verifiedEmails[token];
    final client = _tokenClient(token);
    if (cachedEmail != null) {
      _replaceClient(
        client,
        cachedEmail,
        epoch,
        generation,
        accessToken: token,
      );
      return cachedEmail;
    }

    _probeClient = client;
    try {
      final about = await drive.DriveApi(client).about
          .get($fields: 'user(emailAddress)');
      _checkRequest(generation, epoch);
      final email = about.user?.emailAddress;
      if (email == null || email.isEmpty) {
        _clearClient();
        return null;
      }

      _probeClient = null; // Transfer ownership to the installed transport.
      _replaceClient(client, email, epoch, generation, accessToken: token);
      _authentication.verifiedEmails[token] = email;
      return email;
    } on drive.DetailedApiRequestError catch (error) {
      if (error.status != 401) rethrow;
      // This failed request never used the installed connection. Do not let
      // _run's 401 handler drop or clear the token of that connection.
      if (identical(_probeClient, client)) _closeProbeClient();
      if (_authentication.epoch == epoch) {
        await _clearInvalidAccessToken(authorization, token);
      }
      throw const _DriveAuthenticationCancelledException();
    } finally {
      if (identical(_probeClient, client)) _closeProbeClient();
    }
  }

  Future<void> _revokeAccess() async {
    final connection = _connection();
    _checkRevocation(connection.account, connection.sessionEpoch);
    await _ensureInitialized();
    _checkRevocation(connection.account, connection.sessionEpoch);
    _authentication.revoking = true;
    try {
      await _google.disconnect();
      // Some platform implementations may complete without emitting sign-out.
      if (_authentication.sessionEpoch == connection.sessionEpoch) {
        _authentication.signOut();
      }
    } finally {
      _authentication.revoking = false;
      if (identical(_driveApi, connection.api)) _clearClient();
    }
  }

  void _checkRevocation(String account, int sessionEpoch) {
    _checkAccount(account, sessionEpoch);
    if (_authentication.knownAccount?.email != account) {
      throw const _DriveAuthenticationCancelledException();
    }
    if (_authentication.revoking || (_pendingSignIns[_google] ?? 0) > 0) {
      throw const _DriveBusyException();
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
    int epoch,
    int generation, {
    required String? accessToken,
  }) {
    final sessionEpoch = _authentication.sessionEpoch;
    if (!_isCurrentRequest(generation, epoch) ||
        !_matchesIdentity(account, sessionEpoch)) {
      if (!identical(_client, client)) _closeClient(client);
      throw const _DriveAuthenticationCancelledException();
    }
    final previous = _client;
    _client = client;
    _authenticatedAccount = account;
    _clientEpoch = sessionEpoch;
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
    _clientEpoch = null;
    if (previous != null) _closeClient(previous);
  }

  void _closeClient(http.Client client) {
    try {
      client.close();
    } on Exception {
      log.warning('google_drive.client.close_failed');
    }
  }

  void _closeProbeClient() {
    final client = _probeClient;
    _probeClient = null;
    if (client != null) _closeClient(client);
  }

  void _invalidateClients({String? preserveAccount}) {
    _closeProbeClient();
    if (preserveAccount == null || _authenticatedAccount != preserveAccount) {
      _clearClient();
    }
  }

  /// Releases transport resources without revoking the user's Drive grant.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _authentication.invalidations.remove(_invalidateClients);
    _invalidateClients();
  }

  Future<List<GoogleDriveFileMetadata>> _fetchAllMetadata(
    String? mimeType,
  ) async {
    final connection = _connection();
    final result = <GoogleDriveFileMetadata>[];
    final seenTokens = <String>{};
    String? token;
    while (true) {
      final page = await _listPageFromApi(connection, token, mimeType);
      _checkAccount(connection.account, connection.sessionEpoch);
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
    _DriveConnection connection,
    String? pageToken,
    String? mimeType, [
    int pageSize = _metadataPageSize,
  ]) async {
    RangeError.checkValueInInterval(pageSize, 1, _metadataPageSize, 'pageSize');
    final filter = mimeType == null
        ? 'trashed=false'
        : "mimeType='${_escapeQueryValue(mimeType)}' and trashed=false";
    final response = await connection.api.files.list(
      spaces: 'appDataFolder',
      q: filter,
      $fields: _metadataFields,
      orderBy: 'createdTime desc',
      pageToken: pageToken,
      pageSize: pageSize,
    );
    _checkAccount(connection.account, connection.sessionEpoch);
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
      _checkAccount(connection.account, connection.sessionEpoch);
      if (previous.length + element.length > maxBytes) {
        throw const _DriveFileTooLargeException();
      }
      return previous..addAll(element);
    });
    _checkAccount(connection.account, connection.sessionEpoch);
    return bytes;
  }

  Future<void> _delete(String fileId) async {
    final connection = _connection();
    await connection.api.files.delete(fileId);
    _checkAccount(connection.account, connection.sessionEpoch);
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
    _checkAccount(connection.account, connection.sessionEpoch);
    return created;
  }
}

typedef _DriveConnection = ({
  drive.DriveApi api,
  String account,
  int sessionEpoch,
});

/// Tracks the SDK account and verified Drive grants once per sign-in instance.
final class _DriveAuthentication {
  final invalidations = <void Function({String? preserveAccount})>{};
  final verifiedEmails = <String, String>{};
  GoogleSignInAccount? knownAccount;
  // Authentication attempts are fenced on every SDK account transition.
  int epoch = 0;
  // Established sessions also survive adoption of their exact probe identity.
  int sessionEpoch = 0;
  bool revoking = false;

  _DriveAuthentication(GoogleSignIn google) {
    google.authenticationEvents.listen(
      (event) {
        switch (event) {
          case GoogleSignInAuthenticationEventSignIn(:final user):
            acceptAccount(user);
          case GoogleSignInAuthenticationEventSignOut():
            signOut();
        }
      },
      onError: (Object error, StackTrace stack) {
        // An attempt can also fail on this stream without signing the user out.
        log.warning('google_drive.authentication.unavailable');
      },
    );
  }

  void acceptAccount(GoogleSignInAccount account) {
    // The SDK may report a sign-in both through the stream and as a return
    // value. Treat them as one account transition.
    final previousEmail = knownAccount?.email;
    knownAccount = account;
    if (previousEmail == account.email) return;
    _advanceEpoch(
      preserveAccount: previousEmail == null ? account.email : null,
    );
  }

  void signOut() {
    knownAccount = null;
    _advanceEpoch();
  }

  void _advanceEpoch({String? preserveAccount}) {
    epoch++;
    if (preserveAccount == null) {
      sessionEpoch++;
      verifiedEmails.clear();
    } else {
      verifiedEmails.removeWhere((_, email) => email != preserveAccount);
    }
    for (final invalidate in invalidations.toList()) {
      invalidate(preserveAccount: preserveAccount);
    }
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
///
/// An injected [authenticatedClient] defaults to SDK identity mode because it
/// replaces the transport only after the SDK provides an account.
@visibleForTesting
GoogleDrive openGoogleDriveForTesting({
  required GoogleSignIn googleSignIn,
  Future<http.Client?> Function()? authenticatedClient,
  http.Client Function()? httpClient,
  String? serverClientId,
  bool? useProbeIdentity,
}) => GoogleDrive._(
  googleSignIn,
  serverClientId: serverClientId,
  authenticatedClient: authenticatedClient,
  httpClient: httpClient,
  useProbeIdentity:
      useProbeIdentity ?? (authenticatedClient == null ? null : false),
);
