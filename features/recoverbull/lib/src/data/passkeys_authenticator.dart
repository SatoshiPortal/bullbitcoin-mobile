import 'package:flutter/services.dart' show PlatformException;
import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart' hide Result;
import 'package:primitives/primitives.dart';
import 'package:recoverbull/recoverbull.dart'
    show
        PasskeyDerivation,
        RecoverBullException,
        decodeCredentialId,
        encodeCredentialId;

import '../domain/entities/passkey_ceremony.dart';
import '../domain/recoverbull_failure.dart';
import '../domain/repositories/passkey_authenticator_port.dart';

/// Drives the installed `passkeys` plugin for the RecoverBull ceremonies.
///
/// Registration requests a discoverable credential with required user
/// verification and the PRF extension. The plugin represents the PRF request
/// as `prf.eval.first` (its 2.24.2 request type has no separate enable flag),
/// which is the create form that enables PRF for the credential. The response
/// must carry `prf.results.first` directly; there is no fallback to
/// `prf.enabled` alone and no second ceremony.
///
/// This adapter only converts platform values into owned bytes and maps plugin
/// failures to [VaultPasskeyUnavailableFailure]. Bindings are checked in
/// `PasskeyCeremonyUsecase`, never here.
final class PasskeysAuthenticator implements PasskeyAuthenticatorPort {
  final PasskeyAuthenticatorInterface _authenticator;

  PasskeysAuthenticator([PasskeyAuthenticatorInterface? authenticator])
    : _authenticator = authenticator ?? PasskeyAuthenticator();

  @override
  Future<Result<PasskeyRegistration, RecoverBullFailure>> register({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> prfSalt,
  }) => _guard(() async {
    final response = await _authenticator.register(
      RegisterRequestType(
        challenge: _encode(challenge),
        relyingParty: RelyingPartyType(name: 'RecoverBull', id: rpId),
        user: UserType(
          displayName: 'RecoverBull backup',
          name: 'RecoverBull backup',
          id: _encode(backupId),
        ),
        excludeCredentials: const [],
        authSelectionType: AuthenticatorSelectionType(
          requireResidentKey: true,
          residentKey: 'required',
          userVerification: 'required',
        ),
        pubKeyCredParams: [
          PubKeyCredParamType(type: 'public-key', alg: -7),
          PubKeyCredParamType(type: 'public-key', alg: -257),
        ],
        prf: _encode(prfSalt),
      ),
    );
    return PasskeyRegistration(
      credentialId: _bytes(response.rawId, 'credential id'),
      prfOutput: _prfOutput(response.clientExtensionResults),
    );
  });

  @override
  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> credentialId,
    required List<int> prfSalt,
  }) => _guard(() async {
    final response = await _authenticator.authenticate(
      AuthenticateRequestType(
        relyingPartyId: rpId,
        challenge: _encode(challenge),
        mediation: MediationType.Optional,
        preferImmediatelyAvailableCredentials: true,
        userVerification: 'required',
        allowCredentials: [
          CredentialType(
            type: 'public-key',
            id: _encode(credentialId),
            transports: const [],
          ),
        ],
        prf: _encode(prfSalt),
      ),
    );
    final handle = response.userHandle;
    if (handle.isEmpty) {
      throw RecoverBullException('Missing user handle');
    }
    // The user handle is decoded once from its canonical unpadded Base64URL
    // text into the exact bytes the authenticator returned. It is never
    // hashed, case-folded or decoded as a text identifier.
    return PasskeyAssertion(
      credentialId: _bytes(response.rawId, 'credential id'),
      userHandle: _bytes(handle, 'user handle'),
      prfOutput: _prfOutput(response.clientExtensionResults),
    );
  });

  static String _encode(List<int> value) => encodeCredentialId(value);

  static List<int> _bytes(String value, String name) {
    try {
      return List<int>.of(decodeCredentialId(value));
    } on RecoverBullException {
      throw RecoverBullException('Invalid $name');
    }
  }

  /// Reads the direct first PRF result. An explicit `prf.enabled: false`, a
  /// missing `results.first`, or a result that is not the 32 bytes the key
  /// derivation requires is rejected here, before any binding is attempted.
  static List<int> _prfOutput(Map<String?, Object?>? extensions) {
    final prf = extensions?['prf'];
    if (prf is! Map) throw RecoverBullException('PRF unavailable');
    if (prf['enabled'] == false) {
      throw RecoverBullException('PRF disabled');
    }
    final results = prf['results'];
    if (results is! Map) throw RecoverBullException('PRF unavailable');
    final first = results['first'];
    if (first is! String || first.isEmpty) {
      throw RecoverBullException('PRF unavailable');
    }
    final bytes = _bytes(first, 'PRF output');
    if (bytes.length != PasskeyDerivation.keyLength) {
      throw RecoverBullException('Invalid PRF output');
    }
    return bytes;
  }

  /// Every plugin failure becomes one typed failure. Plugin codes, platform
  /// messages and exception details never leave this boundary.
  static Future<Result<T, RecoverBullFailure>> _guard<T>(
    Future<T> Function() action,
  ) async {
    try {
      return Ok(await action());
    } on AuthenticatorException {
      return const Err(VaultPasskeyUnavailableFailure());
    } on PlatformException {
      return const Err(VaultPasskeyUnavailableFailure());
    } on RecoverBullException {
      return const Err(VaultPasskeyUnavailableFailure());
    } on FormatException {
      return const Err(VaultPasskeyUnavailableFailure());
    }
  }
}
