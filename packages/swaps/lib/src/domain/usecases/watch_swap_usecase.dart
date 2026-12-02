import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/swap_store.dart';
import 'package:swaps/src/log.dart';

/// Watches one stored swap by id.
///
/// The store's watch is a throwing stream: an id that both chains of the
/// environment hold ends it with `SwapAmbiguousIdentityException`, and a failed
/// read ends it with an infrastructure error. This is the boundary that turns
/// those into the engine's modeled [SwapsFailure], so no consumer ever receives
/// an untyped stream error. The watch ends with the single [Err]; the caller
/// stops there and decides what its own state shows.
///
/// The bridge is an explicit controller rather than an `async*` generator: a
/// generator suspended on a yielded event does not complete its cancellation
/// while the store's watch is still open, and every consumer awaits
/// `StreamSubscription.cancel()` when it stops observing.
class WatchSwapUsecase {
  final SwapStore _store;

  const WatchSwapUsecase(this._store);

  Stream<Result<Swap, SwapsFailure>> execute(String swapId) {
    StreamSubscription<Swap>? subscription;
    Future<void>? cancellation;
    var ended = false;
    late final StreamController<Result<Swap, SwapsFailure>> controller;

    /// Releases the store's watch exactly once and keeps the future, so the
    /// consumer's `cancel()` can await the source actually stopping — even
    /// when [end] already started the release on its own.
    ///
    /// The returned future never errors: [end] has no caller to report a
    /// failed release to, and Dart delivers the stream's done event only after
    /// this future settles, so an error here would become an unhandled
    /// asynchronous error.
    Future<void> cancelSource() {
      final pending = cancellation;
      if (pending != null) return pending;
      ended = true;
      final source = subscription;
      subscription = null;
      Future<void> released;
      try {
        released = source?.cancel() ?? Future<void>.value();
      } catch (error, stackTrace) {
        released = Future<void>.error(error, stackTrace);
      }
      return cancellation = released.then<void>((_) {}, onError: (Object _) {});
    }

    /// Ends the watch: nothing more is forwarded, and the store's watch is
    /// released now rather than when the consumer gets around to cancelling.
    /// It keeps emitting after a failed read (`watchAny`), so an event that
    /// arrives while the failure is still being delivered would otherwise be
    /// added to a closed controller and throw `StateError`.
    void end() {
      ended = true;
      unawaited(cancelSource());
      unawaited(controller.close());
    }

    // A programmer bug must keep propagating; only recoverable failures are
    // modeled. Type only: the on-device log is shareable, and a swap id is
    // never logged.
    void fail(Object error, StackTrace stackTrace) {
      if (ended) return;
      if (error is Error) {
        controller.addError(error, stackTrace);
      } else {
        swapsLog.warning('SWAPS: watching a swap failed: ${error.runtimeType}');
        controller.add(Err(classifySwapsFailure(error)));
      }
      end();
    }

    controller = StreamController(
      onListen: () {
        final Stream<Swap> source;
        try {
          source = _store.watch(swapId);
        } catch (error, stackTrace) {
          fail(error, stackTrace);
          return;
        }
        subscription = source.listen(
          (swap) {
            if (!ended) controller.add(Ok(swap));
          },
          onError: fail,
          onDone: () {
            if (!ended) end();
          },
        );
      },
      onCancel: cancelSource,
    );
    return controller.stream;
  }
}
