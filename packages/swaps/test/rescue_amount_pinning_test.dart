import 'dart:convert';

import 'package:swaps/src/data/boltz_swap_repository.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/domain/entities/restored_swap.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:test/test.dart';

void main() {
  group('rescued swap data', () {
    const restored = '{"id":"swap","out_amount":1000,"keys":"restored"}';

    Map<String, dynamic> decode(String blob) =>
        jsonDecode(blob) as Map<String, dynamic>;

    test('a swap unknown to the device stores the restored copy with the '
        'confirmed amount', () {
      final blob = rescuedSwapBlob(
        stored: null,
        restored: restored,
        confirmedLockupSat: 950,
      );

      expect(decode(blob)['keys'], 'restored');
      expect(decode(blob)['expected_onchain_amount'], 950);
    });

    test('a swap created on this device keeps its data and its amount', () {
      const stored =
          '{"id":"swap","keys":"local","expected_onchain_amount":99000}';

      final blob = rescuedSwapBlob(
        stored: stored,
        restored: restored,
        confirmedLockupSat: 1000,
      );

      expect(blob, stored);
    });

    test('stored data with no amount is kept and gains the confirmed one', () {
      const stored = '{"id":"swap","keys":"local"}';

      final blob = rescuedSwapBlob(
        stored: stored,
        restored: restored,
        confirmedLockupSat: 950,
      );

      expect(decode(blob)['keys'], 'local');
      expect(decode(blob)['expected_onchain_amount'], 950);
    });

    test('without a confirmed amount nothing is pinned', () {
      expect(
        rescuedSwapBlob(
          stored: null,
          restored: restored,
          confirmedLockupSat: null,
        ),
        restored,
      );
      expect(
        rescuedSwapBlob(
          stored: '{"id":"swap","keys":"local"}',
          restored: restored,
          confirmedLockupSat: null,
        ),
        '{"id":"swap","keys":"local"}',
      );
    });
  });

  group('rescued swap row', () {
    SwapModel row({int? expectedOnchainAmount}) => SwapModel.chain(
      id: 'swap',
      type: 'liquidToBitcoin',
      status: 'claimable',
      network: 'liquidMainnet',
      keyIndex: 1,
      creationTime: 0,
      sendWalletId: 'w',
      paymentAddress: 'lq1lockup',
      paymentAmount: 100000,
      expectedOnchainAmount: expectedOnchainAmount,
    );

    test('the amount recorded at creation survives a rescue', () {
      final merged = mergeRescuedSwap(
        row(expectedOnchainAmount: 99000),
        row(expectedOnchainAmount: 1000),
      ) as ChainSwapModel;

      expect(merged.expectedOnchainAmount, 99000);
    });

    test('the key index, lockup address and amount stay the local ones', () {
      final provider = SwapModel.chain(
        id: 'swap',
        type: 'liquidToBitcoin',
        status: 'claimable',
        network: 'liquidMainnet',
        keyIndex: 900,
        creationTime: 99,
        sendWalletId: 'w',
        paymentAddress: 'lq1other',
        paymentAmount: 5,
      );

      final merged = mergeRescuedSwap(row(), provider) as ChainSwapModel;

      expect(merged.keyIndex, 1);
      expect(merged.creationTime, 0);
      expect(merged.paymentAddress, 'lq1lockup');
      expect(merged.paymentAmount, 100000);
    });

    test('a row without one takes the confirmed amount', () {
      final merged = mergeRescuedSwap(
        row(),
        row(expectedOnchainAmount: 950),
      ) as ChainSwapModel;

      expect(merged.expectedOnchainAmount, 950);
    });
  });

  group('expected lockup of a rescue', () {
    RestoredSwap restored({
      RestoredSwapKind kind = RestoredSwapKind.crossChain,
      SwapStatus status = SwapStatus.claimable,
      int amountSat = 1000,
    }) => RestoredSwap(
      id: 'swap',
      kind: kind,
      status: status,
      recoverable: true,
      amountSat: amountSat,
      createdAt: DateTime.utc(2026),
      fromAsset: 'L-BTC',
      toAsset: 'BTC',
    );

    test('the amount seen on chain is used when there is one', () {
      expect(restored().expectedLockupSat(seenOnChainSat: 950), 950);
    });

    test('with nothing seen on chain the provider amount is used', () {
      expect(restored().expectedLockupSat(seenOnChainSat: null), 1000);
    });

    test('an unknown provider amount leaves nothing to claim against', () {
      expect(
        restored(amountSat: 0).expectedLockupSat(seenOnChainSat: null),
        isNull,
      );
    });

    test('a refund or a submarine swap needs no amount', () {
      expect(
        restored(status: SwapStatus.failed)
            .expectedLockupSat(seenOnChainSat: 950),
        isNull,
      );
      expect(
        restored(kind: RestoredSwapKind.lightningSend)
            .expectedLockupSat(seenOnChainSat: 950),
        isNull,
      );
    });
  });

  group('amount check of a rescue', () {
    RescueAmountCheck chain(RescueLockupAmounts lockup, {int statedSat = 0}) =>
        lockup.check(statedSat: statedSat, isChainSwap: true);
    RescueAmountCheck receive(
      RescueLockupAmounts lockup, {
      int statedSat = 0,
    }) => lockup.check(statedSat: statedSat, isChainSwap: false);

    test('a chain swap is judged against our own lockup', () {
      const honest = RescueLockupAmounts(
        providerLockupSat: 99000,
        ownLockupSat: 100000,
      );
      const dust = RescueLockupAmounts(
        providerLockupSat: 1000,
        ownLockupSat: 100000,
      );

      expect(chain(honest, statedSat: 1000), RescueAmountCheck.ok);
      expect(chain(dust, statedSat: 1000), RescueAmountCheck.short);
    });

    test('five percent below our own lockup is still accepted', () {
      const atLimit = RescueLockupAmounts(
        providerLockupSat: 95000,
        ownLockupSat: 100000,
      );
      const below = RescueLockupAmounts(
        providerLockupSat: 94999,
        ownLockupSat: 100000,
      );

      expect(chain(atLimit), RescueAmountCheck.ok);
      expect(chain(below), RescueAmountCheck.short);
    });

    test('with no provider lockup visible the reported amount is judged '
        'against our own lockup', () {
      const ownOnly = RescueLockupAmounts(ownLockupSat: 1000000);

      expect(chain(ownOnly, statedSat: 1000), RescueAmountCheck.short);
      expect(chain(ownOnly, statedSat: 995000), RescueAmountCheck.ok);
    });

    test('a chain swap whose own lockup is unreadable cannot be judged', () {
      const providerOnly = RescueLockupAmounts(providerLockupSat: 1000);

      expect(
        chain(providerOnly, statedSat: 1000),
        RescueAmountCheck.unverified,
      );
      expect(
        chain(const RescueLockupAmounts(), statedSat: 1000),
        RescueAmountCheck.unverified,
      );
    });

    test('a Lightning receive is judged against the reported amount', () {
      const lockup = RescueLockupAmounts(providerLockupSat: 900);

      expect(receive(lockup, statedSat: 1000), RescueAmountCheck.short);
      expect(receive(lockup, statedSat: 900), RescueAmountCheck.ok);
      expect(
        receive(const RescueLockupAmounts(), statedSat: 1000),
        RescueAmountCheck.ok,
      );
    });

    test('with no amount at all there is nothing to judge', () {
      expect(chain(const RescueLockupAmounts()), RescueAmountCheck.ok);
    });
  });

  group('swap keys', () {
    SwapModel chainRow(String type, int keyIndex) => SwapModel.chain(
      id: 'chain',
      type: type,
      status: 'pending',
      network: 'liquidMainnet',
      keyIndex: keyIndex,
      creationTime: 0,
      sendWalletId: 'w',
      paymentAddress: 'lockup',
      paymentAmount: 1000,
    );

    test('a Lightning swap holds one key on its own chain', () {
      const receive = SwapModel.lnReceive(
        id: 'r',
        type: 'lightningToLiquid',
        status: 'pending',
        network: 'liquidMainnet',
        keyIndex: 7,
        creationTime: 0,
        receiveWalletId: 'w',
        invoice: '',
      );

      expect(swapKeysOf(receive), {(liquid: true, index: 7)});
    });

    test('a chain swap holds its refund key and the next key on the other '
        'chain', () {
      expect(swapKeysOf(chainRow('liquidToBitcoin', 4)), {
        (liquid: true, index: 4),
        (liquid: false, index: 5),
      });
      expect(swapKeysOf(chainRow('bitcoinToLiquid', 4)), {
        (liquid: false, index: 4),
        (liquid: true, index: 5),
      });
    });

    test('a decoy on the claim key of a live chain swap shares a key', () {
      const decoy = (liquid: false, index: 5);

      expect(swapKeysOf(chainRow('liquidToBitcoin', 4)), contains(decoy));
    });
  });
}
