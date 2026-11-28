import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swap_feature/src/domain/entities/transfer_external_destination.dart';
import 'package:swap_feature/src/domain/usecases/select_external_transfer_source_usecase.dart';
import 'package:swaps/order_swaps.dart';

class _Inventory extends Mock implements WalletInventory {}

WalletRegistration _registration(
  String id,
  Network network, {
  WalletSigner signer = WalletSigner.local,
  bool isDefault = false,
}) => walletRegistrationForTesting(
  id: id,
  network: network,
  signer: signer,
  isDefault: isDefault,
);

SwapWallet _wallet(
  String id,
  Network network, {
  WalletSigner signer = WalletSigner.local,
  bool isDefault = false,
}) => SwapWallet(
  _registration(id, network, signer: signer, isDefault: isDefault),
  BigInt.zero,
  false,
);

void main() {
  const toBitcoin = TransferExternalDestination(
    address: 'tb1qexternal',
    network: BitcoinNetwork.testnet,
  );
  const select = SelectExternalTransferSourceUsecase();

  setUpAll(() => registerFallbackValue(BitcoinNetwork.mainnet));

  test('funds from the default wallet on the other chain', () {
    final result = select.execute([
      _wallet('btc', BitcoinNetwork.testnet),
      _wallet('lq-a', LiquidNetwork.testnet),
      _wallet('lq-default', LiquidNetwork.testnet, isDefault: true),
    ], toBitcoin);

    final (:from, :to) = switch (result) {
      Ok(:final value) => value,
      Err() => fail('expected wallets'),
    };
    expect(from.id, 'lq-default');
    expect(to.id, 'btc');
  });

  test('a watch-only wallet cannot fund it', () {
    final result = select.execute([
      _wallet('btc', BitcoinNetwork.testnet),
      _wallet('lq', LiquidNetwork.testnet, signer: WalletSigner.none),
    ], toBitcoin);

    expect(switch (result) {
      Err(:final failure) => failure,
      Ok() => null,
    }, isA<SwapSourceWalletMissingFailure>());
  });

  group('whether a transfer can be funded', () {
    late _Inventory inventory;
    late CanFundExternalTransferUsecase canFund;

    setUp(() {
      inventory = _Inventory();
      canFund = CanFundExternalTransferUsecase(inventory);
    });

    void holds(Network network, List<WalletRegistration> wallets) =>
        when(() => inventory.walletsForNetwork(network))
            .thenAnswer((_) async => Ok(walletSelectionForTesting(wallets)));

    test('looks for a funding wallet on the other chain', () async {
      holds(LiquidNetwork.testnet, [
        _registration('lq', LiquidNetwork.testnet, signer: WalletSigner.none),
      ]);
      holds(BitcoinNetwork.testnet, [
        _registration('btc', BitcoinNetwork.testnet),
      ]);

      expect(await canFund.execute(BitcoinNetwork.testnet), isFalse);
      expect(await canFund.execute(LiquidNetwork.testnet), isTrue);
    });

    test(
      'the default Liquid wallet funds it without signing locally',
      () async {
        holds(LiquidNetwork.testnet, [
          _registration(
            'lq',
            LiquidNetwork.testnet,
            signer: WalletSigner.none,
            isDefault: true,
          ),
        ]);

        expect(await canFund.execute(BitcoinNetwork.testnet), isTrue);
      },
    );

    test('signet has no Liquid to fund from', () async {
      expect(await canFund.execute(BitcoinNetwork.signet), isFalse);
      verifyNever(() => inventory.walletsForNetwork(any()));
    });
  });
}
