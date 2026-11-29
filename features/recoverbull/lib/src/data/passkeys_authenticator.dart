import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:passkeys/authenticator.dart';
import 'package:passkeys/types.dart' hide Result;
import 'package:primitives/primitives.dart';

import '../domain/entities/vault_passkey.dart';
import '../domain/passkey_port.dart';
import '../domain/recoverbull_failure.dart';

/// Platform passkey ceremonies for one build-configured relying party.
///
/// The vault never supplies the relying party, and a credential that does not
/// match the configured one is refused before the platform is called. The
/// caller owns the returned PRF bytes and must erase them.
final class PasskeysAuthenticator implements PasskeyPort {
  static const _name = 'RecoverBull backup';

  /// The WebAuthn challenge is not verified by anybody: no server speaks
  /// WebAuthn, only the PRF output is used. It still has to be a fresh,
  /// unpredictable base64url value.
  static const _challengeBytes = 32;
  static const _prfBytes = 32;

  @override
  final String rpId;
  final PasskeyAuthenticatorInterface _authenticator;

  PasskeysAuthenticator(
    this.rpId, {
    PasskeyAuthenticatorInterface? authenticator,
  }) : _authenticator = authenticator ?? PasskeyAuthenticator();

  @override
  Future<Result<({VaultPasskey passkey, Uint8List prf}), RecoverBullFailure>>
  register({required String userId}) async {
    final random = Random.secure();
    final prfSalt = _randomBytes(random, _prfBytes);
    try {
      final response = await _authenticator.register(
        RegisterRequestType(
          challenge: _encode(_randomBytes(random, _challengeBytes)),
          relyingParty: RelyingPartyType(name: 'RecoverBull', id: rpId),
          user: UserType(displayName: _name, name: _name, id: userId),
          excludeCredentials: const [],
          authSelectionType: AuthenticatorSelectionType(
            requireResidentKey: true,
            residentKey: 'required',
            userVerification: 'required',
          ),
          attestation: 'none',
          // The platform refuses a creation request without algorithms, as
          // Android's GPM does. ES256 then RS256 is the usual order.
          pubKeyCredParams: [
            PubKeyCredParamType(type: 'public-key', alg: -7),
            PubKeyCredParamType(type: 'public-key', alg: -257),
          ],
          prf: _encode(prfSalt),
        ),
      );
      final credentialId = _decode(response.id);
      return switch (_firstPrf(
        response.clientExtensionResults,
        requireEnabled: true,
      )) {
        Err(:final failure) => Err(failure),
        Ok(:final value) => Ok((
          passkey: VaultPasskey(
            rpId: rpId,
            credentialId: credentialId,
            prfSalt: prfSalt,
          ),
          prf: value,
        )),
      };
    } on CredentialNotAuthenticatedException {
      // A subclass of the cancellation exception: the provider reports it both
      // when the user skips the prompt and when the credential fails, so it
      // must stay visible instead of being cleared like a cancellation.
      return const Err(VaultPasskeyUnavailableFailure());
    } on PasskeyAuthCancelledException {
      return const Err(VaultCancelledFailure());
    } on Exception {
      return const Err(VaultPasskeyUnavailableFailure());
    } on ArgumentError {
      return const Err(VaultPasskeyUnavailableFailure());
    }
  }

  @override
  Future<Result<Uint8List, RecoverBullFailure>> authenticate(
    VaultPasskey passkey,
  ) async {
    if (passkey.rpId != rpId) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    try {
      final response = await _authenticator.authenticate(
        AuthenticateRequestType(
          relyingPartyId: rpId,
          challenge: _encode(_randomBytes(Random.secure(), _challengeBytes)),
          mediation: MediationType.Optional,
          preferImmediatelyAvailableCredentials: false,
          userVerification: 'required',
          allowCredentials: [
            CredentialType(
              type: 'public-key',
              id: _encode(passkey.credentialId),
              transports: const [],
            ),
          ],
          prf: _encode(passkey.prfSalt),
        ),
      );
      return _firstPrf(response.clientExtensionResults);
    } on CredentialNotAuthenticatedException {
      return const Err(VaultPasskeyUnavailableFailure());
    } on PasskeyAuthCancelledException {
      return const Err(VaultCancelledFailure());
    } on Exception {
      return const Err(VaultPasskeyUnavailableFailure());
    } on ArgumentError {
      return const Err(VaultPasskeyUnavailableFailure());
    }
  }

  /// Reads the PRF result, which is required because the salt was evaluated in
  /// the same request. Anything else fails before the vault is offered
  /// anywhere.
  ///
  /// [requireEnabled] is set for registration, which must report PRF as
  /// enabled. Only creation reports that capability: Android's GPM omits it
  /// when asserting, but an explicit `false` still means no usable output.
  static Result<Uint8List, RecoverBullFailure> _firstPrf(
    Map<Object?, Object?>? extensionResults, {
    bool requireEnabled = false,
  }) {
    final prf = extensionResults?['prf'];
    if (prf is! Map) return const Err(VaultPasskeyUnavailableFailure());
    final enabled = prf['enabled'];
    if (enabled != null && enabled != true) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    if (requireEnabled && enabled != true) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    final results = prf['results'];
    final first = results is Map ? results['first'] : null;
    if (first is! String) return const Err(VaultPasskeyUnavailableFailure());
    final Uint8List decoded;
    try {
      decoded = _decode(first);
    } on FormatException {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    if (decoded.length != _prfBytes) {
      return const Err(VaultPasskeyUnavailableFailure());
    }
    return Ok(decoded);
  }

  static Uint8List _randomBytes(Random random, int length) =>
      Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

  static String _encode(List<int> value) =>
      base64Url.encode(value).replaceAll('=', '');

  static Uint8List _decode(String value) =>
      Uint8List.fromList(base64Url.decode(base64Url.normalize(value)));
}
