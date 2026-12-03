part of 'foreground_balance_startup.dart';

/// Identity for one admitted environment and catalogue. Null environment
/// means the committed setting could not be read.
final class ForegroundBalanceContext {
  final NetworkEnv? environment;
  final _Candidate _candidate;

  const ForegroundBalanceContext._(this.environment, this._candidate);
}

/// Passive access to the existing observation. Nothing here queues, opens or
/// loads a wallet: Startup does that once per selected key, and this reads what
/// the shared values already publish.
final class ForegroundBalanceObservation {
  final ForegroundBalanceStartup _owner;

  const ForegroundBalanceObservation._(this._owner);

  ForegroundBalanceContext? get current {
    final context = _owner._context;
    return context != null && isCurrent(context) ? context : null;
  }

  bool isCurrent(ForegroundBalanceContext context) =>
      identical(_owner._context, context) &&
      _owner._current(context._candidate);

  Stream<void> get changes => _owner._changes.stream;

  /// The last published total for [key] under [context], re-read from the
  /// shared balances on every call. Null when [context] is no longer current,
  /// [key] is not admitted here, or the value is not loaded, unavailable or
  /// closed: null never means zero.
  BigInt? balance(ForegroundBalanceContext context, WalletKey key) {
    if (!isCurrent(context)) return null;
    final handle = _owner._handles[key];
    if (handle == null) return null;
    final value = handle.balances.now;
    if (value.status != ValueStatus.ready &&
        value.status != ValueStatus.stale) {
      return null;
    }
    return value.data?.totalSat;
  }
}
