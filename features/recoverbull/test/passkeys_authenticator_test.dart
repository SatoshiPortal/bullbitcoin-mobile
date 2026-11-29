import 'dart:convert';
import 'dart:typed_data';

import 'package:bull_recoverbull/src/data/passkeys_authenticator.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_passkey.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:passkeys/types.dart' hide Result;
import 'package:primitives/primitives.dart';

const _rpId = 'passkey-demo.ethicnology.com';
const _credentialId = 'AAECAwT_';
List<int> get _prfSalt => List.generate(32, (i) => 7 + i);

/// The user handle a creation sends: 16 bytes, so its base64url form is
/// padded and any normalisation would show.
final _userId = base64Url.encode(List.generate(16, (i) => i));

String _encode(List<int> value) => base64Url.encode(value).replaceAll('=', '');

/// A PRF output distinct from any salt, so a read of the response is provable.
final _prfOutput = Uint8List.fromList(List.generate(32, (i) => 255 - i));

Map<String?, Object?> _prfExtensions({
  Object? first = const _Unset(),
  bool? enabled = true,
  bool withResults = true,
}) => {
  'prf': {
    'enabled': ?enabled,
    if (withResults)
      'results': {'first': first is _Unset ? _encode(_prfOutput) : first},
  },
};

final class _Unset {
  const _Unset();
}

void main() {
  late _Authenticator authenticator;
  late PasskeysAuthenticator adapter;

  setUp(() {
    authenticator = _Authenticator();
    adapter = PasskeysAuthenticator(_rpId, authenticator: authenticator);
  });

  RegisterResponseType registrationWith(
    Map<String?, Object?>? extensions, {
    String id = _credentialId,
  }) => RegisterResponseType(
    id: id,
    rawId: id,
    clientDataJSON: '',
    attestationObject: '',
    transports: const [],
    clientExtensionResults: extensions,
  );

  AuthenticateResponseType authenticationWith(
    Map<String?, Object?>? extensions,
  ) => AuthenticateResponseType(
    id: _credentialId,
    rawId: _credentialId,
    clientDataJSON: '',
    authenticatorData: '',
    signature: '',
    userHandle: '',
    clientExtensionResults: extensions,
  );

  VaultPasskey storedPasskey({String rpId = _rpId}) => VaultPasskey(
    rpId: rpId,
    credentialId: base64Url.decode(base64Url.normalize(_credentialId)),
    prfSalt: _prfSalt,
  );

  test(
    'registration sends one request for the configured relying party',
    () async {
      authenticator.onRegister = (_) => registrationWith(_prfExtensions());
      final result = await adapter.register(userId: _userId);

      expect(authenticator.registrations, hasLength(1));
      expect(authenticator.authentications, isEmpty);
      final request = authenticator.registrations.single;
      expect(request.relyingParty.id, _rpId);
      expect(request.user.id, _userId);
      expect(request.user.id, base64Url.encode(List.generate(16, (i) => i)));
      expect(request.excludeCredentials, isEmpty);
      expect(request.attestation, 'none');

      final selection = request.authSelectionType;
      if (selection == null) fail('missing authenticator selection');
      expect(selection.residentKey, 'required');
      expect(selection.requireResidentKey, isTrue);
      expect(selection.userVerification, 'required');

      final salt = request.prf;
      if (salt == null) fail('missing PRF evaluation salt');
      expect(salt, isNot(contains('=')));
      expect(base64Url.decode(base64Url.normalize(salt)), hasLength(32));

      expect(request.challenge, isNot(contains('=')));
      expect(
        base64Url.decode(base64Url.normalize(request.challenge)),
        hasLength(32),
      );

      final passkey = switch (result) {
        Ok(:final value) => value.passkey,
        Err(:final failure) => fail('unexpected $failure'),
      };
      expect(passkey.rpId, _rpId);
      expect(
        passkey.credentialId,
        base64Url.decode(base64Url.normalize(_credentialId)),
      );
      expect(passkey.prfSalt, base64Url.decode(base64Url.normalize(salt)));
    },
  );

  test(
    'registration requests the standard ES256 then RS256 algorithms',
    () async {
      authenticator.onRegister = (_) => registrationWith(_prfExtensions());
      await adapter.register(userId: _userId);

      final params = authenticator.registrations.single.pubKeyCredParams;
      if (params == null) fail('missing pubKeyCredParams');
      expect(params.map((param) => (param.type, param.alg)).toList(), [
        ('public-key', -7),
        ('public-key', -257),
      ]);
    },
  );

  test('registration returns the PRF read from the response', () async {
    authenticator.onRegister = (_) => registrationWith(_prfExtensions());
    final result = await adapter.register(userId: _userId);
    final prf = switch (result) {
      Ok(:final value) => value.prf,
      Err(:final failure) => fail('unexpected $failure'),
    };
    expect(prf, _prfOutput);
    expect(authenticator.authentications, isEmpty);
  });

  group('registration refuses unusable PRF results', () {
    for (final entry in <String, Map<String?, Object?>?>{
      'enabled missing': _prfExtensions(enabled: null),
      'enabled false': _prfExtensions(enabled: false),
      'results missing': _prfExtensions(withResults: false),
      'first is not a string': _prfExtensions(first: 42),
      'first is invalid base64url': _prfExtensions(first: 'not base64!'),
      'first is 31 bytes': _prfExtensions(first: _encode(List.filled(31, 1))),
      'first is 33 bytes': _prfExtensions(first: _encode(List.filled(33, 1))),
      'no extensions': null,
    }.entries) {
      test(entry.key, () async {
        authenticator.onRegister = (_) => registrationWith(entry.value);
        final result = await adapter.register(userId: _userId);
        expect(
          (result
                  as Err<
                    ({VaultPasskey passkey, Uint8List prf}),
                    RecoverBullFailure
                  >)
              .failure,
          isA<VaultPasskeyUnavailableFailure>(),
        );
        expect(authenticator.registrations, hasLength(1));
        expect(authenticator.authentications, isEmpty);
      });
    }
  });

  test(
    'authentication sends one request restricted to the stored credential',
    () async {
      authenticator.onAuthenticate = (_) =>
          authenticationWith(_prfExtensions());
      final result = await adapter.authenticate(storedPasskey());

      expect(authenticator.authentications, hasLength(1));
      expect(authenticator.registrations, isEmpty);
      final request = authenticator.authentications.single;
      expect(request.relyingPartyId, _rpId);
      expect(request.userVerification, 'required');
      expect(request.prf, _encode(_prfSalt));
      final allowed = request.allowCredentials;
      if (allowed == null) fail('missing allowCredentials');
      expect(allowed, hasLength(1));
      expect(allowed.single.type, 'public-key');
      expect(allowed.single.id, _credentialId);

      final prf = switch (result) {
        Ok(:final value) => value,
        Err(:final failure) => fail('unexpected $failure'),
      };
      expect(prf, _prfOutput);
    },
  );

  test(
    'authentication refuses a foreign relying party before the platform',
    () async {
      final result = await adapter.authenticate(
        storedPasskey(rpId: 'other.example.com'),
      );
      expect(
        (result as Err<Uint8List, RecoverBullFailure>).failure,
        isA<VaultPasskeyUnavailableFailure>(),
      );
      expect(authenticator.authentications, isEmpty);
      expect(authenticator.registrations, isEmpty);
    },
  );

  test('authentication accepts PRF results without the enabled flag', () async {
    // The exact shape Android's GPM returns when asserting: `enabled`
    // describes the creation-time capability and is not reported here.
    authenticator.onAuthenticate = (_) => authenticationWith({
      'prf': {
        'results': {'first': _encode(_prfOutput)},
      },
    });
    final result = await adapter.authenticate(storedPasskey());

    expect(authenticator.authentications, hasLength(1));
    expect(authenticator.registrations, isEmpty);
    final prf = switch (result) {
      Ok(:final value) => value,
      Err(:final failure) => fail('unexpected $failure'),
    };
    expect(prf, _prfOutput);
  });

  test('authentication refuses an unusable PRF result', () async {
    authenticator.onAuthenticate = (_) =>
        authenticationWith(_prfExtensions(enabled: false));
    final result = await adapter.authenticate(storedPasskey());
    expect(
      (result as Err<Uint8List, RecoverBullFailure>).failure,
      isA<VaultPasskeyUnavailableFailure>(),
    );
    expect(authenticator.authentications, hasLength(1));
  });

  test(
    'user cancellation stays a typed cancellation for both ceremonies',
    () async {
      authenticator.onRegister = (_) => throw PasskeyAuthCancelledException();
      expect(
        (await adapter.register(userId: _userId)
                as Err<
                  ({VaultPasskey passkey, Uint8List prf}),
                  RecoverBullFailure
                >)
            .failure,
        isA<VaultCancelledFailure>(),
      );
      authenticator.onAuthenticate = (_) =>
          throw PasskeyAuthCancelledException();
      expect(
        (await adapter.authenticate(
          storedPasskey(),
        ) as Err<Uint8List, RecoverBullFailure>).failure,
        isA<VaultCancelledFailure>(),
      );
    },
  );

  test(
    'a credential provider refusal is unavailable, not cancellation',
    () async {
      // The package reports this subclass both when the user skips the
      // biometric prompt and when the provider fails, so it must not be
      // silently cleared like a cancellation.
      authenticator.onRegister = (_) =>
          throw CredentialNotAuthenticatedException();
      expect(
        (await adapter.register(userId: _userId)
                as Err<
                  ({VaultPasskey passkey, Uint8List prf}),
                  RecoverBullFailure
                >)
            .failure,
        isA<VaultPasskeyUnavailableFailure>(),
      );
      expect(authenticator.registrations, hasLength(1));

      authenticator.onAuthenticate = (_) =>
          throw CredentialNotAuthenticatedException();
      expect(
        (await adapter.authenticate(
          storedPasskey(),
        ) as Err<Uint8List, RecoverBullFailure>).failure,
        isA<VaultPasskeyUnavailableFailure>(),
      );
      expect(authenticator.authentications, hasLength(1));
    },
  );

  test('a platform refusal becomes a typed unavailable failure', () async {
    authenticator.onRegister = (_) => throw DomainNotAssociatedException(null);
    expect(
      (await adapter.register(
            userId: _userId,
          ) as Err<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>)
          .failure,
      isA<VaultPasskeyUnavailableFailure>(),
    );
    authenticator.onRegister = (_) => throw DeviceNotSupportedException();
    expect(
      (await adapter.register(
            userId: _userId,
          ) as Err<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>)
          .failure,
      isA<VaultPasskeyUnavailableFailure>(),
    );
    authenticator.onAuthenticate = (_) =>
        throw NoCredentialsAvailableException();
    expect(
      (await adapter.authenticate(
        storedPasskey(),
      ) as Err<Uint8List, RecoverBullFailure>).failure,
      isA<VaultPasskeyUnavailableFailure>(),
    );
  });
}

final class _Authenticator implements PasskeyAuthenticatorInterface {
  final List<RegisterRequestType> registrations = [];
  final List<AuthenticateRequestType> authentications = [];
  RegisterResponseType Function(RegisterRequestType)? onRegister;
  AuthenticateResponseType Function(AuthenticateRequestType)? onAuthenticate;

  @override
  Future<RegisterResponseType> register(RegisterRequestType request) async {
    registrations.add(request);
    final handler = onRegister;
    if (handler == null) throw StateError('unexpected register');
    return handler(request);
  }

  @override
  Future<AuthenticateResponseType> authenticate(
    AuthenticateRequestType request,
  ) async {
    authentications.add(request);
    final handler = onAuthenticate;
    if (handler == null) throw StateError('unexpected authenticate');
    return handler(request);
  }

  @override
  Future<void> signalUnknownCredential(
    SignalUnknownCredentialRequestType request,
  ) async {}

  @override
  Future<void> signalAllAcceptedCredentials(
    SignalAllAcceptedCredentialsRequestType request,
  ) async {}
}
