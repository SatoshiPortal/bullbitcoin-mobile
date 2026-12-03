import 'package:secrets/testing.dart';
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, NetworkEnv;
import 'package:primitives/primitives.dart' show Err, Ok, Sats;
import 'package:fees/fees.dart';
import 'package:swaps/swaps.dart';
import 'package:swap_feature/testing.dart';
import 'package:address_view/address_view.dart';
import 'package:labels/labels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:spend/spend.dart';
import 'package:spend/testing.dart';

class _MockGetSwapLimitsAndFees extends Mock
    implements GetSwapLimitsAndFeesUsecase {}

class _MockCreateLiquidToBitcoinSwap extends Mock
    implements CreateLiquidToBitcoinSwapUsecase {}

class _MockRecordSwapLockup extends Mock implements RecordSwapLockupUsecase {}

class _MockRecordPendingLockup extends Mock
    implements RecordPendingSwapLockupUsecase {}

class _MockDropPendingLockup extends Mock
    implements DropPendingSwapLockupUsecase {}

class _MockWalletRepository extends Mock implements LoadSwapWalletsUsecase {}

class _MockSpend extends Mock implements Spend {}

class _MockGetReceiveAddress extends Mock implements AddressView {}

class _MockLabels extends Mock implements Labels {}

SwapWallet _wallet({
  required bool liquid,
  LiquidNetwork liquidNetwork = LiquidNetwork.testnet,
  BitcoinNetwork bitcoinNetwork = BitcoinNetwork.testnet,
}) => SwapWallet(
  walletRegistrationForTesting(
    id: liquid ? 'liquid-wallet' : 'bitcoin-wallet',
    network: liquid ? liquidNetwork : bitcoinNetwork,
    isDefault: true,
    signer: WalletSigner.local,
  ),
  BigInt.from(liquid ? 3_000_000 : 0),
  false,
);

Matcher _toWallet(String walletId) =>
    isA<ToWallet>().having((d) => d.walletId, 'walletId', walletId);

void main() {
  late _MockGetSwapLimitsAndFees getLimitsAndFees;
  late _MockCreateLiquidToBitcoinSwap createLiquidToBitcoinSwap;
  late _MockRecordSwapLockup recordLockup;
  late _MockRecordPendingLockup recordPendingLockup;
  late _MockDropPendingLockup dropPendingLockup;
  late _MockWalletRepository walletRepository;
  late _MockSpend spend;
  late _MockGetReceiveAddress getReceiveAddress;
  late _MockLabels labelsFacade;
  late BoltzAutoswapProvider provider;
  final prepared = SpendFixtures.preparedLiquid(
    unsignedPset: 'pset',
    fee: Sats.fromInt(500),
    amountSent: Sats.fromInt(2_499_500),
  );
  final signed = SpendFixtures.signedLiquid('signed-pset');

  const settings = AutoSwap(
    enabled: true,
    showWarning: false,
    balanceThresholdSats: 500_000,
    triggerBalanceSats: 1_000_000,
    feeThresholdPercent: 3,
    recipientWalletId: 'bitcoin-wallet',
  );

  ChainSwap createdSwap({
    int? expectedOnchainAmount = 2_492_251,
    int boltzFee = 6_249,
  }) => Swap.chain(
    id: 'swap-id',
    keyIndex: 0,
    type: SwapType.liquidToBitcoin,
    status: SwapStatus.pending,
    network: LiquidNetwork.testnet,
    creationTime: DateTime.utc(2026),
    sendWalletId: 'liquid-wallet',
    paymentAddress: 'tlq1payin',
    paymentAmount: 2_499_500,
    receiveWalletId: 'bitcoin-wallet',
    expectedOnchainAmount: expectedOnchainAmount,
    fees: SwapFees(boltzFee: boltzFee, claimFee: 389, serverNetworkFees: 1_000),
  ) as ChainSwap;

  void createReturns(ChainSwap swap) {
    when(
      () => createLiquidToBitcoinSwap.execute(
        sendWalletId: 'liquid-wallet',
        amountSat: 2_499_500,
        destination: any(
          named: 'destination',
          that: _toWallet('bitcoin-wallet'),
        ),
      ),
    ).thenAnswer((_) async => Ok(swap));
  }

  setUpAll(() {
    registerFallbackValue(const RelativeFee(25));
    registerFallbackValue(prepared);
    registerFallbackValue(signed);
    registerFallbackValue(SwapType.liquidToBitcoin);
    registerFallbackValue(const ToWallet(''));
    registerFallbackValue(
      NewLabel.tx(transactionId: '', origin: '', label: ''),
    );
  });

  setUp(() {
    getLimitsAndFees = _MockGetSwapLimitsAndFees();
    createLiquidToBitcoinSwap = _MockCreateLiquidToBitcoinSwap();
    recordLockup = _MockRecordSwapLockup();
    recordPendingLockup = _MockRecordPendingLockup();
    dropPendingLockup = _MockDropPendingLockup();
    when(
      () => recordPendingLockup.execute(
        swapId: any(named: 'swapId'),
        signedTx: any(named: 'signedTx'),
      ),
    ).thenAnswer(
      (_) async => Ok(
        Swap.chain(
          id: 'pending',
          keyIndex: 0,
          type: SwapType.liquidToBitcoin,
          status: SwapStatus.pending,
          network: LiquidNetwork.testnet,
          creationTime: DateTime.utc(2026),
          sendWalletId: 'liquid-wallet',
          paymentAddress: 'tlq1payin',
          paymentAmount: 1_000,
        ),
      ),
    );
    when(() => dropPendingLockup.execute(any()))
        .thenAnswer((_) async => const Ok(null));
    walletRepository = _MockWalletRepository();
    spend = _MockSpend();
    getReceiveAddress = _MockGetReceiveAddress();
    labelsFacade = _MockLabels();
    provider = BoltzAutoswapProvider(
      getLimitsAndFees,
      createLiquidToBitcoinSwap,
      recordLockup,
      recordPendingLockup,
      dropPendingLockup,
      walletRepository,
      spend,
      getReceiveAddress,
      labelsFacade,
    );

    when(() => walletRepository.execute(NetworkEnv.testnet)).thenAnswer(
      (_) async => Ok([_wallet(liquid: true), _wallet(liquid: false)]),
    );
    when(() => getReceiveAddress.receiveAddress(walletId: 'liquid-wallet'))
        .thenAnswer(
          (_) async => Ok(
            WalletAddress(
              walletId: 'liquid-wallet',
              index: 0,
              address: 'tlq1fallback',
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          ),
        );
    when(
      () => spend.prepareLiquid(
        walletId: 'liquid-wallet',
        address: any(named: 'address'),
        amountSat: any(named: 'amountSat'),
        feeRate: any(named: 'feeRate'),
      ),
    ).thenAnswer((_) async => Ok(prepared));
    when(() => getLimitsAndFees.execute(SwapType.liquidToBitcoin)).thenAnswer(
      (_) async => const Ok((
        SwapLimits(min: 3_570, max: 10_000_000),
        SwapFees(boltzPercent: 0.25, claimFee: 389),
      )),
    );
    when(
      () => createLiquidToBitcoinSwap.execute(
        sendWalletId: 'liquid-wallet',
        amountSat: 2_499_500,
        destination: any(
          named: 'destination',
          that: _toWallet('bitcoin-wallet'),
        ),
      ),
    ).thenAnswer((_) async => Ok(createdSwap()));
    when(() => spend.signLiquid(prepared: prepared))
        .thenAnswer((_) async => Ok(signed));
    when(() => spend.broadcastLiquid(signed)).thenAnswer(
      (_) async => const Ok((txid: 'txid', guarded: false, durable: false)),
    );
    when(
      () => recordLockup.execute(
        swapId: 'swap-id',
        txid: 'txid',
        lockupFeeSat: 500,
      ),
    ).thenAnswer((_) async => const Err(SwapsUnexpectedFailure()));
    when(() => labelsFacade.store(any()))
        .thenAnswer((_) async => const Err(LabelUnexpectedFailure()));
  });

  test('stops before signing when Liquid build 1 returns Err', () async {
    var builds = 0;
    when(
      () => spend.prepareLiquid(
        walletId: 'liquid-wallet',
        address: any(named: 'address'),
        amountSat: any(named: 'amountSat'),
        feeRate: any(named: 'feeRate'),
      ),
    ).thenAnswer(
      (_) async => builds++ == 0
          ? const Err(SpendNoSpendableInputsFailure())
          : Ok(prepared),
    );
    final result = await provider.execute(
      settings,
      network: LiquidNetwork.testnet,
    );
    expect(result, isA<Err<String, AutoswapFailure>>());
    expect(builds, 1);
    verifyNever(() => spend.signLiquid(prepared: any(named: 'prepared')));
    verifyNever(() => spend.broadcastLiquid(any()));
  });

  test('stops before signing when Liquid build 2 returns Err', () async {
    var builds = 0;
    when(
      () => spend.prepareLiquid(
        walletId: 'liquid-wallet',
        address: any(named: 'address'),
        amountSat: any(named: 'amountSat'),
        feeRate: any(named: 'feeRate'),
      ),
    ).thenAnswer(
      (_) async => builds++ == 1
          ? const Err(SpendNoSpendableInputsFailure())
          : Ok(prepared),
    );
    final result = await provider.execute(
      settings,
      network: LiquidNetwork.testnet,
    );
    expect(result, isA<Err<String, AutoswapFailure>>());
    expect(builds, 2);
    verifyNever(() => spend.signLiquid(prepared: any(named: 'prepared')));
    verifyNever(() => spend.broadcastLiquid(any()));
  });

  test(
    'creates the chain swap, broadcasts the lockup and records it',
    () async {
      final result = await provider.execute(
        settings,
        network: LiquidNetwork.testnet,
      );

      expect(result, isA<Ok<String, AutoswapFailure>>());
      expect((result as Ok<String, AutoswapFailure>).value, 'swap-id');
      verify(
        () => createLiquidToBitcoinSwap.execute(
          sendWalletId: 'liquid-wallet',
          amountSat: 2_499_500,
          destination: any(
            named: 'destination',
            that: _toWallet('bitcoin-wallet'),
          ),
        ),
      ).called(1);
      verify(() => spend.broadcastLiquid(signed)).called(1);
      verify(
        () => recordLockup.execute(
          swapId: 'swap-id',
          txid: 'txid',
          lockupFeeSat: 500,
        ),
      ).called(1);
    },
  );

  test(
    'a swap that delivers less than the fee limit allows is never signed',
    () async {
      createReturns(createdSwap(expectedOnchainAmount: 24_995));

      final result = await provider.execute(
        settings,
        network: LiquidNetwork.testnet,
      );

      final failure = (result as Err<String, AutoswapFailure>).failure;
      expect(failure, isA<AutoswapFeeLimitExceededFailure>());
      expect(
        (failure as AutoswapFeeLimitExceededFailure).feePercent,
        greaterThan(98),
      );
      verifyNever(() => spend.signLiquid(prepared: any(named: 'prepared')));
      verifyNever(() => spend.broadcastLiquid(any()));
    },
  );

  test('a swap with no committed amount is never signed', () async {
    createReturns(createdSwap(expectedOnchainAmount: null));

    final result = await provider.execute(
      settings,
      network: LiquidNetwork.testnet,
    );

    expect(
      (result as Err<String, AutoswapFailure>).failure,
      isA<AutoswapProviderFailure>(),
    );
    verifyNever(() => spend.signLiquid(prepared: any(named: 'prepared')));
  });

  test(
    'a created swap whose provider fee is above 1% is never signed',
    () async {
      createReturns(
        createdSwap(expectedOnchainAmount: 2_462_000, boltzFee: 37_493),
      );

      final result = await provider.execute(
        settings,
        network: LiquidNetwork.testnet,
      );

      expect(
        (result as Err<String, AutoswapFailure>).failure,
        isA<AutoswapProviderFeeTooHighFailure>(),
      );
      verifyNever(() => spend.signLiquid(prepared: any(named: 'prepared')));
    },
  );

  test('a quoted provider fee above 1% creates no swap', () async {
    when(() => getLimitsAndFees.execute(SwapType.liquidToBitcoin)).thenAnswer(
      (_) async => const Ok((
        SwapLimits(min: 3_570, max: 10_000_000),
        SwapFees(boltzPercent: 1.01, claimFee: 389),
      )),
    );

    final result = await provider.execute(
      settings,
      network: LiquidNetwork.testnet,
    );

    expect(
      (result as Err<String, AutoswapFailure>).failure,
      isA<AutoswapProviderFeeTooHighFailure>(),
    );
    verifyNever(
      () => createLiquidToBitcoinSwap.execute(
        sendWalletId: any(named: 'sendWalletId'),
        amountSat: any(named: 'amountSat'),
        destination: any(named: 'destination'),
      ),
    );
  });

  test(
    'refuses same-id wallets from another network before any swap I/O',
    () async {
      when(() => walletRepository.execute(NetworkEnv.testnet)).thenAnswer(
        (_) async => Ok([
          _wallet(liquid: true, liquidNetwork: LiquidNetwork.regtest),
          _wallet(liquid: false, bitcoinNetwork: BitcoinNetwork.regtest),
        ]),
      );

      final result = await provider.execute(
        settings,
        network: LiquidNetwork.testnet,
      );

      expect((result as Err).failure, isA<AutoswapNoWalletFailure>());
      verifyNever(() => getLimitsAndFees.execute(any()));
      verifyNever(
        () => createLiquidToBitcoinSwap.execute(
          sendWalletId: any(named: 'sendWalletId'),
          amountSat: any(named: 'amountSat'),
          destination: any(named: 'destination'),
        ),
      );
      verifyNever(() => spend.broadcastLiquid(any()));
    },
  );

  test('runs Boltz autoswap for the synced Regtest Liquid network', () async {
    when(() => walletRepository.execute(NetworkEnv.regtest)).thenAnswer(
      (_) async => Ok([
        _wallet(liquid: true, liquidNetwork: LiquidNetwork.regtest),
        _wallet(liquid: false, bitcoinNetwork: BitcoinNetwork.regtest),
      ]),
    );

    final result = await provider.execute(
      settings,
      network: LiquidNetwork.regtest,
    );

    expect(result, isA<Ok<String, AutoswapFailure>>());
    verify(() => walletRepository.execute(NetworkEnv.regtest)).called(1);
  });

  test('stores the signed lockup before broadcasting it', () async {
    await provider.execute(settings, network: LiquidNetwork.testnet);

    verifyInOrder([
      () => recordPendingLockup.execute(
        swapId: 'swap-id',
        signedTx: 'signed-pset',
      ),
      () => spend.broadcastLiquid(signed),
    ]);
  });

  test('broadcasts nothing when the lockup cannot be stored', () async {
    when(
      () => recordPendingLockup.execute(
        swapId: any(named: 'swapId'),
        signedTx: any(named: 'signedTx'),
      ),
    ).thenAnswer((_) async => const Err(SwapsUnexpectedFailure()));

    final result = await provider.execute(
      settings,
      network: LiquidNetwork.testnet,
    );

    expect((result as Err).failure, isA<AutoswapExecutionFailure>());
    verifyNever(() => spend.broadcastLiquid(any()));
  });

  test('keeps the pending lockup after an uncertain broadcast', () async {
    when(
      () => spend.broadcastLiquid(signed),
    ).thenAnswer((_) async => const Err(SpendBroadcastOutcomeUnknownFailure()));
    expect(
      await provider.execute(settings, network: LiquidNetwork.testnet),
      isA<Err<String, AutoswapFailure>>(),
    );
    verifyNever(() => dropPendingLockup.execute(any()));
    verifyNever(
      () => recordLockup.execute(
        swapId: any(named: 'swapId'),
        txid: any(named: 'txid'),
        lockupFeeSat: any(named: 'lockupFeeSat'),
      ),
    );
  });

  test('drops the pending lockup after a definitive rejection', () async {
    when(() => spend.broadcastLiquid(signed)).thenAnswer(
      (_) async => const Err(
        SpendBroadcastRejectedFailure(SpendBroadcastRejection.nodeRejected),
      ),
    );
    expect(
      await provider.execute(settings, network: LiquidNetwork.testnet),
      isA<Err<String, AutoswapFailure>>(),
    );
    verify(() => dropPendingLockup.execute('swap-id')).called(1);
  });

  test(
    'a misclassified fee or limits failure never opens the fallback',
    () async {
      when(() => getLimitsAndFees.execute(SwapType.liquidToBitcoin)).thenAnswer(
        (_) async => const Err(SwapsBoltzUnavailableFailure('outage')),
      );

      final result = await provider.execute(
        settings,
        network: LiquidNetwork.testnet,
      );

      expect((result as Err).failure, isA<AutoswapProviderFailure>());
      verifyNever(
        () => createLiquidToBitcoinSwap.execute(
          sendWalletId: any(named: 'sendWalletId'),
          amountSat: any(named: 'amountSat'),
          destination: any(named: 'destination'),
        ),
      );
    },
  );

  test('a refused creation preserves its amount failure', () async {
    when(
      () => createLiquidToBitcoinSwap.execute(
        sendWalletId: any(named: 'sendWalletId'),
        amountSat: any(named: 'amountSat'),
        destination: any(named: 'destination'),
      ),
    ).thenAnswer(
      (_) async => const Err(
        SwapsAmountOutOfLimitsFailure(minSat: 3_570, maxSat: 2_000_000),
      ),
    );

    final result = await provider.execute(
      settings,
      network: LiquidNetwork.testnet,
    );

    expect((result as Err).failure, isA<AutoswapAmountOutOfBoundsFailure>());
    verifyNever(() => spend.broadcastLiquid(any()));
  });
}
