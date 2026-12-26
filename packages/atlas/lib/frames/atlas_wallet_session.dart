import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/frames/wallet_demo_history.dart';
import 'package:swap_pages/swap_pages.dart' show SwapServerTestOutcome;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// Mutable demo data belongs to a phone's router, not to any individual route.
class AtlasWalletSession extends ChangeNotifier {
  final clock = DateTime.now();
  late final transactions = demoTransactions(clock);
  BitcoinUnit _unit = .sats;
  bool _hideAmounts = false;
  String _currency = 'USD';
  bool _silentAutoScan = true;
  bool _silentHasScanned = true;
  bool _electrumFees = false;
  final Map<String, String> _autoswapTyped = {};
  bool _swapAutoSwap = true;
  bool _swapFallback = false;
  int _swapRouteOverride = 0;
  bool _swapZeroConfLiquid = true;
  bool _swapZeroConfBitcoin = false;
  String _swapRescueWallet = 'liquid';
  bool _swapRbf = true;
  bool _swapCoinSelected = false;
  bool _swapDraftCoinSelected = false;
  String _swapTypedAmount = '';
  String _swapTypedAddress = '';
  SwapServerTestOutcome? _swapServerOutcome;
  bool _swapServerTesting = false;
  bool _swapServerEdited = false;
  final _frozen = <String, Set<String>>{
    demoBitcoinWalletId: {'sample-reserve'},
  };

  BitcoinUnit get unit => _unit;
  bool get hideAmounts => _hideAmounts;
  String get currency => _currency;
  bool get silentAutoScan => _silentAutoScan;
  bool get silentHasScanned => _silentHasScanned;
  bool get electrumFees => _electrumFees;

  /// The text last typed in each autoswap field, by field name.
  Map<String, String> get autoswapTyped => Map.unmodifiable(_autoswapTyped);
  bool get swapAutoSwap => _swapAutoSwap;
  bool get swapFallback => _swapFallback;
  int get swapRouteOverride => _swapRouteOverride;
  bool get swapZeroConfLiquid => _swapZeroConfLiquid;
  bool get swapZeroConfBitcoin => _swapZeroConfBitcoin;
  String get swapRescueWallet => _swapRescueWallet;
  bool get swapRbf => _swapRbf;
  bool get swapDraftCoinSelected => _swapDraftCoinSelected;
  SwapServerTestOutcome? get swapServerOutcome => _swapServerOutcome;
  bool get swapServerTesting => _swapServerTesting;

  /// The editor's fields changed after a test, so the test no longer applies.
  bool get swapServerEdited => _swapServerEdited;
  String get feeSourceLabel => _electrumFees ? 'Electrum' : 'Mempool';

  /// Keeps the text typed in an autoswap field that no registered entry matches.
  void typeAutoswap(String field, String text) {
    if (_autoswapTyped[field] == text) return;
    _autoswapTyped[field] = text;
    notifyListeners();
  }

  set swapAutoSwap(bool value) {
    if (_swapAutoSwap == value) return;
    _swapAutoSwap = value;
    notifyListeners();
  }

  set swapFallback(bool value) {
    if (_swapFallback == value) return;
    _swapFallback = value;
    notifyListeners();
  }

  set swapRouteOverride(int value) {
    if (_swapRouteOverride == value) return;
    _swapRouteOverride = value;
    notifyListeners();
  }

  set swapZeroConfLiquid(bool value) {
    if (_swapZeroConfLiquid == value) return;
    _swapZeroConfLiquid = value;
    notifyListeners();
  }

  set swapZeroConfBitcoin(bool value) {
    if (_swapZeroConfBitcoin == value) return;
    _swapZeroConfBitcoin = value;
    notifyListeners();
  }

  Future<void> testSwapServer() async {
    _swapServerTesting = true;
    _swapServerOutcome = null;
    notifyListeners();
    await simulateAtlasRefresh();
    _swapServerTesting = false;
    _swapServerOutcome = SwapServerTestOutcome.answered;
    notifyListeners();
  }

  void editSwapServer() {
    if (_swapServerEdited) return;
    _swapServerEdited = true;
    notifyListeners();
  }

  /// Back to the default server: the editor has no edit left to test.
  void resetSwapServer() {
    if (!_swapServerEdited && _swapServerOutcome == null) return;
    _swapServerEdited = false;
    _swapServerOutcome = null;
    notifyListeners();
  }

  /// The amount typed in the swap form when no registered amount matches it.
  String get swapTypedAmount => _swapTypedAmount;

  set swapTypedAmount(String value) {
    if (_swapTypedAmount == value) return;
    _swapTypedAmount = value;
    notifyListeners();
  }

  String get swapTypedAddress => _swapTypedAddress;

  set swapTypedAddress(String value) {
    if (_swapTypedAddress == value) return;
    _swapTypedAddress = value;
    notifyListeners();
  }

  set swapRbf(bool value) {
    if (_swapRbf == value) return;
    _swapRbf = value;
    notifyListeners();
  }

  void openSwapCoinSelection() => _swapDraftCoinSelected = _swapCoinSelected;

  void toggleSwapCoin() {
    _swapDraftCoinSelected = !_swapDraftCoinSelected;
    notifyListeners();
  }

  void confirmSwapCoinSelection() => _swapCoinSelected = _swapDraftCoinSelected;

  set swapRescueWallet(String value) {
    if (_swapRescueWallet == value) return;
    _swapRescueWallet = value;
    notifyListeners();
  }

  set swapServerOutcome(SwapServerTestOutcome? value) {
    if (_swapServerOutcome == value) return;
    _swapServerOutcome = value;
    notifyListeners();
  }

  set electrumFees(bool value) {
    if (_electrumFees == value) return;
    _electrumFees = value;
    notifyListeners();
  }

  set silentAutoScan(bool value) {
    if (_silentAutoScan == value) return;
    _silentAutoScan = value;
    notifyListeners();
  }

  set silentHasScanned(bool value) {
    if (_silentHasScanned == value) return;
    _silentHasScanned = value;
    notifyListeners();
  }

  set unit(BitcoinUnit value) {
    if (_unit == value) return;
    _unit = value;
    notifyListeners();
  }

  set hideAmounts(bool value) {
    if (_hideAmounts == value) return;
    _hideAmounts = value;
    notifyListeners();
  }

  set currency(String value) {
    if (_currency == value) return;
    _currency = value;
    notifyListeners();
  }

  bool isFrozen(String walletId, String coinId) =>
      _frozen[walletId]?.contains(coinId) ?? false;

  void setFrozen(String walletId, Set<String> ids, {required bool frozen}) {
    final coins = _frozen.putIfAbsent(walletId, () => {});
    if (frozen) {
      coins.addAll(ids);
    } else {
      coins.removeAll(ids);
    }
    notifyListeners();
  }
}

class AtlasWalletScope extends InheritedNotifier<AtlasWalletSession> {
  const AtlasWalletScope({
    super.key,
    required AtlasWalletSession session,
    required super.child,
  }) : super(notifier: session);

  static AtlasWalletSession of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AtlasWalletScope>()
          ?.notifier ??
      (throw StateError('The atlas route has no wallet session.'));
}
