import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/domain/entities/swap.dart' as swap_entity;
import 'package:swaps/src/domain/entities/zero_conf_policy.dart';
import 'package:rust_bindings/boltz.dart' as boltz;

/// Outcome of mapping an incoming Boltz status onto the locally stored swap.
sealed class SwapStatusMapping {
  const SwapStatusMapping();
}

/// Nothing to store for this event.
class SwapUnchanged extends SwapStatusMapping {
  const SwapUnchanged();
}

/// Store [swap] (and emit it when the status changed or action is needed).
class SwapUpdated extends SwapStatusMapping {
  final SwapModel swap;
  const SwapUpdated(this.swap);
}

class SwapStatusMapper {
  const SwapStatusMapper();

  SwapStatusMapping map({
    required SwapModel swap,
    required boltz.SwapStatus boltzStatus,
    String? transactionId,
    required DateTime now,
    required ZeroConfPolicy zeroConf,
  }) {
    final localStatus = _localStatus(swap);

    final SwapModel? updated = _applyStatus(
      swap,
      localStatus,
      boltzStatus,
      transactionId,
      now,
      zeroConf,
    );

    if (updated == null) return const SwapUnchanged();

    final targetStatus = _localStatus(updated);
    if (targetStatus != localStatus &&
        !isAllowedTransition(
          from: localStatus,
          to: targetStatus,
          swap: swap,
          learnsPreimageSent: !_preimageSent(swap) && _preimageSent(updated),
        )) {
      // A stale status never wins, but the lockup txid it carries is
      // evidence: without it a locked swap reads as never funded and is
      // never refunded.
      final learnedLockup = _sendTxid(swap) == null ? _sendTxid(updated) : null;
      if (learnedLockup != null) {
        return SwapUpdated(_withSendTxid(swap, learnedLockup));
      }
      final candidate = _pendingTxid(updated);
      if (candidate != null && candidate != _pendingTxid(swap)) {
        return SwapUpdated(_withPendingTxid(swap, candidate));
      }
      return const SwapUnchanged();
    }

    if (updated == swap) return const SwapUnchanged();

    return SwapUpdated(updated);
  }

  /// Boltz replays events and can deliver them out of order; this blocks a
  /// stale event from regressing a swap.
  bool isAllowedTransition({
    required swap_entity.SwapStatus from,
    required swap_entity.SwapStatus to,
    required SwapModel swap,
    bool learnsPreimageSent = false,
  }) {
    if (from == to) return true;

    // Boltz holds the preimage and can settle with it whatever it reports
    // next, so a swap whose claim is still owed keeps that claim: it never
    // moves to a state that stops claiming. A chain swap kept here still
    // refunds its own lockup after the timeout when the claim fails.
    if (_claimOwed(swap) &&
        (to == swap_entity.SwapStatus.expired ||
            to == swap_entity.SwapStatus.failed ||
            to == swap_entity.SwapStatus.refundable)) {
      return false;
    }
    // Boltz reporting that it used the preimage reopens the claim of a swap
    // that had read as expired or failed.
    if (learnsPreimageSent &&
        to == swap_entity.SwapStatus.claimable &&
        (from == swap_entity.SwapStatus.expired ||
            from == swap_entity.SwapStatus.failed ||
            from == swap_entity.SwapStatus.refundable)) {
      return true;
    }

    if (from == swap_entity.SwapStatus.completed) {
      if (to != swap_entity.SwapStatus.claimable) return false;
      return switch (swap) {
        LnReceiveSwapModel(:final receiveTxid, :final wasDirectPayment) =>
          receiveTxid == null && !wasDirectPayment,
        ChainSwapModel(:final receiveTxid, :final refundTxid) =>
          receiveTxid == null && refundTxid == null,
        LnSendSwapModel() => false,
      };
    }
    if (from == swap_entity.SwapStatus.refunded) return false;

    // Expired/failed swaps with locked, unrefunded funds must be able to
    // become refundable — otherwise funds are stranded forever.
    if (from == swap_entity.SwapStatus.expired ||
        from == swap_entity.SwapStatus.failed) {
      final fundsAtRisk = _sendTxid(swap) != null && _refundTxid(swap) == null;
      if (to == swap_entity.SwapStatus.refundable) return fundsAtRisk;
      return to == swap_entity.SwapStatus.expired ||
          to == swap_entity.SwapStatus.failed ||
          to == swap_entity.SwapStatus.refunded;
    }

    // A refundable swap has funds locked awaiting refund; a later boltz
    // failure/expiry event must not regress it to terminal failed/expired and
    // strand them. (Rescued swaps don't record a sendTxid for _failureOutcome
    // to key on, so its reconcile re-map would otherwise downgrade them.) Only
    // resolved outcomes and the lateral move to claimable stay valid.
    if (from == swap_entity.SwapStatus.refundable) {
      return to == swap_entity.SwapStatus.refunded ||
          to == swap_entity.SwapStatus.completed ||
          to == swap_entity.SwapStatus.claimable ||
          to == swap_entity.SwapStatus.canCoop;
    }

    final fromRank = _rank(from);
    final toRank = _rank(to);
    if (toRank > fromRank) return true;
    // Lateral moves between action states follow the server's judgement
    // (e.g. claimable -> refundable when a chain swap lockup fails).
    if (toRank == fromRank && fromRank == 2) return true;
    return false;
  }

  bool _preimageSent(SwapModel swap) => switch (swap) {
    LnReceiveSwapModel(:final preimageSent) ||
    ChainSwapModel(:final preimageSent) => preimageSent,
    LnSendSwapModel() => false,
  };

  /// The preimage may be out and our claim is not recorded yet.
  bool _claimOwed(SwapModel swap) => switch (swap) {
    LnReceiveSwapModel(
      :final preimageSent,
      :final receiveTxid,
      :final wasDirectPayment,
    ) =>
      preimageSent && receiveTxid == null && !wasDirectPayment,
    ChainSwapModel(
      :final preimageSent,
      :final receiveTxid,
      :final refundTxid,
    ) =>
      preimageSent && receiveTxid == null && refundTxid == null,
    LnSendSwapModel() => false,
  };

  int _rank(swap_entity.SwapStatus status) => switch (status) {
    swap_entity.SwapStatus.pending => 0,
    swap_entity.SwapStatus.paid => 1,
    swap_entity.SwapStatus.canCoop ||
    swap_entity.SwapStatus.claimable ||
    swap_entity.SwapStatus.refundable => 2,
    swap_entity.SwapStatus.completed ||
    swap_entity.SwapStatus.refunded ||
    swap_entity.SwapStatus.expired ||
    swap_entity.SwapStatus.failed => 3,
  };

  SwapModel? _applyStatus(
    SwapModel swap,
    swap_entity.SwapStatus localStatus,
    boltz.SwapStatus boltzStatus,
    String? transactionId,
    DateTime now,
    ZeroConfPolicy zeroConf,
  ) {
    final nowMs = now.millisecondsSinceEpoch;

    switch (boltzStatus) {
      case boltz.SwapStatus.swapCreated:
      case boltz.SwapStatus.invoiceSet:
      case boltz.SwapStatus.invoicePending:
      case boltz.SwapStatus.minerfeePaid:
        return null;

      // Magic Routing Hint direct payment: the sender paid our chain address
      // directly — no lockup exists and there is nothing to claim. The event
      // only names a candidate txid; the swap completes once the receiving
      // wallet holds that incoming transaction (docs: transaction.direct is
      // not a sole source of truth).
      case boltz.SwapStatus.txnDirect:
        if (swap is! LnReceiveSwapModel) return null;
        return swap.copyWith(
          receiveTxid: swap.receiveTxid ?? transactionId,
          wasDirectPayment: true,
          status: swap_entity.SwapStatus.paid.name,
        );

      // The invoice is paid: the send swap's purpose is fulfilled. The coop
      // close handshake is driven by txnClaimPending; completion by
      // txnClaimed.
      case boltz.SwapStatus.invoicePaid:
        if (swap is! LnSendSwapModel) return null;
        return swap.copyWith(
          status: swap_entity.SwapStatus.paid.name,
          completionTime: nowMs,
        );

      case boltz.SwapStatus.txnClaimPending:
        if (swap is! LnSendSwapModel) return null;
        return swap.copyWith(status: swap_entity.SwapStatus.canCoop.name);

      case boltz.SwapStatus.invoiceSettled:
        if (swap is! LnReceiveSwapModel) return null;
        if (swap.wasDirectPayment) return null;
        if (swap.receiveTxid != null) {
          if (localStatus == swap_entity.SwapStatus.completed) return null;
          return swap.copyWith(
            status: swap_entity.SwapStatus.completed.name,
            completionTime: swap.completionTime ?? nowMs,
          );
        }
        // Boltz settled the invoice: it holds the preimage.
        return swap.copyWith(
          status: swap_entity.SwapStatus.claimable.name,
          preimageSent: true,
        );

      case boltz.SwapStatus.invoiceFailedToPay:
        if (swap is! LnSendSwapModel) return null;
        return _failureOutcome(swap, nowMs);

      case boltz.SwapStatus.txnMempool:
        switch (swap) {
          case LnReceiveSwapModel():
            // An unconfirmed lockup is claimable only on a chain the user
            // accepts zero-conf on.
            final claimableAtMempool = zeroConf.accepts(
              isLiquid:
                  swap.type == swap_entity.SwapType.lightningToLiquid.name,
            );
            return swap.copyWith(
              status: claimableAtMempool
                  ? swap_entity.SwapStatus.claimable.name
                  : swap_entity.SwapStatus.paid.name,
            );
          // These events carry OUR lockup's txid as Boltz saw it. The
          // app-recorded broadcast txid stays authoritative; the event's is
          // taken only when none was recorded (app killed between broadcast
          // and store) — without it the row would read as "no funds moved"
          // and be excluded from refund, watch and rescue forever.
          case LnSendSwapModel():
            return _recordEventLockup(
              swap.copyWith(status: swap_entity.SwapStatus.paid.name),
              transactionId,
            );
          case ChainSwapModel():
            return _recordEventLockup(
              swap.copyWith(status: swap_entity.SwapStatus.paid.name),
              transactionId,
            );
        }

      case boltz.SwapStatus.txnConfirmed:
        switch (swap) {
          case LnReceiveSwapModel():
            return swap.copyWith(status: swap_entity.SwapStatus.claimable.name);
          case LnSendSwapModel():
            return _recordEventLockup(
              swap.copyWith(status: swap_entity.SwapStatus.paid.name),
              transactionId,
            );
          case ChainSwapModel():
            return _recordEventLockup(
              swap.copyWith(status: swap_entity.SwapStatus.paid.name),
              transactionId,
            );
        }

      // Boltz claimed our lockup. A send completes only on proof the invoice
      // was paid: a stored preimage, which is verified before it is stored.
      // Without one it stays paid until the resolver fetches and verifies
      // it, or refunds once the timelock passes.
      case boltz.SwapStatus.txnClaimed:
        switch (swap) {
          case LnSendSwapModel():
            if (swap.preimage == null) {
              return swap.copyWith(status: swap_entity.SwapStatus.paid.name);
            }
            return swap.copyWith(
              status: swap_entity.SwapStatus.completed.name,
              completionTime: swap.completionTime ?? nowMs,
            );
          case ChainSwapModel():
            if (swap.receiveTxid == null) {
              // Boltz claimed our lockup: it holds the preimage.
              return swap.copyWith(
                status: swap_entity.SwapStatus.claimable.name,
                preimageSent: true,
              );
            }
            return swap.copyWith(
              status: swap_entity.SwapStatus.completed.name,
              completionTime: swap.completionTime ?? nowMs,
            );
          case LnReceiveSwapModel():
            return null;
        }

      // Boltz refunded its own lockup. For a reverse swap that means the
      // swap failed (we never claimed). For send/chain swaps our own lockup
      // may still need refunding.
      case boltz.SwapStatus.txnRefunded:
      case boltz.SwapStatus.swapRefunded:
        switch (swap) {
          case LnReceiveSwapModel():
            return swap.copyWith(status: swap_entity.SwapStatus.failed.name);
          case LnSendSwapModel():
          case ChainSwapModel():
            return _failureOutcome(swap, nowMs);
        }

      case boltz.SwapStatus.txnLockupFailed:
      case boltz.SwapStatus.txnFailed:
        switch (swap) {
          case LnReceiveSwapModel():
            // Boltz could not lock up; the Lightning payment is cancelled
            // and no user funds are at risk.
            return swap.copyWith(status: swap_entity.SwapStatus.failed.name);
          case LnSendSwapModel():
          case ChainSwapModel():
            return _failureOutcome(swap, nowMs);
        }

      case boltz.SwapStatus.swapExpired:
      case boltz.SwapStatus.invoiceExpired:
        switch (swap) {
          case LnReceiveSwapModel():
            // MRH lifecycle ends in swap.expired even though the user was
            // paid directly on-chain — expiry must never relabel a direct
            // payment (boltz docs + issue #1920).
            if (swap.wasDirectPayment) return null;
            return swap.copyWith(status: swap_entity.SwapStatus.expired.name);
          case LnSendSwapModel():
          case ChainSwapModel():
            return _failureOutcome(
              swap,
              nowMs,
              noFundsStatus: swap_entity.SwapStatus.expired,
            );
        }

      case boltz.SwapStatus.swapError:
        return null;

      case boltz.SwapStatus.txnServerMempool:
      case boltz.SwapStatus.txnServerConfirmed:
        if (swap is! ChainSwapModel) return null;
        // An unconfirmed server lockup is claimable only on a chain the
        // user accepts zero-conf on.
        final claimable =
            boltzStatus == boltz.SwapStatus.txnServerConfirmed ||
            zeroConf.accepts(
              isLiquid: swap.type == swap_entity.SwapType.bitcoinToLiquid.name,
            );
        return swap.copyWith(
          status: claimable
              ? swap_entity.SwapStatus.claimable.name
              : swap_entity.SwapStatus.paid.name,
          serverLockupSeen: true,
        );
    }
  }

  SwapModel _failureOutcome(
    SwapModel swap,
    int nowMs, {
    swap_entity.SwapStatus noFundsStatus = swap_entity.SwapStatus.failed,
  }) {
    final hasSentFunds = _sendTxid(swap) != null;
    final hasRefunded = _refundTxid(swap) != null;

    final swap_entity.SwapStatus target;
    int? completionTime;
    if (hasRefunded) {
      target = swap_entity.SwapStatus.refunded;
      completionTime = nowMs;
    } else if (hasSentFunds) {
      target = swap_entity.SwapStatus.refundable;
    } else {
      target = noFundsStatus;
    }

    return switch (swap) {
      LnSendSwapModel() => swap.copyWith(
        status: target.name,
        completionTime: completionTime ?? swap.completionTime,
      ),
      ChainSwapModel() => swap.copyWith(
        status: target.name,
        completionTime: completionTime ?? swap.completionTime,
      ),
      LnReceiveSwapModel() => swap,
    };
  }

  swap_entity.SwapStatus _localStatus(SwapModel swap) =>
      swap_entity.SwapStatus.values.firstWhere(
        (s) => s.name == swap.status,
        orElse: () => swap_entity.SwapStatus.pending,
      );

  String? _sendTxid(SwapModel swap) => switch (swap) {
    LnReceiveSwapModel() => null,
    LnSendSwapModel(:final sendTxid) => sendTxid,
    ChainSwapModel(:final sendTxid) => sendTxid,
  };

  SwapModel _withSendTxid(SwapModel swap, String sendTxid) => switch (swap) {
    LnSendSwapModel() => swap.copyWith(
      sendTxid: sendTxid,
      pendingLockupTx: null,
      pendingLockupTxid: null,
    ),
    ChainSwapModel() => swap.copyWith(
      sendTxid: sendTxid,
      pendingLockupTx: null,
      pendingLockupTxid: null,
    ),
    LnReceiveSwapModel() => swap,
  };

  /// Boltz reported our lockup on chain: the app-recorded txid stays
  /// authoritative; the event's is taken only when none was recorded (app
  /// killed between broadcast and store, or a broadcast whose outcome was
  /// unknown), and settles a pending lockup either way.
  SwapModel _recordEventLockup(SwapModel swap, String? transactionId) {
    final recorded = _sendTxid(swap);
    if (recorded != null || transactionId == null) return swap;
    // With our signed lockup stored, Boltz's txid is only a candidate for
    // the watcher to confirm against the user's own Electrum server — never
    // recorded on Boltz's word. Our own txid (Bitcoin) always wins.
    return switch (swap) {
      LnSendSwapModel(:final pendingLockupTx, :final pendingLockupTxid)
          when pendingLockupTx != null =>
        pendingLockupTxid != null
            ? swap
            : swap.copyWith(pendingLockupTxid: transactionId),
      ChainSwapModel(:final pendingLockupTx, :final pendingLockupTxid)
          when pendingLockupTx != null =>
        pendingLockupTxid != null
            ? swap
            : swap.copyWith(pendingLockupTxid: transactionId),
      _ => _withSendTxid(swap, transactionId),
    };
  }

  String? _pendingTxid(SwapModel swap) => switch (swap) {
    LnSendSwapModel(:final pendingLockupTxid) => pendingLockupTxid,
    ChainSwapModel(:final pendingLockupTxid) => pendingLockupTxid,
    LnReceiveSwapModel() => null,
  };

  SwapModel _withPendingTxid(SwapModel swap, String txid) => switch (swap) {
    LnSendSwapModel() => swap.copyWith(pendingLockupTxid: txid),
    ChainSwapModel() => swap.copyWith(pendingLockupTxid: txid),
    LnReceiveSwapModel() => swap,
  };

  String? _refundTxid(SwapModel swap) => switch (swap) {
    LnReceiveSwapModel() => null,
    LnSendSwapModel(:final refundTxid) => refundTxid,
    ChainSwapModel(:final refundTxid) => refundTxid,
  };
}
