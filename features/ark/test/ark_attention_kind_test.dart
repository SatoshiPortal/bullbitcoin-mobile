import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ark/src/ark_attention_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'ark_operations_test.dart' show account;

ArkVtxo _vtxo({
  ArkVtxoState state = ArkVtxoState.spendable,
  bool missed = false,
  ArkCosignerVerdict? cosigners,
}) => ArkVtxo(
  id: 'vtxo',
  amount: Sats.fromInt(1000),
  expiryHeight: 2000,
  state: state,
  refreshMissed: missed,
  cosigners: cosigners,
);

ArkAccountAttention? _kind(
  ArkVtxo vtxo, {
  ArkRenewalStatus renewal = ArkRenewalStatus.current,
}) => arkAttentionKind(
  enabled: true,
  snapshot: ArkSnapshot(
    account: account(),
    revision: 1,
    observedAt: DateTime.utc(2026),
    tipHeight: 1000,
    stale: false,
    vtxos: [vtxo],
    renewal: renewal,
  ),
);

void main() {
  test('a missed renewal comes before a due one, until replaced', () {
    final missed = _vtxo(missed: true);
    expect(
      _kind(missed, renewal: ArkRenewalStatus.due),
      ArkAccountAttention.refreshMissed,
    );
    expect(_kind(missed, renewal: ArkRenewalStatus.delegated), isNull);
    expect(
      _kind(_vtxo(), renewal: ArkRenewalStatus.due),
      ArkAccountAttention.renewalDue,
    );
  });

  test('every co-signer verdict but a met one asks for attention', () {
    for (final verdict in ArkCosignerVerdict.values) {
      expect(
        _kind(_vtxo(cosigners: verdict)),
        verdict == ArkCosignerVerdict.met
            ? isNull
            : ArkAccountAttention.cosignersUnconfirmed,
      );
    }
    expect(_kind(_vtxo()), isNull);
  });

  test('a VTXO that left without a record warns last, once up to date', () {
    ArkAccountAttention? kind({
      bool stale = false,
      bool enabled = true,
      bool board = false,
      ArkRenewalStatus renewal = ArkRenewalStatus.current,
    }) => arkAttentionKind(
      enabled: enabled,
      snapshot: ArkSnapshot(
        account: account(),
        revision: 1,
        observedAt: DateTime.utc(2026),
        tipHeight: 1000,
        stale: stale,
        vtxos: [_vtxo(state: ArkVtxoState.unknown)],
        renewal: renewal,
        pendingBoards: [
          if (board)
            ArkPendingBoard(
              vtxoId: 'vtxo',
              fundingTxid: 'f' * 64,
              amount: Sats.fromInt(1000),
            ),
        ],
      ),
    );
    expect(kind(), ArkAccountAttention.unaccounted);
    expect(kind(stale: true), isNull);
    expect(kind(board: true), isNull);
    expect(kind(enabled: false), ArkAccountAttention.offFunded);
    expect(kind(renewal: ArkRenewalStatus.due), ArkAccountAttention.renewalDue);
  });

  test('spent VTXOs warn of nothing', () {
    expect(
      _kind(
        _vtxo(
          state: ArkVtxoState.spent,
          missed: true,
          cosigners: ArkCosignerVerdict.invalid,
        ),
      ),
      isNull,
    );
  });
}
