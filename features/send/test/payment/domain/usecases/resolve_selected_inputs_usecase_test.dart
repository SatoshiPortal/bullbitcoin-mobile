import 'package:primitives/primitives.dart';
import 'package:coins/coins.dart';
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/domain/usecases/resolve_selected_inputs_usecase.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:coins/testing.dart';

class _MockPayjoinSessions extends Mock implements PayjoinSessions {}

void main() {
  late _MockPayjoinSessions payjoinSessions;
  late ResolveSelectedInputsUsecase usecase;

  setUp(() {
    registerFallbackValue(BitcoinNetwork.testnet);
    payjoinSessions = _MockPayjoinSessions();
    usecase = ResolveSelectedInputsUsecase(payjoinSessions);
    when(
      () => payjoinSessions.reservedOutpoints(network: any(named: 'network')),
    ).thenAnswer((_) async => const Ok(<Outpoint>{}));
  });

  test('resolves exactly the requested spendable coins', () async {
    final first = walletUtxoFixture(txId: 'shared', vout: 0, sats: 40000);
    final second = walletUtxoFixture(txId: 'shared', vout: 1, sats: 35000);
    final other = walletUtxoFixture(txId: 'other', sats: 225000);

    final result = await usecase.execute(
      outpoints: const {(txId: 'shared', vout: 0), (txId: 'shared', vout: 1)},
      availableUtxos: [first, second, other],
      network: BitcoinNetwork.testnet,
    );

    expect(result, isA<Ok<List<WalletUtxo>, SendFailure>>());
    expect((result as Ok<List<WalletUtxo>, SendFailure>).value, [
      first,
      second,
    ]);
  });

  test('fails when a requested coin is missing', () async {
    final result = await usecase.execute(
      outpoints: const {
        (txId: 'selected', vout: 0),
        (txId: 'missing', vout: 1),
      },
      availableUtxos: [walletUtxoFixture(txId: 'selected')],
      network: BitcoinNetwork.testnet,
    );

    expect(result, isA<Err<List<WalletUtxo>, SendFailure>>());
    expect(
      (result as Err<List<WalletUtxo>, SendFailure>).failure,
      isA<SendSelectedCoinsUnavailableFailure>(),
    );
  });

  test('fails when a requested coin is frozen', () async {
    final result = await usecase.execute(
      outpoints: const {(txId: 'selected', vout: 0)},
      availableUtxos: [walletUtxoFixture(txId: 'selected', isFrozen: true)],
      network: BitcoinNetwork.testnet,
    );

    expect(result, isA<Err<List<WalletUtxo>, SendFailure>>());
  });

  test('fails when a requested coin is Payjoin-reserved', () async {
    when(
      () => payjoinSessions.reservedOutpoints(network: BitcoinNetwork.testnet),
    ).thenAnswer(
      (_) async => const Ok(<Outpoint>{(txId: 'selected', vout: 0)}),
    );

    final result = await usecase.execute(
      outpoints: const {(txId: 'selected', vout: 0)},
      availableUtxos: [walletUtxoFixture(txId: 'selected')],
      network: BitcoinNetwork.testnet,
    );

    expect(result, isA<Err<List<WalletUtxo>, SendFailure>>());
    expect(
      (result as Err<List<WalletUtxo>, SendFailure>).failure,
      isA<SendSelectedCoinsUnavailableFailure>(),
    );
  });

  test('only asks Payjoin for the wallet\'s own network', () async {
    // The same outpoint is held by a testnet session: a mainnet selection
    // must not read that reservation, and must spend the coin.
    when(
      () => payjoinSessions.reservedOutpoints(network: BitcoinNetwork.testnet),
    ).thenAnswer(
      (_) async => const Ok(<Outpoint>{(txId: 'selected', vout: 0)}),
    );

    final result = await usecase.execute(
      outpoints: const {(txId: 'selected', vout: 0)},
      availableUtxos: [walletUtxoFixture(txId: 'selected')],
      network: BitcoinNetwork.mainnet,
    );

    expect(result, isA<Ok<List<WalletUtxo>, SendFailure>>());
    verify(
      () => payjoinSessions.reservedOutpoints(network: BitcoinNetwork.mainnet),
    ).called(1);
    verifyNever(
      () => payjoinSessions.reservedOutpoints(network: BitcoinNetwork.testnet),
    );
  });

  test('never asks Payjoin for a Liquid selection', () async {
    final result = await usecase.execute(
      outpoints: const {(txId: 'liquid', vout: 0)},
      availableUtxos: [
        WalletUtxo.liquid(
          walletId: 'wallet-1',
          txId: 'liquid',
          vout: 0,
          scriptPubkey: 'script',
          amountSat: BigInt.from(100000),
          standardAddress: 'ex1qaddr',
          confidentialAddress: 'lq1qqaddr',
        ),
      ],
      network: LiquidNetwork.testnet,
    );

    expect(result, isA<Ok<List<WalletUtxo>, SendFailure>>());
    verifyNever(
      () => payjoinSessions.reservedOutpoints(network: any(named: 'network')),
    );
  });
}
