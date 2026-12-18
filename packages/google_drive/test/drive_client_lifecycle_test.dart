import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_drive/google_drive.dart';
import 'package:google_drive/testing.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:primitives/primitives.dart';

void main() {
  late _Google google;
  late _AuthorizationClient authorization;
  late _Client client;
  late GoogleDrive drive;
  late Future<http.Client?> Function() authenticate;

  setUp(() {
    authorization = _AuthorizationClient();
    google = _Google(authorization);
    client = _Client();
    authenticate = () async => client;
    drive = openGoogleDriveForTesting(
      googleSignIn: google,
      authenticatedClient: () => authenticate(),
      serverClientId: 'test-web-client-id',
    );
  });

  tearDown(() async {
    drive.dispose();
    await google.events.close();
  });

  test(
    'initializes GoogleSignIn once with the configured serverClientId',
    () async {
      final second = openGoogleDriveForTesting(
        googleSignIn: google,
        authenticatedClient: () => authenticate(),
        serverClientId: 'test-web-client-id',
      );
      addTearDown(second.dispose);

      expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      expect(
        await second.connectSilently(),
        isA<Ok<String?, GoogleDriveFailure>>(),
      );
      expect(google.initializations, ['test-web-client-id']);
    },
  );

  test(
    'retries initialization after an initial configuration failure',
    () async {
      google.failInitializeOnce = true;

      expect(
        await drive.connect(),
        isA<Err<void, GoogleDriveFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<GoogleDriveUnavailableFailure>(),
        ),
      );
      expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      expect(google.initializations, [
        'test-web-client-id',
        'test-web-client-id',
      ]);
    },
  );

  test('a Drive page arriving after an account change is discarded', () async {
    final requested = Completer<void>();
    final response = Completer<http.StreamedResponse>();
    client.respond = (_) {
      requested.complete();
      return response.future;
    };

    expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
    final listing = drive.listFiles();
    await requested.future;

    google.account = _Account('second@example.invalid', authorization);
    response.complete(
      _jsonResponse({
        'nextPageToken': 'more-files',
        'files': [
          {
            'id': 'first-account-file',
            'name': 'example.txt',
            'createdTime': '2026-11-09T00:00:00Z',
          },
        ],
      }),
    );

    expect(
      await listing,
      isA<Err<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>(),
    );
  });

  test('lists arbitrary MIME types with an escaped app-folder query', () async {
    expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
    client.respond = (request) async {
      expect(request.url.queryParameters['spaces'], 'appDataFolder');
      expect(
        request.url.queryParameters['q'],
        r"mimeType='text/plain;key=\'value' and trashed=false",
      );
      return _jsonResponse({'files': []});
    };

    expect(
      await drive.listFiles(mimeType: "text/plain;key='value"),
      isA<Ok<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>(),
    );
  });

  test('writes arbitrary app-folder bytes and deletes by file id', () async {
    expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
    final requests = <http.BaseRequest>[];
    client.respond = (request) async {
      requests.add(request);
      if (request.method == 'POST') {
        final body = utf8.decode(await request.finalize().toBytes());
        expect(body, contains('"parents":["appDataFolder"]'));
        expect(body, contains('"mimeType":"text/plain"'));
        expect(body, contains('"name":"example.txt"'));
        expect(
          body,
          contains(base64.encode(utf8.encode('test document bytes'))),
        );
        return _jsonResponse({'id': 'test-file'});
      }
      return http.StreamedResponse(const Stream.empty(), 204);
    };

    expect(
      await drive.writeFile(
        filename: 'example.txt',
        bytes: utf8.encode('test document bytes'),
        mimeType: 'text/plain',
      ),
      isA<Ok<void, GoogleDriveFailure>>(),
    );
    expect(
      await drive.deleteFile('test-file'),
      isA<Ok<void, GoogleDriveFailure>>(),
    );
    expect(requests.map((request) => request.method), ['POST', 'DELETE']);
    expect(requests.last.url.pathSegments.last, 'test-file');
  });

  test('rejects a download exceeding its caller-supplied limit', () async {
    expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
    client.respond = (request) async {
      expect(request.url.queryParameters['alt'], 'media');
      return http.StreamedResponse(
        Stream.fromIterable([
          [1, 2],
          [3, 4],
        ]),
        200,
        headers: {'content-type': 'application/octet-stream'},
      );
    };

    expect(
      await drive.readFile(fileId: 'file-id', maxBytes: 3),
      isA<Err<List<int>, GoogleDriveFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<GoogleDriveTooLargeFailure>(),
      ),
    );
  });

  test('a sign-out invalidates the foreground client', () async {
    expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
    await google.signOut();
    expect(client.closes, 1);
    expect(
      await drive.listFiles(),
      isA<Err<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>(),
    );
    expect(google.disconnects, 0);
  });

  test(
    'explicit revocation clears the account and closes its transport',
    () async {
      expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      expect(google.disconnects, 0);

      expect(await drive.revokeAccess(), isA<Ok<void, GoogleDriveFailure>>());
      expect(google.disconnects, 1);
      expect(google.account, isNull);
      expect(client.closes, 1);
      client.respond = (_) =>
          fail('the revoked account must not send requests');
      expect(
        await drive.listFiles(),
        isA<Err<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<GoogleDriveAuthorizationRequiredFailure>(),
        ),
      );

      drive.dispose();
      expect(google.disconnects, 1);
      expect(client.closes, 1);
    },
  );

  test(
    'immediate reconnect after disconnect tolerates queued async sign-out',
    () async {
      final asyncEvents =
          StreamController<GoogleSignInAuthenticationEvent>.broadcast();
      final asyncGoogle = _Google(authorization, events: asyncEvents);
      final asyncDrive = openGoogleDriveForTesting(
        googleSignIn: asyncGoogle,
        authenticatedClient: () async => _Client(),
        serverClientId: 'test-web-client-id',
      );
      addTearDown(() async {
        asyncDrive.dispose();
        await asyncEvents.close();
      });

      expect(await asyncDrive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      expect(
        await asyncDrive.revokeAccess(),
        isA<Ok<void, GoogleDriveFailure>>(),
      );
      asyncGoogle.restoreAccountWithoutEvent(
        _Account('first@example.invalid', authorization),
      );
      expect(await asyncDrive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      expect(asyncDrive.account, 'first@example.invalid');
    },
  );

  test('silent sign-in returns the account without prompting', () async {
    drive.dispose();
    drive = openGoogleDriveForTesting(
      googleSignIn: google,
      httpClient: () => client,
    );

    expect(
      await drive.connectSilently(),
      isA<Ok<String?, GoogleDriveFailure>>().having(
        (result) => result.value,
        'account',
        'first@example.invalid',
      ),
    );
    expect(authorization.silentRequests, 2);
    expect(authorization.interactiveRequests, 0);
    expect(google.lightweightSignIns, 1);
    expect(google.lastReportAllExceptions, isTrue);
    expect(google.signIns, 0);
    expect(google.disconnects, 0);
  });

  test('silent discovery never requests interactive authorization', () async {
    drive.dispose();
    drive = openGoogleDriveForTesting(
      googleSignIn: google,
      httpClient: () => client,
    );
    authorization.silentToken = null;

    expect(
      (await drive.connectSilently()).fold(
        (value) => value,
        (_) => fail('silent sign-in failed'),
      ),
      isNull,
    );
    expect(authorization.silentRequests, 1);
    expect(authorization.interactiveRequests, 0);
    expect(google.lightweightSignIns, 0);
    expect(google.signIns, 0);
    expect(google.disconnects, 0);
    expect(
      await drive.listFiles(),
      isA<Err<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>(),
    );
  });

  test('silent connect after interactive connect reuses known account without Credential Manager', () async {
    drive.dispose();
    drive = openGoogleDriveForTesting(
      googleSignIn: google,
      httpClient: () => client,
    );
    expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());

    final second = openGoogleDriveForTesting(
      googleSignIn: google,
      httpClient: () => _Client(),
    );
    addTearDown(second.dispose);

    expect(
      await second.connectSilently(),
      isA<Ok<String?, GoogleDriveFailure>>().having(
        (result) => result.value,
        'account',
        'first@example.invalid',
      ),
    );
    expect(google.lightweightSignIns, 0);
    expect(authorization.interactiveRequests, 0);
  });

  test(
    'concurrent cold-start silent connects share one lightweight attempt',
    () async {
      final pending = Completer<GoogleSignInAccount?>();
      google.pendingSilent = pending.future;
      final second = openGoogleDriveForTesting(
        googleSignIn: google,
        authenticatedClient: () async => _Client(),
        serverClientId: 'test-web-client-id',
      );
      addTearDown(second.dispose);

      final firstCall = drive.connectSilently();
      final secondCall = second.connectSilently();
      await Future<void>.delayed(Duration.zero);
      expect(google.lightweightSignIns, 1);

      pending.complete(google.account);
      expect(
        await firstCall,
        isA<Ok<String?, GoogleDriveFailure>>().having(
          (result) => result.value,
          'account',
          'first@example.invalid',
        ),
      );
      expect(
        await secondCall,
        isA<Ok<String?, GoogleDriveFailure>>().having(
          (result) => result.value,
          'account',
          'first@example.invalid',
        ),
      );
    },
  );

  test(
    'foreground connection requests interactive scopes when needed',
    () async {
      drive.dispose();
      drive = openGoogleDriveForTesting(
        googleSignIn: google,
        httpClient: () => client,
      );
      authorization.silentToken = null;

      expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      expect(google.signIns, 1);
      expect(google.lastScopeHint, [
        'https://www.googleapis.com/auth/drive.appdata',
      ]);
      expect(authorization.silentRequests, 1);
      expect(authorization.interactiveRequests, 1);
      expect(google.disconnects, 0);
    },
  );

  test(
    'HTTP 401 clears the cached access token and drops the client',
    () async {
      drive.dispose();
      drive = openGoogleDriveForTesting(
        googleSignIn: google,
        httpClient: () => client,
      );
      expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      client.respond = (request) async {
        expect(request.headers['authorization'], 'Bearer synthetic-test-token');
        return _jsonResponse({
          'error': {
            'code': 401,
            'message': 'Invalid Credentials',
            'errors': [
              {'reason': 'authError', 'domain': 'global'},
            ],
          },
        }, 401);
      };

      expect(
        await drive.listFiles(),
        isA<Err<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<GoogleDriveAuthorizationRequiredFailure>(),
        ),
      );
      expect(authorization.clearedTokens, ['synthetic-test-token']);
      expect(client.closes, 1);
    },
  );

  for (final (code, expected) in [
    (GoogleSignInExceptionCode.canceled, isA<GoogleDriveCancelledFailure>()),
    (
      GoogleSignInExceptionCode.userMismatch,
      isA<GoogleDriveAuthorizationRequiredFailure>(),
    ),
    (
      GoogleSignInExceptionCode.clientConfigurationError,
      isA<GoogleDriveUnavailableFailure>(),
    ),
  ]) {
    test('maps GoogleSignInException($code) to a typed failure', () async {
      google.authenticateError = GoogleSignInException(
        code: code,
        description: 'untrusted platform text',
      );
      expect(
        await drive.connect(),
        isA<Err<void, GoogleDriveFailure>>().having(
          (result) => result.failure,
          'failure',
          expected,
        ),
      );
    });
  }

  for (final disposed in [false, true]) {
    test('late token recovery is fenced after '
        '${disposed ? 'disposal' : 'account change'}', () async {
      drive.dispose();
      drive = openGoogleDriveForTesting(
        googleSignIn: google,
        httpClient: () => client,
      );
      final pending = Completer<GoogleSignInClientAuthorization?>();
      authorization.pendingSilent = pending.future;
      final refresh = drive.connectSilently();
      await authorization.requested.future;
      if (disposed) {
        drive.dispose();
      } else {
        google.account = _Account('second@example.invalid', authorization);
      }
      pending.complete(
        const GoogleSignInClientAuthorization(
          accessToken: 'synthetic-test-token',
        ),
      );
      expect(await refresh, isA<Err<String?, GoogleDriveFailure>>());
      expect(
        await drive.listFiles(),
        isA<Err<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>().having(
          (result) => result.failure,
          'failure',
          disposed
              ? isA<GoogleDriveDisposedFailure>()
              : isA<GoogleDriveAuthorizationRequiredFailure>(),
        ),
      );
      expect(authorization.silentRequests, 1);
      expect(authorization.interactiveRequests, 0);
      expect(google.disconnects, 0);
    });
  }

  for (final returnsAccount in [true, false]) {
    test(
      'a late silent result ($returnsAccount) cannot replace a newer account',
      () async {
        final first = google.account;
        final pending = Completer<GoogleSignInAccount?>();
        google.pendingSilent = pending.future;
        final refresh = drive.connectSilently();
        await Future<void>.delayed(Duration.zero);
        google.account = _Account('second@example.invalid', authorization);
        final replacement = _Client();
        authenticate = () async => replacement;
        expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
        pending.complete(returnsAccount ? first : null);
        expect(await refresh, isA<Err<String?, GoogleDriveFailure>>());
        expect(client.writes, 0);
        expect(replacement.closes, 0);
        expect(
          (await drive.listFiles()).fold(
            (value) => value,
            (_) => fail('listing files failed'),
          ),
          isEmpty,
        );
        expect(google.disconnects, 0);
      },
    );
  }

  test('a failed silent discovery preserves the foreground client', () async {
    expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
    authenticate = () async => throw const FormatException('Unavailable');
    expect(
      await drive.connectSilently(),
      isA<Err<String?, GoogleDriveFailure>>(),
    );
    expect(
      (await drive.listFiles()).fold(
        (value) => value,
        (_) => fail('listing files failed'),
      ),
      isEmpty,
    );
    expect(client.closes, 0);
    expect(google.disconnects, 0);
  });

  test(
    'a null silent probe on a second instance preserves a connected session',
    () async {
      final probe = openGoogleDriveForTesting(
        googleSignIn: google,
        authenticatedClient: () async => _Client(),
        serverClientId: 'test-web-client-id',
      );
      addTearDown(probe.dispose);
      final pending = Completer<GoogleSignInAccount?>();
      google.pendingSilent = pending.future;
      final discovery = probe.connectSilently();
      await Future<void>.delayed(Duration.zero);

      expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      pending.complete(null);
      expect(await discovery, isA<Err<String?, GoogleDriveFailure>>());
      expect(google.lastReportAllExceptions, isTrue);
      expect(drive.account, 'first@example.invalid');
      expect(
        (await drive.listFiles()).fold(
          (value) => value,
          (_) => fail('foreground session must remain usable'),
        ),
        isEmpty,
      );
      expect(client.closes, 0);
      expect(google.disconnects, 0);
    },
  );

  test(
    'a changed account cannot retain the old client on refresh failure',
    () async {
      expect(await drive.connect(), isA<Ok<void, GoogleDriveFailure>>());
      google.account = _Account('second@example.invalid', authorization);
      authenticate = () async => throw const FormatException('Unavailable');
      expect(
        await drive.connectSilently(),
        isA<Err<String?, GoogleDriveFailure>>(),
      );
      expect(client.closes, 1);
      expect(
        await drive.listFiles(),
        isA<Err<List<GoogleDriveFileMetadata>, GoogleDriveFailure>>(),
      );
    },
  );

  test(
    'late authentication after disposal closes its transport once',
    () async {
      final pending = Completer<http.Client?>();
      authenticate = () => pending.future;
      final connect = drive.connect();
      await Future<void>.delayed(Duration.zero);
      drive.dispose();

      pending.complete(client);
      expect(await connect, isA<Err<void, GoogleDriveFailure>>());
      expect(client.closes, 1);
      expect(google.disconnects, 0);
    },
  );
}

final class _Account extends Fake implements GoogleSignInAccount {
  @override
  final String email;
  @override
  final GoogleSignInAuthorizationClient authorizationClient;

  _Account(this.email, this.authorizationClient);
}

final class _AuthorizationClient extends Fake
    implements GoogleSignInAuthorizationClient {
  int silentRequests = 0;
  int interactiveRequests = 0;
  String? silentToken = 'synthetic-test-token';
  String interactiveToken = 'synthetic-interactive-token';
  Future<GoogleSignInClientAuthorization?>? pendingSilent;
  final requested = Completer<void>();
  final clearedTokens = <String>[];

  @override
  Future<GoogleSignInClientAuthorization?> authorizationForScopes(
    List<String> scopes,
  ) async {
    silentRequests++;
    if (!requested.isCompleted) requested.complete();
    final pending = pendingSilent;
    if (pending != null) return await pending;
    final token = silentToken;
    return token == null
        ? null
        : GoogleSignInClientAuthorization(accessToken: token);
  }

  @override
  Future<GoogleSignInClientAuthorization> authorizeScopes(
    List<String> scopes,
  ) async {
    interactiveRequests++;
    return GoogleSignInClientAuthorization(accessToken: interactiveToken);
  }

  @override
  Future<void> clearAuthorizationToken({required String accessToken}) async {
    clearedTokens.add(accessToken);
  }
}

final class _Google extends Fake implements GoogleSignIn {
  final _AuthorizationClient _authorization;
  GoogleSignInAccount? _account;
  final StreamController<GoogleSignInAuthenticationEvent> events;
  final initializations = <String?>[];
  bool failInitializeOnce = false;
  bool failSilently = false;
  bool returnNullSilently = false;
  bool? lastReportAllExceptions;
  GoogleSignInException? authenticateError;
  Future<GoogleSignInAccount?>? pendingSilent;
  List<String>? lastScopeHint;
  int disconnects = 0;
  int signIns = 0;
  int lightweightSignIns = 0;

  _Google(
    this._authorization, {
    StreamController<GoogleSignInAuthenticationEvent>? events,
  }) : events =
           events ??
           StreamController<GoogleSignInAuthenticationEvent>.broadcast(
             sync: true,
           ),
       _account = _Account('first@example.invalid', _authorization);

  void restoreAccountWithoutEvent(GoogleSignInAccount value) {
    _account = value;
  }

  GoogleSignInAccount? get account => _account;
  set account(GoogleSignInAccount? value) {
    _account = value;
    events.add(
      value == null
          ? GoogleSignInAuthenticationEventSignOut()
          : GoogleSignInAuthenticationEventSignIn(user: value),
    );
  }

  @override
  GoogleSignInAuthorizationClient get authorizationClient => _authorization;

  @override
  Stream<GoogleSignInAuthenticationEvent> get authenticationEvents =>
      events.stream;

  @override
  Future<void> initialize({
    String? clientId,
    String? serverClientId,
    String? nonce,
    String? hostedDomain,
  }) async {
    initializations.add(serverClientId);
    if (failInitializeOnce) {
      failInitializeOnce = false;
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.clientConfigurationError,
        description: 'temporary failure',
      );
    }
  }

  @override
  Future<GoogleSignInAccount> authenticate({
    List<String> scopeHint = const <String>[],
  }) async {
    signIns++;
    lastScopeHint = scopeHint;
    final error = authenticateError;
    if (error != null) {
      events.addError(error);
      throw error;
    }
    final value = account;
    if (value == null) {
      const canceled = GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
      events.addError(canceled);
      throw canceled;
    }
    events.add(GoogleSignInAuthenticationEventSignIn(user: value));
    return value;
  }

  @override
  Future<GoogleSignInAccount?>? attemptLightweightAuthentication({
    bool reportAllExceptions = false,
  }) {
    lightweightSignIns++;
    lastReportAllExceptions = reportAllExceptions;
    final pending = pendingSilent;
    if (pending != null) return pending;
    if (failSilently) {
      const error = GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'Unavailable',
      );
      events.addError(error);
      return Future<GoogleSignInAccount?>.error(error);
    }
    if (returnNullSilently) {
      return Future<GoogleSignInAccount?>.value();
    }
    final value = account;
    if (value != null) {
      events.add(GoogleSignInAuthenticationEventSignIn(user: value));
    }
    return Future<GoogleSignInAccount?>.value(value);
  }

  @override
  Future<void> signOut() async {
    account = null;
  }

  @override
  Future<void> disconnect() async {
    disconnects++;
    account = null;
  }
}

http.StreamedResponse _jsonResponse(
  Map<String, Object> body, [
  int status = 200,
]) => http.StreamedResponse(
  Stream.value(utf8.encode(jsonEncode(body))),
  status,
  headers: {'content-type': 'application/json'},
);

final class _Client extends http.BaseClient {
  int closes = 0;
  int writes = 0;
  Future<http.StreamedResponse> Function(http.BaseRequest)? respond;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method != 'GET') writes++;
    final handler = respond;
    return handler == null
        ? _jsonResponse({'files': []})
        : await handler(request);
  }

  @override
  void close() {
    closes++;
  }
}
