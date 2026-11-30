import 'package:bull_recoverbull/src/data/passkeys_authenticator.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_ceremony.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:passkeys/types.dart' hide Result;
import 'package:primitives/primitives.dart';
import 'package:recoverbull/recoverbull.dart'
    show PasskeyDerivation, encodeCredentialId;

void main() {
  const rpId = 'passkey-demo.ethicnology.com';
  final backupId = List<int>.generate(32, (i) => i + 1);
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);
  final challenge = List<int>.generate(32, (i) => 0x80 + i);
  final prfSalt = PasskeyDerivation.prfSalt(backupId: backupId);
  final prfOutput = List<int>.generate(32, (i) => 0xa0 + i);

  Map<String, Object?> prfResults({bool? enabled, List<int>? output}) => {
    'prf': {
      'enabled': ?enabled,
      if (output != null) 'results': {'first': encodeCredentialId(output)},
    },
  };

  PasskeysAuthenticator authenticatorWith(_FakeAuthenticator fake) =>
      PasskeysAuthenticator(fake);

  PasskeysAuthenticator registrationAuthenticator(_FakeAuthenticator fake) {
    fake.onRegister = (_) async => RegisterResponseType(
      id: encodeCredentialId(credentialId),
      rawId: encodeCredentialId(credentialId),
      clientDataJSON: 'client-data',
      attestationObject: 'attestation',
      transports: const ['internal'],
      clientExtensionResults: prfResults(enabled: true, output: prfOutput),
    );
    return authenticatorWith(fake);
  }

  PasskeysAuthenticator assertionAuthenticator(_FakeAuthenticator fake) {
    fake.onAuthenticate = (_) async => AuthenticateResponseType(
      id: encodeCredentialId(credentialId),
      rawId: encodeCredentialId(credentialId),
      clientDataJSON: 'client-data',
      authenticatorData: 'authenticator-data',
      signature: 'signature',
      userHandle: encodeCredentialId(backupId),
      clientExtensionResults: prfResults(enabled: true, output: prfOutput),
    );
    return authenticatorWith(fake);
  }

  Future<Result<PasskeyRegistration, RecoverBullFailure>> register(
    PasskeysAuthenticator authenticator,
  ) => authenticator.register(
    rpId: rpId,
    challenge: challenge,
    backupId: backupId,
    prfSalt: prfSalt,
  );

  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey(
    PasskeysAuthenticator authenticator,
  ) => authenticator.assertPasskey(
    rpId: rpId,
    challenge: challenge,
    backupId: backupId,
    credentialId: credentialId,
    prfSalt: prfSalt,
  );

  group('registration', () {
    test('requests UV, a resident key and the exact PRF salt', () async {
      final fake = _FakeAuthenticator();
      final result = await register(registrationAuthenticator(fake));

      expect(result, isA<Ok<PasskeyRegistration, RecoverBullFailure>>());
      final request = fake.registration;
      expect(request, isNotNull);
      expect(request?.relyingParty.id, rpId);
      expect(request?.challenge, encodeCredentialId(challenge));
      expect(request?.user.id, encodeCredentialId(backupId));
      expect(request?.prf, encodeCredentialId(prfSalt));
      expect(request?.authSelectionType?.userVerification, 'required');
      expect(request?.authSelectionType?.residentKey, 'required');
      expect(request?.authSelectionType?.requireResidentKey, isTrue);
      expect(request?.authSelectionType?.authenticatorAttachment, isNull);
      expect(request?.excludeCredentials, isEmpty);
      expect(
        request?.pubKeyCredParams?.map((param) => param.alg),
        contains(-7),
      );
      expect(request?.toJson()['extensions'], {
        'prf': {
          'eval': {'first': encodeCredentialId(prfSalt)},
        },
      });
    });

    test(
      'returns the raw credential bytes and the direct PRF output',
      () async {
        final result = await register(
          registrationAuthenticator(_FakeAuthenticator()),
        );

        switch (result) {
          case Ok(:final value):
            expect(value.credentialId, credentialId);
            expect(value.prfOutput, prfOutput);
          case Err():
            fail('Expected a registration');
        }
      },
    );

    test('a missing direct first PRF result is rejected', () async {
      final fake = _FakeAuthenticator()
        ..onRegister = (_) async => RegisterResponseType(
          id: encodeCredentialId(credentialId),
          rawId: encodeCredentialId(credentialId),
          clientDataJSON: '',
          attestationObject: '',
          transports: const [],
          clientExtensionResults: prfResults(enabled: true),
        );

      expect(
        await register(authenticatorWith(fake)),
        unavailable<PasskeyRegistration>(),
      );
    });

    test('an explicit prf.enabled false is rejected', () async {
      final fake = _FakeAuthenticator()
        ..onRegister = (_) async => RegisterResponseType(
          id: encodeCredentialId(credentialId),
          rawId: encodeCredentialId(credentialId),
          clientDataJSON: '',
          attestationObject: '',
          transports: const [],
          clientExtensionResults: prfResults(enabled: false, output: prfOutput),
        );

      expect(
        await register(authenticatorWith(fake)),
        unavailable<PasskeyRegistration>(),
      );
    });

    test('a PRF output that is not 32 bytes is rejected', () async {
      final fake = _FakeAuthenticator()
        ..onRegister = (_) async => RegisterResponseType(
          id: encodeCredentialId(credentialId),
          rawId: encodeCredentialId(credentialId),
          clientDataJSON: '',
          attestationObject: '',
          transports: const [],
          clientExtensionResults: prfResults(
            enabled: true,
            output: List<int>.filled(31, 0),
          ),
        );

      expect(
        await register(authenticatorWith(fake)),
        unavailable<PasskeyRegistration>(),
      );
    });

    test('a cancellation maps to the typed failure', () async {
      final fake = _FakeAuthenticator()
        ..onRegister = (_) async => throw PasskeyAuthCancelledException();

      expect(
        await register(authenticatorWith(fake)),
        unavailable<PasskeyRegistration>(),
      );
    });

    test('a plugin platform error maps to the typed failure', () async {
      final fake = _FakeAuthenticator()
        ..onRegister = (_) async =>
            throw PlatformException(code: 'android-unhandled');

      expect(
        await register(authenticatorWith(fake)),
        unavailable<PasskeyRegistration>(),
      );
    });
  });

  group('assertion', () {
    test('pins the credential, UV and the exact PRF salt', () async {
      final fake = _FakeAuthenticator();
      final result = await assertPasskey(assertionAuthenticator(fake));

      expect(result, isA<Ok<PasskeyAssertion, RecoverBullFailure>>());
      final request = fake.assertion;
      expect(request, isNotNull);
      expect(request?.relyingPartyId, rpId);
      expect(request?.challenge, encodeCredentialId(challenge));
      expect(request?.userVerification, 'required');
      expect(request?.prf, encodeCredentialId(prfSalt));
      expect(request?.allowCredentials, hasLength(1));
      expect(
        request?.allowCredentials?.single.id,
        encodeCredentialId(credentialId),
      );
      expect(request?.allowCredentials?.single.type, 'public-key');
    });

    test('returns the raw credential, user handle and PRF bytes', () async {
      final result = await assertPasskey(
        assertionAuthenticator(_FakeAuthenticator()),
      );

      switch (result) {
        case Ok(:final value):
          expect(value.credentialId, credentialId);
          expect(value.userHandle, backupId);
          expect(value.prfOutput, prfOutput);
        case Err():
          fail('Expected an assertion');
      }
    });

    test('an empty user handle is rejected', () async {
      final fake = _FakeAuthenticator()
        ..onAuthenticate = (_) async => AuthenticateResponseType(
          id: encodeCredentialId(credentialId),
          rawId: encodeCredentialId(credentialId),
          clientDataJSON: '',
          authenticatorData: '',
          signature: '',
          userHandle: '',
          clientExtensionResults: prfResults(enabled: true, output: prfOutput),
        );

      expect(
        await assertPasskey(authenticatorWith(fake)),
        unavailable<PasskeyAssertion>(),
      );
    });

    test('a padded user handle is rejected instead of normalized', () async {
      final fake = _FakeAuthenticator()
        ..onAuthenticate = (_) async => AuthenticateResponseType(
          id: encodeCredentialId(credentialId),
          rawId: encodeCredentialId(credentialId),
          clientDataJSON: '',
          authenticatorData: '',
          signature: '',
          userHandle: '${encodeCredentialId(backupId)}==',
          clientExtensionResults: prfResults(enabled: true, output: prfOutput),
        );

      expect(
        await assertPasskey(authenticatorWith(fake)),
        unavailable<PasskeyAssertion>(),
      );
    });

    test('a missing direct first PRF result is rejected', () async {
      final fake = _FakeAuthenticator()
        ..onAuthenticate = (_) async => AuthenticateResponseType(
          id: encodeCredentialId(credentialId),
          rawId: encodeCredentialId(credentialId),
          clientDataJSON: '',
          authenticatorData: '',
          signature: '',
          userHandle: encodeCredentialId(backupId),
          clientExtensionResults: prfResults(enabled: true),
        );

      expect(
        await assertPasskey(authenticatorWith(fake)),
        unavailable<PasskeyAssertion>(),
      );
    });

    test('an explicit prf.enabled false is rejected', () async {
      final fake = _FakeAuthenticator()
        ..onAuthenticate = (_) async => AuthenticateResponseType(
          id: encodeCredentialId(credentialId),
          rawId: encodeCredentialId(credentialId),
          clientDataJSON: '',
          authenticatorData: '',
          signature: '',
          userHandle: encodeCredentialId(backupId),
          clientExtensionResults: prfResults(enabled: false, output: prfOutput),
        );

      expect(
        await assertPasskey(authenticatorWith(fake)),
        unavailable<PasskeyAssertion>(),
      );
    });

    test('a cancellation maps to the typed failure', () async {
      final fake = _FakeAuthenticator()
        ..onAuthenticate = (_) async => throw PasskeyAuthCancelledException();

      expect(
        await assertPasskey(authenticatorWith(fake)),
        unavailable<PasskeyAssertion>(),
      );
    });

    test('a malformed raw credential is rejected', () async {
      final fake = _FakeAuthenticator()
        ..onAuthenticate = (_) async => AuthenticateResponseType(
          id: '',
          rawId: 'not base64url!',
          clientDataJSON: '',
          authenticatorData: '',
          signature: '',
          userHandle: encodeCredentialId(backupId),
          clientExtensionResults: prfResults(enabled: true, output: prfOutput),
        );

      expect(
        await assertPasskey(authenticatorWith(fake)),
        unavailable<PasskeyAssertion>(),
      );
    });
  });
}

Matcher unavailable<T>() => isA<Err<T, RecoverBullFailure>>().having(
  (result) => result.failure,
  'failure',
  isA<VaultPasskeyUnavailableFailure>(),
);

final class _FakeAuthenticator implements PasskeyAuthenticatorInterface {
  RegisterRequestType? registration;
  AuthenticateRequestType? assertion;
  Future<RegisterResponseType> Function(RegisterRequestType)? onRegister;
  Future<AuthenticateResponseType> Function(AuthenticateRequestType)?
  onAuthenticate;

  @override
  Future<RegisterResponseType> register(RegisterRequestType request) {
    registration = request;
    final handler = onRegister;
    if (handler == null) throw StateError('Unexpected registration');
    return handler(request);
  }

  @override
  Future<AuthenticateResponseType> authenticate(
    AuthenticateRequestType request,
  ) {
    assertion = request;
    final handler = onAuthenticate;
    if (handler == null) throw StateError('Unexpected assertion');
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
