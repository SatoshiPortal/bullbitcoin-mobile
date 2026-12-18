import 'package:primitives/primitives.dart' show BitcoinNetwork, LiquidNetwork;
import 'package:swaps/order_swaps.dart';
import 'package:swaps/swaps.dart';
import 'package:signers/signers.dart';
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:fees/fees.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:send/src/payment/domain/send_source.dart';

import '../../testing/send_source_fixture.dart';

import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/presentation/bloc/send_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart'
    show BitcoinUnit, FormatAmount, Sats;

import 'package:coins/testing.dart';

import 'package:send/src/payment/presentation/send_wallet_view.dart';

/// Tests for [SendState.absoluteFees] — the getter that decides which number
/// the user sees as their transaction fee.
///
/// The getter has three branches: no wallet → null; Liquid → the PSET-derived
/// `liquidAbsoluteFees`; Bitcoin → the PSBT-derived `bitcoinAbsoluteFeesSat`.
/// There is NO `rate × vsize` prediction fallback — when no PSBT exists the
/// getter returns null and the UI renders a shimmer placeholder. See
/// [issue #2133](https://github.com/SatoshiPortal/bullbitcoin-mobile/issues/2133)
/// and the on-chain reproducers `f0b40a72…` (paid 16 sat, predicted 14) and
/// `b734968d…` (paid 30 sat, predicted 28) — divergences that justified
/// removing the prediction path entirely.
void main() {
  SendSource fundedSource(int balanceSat) =>
      sendSourceFixture(balanceSat: BigInt.from(balanceSat));
  test('only the active amount fields can block continuation', () {
    const recipients = [
      (
        id: 0,
        address: 'bc1qa',
        amount: '1000',
        receivesRemainder: false,
        isValid: true,
      ),
      (
        id: 1,
        address: 'bc1qb',
        amount: '2000',
        receivesRemainder: false,
        isValid: true,
      ),
    ];
    final wallet = sendSourceFixture(
      id: 'test',
      network: BitcoinNetwork.mainnet,
      balanceSat: BigInt.zero,
    );
    final multi = SendState(
      selectedWallet: SendWalletBitcoin(wallet),
      paymentRequest: const PaymentRequest.bitcoin(
        address: 'bc1qa',
        isTestnet: false,
      ),
      inputAmountCurrencyCode: 'sats',
      amountEntryValid: false,
      recipientDrafts: recipients,
      invalidAmountRecipientIds: {99},
    );
    expect(multi.hasValidAmountEntry, isTrue);
    expect(
      multi.copyWith(invalidAmountRecipientIds: {1}).hasValidAmountEntry,
      isFalse,
    );
    final fixed = multi.copyWith(
      paymentRequest: const PaymentRequest.bip21(
        network: BitcoinNetwork.mainnet,
        uri: 'bitcoin:bc1qa?amount=0.00001',
        address: 'bc1qa',
        amountSat: 1000,
      ),
      recipientDrafts: const [],
    );
    expect(fixed.hasValidAmountEntry, isTrue);
  });

  test('a background swap poll does not pull the user back from amount', () {
    expect(
      sendStepForWatchedOrderSwap(
        SendStep.amount,
        OrderSwapLocalStatus.readyToBroadcast,
      ),
      SendStep.amount,
    );
  });

  test('a post-broadcast persistence failure still completes the send', () {
    expect(
      sendStepAfterBroadcastPersistenceFailure(
        current: SendStep.sending,
        transactionId: 'txid-1',
      ),
      SendStep.success,
    );
    expect(
      sendStepAfterBroadcastPersistenceFailure(
        current: SendStep.sending,
        transactionId: null,
      ),
      SendStep.confirm,
    );
  });

  SendSource bitcoinWallet() => sendSourceFixture(
    id: 'test-btc-origin',
    network: BitcoinNetwork.mainnet,
    balanceSat: BigInt.from(100000),
  );

  SendSource liquidWallet() => sendSourceFixture(
    id: 'test-lbtc-origin',
    network: LiquidNetwork.mainnet,
    balanceSat: BigInt.from(100000),
  );

  group('sendStepForOrderSwapStatus', () {
    test('keeps orders requiring user action on confirmation', () {
      for (final status in [
        OrderSwapLocalStatus.awaitingUserConfirmation,
        OrderSwapLocalStatus.preparingPayin,
        OrderSwapLocalStatus.readyToBroadcast,
        OrderSwapLocalStatus.broadcastUnknown,
      ]) {
        expect(sendStepForOrderSwapStatus(status), SendStep.confirm);
      }
    });

    test('shows the result once the payin was broadcast', () {
      for (final status in [
        OrderSwapLocalStatus.payinBroadcast,
        OrderSwapLocalStatus.payoutInProgress,
        OrderSwapLocalStatus.completed,
        OrderSwapLocalStatus.refunded,
        OrderSwapLocalStatus.expired,
        OrderSwapLocalStatus.failed,
      ]) {
        expect(sendStepForOrderSwapStatus(status), SendStep.success);
      }
    });

    test('keeps unresolved creations on the address step', () {
      for (final status in [
        OrderSwapLocalStatus.creating,
        OrderSwapLocalStatus.creationUnknown,
      ]) {
        expect(sendStepForOrderSwapStatus(status), SendStep.address);
      }
    });
  });

  group('SendState.showFeeWarning counts the miner fee', () {
    final chainSwap = Swap.chain(
      id: 'chain',
      keyIndex: 0,
      type: SwapType.bitcoinToLiquid,
      status: SwapStatus.pending,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'w',
      paymentAddress: 'address',
      paymentAmount: 100000,
      fees: const SwapFees(boltzFee: 1000),
    ) as ChainSwap;

    final lightningSwap = Swap.lnSend(
      id: 'ln',
      keyIndex: 0,
      type: SwapType.bitcoinToLightning,
      status: SwapStatus.pending,
      network: BitcoinNetwork.mainnet,
      creationTime: DateTime.utc(2026),
      sendWalletId: 'w',
      invoice: 'fixture-invoice',
      paymentAddress: 'address',
      paymentAmount: 100000,
    ) as LnSendSwap;

    const invoice = Bolt11PaymentRequest(
      invoice: 'fixture-invoice',
      amountSat: 98000,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: false,
    );

    SendState chain({int? minerFee}) => SendState(
      selectedWallet: SendWalletBitcoin(bitcoinWallet()),
      chainSwap: chainSwap,
      bitcoinAbsoluteFeesSat: minerFee,
    );

    SendState lightning({int? minerFee}) => SendState(
      selectedWallet: SendWalletBitcoin(bitcoinWallet()),
      lightningSwap: lightningSwap,
      lightningInvoice: invoice,
      bitcoinAbsoluteFeesSat: minerFee,
    );

    test('chain swap: swap fee alone stays under the threshold', () {
      expect(chain().showFeeWarning, isFalse);
      expect(chain(minerFee: 4000).showFeeWarning, isFalse);
    });

    test('chain swap: the funding miner fee tips it over', () {
      final state = chain(minerFee: 4500);
      expect(state.showFeeWarning, isTrue);
      expect(state.getFeeAsPercentOfAmount(), closeTo(5.5, 0.001));
    });

    test('lightning swap: swap fee alone stays under the threshold', () {
      expect(lightning().showFeeWarning, isFalse);
      expect(lightning(minerFee: 2900).showFeeWarning, isFalse);
    });

    test('lightning swap: the funding miner fee tips it over', () {
      final state = lightning(minerFee: 3100);
      expect(state.showFeeWarning, isTrue);
      expect(state.getFeeAsPercentOfAmount(), closeTo(5.2, 0.05));
    });

    test('plain Liquid send warns on a high miner fee', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(liquidWallet()),
        confirmedAmountSat: 10000,
        liquidAbsoluteFees: 600,
      );
      expect(state.showFeeWarning, isTrue);
    });
  });

  group('SendState.absoluteFees — no wallet', () {
    test('returns null when no wallet is selected', () {
      const state = SendState();
      expect(state.absoluteFees, isNull);
    });
  });

  group('SendState.absoluteFees — Liquid', () {
    test('returns liquidAbsoluteFees verbatim (already PSET-derived)', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(liquidWallet()),
        liquidAbsoluteFees: 1234,
      );
      expect(state.absoluteFees, 1234);
    });

    test('returns null when liquidAbsoluteFees not set', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(liquidWallet()),
      );
      expect(state.absoluteFees, isNull);
    });

    test('ignores bitcoinAbsoluteFeesSat for a Liquid wallet', () {
      // Cross-talk guard: a stray bitcoin fee in state must never leak into
      // the liquid display path.
      final state = SendState(
        selectedWallet: SendWalletBitcoin(liquidWallet()),
        liquidAbsoluteFees: 100,
        bitcoinAbsoluteFeesSat: 9999,
      );
      expect(state.absoluteFees, 100);
    });
  });

  group('SendState.absoluteFees — Bitcoin, real fee takes priority', () {
    test('returns bitcoinAbsoluteFeesSat when set, ignoring prediction', () {
      // #2133 reproducer tx 1 (f0b40a72…): user picked 0.1 sat/vB, predicted
      // vsize 140 vB → naive prediction 14 sat. BDK actually broadcast 16
      // sat (ceil + sub-dust change absorption at weight 561). The
      // displayed fee MUST be 16, not 14.
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        selectedFeeOption: FeeSelection.custom,
        customFee: NetworkFee.relativeFromSatPerVbyte(0.1),
        bitcoinTxSize: 140,
        bitcoinAbsoluteFeesSat: 16,
      );
      expect(state.absoluteFees, 16);
    });

    test('reproducer tx 2 (b734968d…): real 30 wins over predicted 28', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        selectedFeeOption: FeeSelection.custom,
        customFee: NetworkFee.relativeFromSatPerVbyte(0.2),
        bitcoinTxSize: 140,
        bitcoinAbsoluteFeesSat: 30,
      );
      expect(state.absoluteFees, 30);
    });

    test('ignores liquidAbsoluteFees on the Bitcoin path', () {
      // Cross-talk guard the other direction.
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        bitcoinAbsoluteFeesSat: 100,
        liquidAbsoluteFees: 9999,
      );
      expect(state.absoluteFees, 100);
    });
  });

  test('MAX uses selected balance and the real built fee', () {
    final state = SendState(
      selectedWallet: SendWalletBitcoin(fundedSource(130000)),
      utxos: [
        walletUtxoFixture(sats: 100000),
        walletUtxoFixture(sats: 30000, vout: 1),
      ],
      selectedUtxos: [walletUtxoFixture(sats: 30000, vout: 1)],
      bitcoinAbsoluteFeesSat: 1200,
    );

    expect(state.maxSpendableBalanceSat, 28800);
  });

  test('MAX available balance uses the selected total before fees', () {
    final state = SendState(
      selectedWallet: SendWalletBitcoin(fundedSource(130000)),
      selectedUtxos: [walletUtxoFixture(sats: 30000)],
    );

    expect(state.maxAvailableBalanceSat, 30000);
  });

  test('selected coins limit normal sends and the displayed balance', () {
    final state = SendState(
      selectedWallet: SendWalletBitcoin(fundedSource(130000)),
      selectedUtxos: [walletUtxoFixture(sats: 30000)],
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      amount: '40000',
    );

    expect(state.formattedWalletBalance(), FormatAmount.sats(30000));
    expect(state.walletHasBalance, isFalse);
    expect(state.usesSelectedInputsOnly, isTrue);
  });

  test('an unresolved selected-input intent has no spendable balance', () {
    final state = SendState(
      selectedWallet: SendWalletBitcoin(fundedSource(130000)),
      selectedInputOutpoints: const {(txId: 'missing', vout: 0)},
      inputAmountCurrencyCode: BitcoinUnit.sats.code,
      amount: '40000',
    );

    expect(state.usesSelectedInputsOnly, isTrue);
    expect(state.selectedInputsUnavailable, isTrue);
    expect(state.maxAvailableBalanceSat, 0);
    expect(state.formattedWalletBalance(), FormatAmount.sats(0));
    expect(state.walletHasBalance, isFalse);
    expect(state.isPayjoinAvailable, isFalse);
  });

  test('MAX clamps a selected balance that cannot cover its fee', () {
    final state = SendState(
      selectedWallet: SendWalletBitcoin(fundedSource(10000)),
      selectedUtxos: [walletUtxoFixture(sats: 1000)],
      bitcoinAbsoluteFeesSat: 1200,
    );

    expect(state.maxSpendableBalanceSat, 0);
  });

  group('SendState.absoluteFees — Bitcoin, no PSBT means no number', () {
    // Architectural invariant from #2133: the displayed fee is the PSBT's
    // fee or nothing. We do NOT compute `rate × vsize` ourselves anywhere
    // — BDK's ceil + sub-dust change absorption makes that math diverge
    // by 1–3 sats at sub-1 sat/vByte rates (see reproducers in the file
    // header). The UI must render a shimmer placeholder via
    // `formattedAbsoluteFees == '…'` instead of a wrong number.

    test('returns null when no PSBT has been built yet', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        selectedFeeOption: FeeSelection.custom,
        customFee: NetworkFee.relativeFromSatPerVbyte(0.1),
        bitcoinTxSize: 140,
      );
      expect(state.bitcoinAbsoluteFeesSat, isNull);
      expect(state.absoluteFees, isNull);
    });

    test('returns null even when a preset rate and txSize are loaded', () {
      final feeOptions = FeeOptions(
        fastest: NetworkFee.relativeFromSatPerVbyte(10),
        economic: NetworkFee.relativeFromSatPerVbyte(5),
        slow: NetworkFee.relativeFromSatPerVbyte(2),
        minRelay: NetworkFee.relativeFromSatPerVbyte(0.1),
      );
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        bitcoinFeesList: feeOptions,
        bitcoinTxSize: 140,
      );
      // Default selectedFeeOption is `fastest`. Old behaviour would have
      // returned 10 × 140 = 1400. New behaviour: no PSBT → null, no
      // arithmetic anywhere.
      expect(state.absoluteFees, isNull);
    });

    test('formattedAbsoluteFees renders the ellipsis placeholder', () {
      // UI contract: the send screen renders this string verbatim. A
      // brief '…' is honest about "not yet known" and works with the
      // shimmer placeholders elsewhere in the modal flow.
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        bitcoinUnit: BitcoinUnit.sats,
        selectedFeeOption: FeeSelection.custom,
        customFee: NetworkFee.relativeFromSatPerVbyte(10),
      );
      expect(state.formattedAbsoluteFees, '…');
    });
  });

  group('SendState.copyWith — explicit null clears bitcoinAbsoluteFeesSat', () {
    // Load-bearing: send_cubit.dart:1173 clears bitcoinAbsoluteFeesSat to
    // null at the start of every rebuild so the UI doesn't pair a stale
    // real fee with newly-changed inputs. If freezed ever changed
    // copyWith's null-handling semantics, that clear would silently no-op
    // and the bug we're fixing would resurface.
    test('copyWith(bitcoinAbsoluteFeesSat: null) actually nulls the field', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        bitcoinAbsoluteFeesSat: 42,
      );
      expect(state.bitcoinAbsoluteFeesSat, 42);

      final cleared = state.copyWith(bitcoinAbsoluteFeesSat: null);
      expect(cleared.bitcoinAbsoluteFeesSat, isNull);
      // Getter must fall back to the prediction, not silently retain 42.
      // No selectedFee here, so the prediction resolves to null.
      expect(cleared.absoluteFees, isNull);
    });

    test('omitting bitcoinAbsoluteFeesSat from copyWith preserves it', () {
      // The other half of the contract: passing nothing keeps the value.
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        bitcoinAbsoluteFeesSat: 42,
      );
      final unchanged = state.copyWith(buildingTransaction: true);
      expect(unchanged.bitcoinAbsoluteFeesSat, 42);
    });
  });

  group('SendState.absoluteFees — realism invariant', () {
    // The "displayed fee is realistic" invariant is now single-pronged:
    // the displayed value IS the PSBT's fee, or it is nothing. Removing
    // the prediction fallback eliminates the divergence class that put
    // tx f0b40a72… (predicted 14, paid 16) and tx b734968d… (predicted
    // 28, paid 30) on chain at the wrong number — and the more recent
    // tx f98dde7c… (displayed 30, broadcast 23) caused by BDK's
    // non-deterministic coin selection between preview and commit.
    //
    // The reproducers below set `bitcoinAbsoluteFeesSat` directly to
    // the on-chain value; the assertion is that `absoluteFees` echoes
    // it without any local math.

    test('at 0.1 sat/vByte the displayed fee is the on-chain fee verbatim '
        '(tx f0b40a72…)', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        selectedFeeOption: FeeSelection.custom,
        customFee: NetworkFee.relativeFromSatPerVbyte(0.1),
        bitcoinTxSize: 140,
        bitcoinAbsoluteFeesSat: 16,
      );
      expect(state.absoluteFees, 16);
    });

    test('at 0.2 sat/vByte the displayed fee is the on-chain fee verbatim '
        '(tx b734968d…)', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        selectedFeeOption: FeeSelection.custom,
        customFee: NetworkFee.relativeFromSatPerVbyte(0.2),
        bitcoinTxSize: 140,
        bitcoinAbsoluteFeesSat: 30,
      );
      expect(state.absoluteFees, 30);
    });

    test('at normal rates the displayed fee is the PSBT fee verbatim', () {
      // Reality at on-chain vsize 140 with BDK ceil for a 10 sat/vB
      // request comes out at 1400. We assert verbatim echo, not
      // arithmetic — the test guards against any reintroduction of a
      // `rate × vsize` shortcut.
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        selectedFeeOption: FeeSelection.custom,
        customFee: NetworkFee.relativeFromSatPerVbyte(10),
        bitcoinTxSize: 140,
        bitcoinAbsoluteFeesSat: 1400,
      );
      expect(state.absoluteFees, 1400);
    });
  });

  // D7: a frozen coin is never spendable. The amount screen, the MAX button and
  // the chain-swap MAX all route through SendState.spendableBalanceSat, so these
  // getters are the unit under test for the "frozen reduces spendable" rule.
  group('SendState frozen/spendable balance (D7)', () {
    test('frozenBalanceSat sums only frozen utxos', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(fundedSource(300000)),
        utxos: [
          walletUtxoFixture(sats: 100000, vout: 0),
          walletUtxoFixture(sats: 50000, vout: 1, isFrozen: true),
          walletUtxoFixture(sats: 150000, vout: 2, isFrozen: true),
        ],
      );

      expect(state.frozenBalanceSat, 200000);
    });

    test('spendableBalanceSat = wallet balance - frozen total', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(fundedSource(300000)),
        utxos: [
          walletUtxoFixture(sats: 100000, vout: 0),
          walletUtxoFixture(sats: 50000, vout: 1, isFrozen: true),
        ],
      );

      expect(state.spendableBalanceSat, 250000);
    });

    test('falls back to the full balance before utxos have loaded', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(fundedSource(300000)),
      );

      expect(state.frozenBalanceSat, 0);
      expect(state.spendableBalanceSat, 300000);
    });

    test('is 0 when no wallet is selected', () {
      const state = SendState();

      expect(state.spendableBalanceSat, 0);
    });
  });

  group('SendState selected-coin sweep', () {
    test('blocks destination input until the selected coins resolve', () {
      const unresolved = SendState(
        sweepOutpoints: {(txId: 'selected', vout: 0)},
      );
      final resolved = unresolved.copyWith(
        selectedUtxos: [walletUtxoFixture(sats: 75000, txId: 'selected')],
      );

      expect(unresolved.selectedInputsUnavailable, isTrue);
      expect(resolved.selectedInputsUnavailable, isFalse);
    });

    test('uses only the selected spendable value as the available balance', () {
      final selected = walletUtxoFixture(sats: 75000, txId: 'selected');
      final state = SendState(
        sweepOutpoints: const {(txId: 'selected', vout: 0)},
        selectedWallet: SendWalletBitcoin(fundedSource(300000)),
        selectedUtxos: [selected],
        utxos: [
          selected,
          walletUtxoFixture(sats: 225000, txId: 'other'),
        ],
      );

      expect(state.spendableBalanceSat, 75000);
    });

    test('never offers Payjoin even when the recipient advertises it', () {
      final state = SendState(
        sweepOutpoints: const {(txId: 'selected', vout: 0)},
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        paymentRequest: const PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qtest?pj=https://payjo.in',
          address: 'bc1qtest',
          pj: 'https://payjo.in',
        ),
        payjoinGloballyEnabled: true,
      );

      expect(state.isPayjoinAvailable, isFalse);
      expect(state.willAttemptPayjoin, isFalse);
    });
  });

  group(
    'SendState.walletHasBalance validates against spendable, not total',
    () {
      SendState withAmount(
        int sats, {
        required int balance,
        required int frozen,
      }) {
        return SendState(
          selectedWallet: SendWalletBitcoin(fundedSource(balance)),
          inputAmountCurrencyCode: BitcoinUnit.sats.code,
          amount: '$sats',
          utxos: frozen > 0
              ? [walletUtxoFixture(sats: frozen, vout: 9, isFrozen: true)]
              : const [],
        );
      }

      test('amount within spendable → true', () {
        final state = withAmount(40000, balance: 100000, frozen: 50000);

        expect(state.walletHasBalance, isTrue);
      });

      test('amount above spendable but below total → false (the D7 fix)', () {
        // Total balance (100k) would have passed the old raw-balance check, but
        // only 50k is actually spendable with 50k frozen.
        final state = withAmount(70000, balance: 100000, frozen: 50000);

        expect(state.walletHasBalance, isFalse);
      });

      test('false when no wallet is selected', () {
        final state = SendState(
          inputAmountCurrencyCode: BitcoinUnit.sats.code,
          amount: '1000',
        );

        expect(state.walletHasBalance, isFalse);
      });

      test('false for a zero amount', () {
        final state = withAmount(0, balance: 100000, frozen: 0);

        expect(state.walletHasBalance, isFalse);
      });
    },
  );

  group('SendState.willAttemptPayjoin', () {
    Bip21PaymentRequest bip21WithPj({String pj = 'https://payjo.in'}) =>
        PaymentRequest.bip21(
          network: BitcoinNetwork.mainnet,
          uri: 'bitcoin:bc1qtest?pj=$pj',
          address: 'bc1qtest',
          pj: pj,
        ) as Bip21PaymentRequest;

    test('the sender opt-out defeats an otherwise-available payjoin, and '
        'isPayjoinAvailable stays true so the toggle keeps rendering', () {
      final state = SendState(
        paymentRequest: bip21WithPj(),
        payjoinGloballyEnabled: true,
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        payjoinOptedOut: true,
      );
      expect(state.isPayjoinAvailable, isTrue);
      expect(state.willAttemptPayjoin, isFalse);
    });

    test('false when payjoin is disabled globally, even with a pj= URI', () {
      final state = SendState(
        paymentRequest: bip21WithPj(),
        payjoinGloballyEnabled: false,
      );
      expect(state.willAttemptPayjoin, isFalse);
    });

    test(
      'false for a self-transfer, even with a pj= URI and the setting on',
      () {
        final state = SendState(
          paymentRequest: bip21WithPj(),
          payjoinGloballyEnabled: true,
          isToSelf: true,
        );
        expect(state.willAttemptPayjoin, isFalse);
      },
    );

    test('false for a BIP21 URI without a pj= parameter', () {
      final state = SendState(
        paymentRequest: bip21WithPj(pj: ''),
        payjoinGloballyEnabled: true,
      );
      expect(state.willAttemptPayjoin, isFalse);
    });

    test('false for a non-BIP21 payment request', () {
      final state = SendState(
        paymentRequest: const PaymentRequest.bitcoin(
          address: 'bc1qtest',
          isTestnet: false,
        ),
        payjoinGloballyEnabled: true,
      );
      expect(state.willAttemptPayjoin, isFalse);
    });

    test('true when enabled globally, not a self-transfer, a locally-signing '
        'wallet, and the BIP21 URI carries a pj= parameter', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        paymentRequest: bip21WithPj(),
        payjoinGloballyEnabled: true,
        isToSelf: false,
      );
      expect(state.willAttemptPayjoin, isTrue);
    });

    test('false when no wallet is selected yet, even if every other condition '
        'is met — fail-closed default', () {
      final state = SendState(
        paymentRequest: bip21WithPj(),
        payjoinGloballyEnabled: true,
        isToSelf: false,
      );
      expect(state.willAttemptPayjoin, isFalse);
    });

    test('false for a hardware/remote-signer wallet: the confirm screen\'s '
        "device-specific sign button never reaches signTransaction's payjoin "
        'branch, so the indicator must not promise one', () {
      final state = SendState(
        selectedWallet: SendWalletBitcoin(
          sendSourceFixture(
            id: 'test-hw-origin',
            network: BitcoinNetwork.mainnet,
            balanceSat: BigInt.from(100000),
            signer: WalletSigner.remote,
            signerDevice: SignerDevice.ledgerNanoX,
          ),
        ),
        paymentRequest: bip21WithPj(),
        payjoinGloballyEnabled: true,
        isToSelf: false,
      );
      expect(state.willAttemptPayjoin, isFalse);
    });
  });

  group('SendState.isUnconfidentialLiquidDestination', () {
    const confidentialAddress =
        'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt24';
    const unconfidentialAddress =
        'ex1qq000000000000000000000000000000000000000';

    test('true for an unconfidential Liquid address', () {
      // The audit case: an unconfidential destination makes the sent amount
      // public on-chain — the confirm screen must be able to flag it.
      final state = SendState(
        sendType: SendType.liquid,
        paymentRequest: const LiquidPaymentRequest(
          address: unconfidentialAddress,
          isTestnet: false,
        ),
      );
      expect(state.isUnconfidentialLiquidDestination, isTrue);
    });

    test('true when a Bitcoin wallet sends through a Liquid chain swap', () {
      final state = SendState(
        sendType: SendType.liquid,
        selectedWallet: SendWalletBitcoin(bitcoinWallet()),
        paymentRequest: const LiquidPaymentRequest(
          address: unconfidentialAddress,
          isTestnet: false,
        ),
      );

      expect(state.requireChainSwap, isTrue);
      expect(state.isUnconfidentialLiquidDestination, isTrue);
    });

    test(
      'true for a liquidnetwork BIP21 URI with an unconfidential address',
      () {
        final state = SendState(
          sendType: SendType.liquid,
          paymentRequest: const Bip21PaymentRequest(
            network: LiquidNetwork.mainnet,
            uri: 'liquidnetwork:$unconfidentialAddress',
            address: unconfidentialAddress,
          ),
        );
        expect(state.isUnconfidentialLiquidDestination, isTrue);
      },
    );

    test('false for a confidential Liquid address', () {
      final state = SendState(
        sendType: SendType.liquid,
        paymentRequest: const LiquidPaymentRequest(
          address: confidentialAddress,
          isTestnet: false,
        ),
      );
      expect(state.isUnconfidentialLiquidDestination, isFalse);
    });

    test('false for a bitcoin send', () {
      final state = SendState(
        sendType: SendType.bitcoin,
        paymentRequest: const BitcoinPaymentRequest(
          address: 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq',
          isTestnet: false,
        ),
      );
      expect(state.isUnconfidentialLiquidDestination, isFalse);
    });

    test('false with no payment request yet', () {
      const state = SendState(sendType: SendType.liquid);
      expect(state.isUnconfidentialLiquidDestination, isFalse);
    });
  });

  group('failure placement predicates', () {
    test('hasBuildFailure means only "could not construct the transaction"', () {
      // Narrow on purpose: it gates whether the amount screen mounts its error
      // block. Widening it to "any build-stage failure" would double-render
      // next to the amount field's own error line.
      expect(
        const SendState(failure: SendTransactionBuildFailure()).hasBuildFailure,
        isTrue,
      );
      for (final other in const <SendFailure>[
        SendFeeBelowRelayFloorFailure(),
        SendFeesUnavailableFailure(),
        SendExchangeOrderMismatchFailure(),
        SendUnexpectedFailure(),
      ]) {
        expect(
          SendState(failure: other).hasBuildFailure,
          isFalse,
          reason: '${other.runtimeType} is not a construction failure',
        );
      }
    });

    test('only a broadcast failure sets hasBroadcastFailure', () {
      expect(
        const SendState(
          failure: SendTransactionConfirmationFailure(isBroadcastFailure: true),
        ).hasBroadcastFailure,
        isTrue,
      );
      expect(
        const SendState(failure: SendTransactionConfirmationFailure())
            .hasBroadcastFailure,
        isFalse,
      );
      expect(
        const SendState(failure: SendUnexpectedFailure()).hasBroadcastFailure,
        isFalse,
      );
    });

    test('frozenBalanceHint only fires for a shortfall with frozen coins', () {
      expect(
        const SendState(failure: SendInsufficientBalanceFailure())
            .frozenBalanceHint,
        isNull,
        reason: 'nothing frozen means no Manage coins hint',
      );
      expect(
        const SendState(failure: SendTransactionBuildFailure())
            .frozenBalanceHint,
        isNull,
      );
    });
  });

  group('SendState multi-recipient compatibility', () {
    final payjoinRequest = const PaymentRequest.bip21(
      network: BitcoinNetwork.mainnet,
      uri: 'bitcoin:bc1qrecipient?pj=https://payjo.in',
      address: 'bc1qrecipient',
      pj: 'https://payjo.in',
    );

    SendState payjoinState() => SendState(
      selectedWallet: SendWalletBitcoin(bitcoinWallet()),
      paymentRequest: payjoinRequest,
      payjoinGloballyEnabled: true,
      isToSelf: false,
    );

    test('disables payjoin for multiple recipients', () {
      final state = payjoinState().copyWith(
        recipientDrafts: const [
          (
            id: 0,
            address: 'bc1qrecipient',
            amount: '1000',
            receivesRemainder: false,
            isValid: true,
          ),
          (
            id: 1,
            address: 'bc1qother',
            amount: '2000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      );

      expect(state.isPayjoinAvailable, isFalse);
      expect(state.willAttemptPayjoin, isFalse);
    });

    test('disables payjoin for manually selected inputs', () {
      final state = payjoinState().copyWith(
        selectedUtxos: [walletUtxoFixture(walletId: 'w1')],
      );

      expect(state.isPayjoinAvailable, isFalse);
      expect(state.willAttemptPayjoin, isFalse);
    });

    test('converts fixed and remainder drafts to transaction recipients', () {
      final state = SendState(
        bitcoinUnit: BitcoinUnit.sats,
        inputAmountCurrencyCode: BitcoinUnit.sats.code,
        recipientDrafts: const [
          (
            id: 0,
            address: 'bc1qfixed',
            amount: '12000',
            receivesRemainder: false,
            isValid: true,
          ),
          (
            id: 1,
            address: 'bc1qremaining',
            amount: '',
            receivesRemainder: true,
            isValid: true,
          ),
        ],
      );

      expect(
        state.bitcoinTransactionRecipients[0].amountSat,
        Sats.fromInt(12000),
      );
      expect(state.bitcoinTransactionRecipients[1].receivesRemainder, isTrue);
      expect(state.totalFixedRecipientAmountSat, 12000);
    });

    test('keeps the established amount input for one fixed recipient', () {
      const state = SendState(
        paymentRequest: BitcoinPaymentRequest(
          address: 'bc1qrecipient',
          isTestnet: false,
        ),
        recipientDrafts: [
          (
            id: 0,
            address: 'bc1qrecipient',
            amount: '12000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      );

      expect(state.usesRecipientList, isTrue);
      expect(state.showsRecipientAmountList, isFalse);
    });

    test('derives recipient-list max from the remainder designation', () {
      const state = SendState(
        paymentRequest: BitcoinPaymentRequest(
          address: 'bc1qrecipient',
          isTestnet: false,
        ),
        recipientDrafts: [
          (
            id: 0,
            address: 'bc1qrecipient',
            amount: '',
            receivesRemainder: true,
            isValid: true,
          ),
        ],
      );

      expect(state.sendMax, isFalse);
      expect(state.isMaxSend, isTrue);
      expect(state.showsRecipientAmountList, isFalse);
      expect(const SendState(sendMax: true).isMaxSend, isTrue);
    });

    test('restricts multiple recipients to matching Bitcoin wallets', () {
      final bitcoin = bitcoinWallet();
      final liquid = liquidWallet();
      final state = SendState(
        paymentRequest: const BitcoinPaymentRequest(
          address: 'bc1qrecipient',
          isTestnet: false,
        ),
        wallets: [liquid, bitcoin],
        recipientDrafts: const [
          (
            id: 0,
            address: 'bc1qrecipient',
            amount: '12000',
            receivesRemainder: false,
            isValid: true,
          ),
          (
            id: 1,
            address: 'bc1qother',
            amount: '13000',
            receivesRemainder: false,
            isValid: true,
          ),
        ],
      );

      expect(state.selectableWallets, [bitcoin]);
      expect(state.showsRecipientAmountList, isTrue);
    });
  });

  test('the review cannot confirm again until the send leaves it', () {
    // The broadcast flags clear before the details take over: the step alone
    // still holds the button.
    expect(const SendState(step: SendStep.sending).disableConfirmSend, isTrue);
    expect(const SendState(step: SendStep.confirm).disableConfirmSend, isFalse);
  });
}
