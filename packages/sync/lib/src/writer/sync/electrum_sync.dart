import 'dart:async';
import 'dart:isolate';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../../domain/native_network_policy.dart';
import '../../domain/ports/wallet_connection_port.dart';
import '../../domain/public_wallet_descriptor.dart';
import '../../domain/sync_completion.dart';
import '../../domain/sync_failure.dart';
import '../../domain/sync_reason.dart';
import '../../domain/sync_transaction_target.dart';
import '../../domain/wallet_key.dart';
import '../../domain/wallet_revision.dart';
import '../lease_diagnostics.dart';
import '../writer_diagnostics.dart';
import 'payment_observation.dart';
import 'sync_pass.dart';
import 'sync_pass_runner.dart';

/// Electrum sync with writer admission. Headless callers cannot provision or reconcile.
final class ElectrumSync {
  final WalletConnectionPort _connections;
  final Future<Result<WalletRevisionState, SyncFailure>> Function(WalletKey)
  _readRevision;
  final Future<Result<void, SyncFailure>> Function(SyncCompletion)?
  _onCompletion;
  final bool _collectIncoming;
  final Future<String> Function() _documentsDirectory;
  final _active = <WalletKey, _PendingPass>{};
  final _failures = <WalletKey, String>{};
  int _runSequence = 0;
  final _started = StreamController<WalletKey>.broadcast();
  final _runsStarted = StreamController<SyncStarted>.broadcast();
  final _finished = StreamController<SyncFinished>.broadcast();
  final _settled = StreamController<WalletKey>.broadcast();

  ElectrumSync({
    required this._connections,
    required this._documentsDirectory,
    required this._readRevision,
    this._onCompletion,
    this._collectIncoming = false,
  });

  Stream<WalletKey> get started => _started.stream;
  Stream<SyncStarted> get runsStarted => _runsStarted.stream;
  Stream<SyncFinished> get finished => _finished.stream;
  @internal
  Stream<WalletKey> get settled => _settled.stream;

  bool isSyncing({String? walletId}) => walletId == null
      ? _active.isNotEmpty
      : _active.keys.any((key) => key.id == walletId);

  /// [collectIncoming] (default: the engine's setting) asks for the wallet's
  /// incoming payment ids in [SyncCompletion.incomingTxids]: `null` there
  /// means they were not collected, an empty set an empty history.
  /// [onCompletion] receives a completion only when they were collected.
  ///
  /// [targets] asks for a targeted pass: the server is asked only about the
  /// wallet scripts those transactions touch, and the completion reports which
  /// of them the pass proved visible. A targeted pass never initializes or
  /// scans a wallet, so it fails with `SyncInitialScanRequiredFailure` on one
  /// that has not completed its initial scan. Only a Bitcoin wallet has
  /// targeted passes: non-empty [targets] on another chain fail with
  /// `SyncUnsupportedNetworkFailure` before any work, never as a routine pass.
  ///
  /// Recoverable outcomes are a [Result]; an unexpected [Exception] becomes a
  /// storage failure. Anything else thrown, a programmer [Error] above all,
  /// completes this future, and every caller joined to it, with that error.
  @useResult
  Future<Result<SyncCompletion, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    bool discover = false,
    SyncReason reason = SyncReason.auto,
    bool headless = false,
    bool allowInitialScan = true,
    bool? collectIncoming,
    List<SyncTransactionTarget> targets = const <SyncTransactionTarget>[],
    Future<Result<void, SyncFailure>> Function(SyncCompletion)? onCompletion,
  }) {
    final failure = nativeDescriptorFailure(descriptor);
    if (failure != null) return Future.value(Err(failure));
    final key = descriptor.key;
    final targeted = targets.isNotEmpty;
    // A targeted pass resolves the wallet's own derivation indices, which only
    // a Bitcoin descriptor has. A Liquid wallet must never satisfy one with a
    // routine Liquid sync that covers no target.
    if (targeted && key.network is! BitcoinNetwork) {
      return Future.value(
        const Err<SyncCompletion, SyncFailure>(SyncUnsupportedNetworkFailure()),
      );
    }
    final previous = _active[key];
    // Joined requests keep the existing pass's reason; each queued discovery owns its reason.
    if (previous != null) {
      // A routine refresh coalesces with a routine pass, which may already be
      // running: it asks only for what that pass already covers.
      if (!targeted && !discover && !previous.targeted) return previous.future;
      // A targeted request coalesces only with a targeted pass that has not
      // started, whose covered scripts it extends. Joining a pass already under
      // way would read a pass that began before this target existed, and its
      // answer would prove nothing about it.
      if (targeted && previous.targeted && !previous.started) {
        previous.targets.addAll(targets);
        return previous.future;
      }
    }
    // A discovery request must not disappear behind a routine sync. Queue it after the current operation; all native access still happens in workers. So does anything the active pass cannot answer, which keeps a single writer per wallet.
    final pass = _PendingPass(targeted: targeted, targets: List.of(targets));
    _active[key] = pass;
    final completer = pass.completer;
    unawaited(() async {
      var runId = 0;
      try {
        // A failed predecessor, whatever it threw, never cancels a queued pass.
        if (previous != null) {
          await previous.future.then<void>((_) {}, onError: (Object _) {});
        }
        // Yield once before fixing the covered scripts: a targeted request
        // issued before this pass actually starts still merges into it, while
        // one issued after gets its own pass.
        await Future<void>.value();
        // The covered scripts are fixed once the pass starts: a later request
        // that arrives from here on gets its own pass.
        pass.started = true;
        final coveredTargets = List<SyncTransactionTarget>.of(pass.targets);
        final watch = Stopwatch()..start();
        runId = ++_runSequence;
        final context =
            'run=$runId chain=${key.network is BitcoinNetwork ? 'bitcoin' : 'liquid'} network=${key.network.env.name} script=${descriptor.scriptType.name} headless=$headless reason=${reason.name}';
        log.fine(
          'Electrum sync started $context discovery=$discover allow_initial_scan=$allowInitialScan targeted=${coveredTargets.length}',
        );
        _started.add(key);
        _runsStarted.add(SyncStarted(key, runId));
        var connectionSummary = 'route=unselected';
        var cacheSummary = '';
        final result = await _run(
          descriptor,
          runId: runId,
          discover: discover,
          headless: headless,
          allowInitialScan: allowInitialScan,
          collectIncoming: collectIncoming ?? _collectIncoming,
          targets: coveredTargets,
          onCompletion: onCompletion ?? _onCompletion,
          onCache: (summary) => cacheSummary = summary,
          onConnection: (connection) {
            connectionSummary =
                'route=${descriptor is LiquidWalletDescriptor || connection.socks5?.isNotEmpty != true ? 'direct' : 'proxy'} stop_gap=${connection.stopGap}';
          },
        );
        switch (result) {
          case Ok(:final value):
            final recovered = _failures.remove(key) != null;
            final revisionLabel = switch (value.revision) {
              final rev? => '${internalWalletRevisionNumbers(rev).revision}',
              null => 'unknown',
            };
            log.fine(
              'Electrum sync finished $context mode=${value.mode.name} recovered=$recovered revision=$revisionLabel incoming=${value.incomingTxids?.length ?? 'unknown'} elapsed_ms=${watch.elapsedMilliseconds} $connectionSummary $cacheSummary',
            );
          case Err(:final failure):
            final previousFailure = _failures[key];
            _failures[key] = failure.logCode;
            if (previousFailure != failure.logCode) {
              final message =
                  'Electrum sync failed $context category=${failure.logCode} elapsed_ms=${watch.elapsedMilliseconds} $connectionSummary';
              if (failure is SyncStorageFailure) {
                log.severe(
                  message: message,
                  error: const LogLabel('storage'),
                  trace: StackTrace.empty,
                );
              } else {
                log.warning(message);
              }
            }
        }
        _finished.add(SyncFinished(key, result, runId: runId));
        completer.complete(result);
      } on Exception {
        const result = Err<SyncCompletion, SyncFailure>(SyncStorageFailure());
        completer.complete(result);
        _unexpected(key, reason);
        _finished.add(SyncFinished(key, result, runId: runId));
      } catch (error, trace) {
        // Not a recoverable failure: every waiting caller receives the error
        // itself, and indicators still learn that the pass ended.
        completer.completeError(error, trace);
        _unexpected(key, reason);
        _finished.add(
          SyncFinished(key, const Err(SyncStorageFailure()), runId: runId),
        );
      } finally {
        if (identical(_active[key], pass)) {
          _active.remove(key);
        }
      }
    }());
    return completer.future;
  }

  /// Logged once per wallet until a pass succeeds; no foreign detail.
  void _unexpected(WalletKey key, SyncReason reason) {
    if (_failures[key] != 'storage') {
      log.severe(
        message: 'Electrum sync unexpected failure reason=${reason.name}',
        error: const LogLabel('storage'),
        trace: StackTrace.empty,
      );
    }
    _failures[key] = 'storage';
  }

  Future<Result<SyncCompletion, SyncFailure>> _run(
    PublicWalletDescriptor descriptor, {
    required int runId,
    required bool discover,
    required bool headless,
    required bool allowInitialScan,
    required bool collectIncoming,
    required List<SyncTransactionTarget> targets,
    required Future<Result<void, SyncFailure>> Function(SyncCompletion)?
    onCompletion,
    required void Function(WalletConnection) onConnection,
    required void Function(String) onCache,
  }) async {
    final String root;
    try {
      root = await _documentsDirectory();
    } on Exception {
      return const Err(SyncStorageFailure());
    }
    // The caller's reader: this class never opens, let alone creates, a store.
    final state = await _readRevision(descriptor.key);
    final WalletLifecycleToken? lifecycle;
    switch (state) {
      case Ok(:final value):
        lifecycle = internalWalletRevisionLifecycle(value.stamp);
      case Err(failure: SyncNotFoundFailure()):
        lifecycle = null;
      case Err(:final failure):
        if (failure is SyncBusyFailure) {
          LeaseDiagnostics(
            role: LeaseRole.writer,
            intent: LeaseIntent.sync,
            scope: headless ? LeaseScope.headless : LeaseScope.foreground,
          ).busy(LeaseBusySource.revisionRead);
        }
        return Err(failure);
    }
    var retryable = false;
    final events = ReceivePort();
    final subscription = events.listen((message) {
      if (message case (WriterLogLevel level, String text)) {
        persistWriterDiagnostic(level, text);
      } else if (message is SendPort) {
        message.send(null);
      }
    });
    try {
      return await _connections.run(
        network: descriptor.key.network,
        mayRetry: (_) => retryable,
        operation: (connection) async {
          onConnection(connection);
          final attempt = await compute(
            performSyncPass,
            SyncParams(
              descriptor,
              root,
              connection,
              discover,
              lifecycle,
              events.sendPort,
              headless,
              // A targeted pass judges its targets from the wallet's own
              // scripts; it never initializes one. The preflight check below
              // defers a wallet that has not completed its initial scan.
              allowInitialScan && targets.isEmpty,
              collectIncoming,
              runId,
              targets: targets,
            ),
          );
          retryable = attempt.retryable;
          if (attempt.cacheDiagnostics case final summary?) onCache(summary);
          if (attempt.settled) _settled.add(descriptor.key);
          // Capture foreground visibility immediately on native completion,
          // before Tor teardown or diagnostic flushing can yield to lifecycle changes.
          if (attempt.result case Ok(:final value) when onCompletion != null) {
            if (value.incomingTxids != null) {
              return recordPaymentObservation(attempt.result, onCompletion);
            }
          }
          return attempt.result;
        },
      );
    } finally {
      await subscription.cancel();
      events.close();
      await log.flush();
    }
  }
}

/// One pass of [ElectrumSync], queued or running, with the targets a targeted
/// one must cover. [targets] grows while the pass has not started; [started]
/// marks the instant it fixed them, after which a further request gets its own
/// pass.
final class _PendingPass {
  final Completer<Result<SyncCompletion, SyncFailure>> completer = Completer();
  final bool targeted;
  final List<SyncTransactionTarget> targets;
  bool started = false;

  _PendingPass({required this.targeted, required this.targets});

  Future<Result<SyncCompletion, SyncFailure>> get future => completer.future;
}
