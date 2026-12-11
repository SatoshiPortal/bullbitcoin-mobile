import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_recipient.dart';
import 'package:silent/src/domain/ports/sp_recipient_address_validator_port.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_network_usecase.dart';
import 'package:silent/src/domain/usecases/validate_sp_recipient_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rust_bindings/bwk.dart' as bwk;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:silent/src/data/bwk_sp_recipient_address_validator.dart';

class _MockGetSpNetworkUsecase extends Mock implements GetSpNetworkUsecase {}

class _MockSpRecipientAddressValidatorPort extends Mock
    implements SpRecipientAddressValidatorPort {}

void main() {
  late _MockGetSpNetworkUsecase networkUsecase;
  late _MockSpRecipientAddressValidatorPort validator;
  late ValidateSpRecipientUsecase usecase;

  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.mainnet);
  });

  setUp(() {
    networkUsecase = _MockGetSpNetworkUsecase();
    validator = _MockSpRecipientAddressValidatorPort();
    usecase = ValidateSpRecipientUsecase(
      getSpNetworkUsecase: networkUsecase,
      validator: validator,
    );
  });

  SilentFailure? failureOf(Result<SilentRecipient, SilentFailure> r) =>
      r is Err<SilentRecipient, SilentFailure> ? r.failure : null;

  test(
    'a link refuses the native Bitcoin fallback without consulting a session',
    () async {
      final linkValidator = ValidateSpRecipientUsecase(
        getSpNetworkUsecase: networkUsecase,
        validator: BwkSpRecipientAddressValidator(
          validateRecipientAddress: ({
            required address,
            required network,
          }) async => bwk.SpRecipientAddressKind.standard,
        ),
      );
      expect(
        await linkValidator.validateLink('sp1example', BitcoinNetwork.mainnet),
        isA<Err<void, SilentFailure>>(),
      );
      verifyZeroInteractions(networkUsecase);
    },
  );

  group('real BIP352 link validation', () {
    setUpAll(BullSdk.init);
    tearDownAll(BullSdk.dispose);
    test('rejects the BIP352 public vector re-encoded with valid Bech32', () async {
      const wrongChecksumVariant =
          'sp1qqgste7k9hx0qftg6qmwlkqtwuy6cycyavzmzj85c6qdfhjdpdjtdgqjuexzk6murw56suy3e0rd2cgqvycxttddwsvgxe2usfpxumr70xcsaxvtw';
      final validator = ValidateSpRecipientUsecase(
        getSpNetworkUsecase: networkUsecase,
        validator: BwkSpRecipientAddressValidator(),
      );
      expect(
        await validator.validateLink(
          wrongChecksumVariant,
          BitcoinNetwork.mainnet,
        ),
        isA<Err<void, SilentFailure>>(),
      );
      verifyZeroInteractions(networkUsecase);
    });
    test('validates public fixtures on mainnet and testnet without a session', () async {
      // Public addresses from BIP352 and silent_payments_seed_bindings_test.dart.
      const mainnet =
          'sp1qqgste7k9hx0qftg6qmwlkqtwuy6cycyavzmzj85c6qdfhjdpdjtdgqjuexzk6murw56suy3e0rd2cgqvycxttddwsvgxe2usfpxumr70xc9pkqwv';
      const testnet =
          'tsp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3n';
      final linkValidator = ValidateSpRecipientUsecase(
        getSpNetworkUsecase: networkUsecase,
        validator: BwkSpRecipientAddressValidator(),
      );
      for (final (address, network) in [
        (mainnet, BitcoinNetwork.mainnet),
        (testnet, BitcoinNetwork.testnet),
        (testnet.toUpperCase(), BitcoinNetwork.testnet),
      ]) {
        expect(
          await linkValidator.validateLink(address, network),
          isA<Ok<void, SilentFailure>>(),
        );
      }
      for (final (address, network) in [
        (testnet, BitcoinNetwork.mainnet),
        (mainnet, BitcoinNetwork.testnet),
        ('${mainnet}x', BitcoinNetwork.mainnet),
        ('T${testnet.substring(1)}', BitcoinNetwork.testnet),
        ('1BoatSLRHtKNngkdXEeobR76b53LETtpyT', BitcoinNetwork.mainnet),
      ]) {
        final result = await linkValidator.validateLink(address, network);
        expect(result, isA<Err<void, SilentFailure>>());
        expect(result.toString(), isNot(contains(address)));
      }
      verifyZeroInteractions(networkUsecase);
    });
  });

  test('accepts a matching-network silent payment address', () async {
    when(() => networkUsecase.execute())
        .thenReturn(const Ok(BitcoinNetwork.mainnet));
    when(
      () => validator.validateRecipientAddress(
        'sp1qexample',
        BitcoinNetwork.mainnet,
      ),
    ).thenAnswer((_) async => const Ok(SpRecipientAddressType.silentPayment));
    final result = await usecase.execute(
      input: 'sp1qexample',
      amountSat: Sats.fromInt(1000),
      isMax: false,
    );
    expect(result, isA<Ok<SilentRecipient, SilentFailure>>());
    expect(
      (result as Ok<SilentRecipient, SilentFailure>).value,
      isA<SilentRecipientSp>(),
    );
  });

  test('rejects a testnet address on a mainnet wallet', () async {
    when(() => networkUsecase.execute())
        .thenReturn(const Ok(BitcoinNetwork.mainnet));
    when(
      () => validator.validateRecipientAddress(
        'tsp1qexample',
        BitcoinNetwork.mainnet,
      ),
    ).thenAnswer((_) async => const Err(SilentAddressNetworkMismatch()));
    final result = await usecase.execute(
      input: 'tsp1qexample',
      amountSat: Sats.zero,
      isMax: false,
    );
    expect(failureOf(result), isA<SilentAddressNetworkMismatch>());
  });

  test('rejects an sprt1 address on a testnet wallet', () async {
    when(() => networkUsecase.execute())
        .thenReturn(const Ok(BitcoinNetwork.testnet));
    when(
      () => validator.validateRecipientAddress(
        'sprt1qexample',
        BitcoinNetwork.testnet,
      ),
    ).thenAnswer((_) async => const Err(SilentAddressNetworkMismatch()));
    final result = await usecase.execute(
      input: 'sprt1qexample',
      amountSat: Sats.zero,
      isMax: false,
    );
    expect(failureOf(result), isA<SilentAddressNetworkMismatch>());
  });

  test('fails closed on a network read error', () async {
    when(() => networkUsecase.execute())
        .thenReturn(const Err(SilentUnexpected('read')));
    final result = await usecase.execute(
      input: 'sp1qexample',
      amountSat: Sats.zero,
      isMax: false,
    );
    // Forwarded unchanged: the guard must never be skipped on a read error.
    expect(failureOf(result), isA<SilentUnexpected>());
    verifyNever(() => validator.validateRecipientAddress(any(), any()));
  });

  test('accepts a standard bitcoin address on a matching network', () async {
    when(() => networkUsecase.execute())
        .thenReturn(const Ok(BitcoinNetwork.mainnet));
    when(
      () => validator.validateRecipientAddress(
        'bc1qexample',
        BitcoinNetwork.mainnet,
      ),
    ).thenAnswer((_) async => const Ok(SpRecipientAddressType.standard));
    final result = await usecase.execute(
      input: 'bc1qexample',
      amountSat: Sats.fromInt(500),
      isMax: false,
    );
    expect(result, isA<Ok<SilentRecipient, SilentFailure>>());
    expect(
      (result as Ok<SilentRecipient, SilentFailure>).value,
      isA<SilentRecipientStandard>(),
    );
  });

  test('rejects a standard bitcoin address from another network', () async {
    when(() => networkUsecase.execute())
        .thenReturn(const Ok(BitcoinNetwork.testnet));
    when(
      () => validator.validateRecipientAddress(
        'bc1qexample',
        BitcoinNetwork.testnet,
      ),
    ).thenAnswer((_) async => const Err(SilentAddressNetworkMismatch()));
    final result = await usecase.execute(
      input: 'bc1qexample',
      amountSat: Sats.fromInt(500),
      isMax: false,
    );
    expect(failureOf(result), isA<SilentAddressNetworkMismatch>());
  });

  test('rejects an unrecognized address with SilentInvalidAddress', () async {
    when(() => networkUsecase.execute())
        .thenReturn(const Ok(BitcoinNetwork.mainnet));
    when(
      () => validator.validateRecipientAddress(
        'lnbc1qexample',
        BitcoinNetwork.mainnet,
      ),
    ).thenAnswer((_) async => const Err(SilentInvalidAddress('invalid')));
    final result = await usecase.execute(
      input: 'lnbc1qexample',
      amountSat: Sats.fromInt(500),
      isMax: false,
    );
    expect(failureOf(result), isA<SilentInvalidAddress>());
  });
}
