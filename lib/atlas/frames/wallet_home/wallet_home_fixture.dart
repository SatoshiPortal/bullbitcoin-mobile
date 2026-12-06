import 'dart:async';

import 'package:overview/overview.dart';
import 'package:preferences/preferences.dart'
    show
        AmountDisplayPreferences,
        AmountDisplayPreferencesReader,
        PreferencesFailure;
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        BitcoinUnit,
        LiquidNetwork,
        Ok,
        Result,
        Sats,
        ScriptType;
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:silent/silent.dart';
import 'package:swap_feature/swap_feature.dart' show SwapHomeServerCheck;
import 'package:swaps/swaps.dart' show Swap;
import 'package:sync/sync.dart' show WalletKey;

/// Deterministic collaborators for the wallet-home frame.
///
/// The frame must render without the app bootstrap: no locator, no native
/// wallet, no Electrum, no Silent session. These ports answer with fixed,
/// readable values and never touch the network.
///
/// Kept next to the frame rather than in `test/`: the viewer is a dev app of
/// its own and cannot import test helpers.
final class WalletHomeFixture {
  final _source = _ReadyHomeSource();

  late final OverviewHomeController controller = OverviewHomeController(
    catalogue: _source,
    sync: _IdleSync(),
    amountDisplay: OverviewAmountDisplay(const _SatsDisplay()),
    ongoingSwaps: const _NoOngoingSwaps(),
    swapServerCheck: const _ReachableSwapServer(),
    readBackupWarning: () async => false,
    readPhysicalBackup: (_) async => true,
    proxyNeedsAttention: () async => false,
    silentHome: SilentHomeObservation(_NoSilentWallet()),
    syncStarted: const Stream<HomeSyncStart>.empty(),
    syncFinished: const Stream<WalletKey>.empty(),
    electrumResults: const Stream<HomeElectrumOutcome>.empty(),
  )..startBackupChecks();

  Future<void> close() async {
    await controller.close();
    await _source.close();
  }
}

/// Two default wallets and one labelled watch-only wallet, all with a known
/// balance so Home shows a total and full cards.
final class _ReadyHomeSource implements OverviewHomeSource {
  static final List<OverviewHomeWallet> _wallets = [
    (
      entry: (
        key: WalletKey(id: 'atlas-btc', network: BitcoinNetwork.mainnet),
        script: ScriptType.bip84,
        signer: WalletSigner.local,
        label: null,
        isDefault: true,
        masterFingerprint: null,
      ),
      balanceSat: 1248000,
    ),
    (
      entry: (
        key: WalletKey(id: 'atlas-lbtc', network: LiquidNetwork.mainnet),
        script: ScriptType.bip84,
        signer: WalletSigner.local,
        label: null,
        isDefault: true,
        masterFingerprint: null,
      ),
      balanceSat: 375000,
    ),
    (
      entry: (
        key: WalletKey(id: 'atlas-cold', network: BitcoinNetwork.mainnet),
        script: ScriptType.bip84,
        signer: WalletSigner.none,
        label: 'Cold storage',
        isDefault: false,
        masterFingerprint: null,
      ),
      balanceSat: 42000,
    ),
  ];

  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  OverviewHomeSnapshot get snapshot =>
      (status: OverviewCatalogueStatus.ready, wallets: _wallets);

  Future<void> close() => _changes.close();
}

/// No foreground pass is running and nothing is requested.
final class _IdleSync implements HomeSyncPass {
  @override
  bool get isSyncPassActive => false;

  @override
  Stream<bool> get activity => const Stream<bool>.empty();

  @override
  Future<HomeSyncOutcome> sync({required SyncTrigger trigger}) async =>
      HomeSyncOutcome.completed;
}

/// Amounts are always shown, in sats, priced in CAD.
final class _SatsDisplay implements AmountDisplayPreferencesReader {
  const _SatsDisplay();

  @override
  Stream<Result<AmountDisplayPreferences, PreferencesFailure>>
  watchDisplayPreferences() => Stream.value(
    const Ok<AmountDisplayPreferences, PreferencesFailure>((
      bitcoinUnit: BitcoinUnit.sats,
      hideAmounts: false,
      currencyCode: 'CAD',
    )),
  );
}

/// No swap is in progress; the server is reachable.
final class _NoOngoingSwaps implements OngoingSwaps {
  const _NoOngoingSwaps();

  @override
  Future<Result<List<Swap>, OngoingSwapsFailure>> read() async =>
      const Ok<List<Swap>, OngoingSwapsFailure>(<Swap>[]);
}

final class _ReachableSwapServer implements SwapHomeServerCheck {
  const _ReachableSwapServer();

  @override
  Future<bool> reachable() async => true;
}

/// The Silent feature is disabled, so Home never offers its card.
///
/// Only the observation read path answers: every wallet action is unreachable
/// in the atlas and fails loudly instead of pretending to work.
final class _NoSilentWallet implements Silent {
  static final _unreachable = UnsupportedError(
    'The atlas home frame has no Silent wallet',
  );

  @override
  bool get isScanning => false;

  @override
  Future<Result<bool, SilentFailure>> isFeatureEnabled() async =>
      const Ok(false);

  @override
  Future<Result<bool, SilentFailure>> isSetUp() async => const Ok(false);

  @override
  Stream<Result<SilentUpdate, SilentFailure>> watchUpdates() =>
      const Stream<Result<SilentUpdate, SilentFailure>>.empty();

  @override
  Future<Result<SilentWallet?, SilentFailure>> refresh() async =>
      const Ok(null);

  @override
  Future<Result<void, SilentFailure>> revoke() async => throw _unreachable;

  @override
  Future<Result<void, SilentFailure>> syncWallet() async => throw _unreachable;

  @override
  Future<Result<BitcoinNetwork?, SilentFailure>> network() async =>
      throw _unreachable;

  @override
  Future<Result<SilentServerStatus, SilentFailure>> checkServerStatus(
    BitcoinNetwork network,
  ) async => throw _unreachable;

  @override
  Future<Result<Sats, SilentFailure>> validateAmount(Sats amountSat) async =>
      throw _unreachable;

  @override
  Future<Result<SilentRecipient, SilentFailure>> validateRecipient({
    required String input,
    required Sats amountSat,
    required bool isMax,
  }) async => throw _unreachable;

  @override
  Future<Result<SilentTxDraft, SilentFailure>> preparePayment({
    required List<SilentRecipient> recipients,
    required BigInt feerateSatVb,
  }) async => throw _unreachable;

  @override
  Future<Result<String, SilentFailure>> sendPayment({
    required SilentTxDraft draft,
  }) async => throw _unreachable;
}
