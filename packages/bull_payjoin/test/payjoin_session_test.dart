import 'dart:typed_data';

import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:bull_payjoin/src/engine/payjoin_ownership.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import 'support/test_codec.dart';

Outpoint _input(String txid, [int vout = 0]) => (txId: txid, vout: vout);

PayjoinTransactionOutput _output(int script, [int value = 1000]) =>
    PayjoinTransactionOutput(
      value: Sats.fromInt(value),
      scriptPubkey: Uint8List.fromList([script]),
    );

void main() {
  final createdAt = DateTime.utc(2026, 7, 30);

  test('hashes a sender URI before exposing its log reference', () {
    final session = PayjoinSenderSession(
      status: PayjoinStatus.requested,
      uri: 'bitcoin:bc1qsecret?amount=1&pj=https://relay.example',
      network: BitcoinNetwork.mainnet,
      walletId: 'wallet',
      createdAt: createdAt,
      expiresAt: createdAt.add(const Duration(hours: 1)),
      amount: Sats.fromInt(100000000),
      originalTransactionId: 'original',
    );

    expect(session.logRef, hasLength(16));
    expect(session.logRef, isNot(contains('bitcoin')));
  });

  test('keeps an opaque receiver ID as its log reference', () {
    final session = PayjoinReceiverSession(
      status: PayjoinStatus.requested,
      id: '0123456789abcdef',
      network: BitcoinNetwork.mainnet,
      walletId: 'wallet',
      createdAt: createdAt,
      expiresAt: createdAt.add(const Duration(hours: 1)),
      payjoinUri: 'bitcoin:address',
      hasOriginalTransaction: true,
    );

    expect(session.logRef, session.id);
    expect(session.canManuallyBroadcastOriginal, isTrue);
  });

  test('offers receiver fallback after publishing a proposal', () {
    final session = PayjoinReceiverSession(
      status: PayjoinStatus.proposed,
      id: '0123456789abcdef',
      network: BitcoinNetwork.mainnet,
      walletId: 'wallet',
      createdAt: createdAt,
      expiresAt: createdAt.add(const Duration(hours: 1)),
      payjoinUri: 'bitcoin:address',
      hasOriginalTransaction: true,
      hasProposal: true,
    );

    expect(session.canManuallyBroadcastOriginal, isTrue);
  });

  test('the same receiver deadline gates every consumer until it elapses', () {
    final until = createdAt.add(const Duration(seconds: 60));
    final session = PayjoinReceiverSession(
      status: PayjoinStatus.proposed,
      id: '0123456789abcdef',
      network: BitcoinNetwork.mainnet,
      walletId: 'wallet',
      createdAt: createdAt,
      expiresAt: createdAt.add(const Duration(hours: 1)),
      payjoinUri: 'bitcoin:address',
      hasOriginalTransaction: true,
      hasProposal: true,
      fallbackAvailableAt: until,
    );
    expect(
      session.canManuallyBroadcastOriginalAt(
        until.subtract(const Duration(microseconds: 1)),
      ),
      isFalse,
    );
    expect(session.canManuallyBroadcastOriginalAt(until), isTrue);
  });

  test('keeps sender fallback available after proposal expiry', () {
    final session = PayjoinSenderSession(
      status: PayjoinStatus.expired,
      uri: 'bitcoin:address?pj=https://example.com',
      network: BitcoinNetwork.mainnet,
      walletId: 'wallet',
      createdAt: createdAt,
      expiresAt: createdAt.add(const Duration(hours: 1)),
      amount: Sats.fromInt(10000),
      originalTransactionId: 'original',
      hasProposal: true,
    );

    expect(session.canManuallyBroadcastOriginal, isTrue);
  });

  test('does not offer fallback after it is marked aborted', () {
    final session = PayjoinSenderSession(
      status: PayjoinStatus.aborted,
      uri: 'bitcoin:address?pj=https://example.com',
      network: BitcoinNetwork.mainnet,
      walletId: 'wallet',
      createdAt: createdAt,
      expiresAt: createdAt.add(const Duration(hours: 1)),
      amount: Sats.fromInt(10000),
      originalTransactionId: 'original',
    );

    expect(session.canManuallyBroadcastOriginal, isFalse);
  });

  test('rejects an invalid session window', () {
    expect(
      () => PayjoinReceiverSession(
        status: PayjoinStatus.started,
        id: '0123456789abcdef',
        network: BitcoinNetwork.mainnet,
        walletId: 'wallet',
        createdAt: createdAt,
        expiresAt: createdAt,
        payjoinUri: 'bitcoin:address',
      ),
      throwsArgumentError,
    );
  });

  test('derives both parties from the original and proposal', () {
    final paymentScript =
        paymentScriptFromBip21(
          'bitcoin:bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq?amount=0.0005',
          codec: const TestPayjoinCodec(),
          network: BitcoinNetwork.mainnet,
        ) ??
        fail('the payment address must decode');

    final original = PayjoinTransaction(
      txid: 'original',
      inputs: [_input('a'), _input('b', 1)],
      outputs: [
        PayjoinTransactionOutput(
          value: Sats.fromInt(50000),
          scriptPubkey: paymentScript,
        ),
        _output(2, 40000),
      ],
    );
    final proposal = PayjoinTransaction(
      txid: 'proposal',
      inputs: [_input('receiver'), _input('a'), _input('b', 1)],
      outputs: [_output(3, 49000), _output(2, 39500), _output(4, 500)],
    );

    final ownership = derivePayjoinOwnership(
      original: original,
      proposal: proposal,
      paymentScript: paymentScript,
    );

    expect(ownership?.inputs, [
      PayjoinParty.recipient,
      PayjoinParty.sender,
      PayjoinParty.sender,
    ]);
    expect(ownership?.outputs, [
      PayjoinParty.recipient,
      PayjoinParty.sender,
      PayjoinParty.recipient,
    ]);
  });

  test('does not guess when the comparison is ambiguous', () {
    final original = PayjoinTransaction(
      txid: 'original',
      inputs: [_input('sender')],
      outputs: [_output(1, 50000), _output(2, 40000)],
    );
    final paymentScript = Uint8List.fromList([1]);

    for (final proposal in [
      PayjoinTransaction(
        txid: 'no receiver input',
        inputs: original.inputs,
        outputs: original.outputs,
      ),
      PayjoinTransaction(
        txid: 'ambiguous sender output',
        inputs: [_input('sender'), _input('receiver')],
        outputs: [_output(2, 39500), _output(2, 500)],
      ),
    ]) {
      expect(
        derivePayjoinOwnership(
          original: original,
          proposal: proposal,
          paymentScript: paymentScript,
        ),
        isNull,
        reason: proposal.txid,
      );
    }
  });

  group('amount received', () {
    const codec = TestPayjoinCodec();
    const address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
    final script =
        codec.addressScript(address, BitcoinNetwork.mainnet) ??
        fail('the fixture address must decode');
    final transaction = PayjoinTransaction(
      txid: 'original',
      inputs: [_input('sender')],
      outputs: [
        PayjoinTransactionOutput(
          value: Sats.fromInt(1000),
          scriptPubkey: script,
        ),
        PayjoinTransactionOutput(
          value: Sats.zero,
          scriptPubkey: Uint8List.fromList([0x6a]),
        ),
        _output(2, 40000),
        PayjoinTransactionOutput(
          value: Sats.fromInt(500),
          scriptPubkey: script,
        ),
      ],
    );

    test('sums every output paying the address, whatever the others', () {
      expect(
        amountReceived(
          transaction,
          codec: codec,
          address: address,
          network: BitcoinNetwork.mainnet,
        ),
        1500,
      );
    });

    test('is zero when the address is not of the session network', () {
      expect(
        amountReceived(
          transaction,
          codec: codec,
          address: address,
          network: BitcoinNetwork.testnet,
        ),
        0,
      );
    });
  });
}
