import 'package:bull_recoverbull/src/domain/entities/encrypted_vault.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_backup_policy.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_ceremony.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_passkey.dart';
import 'package:bull_recoverbull/src/domain/recoverbull_failure.dart';
import 'package:bull_recoverbull/src/domain/repositories/passkey_authenticator_port.dart';
import 'package:bull_recoverbull/src/domain/usecases/passkey_ceremony_usecase.dart';
import 'package:convert/convert.dart' as convert;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:recoverbull/recoverbull.dart'
    show PasskeyDerivation, encodeCredentialId;

void main() {
  const rpId = 'passkey-demo.ethicnology.com';
  const enabledPolicy = PasskeyBackupPolicy(
    debug: true,
    android: true,
    network: BitcoinNetwork.regtest,
  );
  const disabledPolicy = PasskeyBackupPolicy(
    debug: false,
    android: true,
    network: BitcoinNetwork.regtest,
  );
  final backupId = List<int>.generate(32, (i) => i + 1);
  final credentialId = List<int>.generate(16, (i) => 0x40 + i);
  final prfOutput = List<int>.generate(32, (i) => 0xa0 + i);

  EncryptedVault passkeyVault({String relyingParty = rpId}) =>
      EncryptedVault.passkey(
        id: convert.hex.encode(backupId),
        passkey: VaultPasskey(rpId: relyingParty, credentialId: credentialId),
        ciphertext: List<int>.filled(29, 0x5a),
        createdAt: DateTime.utc(2026, 11, 20),
      );

  final v1Vault = EncryptedVault(
    id: convert.hex.encode(backupId),
    salt: '22' * 16,
    ciphertext: List<int>.filled(64, 0),
    createdAt: DateTime.utc(2026, 11, 20),
  );

  ({List<int> authenticationKey, List<int> encryptionKey}) expected() =>
      PasskeyDerivation.deriveKeys(
        prfOutput: prfOutput,
        rpId: rpId,
        credentialId: credentialId,
        backupId: backupId,
      );

  test('a disabled build performs no ceremony', () async {
    final port = _FakePort();

    expect(
      await PasskeyCeremonyUsecase(
        disabledPolicy,
        port,
      ).register(backupId: backupId),
      isErr<PasskeyBackupRegistration>(),
    );
    expect(
      await PasskeyCeremonyUsecase(
        disabledPolicy,
        port,
      ).restore(vault: passkeyVault()),
      isErr<PasskeyServerKeys>(),
    );
    expect(port.registrations, 0);
    expect(port.assertions, 0);
  });

  test('a version 1 vault never reaches the authenticator', () async {
    final port = _FakePort();

    expect(
      await PasskeyCeremonyUsecase(enabledPolicy, port).restore(vault: v1Vault),
      isErr<PasskeyServerKeys>(),
    );
    expect(port.assertions, 0);
  });

  test('a different relying party is rejected before the plugin', () async {
    final port = _FakePort();

    expect(
      await PasskeyCeremonyUsecase(
        enabledPolicy,
        port,
      ).restore(vault: passkeyVault(relyingParty: 'other.example.com')),
      isErr<PasskeyServerKeys>(),
    );
    expect(port.assertions, 0);
  });

  test('registration derives the exact expected server keys', () async {
    final port = _FakePort()
      ..registration = Ok(
        PasskeyRegistration(
          credentialId: credentialId,
          prfOutput: List<int>.of(prfOutput),
        ),
      );

    final result = await PasskeyCeremonyUsecase(
      enabledPolicy,
      port,
    ).register(backupId: backupId);

    switch (result) {
      case Ok(:final value):
        expect(value.passkey.rpId, rpId);
        expect(value.passkey.credentialId, credentialId);
        expect(value.keys.authenticationKey, expected().authenticationKey);
        expect(value.keys.encryptionKey, expected().encryptionKey);
      case Err():
        fail('Expected a registration');
    }
    expect(port.registrations, 1);
    expect(port.rpId, rpId);
    expect(port.backupId, backupId);
    expect(port.prfSalt, PasskeyDerivation.prfSalt(backupId: backupId));
    expect(port.challenge, hasLength(32));
    expect(encodeCredentialId(port.challenge ?? const []), isNotEmpty);
    expect(port.returnedPrfOutput, List<int>.filled(32, 0));
  });

  test('two registrations use different CSPRNG challenges', () async {
    final port = _FakePort()
      ..registration = Ok(
        PasskeyRegistration(
          credentialId: credentialId,
          prfOutput: List<int>.of(prfOutput),
        ),
      );
    final usecase = PasskeyCeremonyUsecase(enabledPolicy, port);

    await usecase.register(backupId: backupId);
    final first = port.challenge;
    await usecase.register(backupId: backupId);

    expect(port.challenge, isNot(first));
  });

  test(
    'a version 2 assertion derives the exact expected server keys',
    () async {
      final port = _FakePort()
        ..assertion = Ok(
          PasskeyAssertion(
            credentialId: List<int>.of(credentialId),
            userHandle: List<int>.of(backupId),
            prfOutput: List<int>.of(prfOutput),
          ),
        );

      final result = await PasskeyCeremonyUsecase(
        enabledPolicy,
        port,
      ).restore(vault: passkeyVault());

      switch (result) {
        case Ok(:final value):
          expect(value.authenticationKey, expected().authenticationKey);
          expect(value.encryptionKey, expected().encryptionKey);
        case Err():
          fail('Expected an assertion');
      }
      expect(port.assertions, 1);
      expect(port.rpId, rpId);
      expect(port.backupId, backupId);
      expect(port.credentialId, credentialId);
      expect(port.prfSalt, PasskeyDerivation.prfSalt(backupId: backupId));
      expect(port.returnedPrfOutput, List<int>.filled(32, 0));
    },
  );

  test('a returned credential that is not the persisted one fails', () async {
    final port = _FakePort()
      ..assertion = Ok(
        PasskeyAssertion(
          credentialId: List<int>.generate(16, (i) => 0x60 + i),
          userHandle: List<int>.of(backupId),
          prfOutput: List<int>.of(prfOutput),
        ),
      );

    expect(
      await PasskeyCeremonyUsecase(
        enabledPolicy,
        port,
      ).restore(vault: passkeyVault()),
      isErr<PasskeyServerKeys>(),
    );
    expect(port.assertions, 1);
    expect(port.returnedPrfOutput, List<int>.filled(32, 0));
  });

  test('a returned user handle that is not the vault id fails', () async {
    final port = _FakePort()
      ..assertion = Ok(
        PasskeyAssertion(
          credentialId: List<int>.of(credentialId),
          userHandle: List<int>.of(backupId)..[0] ^= 0xff,
          prfOutput: List<int>.of(prfOutput),
        ),
      );

    expect(
      await PasskeyCeremonyUsecase(
        enabledPolicy,
        port,
      ).restore(vault: passkeyVault()),
      isErr<PasskeyServerKeys>(),
    );
    expect(port.returnedPrfOutput, List<int>.filled(32, 0));
  });

  test('an empty user handle fails before derivation', () async {
    final port = _FakePort()
      ..assertion = Ok(
        PasskeyAssertion(
          credentialId: List<int>.of(credentialId),
          userHandle: const [],
          prfOutput: List<int>.of(prfOutput),
        ),
      );

    expect(
      await PasskeyCeremonyUsecase(
        enabledPolicy,
        port,
      ).restore(vault: passkeyVault()),
      isErr<PasskeyServerKeys>(),
    );
    expect(port.returnedPrfOutput, List<int>.filled(32, 0));
  });

  test(
    'a PRF output that is not 32 bytes fails instead of truncating',
    () async {
      final port = _FakePort()
        ..registration = Ok(
          PasskeyRegistration(
            credentialId: credentialId,
            prfOutput: List<int>.filled(31, 0x11),
          ),
        );

      expect(
        await PasskeyCeremonyUsecase(
          enabledPolicy,
          port,
        ).register(backupId: backupId),
        isErr<PasskeyBackupRegistration>(),
      );
      expect(port.returnedPrfOutput, List<int>.filled(31, 0));
    },
  );

  test('a ceremony error is returned as the typed failure', () async {
    const failure = VaultCancelledFailure();
    final port = _FakePort()..assertion = const Err(failure);

    expect(
      await PasskeyCeremonyUsecase(
        enabledPolicy,
        port,
      ).restore(vault: passkeyVault()),
      isErr<PasskeyServerKeys>(failure: same(failure)),
    );
  });
}

Matcher isErr<T>({Matcher? failure}) {
  final matcher = isA<Err<T, RecoverBullFailure>>();
  return failure == null
      ? matcher.having(
          (result) => result.failure,
          'failure',
          isA<VaultPasskeyUnavailableFailure>(),
        )
      : matcher.having((result) => result.failure, 'failure', failure);
}

final class _FakePort implements PasskeyAuthenticatorPort {
  Result<PasskeyRegistration, RecoverBullFailure>? registration;
  Result<PasskeyAssertion, RecoverBullFailure>? assertion;
  int registrations = 0;
  int assertions = 0;
  String? rpId;
  List<int>? challenge;
  List<int>? backupId;
  List<int>? credentialId;
  List<int>? prfSalt;
  List<int>? returnedPrfOutput;

  @override
  Future<Result<PasskeyRegistration, RecoverBullFailure>> register({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> prfSalt,
  }) async {
    registrations++;
    this.rpId = rpId;
    this.challenge = challenge;
    this.backupId = backupId;
    this.prfSalt = prfSalt;
    final result = registration ?? (throw StateError('Unexpected register'));
    if (result case Ok(:final value)) returnedPrfOutput = value.prfOutput;
    return result;
  }

  @override
  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> credentialId,
    required List<int> prfSalt,
  }) async {
    assertions++;
    this.rpId = rpId;
    this.challenge = challenge;
    this.backupId = backupId;
    this.credentialId = credentialId;
    this.prfSalt = prfSalt;
    final result = assertion ?? (throw StateError('Unexpected assertion'));
    if (result case Ok(:final value)) returnedPrfOutput = value.prfOutput;
    return result;
  }
}
