import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:satoshifier/bbqr.dart';

import 'package:preferences/preferences.dart';
import 'package:send/src/broadcast_signed_tx/domain/broadcast_imported_bitcoin_usecase.dart';
import 'package:sync/sync.dart' show BitcoinTx;
import 'package:primitives/primitives.dart';
import 'package:send/src/broadcast_signed_tx/domain/broadcast_signed_tx_failure.dart';
import 'package:send/src/broadcast_signed_tx/domain/verify_broadcast_signed_tx_usecase.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_cubit.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_failure_l10n.dart';
import 'package:send_pages/send_pages.dart' show BroadcastSignedTxIssue;
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:rust_bindings/rust_bindings.dart';
import 'package:convert/convert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:spend/spend.dart';
import 'package:spend/testing.dart';

class _MockBroadcastImportedBitcoin extends Mock
    implements BroadcastImportedBitcoinUsecase {}

class _MockVerifySignedTxUsecase extends Mock
    implements VerifyBroadcastSignedTxUsecase {}

final class _FailingSpend extends FakeSpend {
  final SpendFailure failure;
  _FailingSpend(this.failure);

  @override
  Future<Result<String, SpendFailure>> broadcastImportedBitcoin({
    required String transaction,
    required BitcoinNetwork network,
    required bool isPsbt,
  }) async => Err(failure);
}

final class _VerifyingSpend extends FakeSpend {
  PreparedBitcoinSpend? reviewed;

  @override
  Result<void, SpendFailure> verifyExternalBitcoin({
    required String unsignedPsbt,
    required String signedTransaction,
    required bool isPsbt,
  }) => SpendFixtures.verifyBitcoin(
    unsignedPsbt: unsignedPsbt,
    signedTransaction: signedTransaction,
    isPsbt: isPsbt,
  );

  @override
  Future<Result<SignedBitcoinSpend, SpendFailure>> verifySignedBitcoin({
    required PreparedBitcoinSpend prepared,
    required String signedTransaction,
    required bool isPsbt,
  }) async {
    reviewed = prepared;
    return verifyExternalBitcoin(
      unsignedPsbt: prepared.unsignedPsbt,
      signedTransaction: signedTransaction,
      isPsbt: isPsbt,
    ).map((_) => SpendFixtures.signedBitcoin(signedTransaction));
  }
}

class _MockEnvironment extends Mock implements ActiveEnvironmentReader {}

void main() {
  setUpAll(BullSdk.init);

  const psbt =
      'cHNidP8BAFICAAAAARERERERERERERERERERERERERERERERERERERERERERAAAAAAD9////'
      'AaCGAQAAAAAAFgAUIiIiIiIiIiIiIiIiIiIiIiIiIiIAAAAAAAEBH2iHAQAAAAAAFgAUMzMz'
      'MzMzMzMzMzMzMzMzMzMzMzMAAA==';
  const tx =
      '020000000111111111111111111111111111111111111111111111111111111111111111110000000000fdffffff'
      '01a086010000000000160014222222222222222222222222222222222222222200000000';

  group('NFC PushTx', () {
    const channel = MethodChannel('flutter_nfc_kit/method');
    final messenger =
        TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    late BroadcastSignedTxCubit cubit;
    late String rawTx;
    late String fragment;

    String encodePart(List<int> bytes) =>
        base64Url.encode(bytes).replaceAll('=', '');
    List<int> checksumOf(List<int> bytes) =>
        sha256.convert(bytes).bytes.sublist(24);
    String pushTxFragment(List<int> bytes) =>
        't=${encodePart(bytes)}&c=${encodePart(checksumOf(bytes))}';

    void readUri(String uri) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'readNDEF');
        return jsonEncode([
          {
            'identifier': '',
            'type': '55',
            // URI RTD prefix byte 0: the remainder contains the full URI.
            'payload': hex.encode([0, ...utf8.encode(uri)]),
            'typeNameFormat': 'nfcWellKnown',
          },
        ]);
      });
    }

    setUp(() {
      final parsedPsbt = bdk.Psbt(psbtBase64: psbt);
      final transaction = parsedPsbt.extractTx();
      final bytes = transaction.serialize();
      rawTx = hex.encode(bytes);
      fragment = pushTxFragment(bytes);
      transaction.dispose();
      parsedPsbt.dispose();
      cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
      );
      addTearDown(cubit.close);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    test(
      'only publishes a URI with its successfully parsed transaction',
      () async {
        final uri = 'https://example.invalid/push#$fragment';
        readUri(uri);
        final states = cubit.stream.toList();
        await cubit.onNfcScanned();

        expect(cubit.state.transaction?.data, rawTx);
        expect(cubit.state.pushTxUri, Uri.parse(uri));

        await cubit.tryParseTransaction('not a transaction');
        expect(cubit.state.failure, isA<InvalidTransactionFailure>());
        expect(cubit.state.pushTxUri, isNull, reason: 'stale PushTx URI');
        expect(cubit.state.transaction, isNull);

        await cubit.close();
        expect(
          (await states)
              .where((state) => state.transaction?.data == rawTx)
              .map((state) => state.pushTxUri),
          everyElement(Uri.parse(uri)),
        );
      },
    );

    test('rejects missing host, HTTP, bad and ambiguous parameters', () async {
      for (final uri in [
        'https:/push#$fragment',
        'http://example.invalid/push#$fragment',
        'https://example.invalid/push#$fragment&t=AA',
        'https://example.invalid/push#$fragment&%63=AAAAAA',
        'https://example.invalid/push#t=%25&c=AAAAAA',
        'https://example.invalid/push#t=AA&c=AAAAAA',
      ]) {
        readUri(uri);
        await cubit.onNfcScanned();
        expect(cubit.state.failure, isA<InvalidPushTxFailure>());
        expect(cubit.state.pushTxUri, isNull);
        expect(cubit.state.transaction, isNull);
      }
    });

    test('rejects a bad checksum before any transaction decoding', () async {
      for (final bytes in [
        [0],
        hex.decode(rawTx),
      ]) {
        final checksum = checksumOf(bytes);
        checksum[0] ^= 1;
        readUri(
          'https://example.invalid/push'
          '#t=${encodePart(bytes)}&c=${encodePart(checksum)}',
        );
        await cubit.onNfcScanned();
        // The malformed bytes would produce InvalidTransactionFailure if
        // decoding ran before checksum verification.
        expect(cubit.state.failure, isA<InvalidPushTxFailure>());
        expect(cubit.state.transaction, isNull);
        expect(cubit.state.pushTxUri, isNull);
      }
    });

    test(
      'invalid transaction with valid checksum clears the previous URI',
      () async {
        readUri('https://example.invalid/push#$fragment');
        await cubit.onNfcScanned();
        expect(cubit.state.pushTxUri, isNotNull);

        readUri('https://example.invalid/push#${pushTxFragment([0])}');
        await cubit.onNfcScanned();
        expect(cubit.state.failure, isA<InvalidTransactionFailure>());
        expect(cubit.state.pushTxUri, isNull);
        expect(cubit.state.transaction, isNull);
      },
    );

    test('a transport failure clears the previous URI and payload', () async {
      readUri('https://example.invalid/push#$fragment');
      await cubit.onNfcScanned();
      expect(cubit.state.pushTxUri, isNotNull);

      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'readNDEF');
        throw PlatformException(code: 'tag_lost', message: 'private-tag-data');
      });
      await cubit.onNfcScanned();

      expect(cubit.state.failure, isA<PushTxReadFailure>());
      expect(cubit.state.failure?.logMessage, isNull);
      expect(cubit.state.failure?.issue, BroadcastSignedTxIssue.unexpected);
      expect(cubit.state.pushTxUri, isNull);
      expect(cubit.state.transaction, isNull);
    });

    test('malformed NFC URI maps to the invalid PushTx message', () async {
      readUri('https://[invalid');
      await cubit.onNfcScanned();

      expect(cubit.state.failure, isA<InvalidPushTxFailure>());
      expect(cubit.state.failure?.issue, BroadcastSignedTxIssue.invalidPushTx);
      expect(cubit.state.pushTxUri, isNull);
      expect(cubit.state.transaction, isNull);
    });
  });

  test(
    'accepts one QR result per scan and allows a fresh scan after reset',
    () async {
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
      );
      addTearDown(cubit.close);
      final imported = cubit.stream
          .where((state) => state.transaction != null)
          .toList();
      await cubit.onQrScanned('invalid QR data');
      expect(cubit.state.transaction, isNull);
      await cubit.onQrScanned(tx);
      final first = cubit.state.transaction;
      expect(first?.data, tx);
      await cubit.onQrScanned(tx);
      expect(cubit.state.transaction, same(first));

      await cubit.resetState();
      await cubit.onQrScanned(tx);
      expect(cubit.state.transaction?.data, tx);
      await cubit.close();
      expect(await imported, hasLength(2));
    },
  );

  for (final firstSucceeds in [true, false]) {
    test(
      'animated QR repeats cannot replace a pending verification ($firstSucceeds)',
      () async {
        final verificationStarted = Completer<void>();
        final verification =
            Completer<Result<void, BroadcastSignedTxFailure>>();
        final verifier = _MockVerifySignedTxUsecase();
        var attempts = 0;
        when(
          () => verifier.execute(
            unsignedPsbt: psbt,
            signedTransaction: tx,
            isPsbt: false,
          ),
        ).thenAnswer((_) {
          if (++attempts == 1) {
            verificationStarted.complete();
            return verification.future;
          }
          return Future.value(const Ok(null));
        });
        final cubit = BroadcastSignedTxCubit(
          network: BitcoinNetwork.testnet,
          broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
          verifySignedTxUsecase: verifier,
          prepared: SpendFixtures.preparedBitcoin(
            unsignedPsbt: psbt,
            fee: Sats.zero,
          ),
        );
        addTearDown(cubit.close);
        final imported = cubit.stream
            .where((state) => state.transaction != null)
            .toList();
        final first = 'B\$HT0200${tx.substring(0, 80).toUpperCase()}';
        final second = 'B\$HT0201${tx.substring(80).toUpperCase()}';

        // Both distinct fragments can arrive before the first callback unwinds.
        final firstDelivery = cubit.onQrScanned(first);
        final secondDelivery = cubit.onQrScanned(second);
        final deliveries = Future.wait([firstDelivery, secondDelivery]);
        await Future.any([
          verificationStarted.future,
          deliveries.then((_) => fail('The BBQR did not reach verification')),
        ]);
        await cubit.onQrScanned(first);
        await cubit.onQrScanned(second);
        verification.complete(
          firstSucceeds
              ? const Ok(null)
              : const Err(InvalidTransactionFailure()),
        );
        await deliveries;

        expect(attempts, 1);
        if (firstSucceeds) {
          expect(cubit.state.transaction?.data, tx);
          await cubit.onQrScanned(tx);
          expect(attempts, 1);
        } else {
          expect(cubit.state.failure, isA<InvalidTransactionFailure>());
          expect(cubit.state.transaction, isNull);
          await cubit.onQrScanned(tx);
          expect(cubit.state.transaction?.data, tx);
          expect(cubit.state.failure, isNull);
          expect(attempts, 2);
        }
        await cubit.close();
        expect(await imported, hasLength(1));
      },
    );
  }

  for (final replacement in ['reset', 'manual', 'nfc']) {
    test('$replacement still supersedes a pending QR import', () async {
      final started = Completer<void>();
      final result = Completer<Result<void, BroadcastSignedTxFailure>>();
      final verifier = _MockVerifySignedTxUsecase();
      var attempts = 0;
      when(
        () => verifier.execute(
          unsignedPsbt: psbt,
          signedTransaction: tx,
          isPsbt: false,
        ),
      ).thenAnswer((_) {
        if (++attempts > 1) return Future.value(const Ok(null));
        started.complete();
        return result.future;
      });
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: verifier,
        prepared: SpendFixtures.preparedBitcoin(
          unsignedPsbt: psbt,
          fee: Sats.zero,
        ),
      );
      addTearDown(cubit.close);
      final qr = cubit.onQrScanned(tx);
      await started.future;

      switch (replacement) {
        case 'reset':
          await cubit.resetState();
          expect(cubit.state.transaction, isNull);
        case 'manual':
          await cubit.tryParseTransaction(tx);
          expect(cubit.state.transaction?.data, tx);
        case 'nfc':
          const channel = MethodChannel('flutter_nfc_kit/method');
          final messenger = TestWidgetsFlutterBinding.ensureInitialized()
              .defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (_) async => '[]');
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          await cubit.onNfcScanned();
          expect(cubit.state.failure, isA<InvalidPushTxFailure>());
      }
      final replacementState = cubit.state;
      result.complete(const Ok(null));
      await qr;
      expect(cubit.state, same(replacementState));
    });
  }

  test(
    'a pasted input that fails to parse keeps its text out of the logs',
    () async {
      final directory = await Directory.systemTemp.createTemp('broadcast-log-');
      addTearDown(() async {
        await log.flush();
        log = Logger.replace(directory: Directory.current);
        await directory.delete(recursive: true);
      });
      log = Logger.replace(directory: directory);
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
        prepared: SpendFixtures.preparedBitcoin(
          unsignedPsbt: psbt,
          fee: Sats.zero,
        ),
      );
      addTearDown(cubit.close);

      await cubit.tryParseTransaction('zz-sentinel-paste');

      expect(cubit.state.failure, isA<InvalidTransactionFailure>());
      final lines = await log.readLogs();
      expect(
        lines.where((line) => line.contains('Pasted input is not a valid')),
        isNotEmpty,
      );
      for (final line in lines) {
        expect(line, isNot(contains('sentinel-paste')));
      }
    },
  );

  test('maps signed transaction verification failures', () async {
    final verifier = _MockVerifySignedTxUsecase();
    when(
      () => verifier.execute(
        unsignedPsbt: psbt,
        signedTransaction: psbt,
        isPsbt: true,
      ),
    ).thenAnswer(
      (_) async => const Err(InvalidTransactionFailure('transaction mismatch')),
    );
    final cubit = BroadcastSignedTxCubit(
      network: BitcoinNetwork.testnet,
      broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
      verifySignedTxUsecase: verifier,
      prepared: SpendFixtures.preparedBitcoin(
        unsignedPsbt: psbt,
        fee: Sats.zero,
      ),
    );
    addTearDown(cubit.close);

    await cubit.tryParseTransaction(psbt);

    expect(cubit.state.transaction, isNull);
    expect(cubit.state.failure, isA<InvalidTransactionFailure>());
    verify(
      () => verifier.execute(
        unsignedPsbt: psbt,
        signedTransaction: psbt,
        isPsbt: true,
      ),
    ).called(1);
  });

  test('allows programmer errors from verification to propagate', () async {
    final verifier = _MockVerifySignedTxUsecase();
    when(
      () => verifier.execute(
        unsignedPsbt: psbt,
        signedTransaction: psbt,
        isPsbt: true,
      ),
    ).thenThrow(StateError('programmer defect'));
    final cubit = BroadcastSignedTxCubit(
      network: BitcoinNetwork.testnet,
      broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
      verifySignedTxUsecase: verifier,
      prepared: SpendFixtures.preparedBitcoin(
        unsignedPsbt: psbt,
        fee: Sats.zero,
      ),
    );
    addTearDown(cubit.close);

    await expectLater(
      cubit.tryParseTransaction(psbt),
      throwsA(isA<StateError>()),
    );

    expect(cubit.state.transaction, isNull);
    expect(cubit.state.failure, isNull);
  });

  test('parses transaction hex before verification', () async {
    final parsedPsbt = bdk.Psbt(psbtBase64: psbt);
    final extractedTx = parsedPsbt.extractTx();
    final rawTx = hex.encode(extractedTx.serialize());
    extractedTx.dispose();
    parsedPsbt.dispose();

    final verifier = _MockVerifySignedTxUsecase();
    when(
      () => verifier.execute(
        unsignedPsbt: psbt,
        signedTransaction: rawTx,
        isPsbt: false,
      ),
    ).thenAnswer((_) async => const Ok(null));
    final cubit = BroadcastSignedTxCubit(
      network: BitcoinNetwork.testnet,
      broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
      verifySignedTxUsecase: verifier,
      prepared: SpendFixtures.preparedBitcoin(
        unsignedPsbt: psbt,
        fee: Sats.zero,
      ),
    );
    addTearDown(cubit.close);

    await cubit.tryParseTransaction(rawTx);

    expect(cubit.state.transaction?.format, TxFormat.hex);
    expect(cubit.state.failure, isNull);
  });

  test(
    'standalone transaction import does not require an original PSBT',
    () async {
      final verifier = _MockVerifySignedTxUsecase();
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: verifier,
      );
      addTearDown(cubit.close);

      await cubit.tryParseTransaction(psbt);

      expect(cubit.state.transaction, isNotNull);
      expect(cubit.state.failure, isNull);
      verifyNever(
        () => verifier.execute(
          unsignedPsbt: any(named: 'unsignedPsbt'),
          signedTransaction: any(named: 'signedTransaction'),
          isPsbt: any(named: 'isPsbt'),
        ),
      );
    },
  );

  test('standalone import captures the network once', () async {
    final environment = _MockEnvironment();
    when(environment.readActiveEnvironment)
        .thenAnswer((_) async => const Ok(Environment.testnet));
    final cubit = BroadcastSignedTxCubit(
      broadcastImportedBitcoin: BroadcastImportedBitcoinUsecase(
        _FailingSpend(const SpendDeveloperAuthorizationFailure()),
        environment,
      ),
      verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
    );
    addTearDown(cubit.close);
    expect(await cubit.capturedNetwork, BitcoinNetwork.testnet);
    when(environment.readActiveEnvironment)
        .thenAnswer((_) async => const Ok(Environment.mainnet));
    await cubit.tryParseTransaction(psbt);
    await cubit.broadcastTransaction();
    expect(await cubit.capturedNetwork, BitcoinNetwork.testnet);
    verify(environment.readActiveEnvironment).called(1);
  });

  group('broadcast failure categories reach the screen', () {
    Future<BroadcastSignedTxCubit> broadcastThrough(
      SpendFailure failure, {
      BitcoinNetwork network = BitcoinNetwork.mainnet,
    }) async {
      final cubit = BroadcastSignedTxCubit(
        network: network,
        broadcastImportedBitcoin: BroadcastImportedBitcoinUsecase(
          _FailingSpend(failure),
          _MockEnvironment(),
        ),
        verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
      );
      addTearDown(cubit.close);
      await cubit.tryParseTransaction(psbt);
      await cubit.broadcastTransaction();
      expect(cubit.state.isBroadcasted, isFalse);
      expect(cubit.state.isBroadcasting, isFalse);
      return cubit;
    }

    // Regression (Pixel 6a): rebroadcasting a confirmed transaction said
    // "Check your internet connection" instead of reporting it confirmed.
    test('-27 reports a transaction already in the chain', () async {
      final cubit = await broadcastThrough(const SpendAlreadyInChainFailure());

      expect(cubit.state.failure, isA<TransactionAlreadyInChainFailure>());
    });

    // Propagation of the rejected category, as for the modified signed
    // transaction refused on the Pixel 6a; not a proof of its cause.
    test('-26 reports a rejected transaction', () async {
      final cubit = await broadcastThrough(
        const SpendBroadcastRejectedFailure(
          SpendBroadcastRejection.nodeRejected,
        ),
      );

      expect(cubit.state.failure, isA<TransactionRejectedFailure>());
    });

    // Propagation of the unexpected category, as for the PSBT pasted again
    // on the Pixel 6a; not a proof of a mempool cause.
    test('an unclassified failure leaves the outcome unknown', () async {
      final cubit = await broadcastThrough(
        const SpendBroadcastOutcomeUnknownFailure(),
      );

      expect(cubit.state.failure, isA<BroadcastOutcomeUnknownFailure>());
    });

    test('only a connection failure blames the connection', () async {
      final cubit = await broadcastThrough(
        const SpendBroadcastConnectionFailure(),
      );

      expect(cubit.state.failure, isA<BroadcastFailedFailure>());
    });

    test('maps developer authorization refusal to a network failure', () async {
      final cubit = await broadcastThrough(
        const SpendDeveloperAuthorizationFailure(),
        network: BitcoinNetwork.testnet,
      );

      expect(cubit.state.failure, isA<BroadcastNetworkNotEnabledFailure>());
    });
  });

  const unsignedPsbt =
      'cHNidP8BAKQCAAAAA6DLc9RAdKwWQb/7Nrq1FyAtDQ3e0w5E4LkLpcrwBL0aAAAAAAD9////78NG2vqjywKaa0QHfo6C44o1+odXeWZ43FfHy4bLdxABAAAAAP3///8rhueJha90HzgJ6alnJ1uvi0Zbq0JQoXnwDb0Cjn79DwAAAAAA/f///wHWCBAAAAAAABYAFDraKFKubXzlSvRQy8V4X+TwKhLXAAAAAE8BBDWHzwQJeplqgAAAAqmHnnoRR+XJd7gJt/PhLazKeWAfCBLJ4/OF/s0PqqF1AzK8fcttOUsU2k9a6Valj6kLb/Bh2gB7YuxenNz7LY5PFJkKc60wAACAAQAAgAAAAIACAACATwEENYfPBEgFouKAAAACOeERUyCmIJuSdQNDB1mxkahw4tc2UCtjxJQoQGnRCtQCZUSXwQF+nA8dl/RG6U1b9ViWJxkzNrDCCagYEWch72cUrnhJ4jAAAIABAACAAAAAgAIAAIAAAQErckUPAAAAAAAiACDwHjagvyTvVDVn+RqxW0xaMLODBm2IVCwDBQm5uK8rDQEFR1IhAi/hk/Tz0aHcNwsVyv86bqQj30sUexPlc738CqJg+flLIQKmgeTdVjPh9P+MPnsTPbFRcGGLPAO3iTyYBR7eYQC4VlKuIgYCL+GT9PPRodw3CxXK/zpupCPfSxR7E+VzvfwKomD5+UscrnhJ4jAAAIABAACAAAAAgAIAAIABAAAACgAAACIGAqaB5N1WM+H0/4w+exM9sVFwYYs8A7eJPJgFHt5hALhWHJkKc60wAACAAQAAgAAAAIACAACAAQAAAAoAAAAAAQErMHUAAAAAAAAiACAUS+ztgOw4wxEOYDdQEZp42Ii3sA39MdXZMWolM3s9VgEFR1IhAmdcnz6cgLhxNS0Lv3mz7OVOGunGsAlEsekZiQRDLDXHIQLfPg77+MKPe073vgkXRfWAZMxohe3ysPahJ0jIFl3GU1KuIgYCZ1yfPpyAuHE1LQu/ebPs5U4a6cawCUSx6RmJBEMsNcccrnhJ4jAAAIABAACAAAAAgAIAAIAAAAAAQgAAACIGAt8+Dvv4wo97Tve+CRdF9YBkzGiF7fKw9qEnSMgWXcZTHJkKc60wAACAAQAAgAAAAIACAACAAAAAAEIAAAAAAQEr8FUAAAAAAAAiACCcheUwIAj6XLtEe5QO+fTi25/ZvJGX9MuZkpghbW3VMgEFR1IhAkhWBpUeAB+UbbJc8f1fkEMEZgIChQVpMdJnD05uBtU4IQMUAdnwr2UVz6AhNBI5j6an4wHRGVX3uhSLaWy2qS70xlKuIgYCSFYGlR4AH5Rtslzx/V+QQwRmAgKFBWkx0mcPTm4G1TgcmQpzrTAAAIABAACAAAAAgAIAAIAAAAAARAAAACIGAxQB2fCvZRXPoCE0EjmPpqfjAdEZVfe6FItpbLapLvTGHK54SeIwAACAAQAAgAAAAIACAACAAAAAAEQAAAAAAA==';
  const firstSignedTrimmedPsbt =
      'cHNidP8BAKQCAAAAA6DLc9RAdKwWQb/7Nrq1FyAtDQ3e0w5E4LkLpcrwBL0aAAAAAAD9////78NG2vqjywKaa0QHfo6C44o1+odXeWZ43FfHy4bLdxABAAAAAP3///8rhueJha90HzgJ6alnJ1uvi0Zbq0JQoXnwDb0Cjn79DwAAAAAA/f///wHWCBAAAAAAABYAFDraKFKubXzlSvRQy8V4X+TwKhLXAAAAAAAiAgKmgeTdVjPh9P+MPnsTPbFRcGGLPAO3iTyYBR7eYQC4VkcwRAIga3QJaZWl+pwWMjMc2PjxNIeFHeg6TF5bb57VYY5qg5cCIGRT9zijaAwbPkBMDqmKQSjEmqWSiAEDkRznqZYggIRGAQAiAgLfPg77+MKPe073vgkXRfWAZMxohe3ysPahJ0jIFl3GU0cwRAIgFEHGf3EbOMs/MPoWmbm/rBqSKyaST4XC+7WLqEsukgUCIFtimNwjtrGq4oI0QbIfJNC2HuedHKE9PyO7HULWTUfHAQAiAgJIVgaVHgAflG2yXPH9X5BDBGYCAoUFaTHSZw9ObgbVOEcwRAIgAsQjpMwk1Hz+LOIc4WWcR4dGA7h/IIqUPpqvVZup1HgCIDkKf/vx5xUQnI3ISjv5/vMd5qpXkMdy6mv8bnn881/pAQAA';
  const secondSignedTrimmedPsbt =
      'cHNidP8BAKQCAAAAA6DLc9RAdKwWQb/7Nrq1FyAtDQ3e0w5E4LkLpcrwBL0aAAAAAAD9////78NG2vqjywKaa0QHfo6C44o1+odXeWZ43FfHy4bLdxABAAAAAP3///8rhueJha90HzgJ6alnJ1uvi0Zbq0JQoXnwDb0Cjn79DwAAAAAA/f///wHWCBAAAAAAABYAFDraKFKubXzlSvRQy8V4X+TwKhLXAAAAAAAiAgIv4ZP089Gh3DcLFcr/Om6kI99LFHsT5XO9/AqiYPn5S0cwRAIgMJcGjoczA/ht/oTuE30a5StXa9l72t5+jayaURudfnECIGw+ymYS2RDszHL+KXRuoiNjvAUiIIKE7wa7+RKORevBAQAiAgJnXJ8+nIC4cTUtC795s+zlThrpxrAJRLHpGYkEQyw1x0cwRAIgH5pFuC079UUXzPJU1ya57Lak9Yc4NkAttmOEsNphd/cCIBnVkzO/wVfD5dxWKXbqdHazwUirh2zcY1MIH1skRqkbAQAiAgMUAdnwr2UVz6AhNBI5j6an4wHRGVX3uhSLaWy2qS70xkcwRAIgVrv+vZ9iG1njv8wrSCuhhLIlkMRqk4lxnHBRMHTzVWUCIELRLHVXUTyL0rFWA8aNADWjkOB/pepeQst7u2GryIylAQAA';

  test(
    'returns a finalized SeedSigner transaction without broadcasting',
    () async {
      final signedTrimmedPsbt = bdk.Psbt(psbtBase64: firstSignedTrimmedPsbt)
          .combine(other: bdk.Psbt(psbtBase64: secondSignedTrimmedPsbt))
          .serialize();
      final broadcast = _MockBroadcastImportedBitcoin();
      final spend = _VerifyingSpend();
      final prepared = SpendFixtures.preparedBitcoin(
        unsignedPsbt: unsignedPsbt,
        fee: Sats.fromInt(1000),
      );
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.mainnet,
        broadcastImportedBitcoin: broadcast,
        verifySignedTxUsecase: VerifyBroadcastSignedTxUsecase(spend),
        prepared: prepared,
      );
      addTearDown(cubit.close);

      await cubit.onQrScanned(signedTrimmedPsbt);

      expect(cubit.state.failure, isNull);
      expect(cubit.state.transaction?.format, TxFormat.hex);
      final finalizedTransaction = cubit.state.transaction!.data;
      expect(finalizedTransaction, startsWith('02000000000103'));
      expect(finalizedTransaction.length, greaterThan(500));

      await cubit.broadcastTransaction();

      verifyNever(
        () => broadcast.execute(
          transaction: finalizedTransaction,
          isPsbt: false,
          network: BitcoinNetwork.mainnet,
        ),
      );
      expect(cubit.state.isBroadcasted, isFalse);
      expect(await cubit.signedForSend(), finalizedTransaction);
      expect(spend.reviewed, same(prepared));
    },
  );

  test('rejects a combined PSBT that cannot be finalized', () async {
    final cubit = BroadcastSignedTxCubit(
      network: BitcoinNetwork.mainnet,
      broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
      verifySignedTxUsecase: VerifyBroadcastSignedTxUsecase(_VerifyingSpend()),
      prepared: SpendFixtures.preparedBitcoin(
        unsignedPsbt: unsignedPsbt,
        fee: Sats.zero,
      ),
    );
    addTearDown(cubit.close);

    await cubit.onQrScanned(firstSignedTrimmedPsbt);

    expect(cubit.state.transaction, isNull);
    expect(cubit.state.failure, isA<PsbtFinalizationFailure>());
  });

  group('pasted signed PSBT that is not finalized', () {
    // Testnet PSBT signed outside the app and left unfinalized, as Jade or
    // SeedSigner return it (Pixel 6a session, no secret), and the transaction
    // it finalizes to, which the network accepted.
    const signedNotFinalized =
        'cHNidP8BAHECAAAAAfAOhBJj1DE7w6dzuW3ZF8x96rOerttpl9v5E+FRPNmoAAAAAAD9////'
        'AhAnAAAAAAAAFgAU//X8Jke25bZNvcJDDc8lhvXYML7QOQAAAAAAABYAFFc5JlhEfrGWMhVW'
        'xEIv5/JMwBv2AAAAAAABAR+oYQAAAAAAABYAFAeWJyDps4EgW6VnjceidD6XUFxBIgID0VAt'
        '56sE1/sWp5/S20QuykHWlRERw12eje3hX0NdqdJHMEQCICC8ub6LKXsRlMqTYxxohmbsPgab'
        'XXIBjiUdgOguz8RMAiAYZffwpGF4hHh8QME4RZ/yI3ta33mk/Abyg8HeabHFjwEiBgPRUC3n'
        'qwTX+xann9LbRC7KQdaVERHDXZ6N7eFfQ12p0hjrf2kMVAAAgAEAAIAAAACAAAAAAAAAAAAA'
        'ACICA0NbsPPjZaxez8EVuvYgGHNTQb23gUUn/T6WZhK7q4URGOt/aQxUAACAAQAAgAAAAIAB'
        'AAAAAAAAAAA=';
    const finalizedTx =
        '02000000000101f00e841263d4313bc3a773b96dd917cc7deab39eaedb6997dbf913e151'
        '3cd9a80000000000fdffffff021027000000000000160014fff5fc2647b6e5b64dbdc243'
        '0dcf2586f5d830bed03900000000000016001457392658447eb196321556c4422fe7f24c'
        'c01bf602473044022020bcb9be8b297b1194ca93631c688666ec3e069b5d72018e251d80'
        'e82ecfc44c02201865f7f0a4617884787c40c138459ff2237b5adf79a4fc06f283c1de69'
        'b1c58f012103d1502de7ab04d7fb16a79fd2db442eca41d6951111c35d9e8dede15f435d'
        'a9d200000000';

    // Regression (Pixel 6a): pasted, it kept its PSBT form, so the review
    // computed the rate without witnesses and the broadcast sent a
    // transaction without signatures, which the node rejected.
    test('is finalized before review and broadcast', () async {
      final broadcast = _MockBroadcastImportedBitcoin();
      when(
        () => broadcast.execute(
          transaction: any(named: 'transaction'),
          isPsbt: any(named: 'isPsbt'),
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer((_) async => const Ok('txid'));
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: broadcast,
        verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
      );
      addTearDown(cubit.close);

      await cubit.tryParseTransaction(signedNotFinalized);

      expect(cubit.state.failure, isNull);
      expect(cubit.state.transaction?.format, TxFormat.hex);
      expect(cubit.state.transaction?.data, finalizedTx);
      expect(
        cubit.state.transaction?.tx.vsize,
        (await BitcoinTx.fromBytes(hex.decode(finalizedTx))).vsize,
      );

      await cubit.broadcastTransaction();

      verify(
        () => broadcast.execute(
          transaction: finalizedTx,
          isPsbt: false,
          network: BitcoinNetwork.testnet,
        ),
      ).called(1);
      expect(cubit.state.isBroadcasted, isTrue);
    });

    test('an already finalized PSBT still reviews and broadcasts', () async {
      const finalizedPsbt =
          'cHNidP8BAHECAAAAAfAOhBJj1DE7w6dzuW3ZF8x96rOerttpl9v5E+FRPNmoAAAAAAD9////'
          'AhAnAAAAAAAAFgAU//X8Jke25bZNvcJDDc8lhvXYML7QOQAAAAAAABYAFFc5JlhEfrGWMhVW'
          'xEIv5/JMwBv2AAAAAAABAR+oYQAAAAAAABYAFAeWJyDps4EgW6VnjceidD6XUFxBAQhrAkcw'
          'RAIgILy5vospexGUypNjHGiGZuw+BptdcgGOJR2A6C7PxEwCIBhl9/CkYXiEeHxAwThFn/Ij'
          'e1rfeaT8BvKDwd5pscWPASED0VAt56sE1/sWp5/S20QuykHWlRERw12eje3hX0NdqdIAACIC'
          'A0NbsPPjZaxez8EVuvYgGHNTQb23gUUn/T6WZhK7q4URGOt/aQxUAACAAQAAgAAAAIABAAAA'
          'AAAAAAA=';
      final broadcast = _MockBroadcastImportedBitcoin();
      when(
        () => broadcast.execute(
          transaction: any(named: 'transaction'),
          isPsbt: any(named: 'isPsbt'),
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer((_) async => const Ok('txid'));
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: broadcast,
        verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
      );
      addTearDown(cubit.close);

      await cubit.tryParseTransaction(finalizedPsbt);

      expect(cubit.state.failure, isNull);
      expect(
        cubit.state.transaction?.tx.vsize,
        (await BitcoinTx.fromBytes(hex.decode(finalizedTx))).vsize,
      );
      await cubit.broadcastTransaction();
      expect(cubit.state.isBroadcasted, isTrue);
    });

    // The PSBT exported for this transaction, and one for another transaction
    // of the same session (different skeleton).
    const exportedPsbt =
        'cHNidP8BAHECAAAAAfAOhBJj1DE7w6dzuW3ZF8x96rOerttpl9v5E+FRPNmoAAAAAAD9////'
        'AhAnAAAAAAAAFgAU//X8Jke25bZNvcJDDc8lhvXYML7QOQAAAAAAABYAFFc5JlhEfrGWMhVW'
        'xEIv5/JMwBv2AAAAAAABAR+oYQAAAAAAABYAFAeWJyDps4EgW6VnjceidD6XUFxBAAAA';
    const otherExportedPsbt =
        'cHNidP8BAHsCAAAAAny1anPmlQ5+fjzQ2m9wrPYLKNpzSGno0JHQSq2Zjr9XAAAAAAD9////'
        'j9d+azCSMr3UWOpNUQ2EIDZiZv1a8HVNHnCUUTbqnbkAAAAAAP3///8BjIcAAAAAAAAWABT/'
        '9fwmR7bltk29wkMNzyWG9dgwvgAAAAAAAQEfIE4AAAAAAAAWABQiC0Jxhif8IkGXqtbwQWRr'
        'MmhNhwABAR+YOgAAAAAAABYAFHGawJyLEBtKQZ3au7nK9uqP2kdsAAA=';

    test('verifies the finalized hex against the exported PSBT', () async {
      final verifier = _MockVerifySignedTxUsecase();
      when(
        () => verifier.execute(
          unsignedPsbt: any(named: 'unsignedPsbt'),
          signedTransaction: any(named: 'signedTransaction'),
          isPsbt: any(named: 'isPsbt'),
        ),
      ).thenAnswer((_) async => const Ok(null));
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: verifier,
        prepared: SpendFixtures.preparedBitcoin(
          unsignedPsbt: exportedPsbt,
          fee: Sats.zero,
        ),
      );
      addTearDown(cubit.close);

      await cubit.tryParseTransaction(signedNotFinalized);

      verify(
        () => verifier.execute(
          unsignedPsbt: exportedPsbt,
          signedTransaction: finalizedTx,
          isPsbt: false,
        ),
      ).called(1);
      expect(cubit.state.transaction?.data, finalizedTx);
    });

    test('accepts it against its own exported PSBT', () async {
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: VerifyBroadcastSignedTxUsecase(
          _VerifyingSpend(),
        ),
        prepared: SpendFixtures.preparedBitcoin(
          unsignedPsbt: exportedPsbt,
          fee: Sats.zero,
        ),
      );
      addTearDown(cubit.close);

      await cubit.tryParseTransaction(signedNotFinalized);

      expect(cubit.state.failure, isNull);
      expect(cubit.state.transaction?.data, finalizedTx);
    });

    test('a different skeleton is refused, without falling back to the '
        'PSBT', () async {
      final cubit = BroadcastSignedTxCubit(
        network: BitcoinNetwork.testnet,
        broadcastImportedBitcoin: _MockBroadcastImportedBitcoin(),
        verifySignedTxUsecase: VerifyBroadcastSignedTxUsecase(
          _VerifyingSpend(),
        ),
        prepared: SpendFixtures.preparedBitcoin(
          unsignedPsbt: otherExportedPsbt,
          fee: Sats.zero,
        ),
      );
      addTearDown(cubit.close);

      await cubit.tryParseTransaction(signedNotFinalized);

      expect(cubit.state.transaction, isNull);
      expect(cubit.state.failure, isNotNull);
    });

    test(
      'passes an unresolved PSBT unchanged to Spend for validation',
      () async {
        final broadcast = _MockBroadcastImportedBitcoin();
        when(
          () => broadcast.execute(
            transaction: any(named: 'transaction'),
            isPsbt: any(named: 'isPsbt'),
            network: BitcoinNetwork.testnet,
          ),
        ).thenAnswer((_) async => const Err(InvalidTransactionFailure()));
        final cubit = BroadcastSignedTxCubit(
          network: BitcoinNetwork.testnet,
          broadcastImportedBitcoin: broadcast,
          verifySignedTxUsecase: _MockVerifySignedTxUsecase(),
        );
        addTearDown(cubit.close);

        await cubit.tryParseTransaction(exportedPsbt);

        expect(cubit.state.failure, isNull);
        expect(cubit.state.transaction?.format, TxFormat.psbt);
        expect(cubit.state.transaction?.data, exportedPsbt);
        await cubit.broadcastTransaction();
        expect(cubit.state.failure, isA<InvalidTransactionFailure>());
        expect(cubit.state.isBroadcasted, isFalse);
        verify(
          () => broadcast.execute(
            transaction: exportedPsbt,
            isPsbt: true,
            network: BitcoinNetwork.testnet,
          ),
        ).called(1);
      },
    );
  });
}
