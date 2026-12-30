import 'package:secrets/secrets.dart' show Secret;
import 'package:silent/src/domain/entities/sp_balance.dart';
import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/domain/entities/sp_notif_log.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/entities/sp_update.dart';
import 'package:silent/src/domain/entities/sp_wallet.dart';
import 'package:silent/src/domain/sp_config.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// The Silent Payments account: the single live session, the read-only views of
/// what it holds, and the event streams other layers observe.
///
/// The public surface uses domain types only; the wire/FFI view types stay in
/// `data/` behind the mappers.
abstract interface class SpAccountRepository {
  /// Create an account from the mnemonic, reusing any existing on-disk sqlite
  /// stores. Establishes the live session. Used both for first-time setup and
  /// to reconstruct the session on load (see `EnsureSpSessionUsecase`).
  ///
  /// Returns `Err(SilentSessionBusy)` when a session is already live: exactly one
  /// `SpAccount` exists, so callers must `dispose()` first. Every legitimate
  /// path (recreate, revoke, ensure) tears the session down before establishing
  /// a new one, so that guard only fires on a real programmer error.
  ///
  /// The account is opened inside `package:secrets` from [secret], so no
  /// mnemonic crosses this boundary; its failures still carry fixed text.
  @useResult
  Future<Result<void, SilentFailure>> createFromSecret({
    required BitcoinNetwork network,
    required Secret secret,
    required String blindbitUrl,
    required String electrumUrl,
    int fetchConcurrencyFactor = SpConfig.defaultFetchConcurrencyFactor,
    int matchConcurrencyFactor = SpConfig.defaultMatchConcurrencyFactor,
    int minScanAmountSat = SpConfig.defaultMinScanAmountSat,
  });

  /// Tear down the live session: cancel the notification stream, join the Rust
  /// thread, drop the sqlite handle. Idempotent; returns `Err` (the session is
  /// kept) when the inner lock is still held, so callers can decline to reopen.
  @useResult
  Future<Result<void, SilentFailure>> dispose();

  bool get hasSession;

  /// True while a recreate/revoke is tearing the session down and (for
  /// recreate) re-establishing it. `EnsureSpSessionUsecase` must not start a
  /// competing establishment while this is set, so the self-heal that fires
  /// when the notification stream closes mid-teardown cannot race the create.
  bool get teardownInProgress;

  /// Bracket a recreate/revoke teardown so a concurrent self-heal cannot
  /// establish a second session. Call [beginTeardown] before `dispose()` and
  /// [endTeardown] after the create (recreate) or after the delete (revoke).
  ///
  /// Calls nest: every [beginTeardown] must be matched by exactly one
  /// [endTeardown], so an inner teardown finishing does not unblock an outer
  /// one still running. A revoke and a recreate can overlap, and the first to
  /// finish must not clear the guard for the other.
  void beginTeardown();
  void endTeardown();

  /// Current snapshot (SP address + balance + scan state). `Err` when no
  /// session is established.
  @useResult
  Result<SilentWallet, SilentFailure> snapshot();

  @useResult
  Result<SilentBalance, SilentFailure> balance();

  /// The payment history, each entry already flagged with whether it landed on
  /// the SP sub-account (the coin set says so, and both reads live here).
  @useResult
  Future<Result<List<SpPayment>, SilentFailure>> history();
  @useResult
  Future<Result<List<SpCoin>, SilentFailure>> coins();

  /// Stamp the confirmed payments still missing a block time from the header
  /// store. Local only, no network call. A no-op with no live session or while
  /// a scan runs: the call is synchronous and the scan can hold the account
  /// lock for a long time, and bwk restamps by itself when headers arrive.
  @useResult
  Result<void, SilentFailure> restampMissingTimestamps();

  /// `Ok(null)` only when no session is established (a genuine unknown); an FFI
  /// read failure is `Err` so callers can fail closed instead of treating a
  /// transient error as "no network".
  @useResult
  Result<BitcoinNetwork?, SilentFailure> network();

  /// Latest header-store tip seen from header progress or [refreshChainTip],
  /// or null if unknown.
  int? chainTip();

  /// Read the tip from the header store. bwk reports it only while catching
  /// up two or more blocks, not after a restart or reconnect with a current
  /// store, nor for each new block. Raises `SilentChainTipChanged` when it
  /// moved up; does nothing without a session.
  Future<void> refreshChainTip();

  /// Monotonic revision of the session and scan state. An automatic scan reads
  /// it before deciding, and the repository refuses to launch when the state
  /// has moved on since: the decision belonged to a session or scan that is no
  /// longer the one in front of it.
  int get scanRevision;

  /// True while a scanner is alive and has not been asked to stop: in a pass,
  /// watching for the next block, or started and not yet heard from. Not the
  /// same as the scan status, which keeps showing a retry until the scanner
  /// that was started for it has reached the server.
  bool get isScannerRunning;

  /// The app left the foreground, so the scanner may no longer follow the
  /// chain: it does not end at the tip, it keeps watching for the next block.
  /// Ends it when it is only waiting for a block; a pass in flight finishes
  /// first, then ends it. Scanning stays on: the next sync tick in the
  /// foreground starts the scanner again.
  Future<void> stopFollowingWhenIdle();

  /// What the scanner is doing. A new listener gets the current value first,
  /// then every change, for as long as the app runs: the stream outlives the
  /// session.
  Stream<SpScanStatus> get scanStatus;

  SpScanStatus get scanStatusNow;

  /// Latest block available from the live session's Blindbit server. Async: the
  /// tip is read over HTTP, not from the account's electrum cursor, which lags
  /// the Blindbit server the scan follows.
  @useResult
  Future<Result<int, SilentFailure>> currentBlockHeight();

  /// Earliest height a scan may start from (taproot activation on mainnet, a
  /// low value on test networks). The scan start chooser uses it as its floor.
  /// Needs a live session.
  @useResult
  Result<int, SilentFailure> minBirthdayHeight();

  /// Broadcast view of the single-take Rust receiver.
  Stream<SpNotification> get notifications;

  /// Buffered notifications (oldest first), capped; survives session recycles.
  List<SpNotifLogLine> get notificationLog;

  /// Live stream of new notification log lines.
  Stream<SpNotifLogLine> get notificationLogStream;

  /// Materially-changed events (balance changes, setup created/revoked) that
  /// other features observe without depending on SP internals. Always-on
  /// (independent of whether a session is established).
  Stream<SilentUpdate> get updates;

  /// Emit a setup-changed event on [updates]. Called by the revoke use case
  /// after it tears the wallet down, so observers (the wallet home) re-evaluate
  /// setup state. `createFromSecret` emits the same event internally on setup.
  void notifySetupChanged();

  /// Emit a balance-changed event with the current unified balance. Used by SP
  /// data loads that observe a fresh snapshot outside the notification path.
  void notifyBalanceChanged(Sats totalUnifiedSat);
}
