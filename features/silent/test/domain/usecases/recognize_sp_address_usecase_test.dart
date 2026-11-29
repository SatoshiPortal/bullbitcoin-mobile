import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_address_kind.dart';
import 'package:silent/src/domain/ports/sp_recipient_address_validator_port.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/recognize_sp_address_usecase.dart';

class _Validator extends Mock implements SpRecipientAddressValidatorPort {}

void main() {
  late _Validator validator;
  late RecognizeSpAddressUsecase usecase;

  setUpAll(() => registerFallbackValue(BitcoinNetwork.mainnet));

  setUp(() {
    validator = _Validator();
    usecase = RecognizeSpAddressUsecase(validator: validator);
  });

  Future<SilentAddressKind?> kindOf(String input) async =>
      switch (await usecase.execute(input)) {
        Ok(:final value) => value,
        Err() => null,
      };

  void validates(String address, BitcoinNetwork network) => when(
    () => validator.validateRecipientAddress(address, network),
  ).thenAnswer((_) async => const Ok(SpRecipientAddressType.silentPayment));

  test('checks each prefix on the network it names', () async {
    validates('sprt1qexample', BitcoinNetwork.regtest);
    validates('tsp1qexample', BitcoinNetwork.testnet);
    validates('sp1qexample', BitcoinNetwork.mainnet);

    expect(
      await kindOf(' sprt1qexample '),
      SilentAddressKind.silentPaymentRegtest,
    );
    expect(
      await kindOf('tsp1qexample'),
      SilentAddressKind.silentPaymentTestnet,
    );
    expect(await kindOf('sp1qexample'), SilentAddressKind.silentPaymentMainnet);
  });

  test('a bad checksum is not an address', () async {
    when(() => validator.validateRecipientAddress('sp1qbroken', any()))
        .thenAnswer((_) async => const Err(SilentInvalidAddress('checksum')));

    final result = await usecase.execute('sp1qbroken');

    expect(
      (result as Err<SilentAddressKind, SilentFailure>).failure,
      isA<SilentInvalidAddress>(),
    );
  });

  test('a plain bitcoin address is not a silent payment address', () async {
    final result = await usecase.execute('bc1qexample');

    expect(
      (result as Err<SilentAddressKind, SilentFailure>).failure,
      isA<SilentInvalidAddress>(),
    );
    verifyNever(() => validator.validateRecipientAddress(any(), any()));
  });
}
