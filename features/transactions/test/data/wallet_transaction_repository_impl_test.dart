import 'package:flutter_test/flutter_test.dart';
import 'package:labels/labels.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:sync/sync.dart'
    show
        LiquidTransaction,
        LiquidTxOut,
        SyncBusyFailure,
        SyncFailure,
        WalletKey;
import 'package:sync/testing.dart' show testWallet;
import 'package:transactions/src/data/models/transaction_input_model.dart';
import 'package:transactions/src/data/models/wallet_transaction_model.dart';
import 'package:transactions/src/data/mappers/transaction_output_mapper.dart';
import 'package:transactions/src/data/mappers/wallet_transaction_mapper.dart';
import 'package:transactions/src/data/wallet_history_datasource.dart';
import 'package:transactions/src/data/wallet_transaction_repository_impl.dart';

class _MockInventory extends Mock implements WalletInventory {}

class _MockLabels extends Mock implements Labels {}

class _MockHistory extends Mock implements WalletHistoryDatasource {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      WalletKey(id: 'fallback', network: BitcoinNetwork.regtest),
    );
  });

  test(
    'Liquid history does not pass off an unlisted owned output as recipient',
    () async {
      final key = WalletKey(id: 'liquid', network: LiquidNetwork.regtest);
      final wallet = await testWallet(
        key: key,
        transactions: [
          LiquidTransaction(
            txid: 'send',
            feeSat: 26,
            vsize: 200,
            confirmationTime: null,
            kind: 'outgoing',
            policyBalanceSat: -12026,
            unblindedUrl: '',
            inputs: const [],
            outputs: [
              LiquidTxOut(
                outpoint: (txId: 'send', vout: 1),
                valueSat: BigInt.from(8000),
                scriptPubkey: 'change-script',
                standardAddress: 'change-standard',
                confidentialAddress: 'change-confidential',
                isPolicyAsset: true,
              ),
            ],
          ),
        ],
      );
      final history = WalletHistoryDatasource(load: (_) async => Ok(wallet));
      final result = await history.getTransactions(key: key);
      switch (result) {
        case Ok(:final value):
          final output = value.single.outputs.single;
          expect(output.isOwn, isTrue);
          expect(output.vout, 1);
        case Err(:final failure):
          fail('history failed: $failure');
      }
    },
  );

  test(
    'Liquid external recipient is selected even when change precedes it',
    () async {
      final key = WalletKey(id: 'liquid', network: LiquidNetwork.regtest);
      final wallet = await testWallet(
        key: key,
        transactions: [
          LiquidTransaction(
            txid: 'send',
            feeSat: 26,
            vsize: 200,
            confirmationTime: null,
            kind: 'outgoing',
            policyBalanceSat: -12026,
            unblindedUrl: '',
            inputs: const [],
            outputs: [
              LiquidTxOut(
                outpoint: (txId: 'send', vout: 0),
                valueSat: BigInt.from(8000),
                scriptPubkey: 'change-script',
                standardAddress: 'change-standard',
                confidentialAddress: 'change-confidential',
                isPolicyAsset: true,
              ),
            ],
            externalOutputs: const [
              (
                vout: 1,
                scriptPubkey: 'recipient-script',
                address: 'recipient-standard',
              ),
            ],
          ),
        ],
      );
      final history = WalletHistoryDatasource(load: (_) async => Ok(wallet));
      final result = await history.getTransactions(key: key);
      switch (result) {
        case Ok(:final value):
          final entry = value.single;
          final tx = WalletTransactionMapper.toEntity(
            entry,
            walletId: key.id,
            inputs: [],
            outputs: entry.outputs
                .map(TransactionOutputMapper.toEntity)
                .toList(),
            isRbf: false,
          );
          expect(tx.amountSat, 12000);
          expect(tx.toAddress, 'recipient-standard');
          expect(tx.destinationOutput?.vout, 1);
          expect(tx.destinationOutput?.value, isNull);
        case Err(:final failure):
          fail('history failed: $failure');
      }
    },
  );

  test(
    'an absent publication is not an empty history and does not hydrate',
    () async {
      final key = WalletKey(id: 'cold', network: BitcoinNetwork.regtest);
      final wallet = await testWallet(
        key: key,
        load: false,
        beforeFirstFrame: () => fail('History reads must not hydrate a handle'),
      );
      final history = WalletHistoryDatasource(load: (_) async => Ok(wallet));
      expect(
        await history.getTransactions(key: key),
        isA<Err<List<WalletTransactionModel>, SyncFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<SyncBusyFailure>(),
        ),
      );
      expect(wallet.snapshot, isNull);
    },
  );

  test('a transaction with inputs maps into the wallet history', () async {
    final inventory = _MockInventory();
    final labels = _MockLabels();
    final history = _MockHistory();
    when(() => inventory.readWallet('w1')).thenAnswer(
      (_) async => Ok(
        walletRegistrationForTesting(id: 'w1', network: BitcoinNetwork.regtest),
      ),
    );
    when(() => labels.fetch(reference: any(named: 'reference')))
        .thenAnswer((_) async => const Ok(<Label>[]));
    when(
      () => history.getTransactions(
        key: any(named: 'key'),
        toAddress: any(named: 'toAddress'),
      ),
    ).thenAnswer(
      (_) async => const Ok([
        WalletTransactionModel(
          txId: 'tx',
          isIncoming: true,
          amountSat: 250000,
          feeSat: 0,
          vsize: 141,
          inputs: [
            TransactionInputModel.bitcoin(
              txId: 'tx',
              vin: 0,
              isOwn: false,
              previousTxId: 'prev',
              previousTxVout: 0,
            ),
          ],
          outputs: [],
          network: BitcoinNetwork.regtest,
          isRbf: false,
        ),
      ]),
    );
    final repository = WalletTransactionRepositoryImpl(
      inventory: inventory,
      labelsFacade: labels,
      history: history,
      synchronize: (_) async => const Ok(null),
    );

    final result = await repository.getWalletTransactions(walletId: 'w1');

    switch (result) {
      case Ok(:final value):
        expect(value, hasLength(1));
        expect(value.single.inputs, hasLength(1));
      case Err(:final failure):
        fail('history failed: $failure');
    }
  });
}
