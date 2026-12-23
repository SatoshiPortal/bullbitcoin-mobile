import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        LiquidNetwork,
        Network,
        NetworkEnv,
        NetworkPersistenceCode;
import 'package:meta/meta.dart' show visibleForTesting;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:swaps/src/util.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/data/models/swap_master_key_model.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/models/swap_tx_outspend_model.dart';
import 'package:swaps/src/data/swap_status_mapper.dart';
import 'package:swaps/src/data/models/boltz_network.dart';
import 'package:swaps/src/domain/entities/derived_swap_master_key.dart';
import 'package:swaps/src/domain/entities/swap.dart' as swap_entity;
import 'package:swaps/src/domain/entities/swap_server.dart';
import 'package:swaps/src/domain/entities/swap_tx_outspend.dart';
import 'package:swaps/src/log.dart';
import 'package:swaps/src/swap_diagnostic_category.dart';
import 'package:boltz_stream/boltz_stream.dart';
import 'package:dio/dio.dart';
import 'package:rust_bindings/boltz.dart' hide Network;
import 'package:rust_bindings/boltz.dart' as boltz;

typedef BoltzWebSocketFactory = BoltzWebSocket Function(
  String boltzUrl, {
  Map<String, String>? headers,
  void Function()? onDone,
  void Function(Object error)? onError,
});

BoltzWebSocket _createBoltzWebSocket(
  String boltzUrl, {
  Map<String, String>? headers,
  void Function()? onDone,
  void Function(Object error)? onError,
}) => BoltzWebSocket.create(
  boltzUrl,
  headers: headers,
  onDone: onDone,
  onError: onError,
);

BoltzApiException boltzApiException(BoltzError error) => BoltzApiException(
  kind: error.kind,
  message: error.message,
  causeKind: error.causeKind,
  statusCode: error.status,
);

/// A signed claim kept until its broadcast is recorded: it is broadcast as
/// is and never signed again.
typedef PendingClaim = ({
  String txHex,
  String txid,
  int feeSat,
  String address,
});

/// Runs [claim] and records what it leaves behind before the claim is
/// returned or its error rethrown: a signed claim is stored, with the mark
/// that the preimage may have left the device; a cooperative attempt that
/// failed once the preimage went to Boltz stores the mark alone. A failed
/// [record] is logged and never holds back a signed claim.
@visibleForTesting
Future<ClaimTx> claimRecordingSigned({
  required Future<ClaimTx> Function() claim,
  required Future<void> Function(ClaimTx? signed) record,
}) async {
  Future<void> recordLogged(ClaimTx? signed) async {
    try {
      await record(signed);
    } catch (e) {
      swapsLog.severe(
        '[Boltz] could not record the signed claim '
        'op=record_signed_claim '
        'category=${swapDiagnosticCategory(e)}',
      );
    }
  }

  try {
    final signed = await claim();
    await recordLogged(signed);
    return signed;
  } on BoltzError catch (e) {
    if (e.kind == preimageSentKind) await recordLogged(null);
    rethrow;
  }
}

/// [blob] holding [signed], paying [address], as its pending claim, marked
/// as having sent its preimage when [signed] says so.
String blobWithSignedClaim(String blob, ClaimTx signed, String address) {
  final swap = jsonDecode(blob) as Map<String, dynamic>;
  if (signed.preimageSent) swap['preimage_sent'] = true;
  swap['pending_claim'] = {
    'tx_hex': signed.txHex,
    'txid': signed.txid,
    'fee_sat': signed.feeSat.toInt(),
    'address': address,
  };
  return jsonEncode(swap);
}

String blobWithoutPendingClaim(String blob) {
  final swap = jsonDecode(blob) as Map<String, dynamic>
    ..remove('pending_claim');
  return jsonEncode(swap);
}

PendingClaim? pendingClaimIn(String? blob) {
  if (blob == null) return null;
  try {
    return switch (jsonDecode(blob)) {
      {
        'pending_claim': {
          'tx_hex': final String txHex,
          'txid': final String txid,
          'fee_sat': final int feeSat,
          'address': final String address,
        },
      } =>
        (txHex: txHex, txid: txid, feeSat: feeSat, address: address),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// [blob] with the mark that the preimage may have left the device: the
/// binding then never claims the swap cooperatively again, and still claims
/// it past the lockup timeout.
String blobWithPreimageSent(String blob) {
  final swap = jsonDecode(blob) as Map<String, dynamic>;
  swap['preimage_sent'] = true;
  return jsonEncode(swap);
}

bool preimageSentIn(String? blob) {
  if (blob == null) return false;
  try {
    return switch (jsonDecode(blob)) {
      {'preimage_sent': true} => true,
      _ => false,
    };
  } on FormatException {
    return false;
  }
}

/// [blob] with its Boltz address replaced by [current] when both name the
/// same server, credentials aside. A swap keeps the address it was created
/// with, so without this it would go on using credentials that have since
/// been changed, or none at all.
@visibleForTesting
String swapBlobOnServer(String blob, {required String current}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(blob);
  } on FormatException {
    return blob;
  }
  if (decoded is! Map<String, dynamic>) return blob;
  final stored = decoded['boltz_url'];
  if (stored is! String || stored == current) return blob;
  if (!_isSameServer(stored, current)) return blob;
  return jsonEncode({...decoded, 'boltz_url': current});
}

bool _isSameServer(String a, String b) {
  Uri? parse(String url) =>
      Uri.tryParse(url.contains('://') ? url : 'https://$url');
  final first = parse(a);
  final second = parse(b);
  return first != null &&
      second != null &&
      first.scheme == second.scheme &&
      first.host == second.host &&
      first.port == second.port &&
      first.path == second.path;
}

/// Boltz partner referral id — fixed product identity, not a backend choice.
const boltzReferralId = 'BULL';

class BoltzDatasource {
  /// Installed by the owning repository, checked after native-store reads.
  void Function()? effectAdmission;

  final String _baseUrl;
  final SwapServerCredentials? _credentials;
  final NetworkEnv environment;
  final String? _webSocketUrl;
  final String? _bitcoinExplorerUrl;
  final String? _liquidExplorerUrl;
  final BoltzWebSocketFactory webSocketFactory;
  late String _httpsUrl;
  late final String _plainUrl;
  late final Dio _http;

  BoltzWebSocket? _boltzWebSocket;
  final SwapStorage _boltzStore;

  /// Default-wallet fingerprint the swap master key is keyed under, bound by
  /// [swapMasterKeyReady] / [storeSwapMasterKey] when wallets become ready.
  /// Public (non-secret) id only; the key material itself lives in secure
  /// storage and is read on demand.
  String? _swapMasterKeyWalletFingerprint;
  int _swapMasterKeyGeneration = 0;
  final SwapStatusMapper _mapper = const SwapStatusMapper();
  final Set<String> _subscribedSwapIds = {};

  final Map<String, Future<void>> _eventChains = {};
  final List<String> _reconcileQueue = [];
  Future<void>? _reconcileWork;

  int _reconnectAttempt = 0;
  Timer? _reconnectTimer;
  bool _disposed = false;

  final StreamController<SwapModel> _swapUpdatesController =
      StreamController<SwapModel>.broadcast();

  static const _feesTtl = Duration(minutes: 5);
  ReverseFeesAndLimits? _reverseFeesAndLimits;
  SubmarineFeesAndLimits? _submarineFeesAndLimits;
  ChainFeesAndLimits? _chainFeesAndLimits;
  DateTime? _reverseFeesFetchedAt;
  DateTime? _submarineFeesFetchedAt;
  DateTime? _chainFeesFetchedAt;

  BoltzDatasource({
    required String url,
    this._credentials,
    required this.environment,
    String? webSocketUrl,
    this._bitcoinExplorerUrl,
    this._liquidExplorerUrl,
    required this._boltzStore,
    this.webSocketFactory = _createBoltzWebSocket,
  }) : _baseUrl = url,
       _webSocketUrl = webSocketUrl {
    BoltzNetwork.fromEnvironment(environment);
    if (environment == NetworkEnv.regtest && webSocketUrl == null) {
      throw ArgumentError('Regtest requires an explicit Boltz websocket');
    }
    // A bare host gets https (the production default cannot be downgraded);
    // an explicit https:// is kept as is; an explicit http:// is a deliberate
    // dev/staging opt-in (SSH tunnel to a local backend) and the websocket
    // follows it as ws://.
    final plainUrl =
        _baseUrl.startsWith('http://') || _baseUrl.startsWith('https://')
        ? _baseUrl
        : 'https://$_baseUrl';
    _plainUrl = plainUrl;
    _httpsUrl = _withUserInfo(plainUrl);
    _http = Dio(
      BaseOptions(
        baseUrl: plainUrl,
        headers: _authorizationHeaders,
        connectTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
  }

  Map<String, String>? get _authorizationHeaders {
    final credentials = _credentials;
    return credentials == null
        ? null
        : {'authorization': credentials.authorization};
  }

  /// The chain-qualified network of one side of [environment]. Swap blobs are
  /// stored under this identity, never the environment alone.
  Network _swapNetwork({required bool isLiquid}) => isLiquid
      ? LiquidNetwork.fromName(environment.name)
      : BitcoinNetwork.fromName(environment.name);

  /// Both chains of this environment, named explicitly wherever an id alone
  /// is all the caller has.
  Set<Network> get _networks => {
    _swapNetwork(isLiquid: false),
    _swapNetwork(isLiquid: true),
  };

  /// Resolves the row first, including ambiguity, then reads key material only
  /// from its network. A keychain failure can never fall through to the other
  /// chain and a duplicate provider id cannot select an arbitrary blob.
  Future<ChainSwap> _requireChainSwap(String swapId) async =>
      (await _requireStoredChainSwap(swapId)).$2;

  Future<(Network, ChainSwap)> _requireStoredChainSwap(String swapId) async {
    final model = await _boltzStore.fetchUnique(_networks, swapId);
    if (model == null) {
      throw SwapsException('chain swap $swapId is not stored');
    }
    final network = model.networkObject;
    return (network, await fetchChainSwap(network, swapId));
  }

  Future<ClaimTx> _recordingSigned(
    Network network,
    String swapId,
    String claimAddress,
    Future<ClaimTx> Function() claim,
  ) => claimRecordingSigned(
    claim: claim,
    record: (signed) => _recordSigned(network, swapId, claimAddress, signed),
  );

  Future<void> _recordSigned(
    Network network,
    String swapId,
    String claimAddress,
    ClaimTx? signed,
  ) => _boltzStore.mutate(network, swapId, () async {
    final blob = await _boltzStore.storedSwapBlob(network, swapId);
    if (blob == null) return;
    final recorded = signed == null
        ? blobWithPreimageSent(blob)
        : blobWithSignedClaim(blob, signed, claimAddress);
    if (recorded == blob) return;
    await _boltzStore.storeSwapBlob(network, swapId, recorded);
  });

  /// The signed claim stored for [swapId] and not yet recorded as broadcast.
  Future<PendingClaim?> pendingClaim(String swapId) async {
    final model = await _boltzStore.fetchUnique(_networks, swapId);
    if (model == null) return null;
    return pendingClaimIn(
      await _boltzStore.storedSwapBlob(model.networkObject, swapId),
    );
  }

  /// Drops the stored signed claim of [swapId] once its txid is recorded.
  Future<void> clearPendingClaim(String swapId) async {
    final model = await _boltzStore.fetchUnique(_networks, swapId);
    if (model == null) return;
    final network = model.networkObject;
    await _boltzStore.mutate(network, swapId, () async {
      final blob = await _boltzStore.storedSwapBlob(network, swapId);
      if (blob == null || pendingClaimIn(blob) == null) return;
      await _boltzStore.storeSwapBlob(
        network,
        swapId,
        blobWithoutPendingClaim(blob),
      );
    });
  }

  /// A stored blob as this datasource reads it: pointed at the server it talks
  /// to now. The rule lives on the instance, so an engine that is built and
  /// then abandoned can never retarget another engine's reads.
  String _blobOnLoad(String blob) => swapBlobOnServer(blob, current: _httpsUrl);

  /// The stored blob for [network] resolved to this datasource's server, for
  /// callers that read the raw record rather than a native swap object.
  Future<String> readStoredSwapBlob(Network network, String swapId) =>
      _boltzStore.readSwapBlob(network, swapId, onLoad: _blobOnLoad);

  /// The stored Bitcoin Lightning swap, read under this engine's server.
  Future<BtcLnSwap> fetchBtcLnSwap(String swapId) => _boltzStore.fetchBtcLnSwap(
    _swapNetwork(isLiquid: false),
    swapId,
    onLoad: _blobOnLoad,
  );

  /// The stored Liquid Lightning swap, read under this engine's server.
  Future<LbtcLnSwap> fetchLbtcLnSwap(String swapId) =>
      _boltzStore.fetchLbtcLnSwap(
        _swapNetwork(isLiquid: true),
        swapId,
        onLoad: _blobOnLoad,
      );

  /// The stored chain swap on [network], read under this engine's server.
  /// Refuses a network of another environment instead of reading its key.
  Future<ChainSwap> fetchChainSwap(Network network, String swapId) {
    _requireEnvironment(network.env);
    return _boltzStore.fetchChainSwap(network, swapId, onLoad: _blobOnLoad);
  }

  /// The native client takes credentials only inside the address. The
  /// clients of this file send them as a header, so no error or log line
  /// that quotes their address can carry them.
  String _withUserInfo(String url) {
    final credentials = _credentials;
    if (credentials == null) return url;
    final scheme = url.substring(0, url.indexOf('://') + 3);
    return '$scheme${credentials.userInfo}@${url.substring(scheme.length)}';
  }

  /// The API origin every HTTP call and native swap is built on, without
  /// the credentials the native client is given with it.
  @visibleForTesting
  String get apiBaseUrl => _plainUrl;

  String get _wsBaseUrl =>
      _webSocketUrl ??
      (_baseUrl.startsWith('http://')
          ? 'ws://${_baseUrl.substring('http://'.length)}'
          : _baseUrl);

  void _requireEnvironment(NetworkEnv requested) {
    if (requested != environment) {
      throw SwapsException('Swap operation network does not match its engine');
    }
  }

  Future<void> updateFees({required swap_entity.SwapType swapType}) async {
    final allFees = Fees(boltzUrl: _httpsUrl);
    try {
      switch (swapType) {
        case swap_entity.SwapType.lightningToBitcoin:
        case swap_entity.SwapType.lightningToLiquid:
          _reverseFeesAndLimits = await allFees.reverse();
          _reverseFeesFetchedAt = DateTime.now();
        case swap_entity.SwapType.bitcoinToLightning:
        case swap_entity.SwapType.liquidToLightning:
          _submarineFeesAndLimits = await allFees.submarine();
          _submarineFeesFetchedAt = DateTime.now();
        case swap_entity.SwapType.bitcoinToLiquid:
        case swap_entity.SwapType.liquidToBitcoin:
          _chainFeesAndLimits = await allFees.chain();
          _chainFeesFetchedAt = DateTime.now();
      }
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  bool _isStale(DateTime? fetchedAt) =>
      fetchedAt == null || DateTime.now().difference(fetchedAt) > _feesTtl;

  SwapStorage get storage => _boltzStore;

  Stream<SwapModel> get swapUpdatesStream => _swapUpdatesController.stream;

  Future<swap_entity.SwapFees> getSwapFees(swap_entity.SwapType type) async {
    if (type.isReverse &&
        (_reverseFeesAndLimits == null || _isStale(_reverseFeesFetchedAt))) {
      await updateFees(swapType: type);
    }
    if (type.isSubmarine &&
        (_submarineFeesAndLimits == null ||
            _isStale(_submarineFeesFetchedAt))) {
      await updateFees(swapType: type);
    }
    if (type.isChain &&
        (_chainFeesAndLimits == null || _isStale(_chainFeesFetchedAt))) {
      await updateFees(swapType: type);
    }
    switch (type) {
      case swap_entity.SwapType.lightningToBitcoin:
        final fees = _reverseFeesAndLimits!;
        return swap_entity.SwapFees(
          boltzPercent: fees.btcFees.percentage as double?,
          lockupFee: fees.btcFees.minerFees.lockup.toInt() as int?,
          claimFee: fees.btcFees.minerFees.claim.toInt() as int?,
        );
      case swap_entity.SwapType.lightningToLiquid:
        final fees = _reverseFeesAndLimits!;
        return swap_entity.SwapFees(
          boltzPercent: fees.lbtcFees.percentage as double?,
          lockupFee: fees.lbtcFees.minerFees.lockup.toInt() as int?,
          claimFee: fees.lbtcFees.minerFees.claim.toInt() as int?,
        );
      case swap_entity.SwapType.bitcoinToLightning:
        final fees = _submarineFeesAndLimits!;
        return swap_entity.SwapFees(
          boltzPercent: fees.btcFees.percentage as double?,
          lockupFee: fees.btcFees.minerFees.toInt() as int?,
          claimFee: fees.btcFees.minerFees.toInt() as int?,
        );
      case swap_entity.SwapType.liquidToLightning:
        final fees = _submarineFeesAndLimits!;
        return swap_entity.SwapFees(
          boltzPercent: fees.lbtcFees.percentage as double?,
          lockupFee: fees.lbtcFees.minerFees.toInt() as int?,
          claimFee: fees.lbtcFees.minerFees.toInt() as int?,
        );
      case swap_entity.SwapType.bitcoinToLiquid:
        final fees = _chainFeesAndLimits!;
        return swap_entity.SwapFees(
          boltzPercent: fees.btcToLbtcFees.percentage as double?,
          lockupFee: fees.btcToLbtcFees.userLockup.toInt() as int?,
          claimFee: ((fees.btcToLbtcFees.userClaim.toInt() as int?) ?? 0) + 3,
          serverNetworkFees: fees.btcToLbtcFees.server.toInt() as int?,
        );
      case swap_entity.SwapType.liquidToBitcoin:
        final fees = _chainFeesAndLimits!;
        return swap_entity.SwapFees(
          boltzPercent: fees.lbtcToBtcFees.percentage as double?,
          lockupFee: fees.lbtcToBtcFees.userLockup.toInt() as int?,
          claimFee: fees.lbtcToBtcFees.userClaim.toInt() as int?,
          serverNetworkFees: fees.lbtcToBtcFees.server.toInt() as int?,
        );
    }
  }

  // SWAP MASTER KEY
  //
  // Derived (BIP85) once at app startup from the default wallet's seed and
  // persisted in secure storage keyed by that wallet's fingerprint — never by
  // network alone. Keying by fingerprint is what makes restore correct and
  // stops a different default wallet (or a stale key the iOS keychain kept
  // after the app was deleted) from ever being read for the current wallet.
  // [storeSwapMasterKey] is the only place that writes; every swap operation
  // READS via [getSwapMasterKey].

  /// Binds the swap master key to [walletFingerprint] for subsequent reads and
  /// reports whether it already exists in storage. Cheap: no seed read, no
  /// derivation — the caller has the secrets layer derive the key and calls
  /// [storeSwapMasterKey] only on a miss. The fingerprint binding is set ONLY
  /// when the key is confirmed present, so a read can never resolve to a
  /// fingerprint whose key was never stored.
  Future<bool> swapMasterKeyReady({
    required String walletFingerprint,
    required NetworkEnv environment,
  }) async {
    final generation = ++_swapMasterKeyGeneration;
    _swapMasterKeyWalletFingerprint = null;
    _requireEnvironment(environment);
    final network = BoltzNetwork.fromEnvironment(environment);
    final exists = await _boltzStore.swapMasterKeyExists(
      network,
      walletFingerprint: walletFingerprint,
    );
    if (exists) {
      final stored = await _boltzStore.fetchSwapMasterKey(
        network,
        walletFingerprint: walletFingerprint,
      );
      stored.requireEnvironment(environment);
    }
    if (generation != _swapMasterKeyGeneration) return false;
    if (exists) _swapMasterKeyWalletFingerprint = walletFingerprint;
    return exists;
  }

  Future<void> storeSwapMasterKey({
    required DerivedSwapMasterKey key,
    required NetworkEnv environment,
  }) async {
    _requireEnvironment(environment);
    if (key.environment != environment) {
      throw SwapsException(
        'swap master key network does not match the engine network',
      );
    }
    await _boltzStore.storeSwapMasterKey(
      SwapMasterKeyModel.fromDerived(key),
      walletFingerprint: key.walletFingerprint,
    );
    final stored = await _boltzStore.fetchSwapMasterKey(
      BoltzNetwork.fromEnvironment(environment),
      walletFingerprint: key.walletFingerprint,
    );
    stored.requireEnvironment(environment);
    // Bind only after a successful store, so a failed store leaves the key
    // "not initialized" rather than bound to an absent blob.
    _swapMasterKeyWalletFingerprint = key.walletFingerprint;
  }

  Future<SwapMasterKeyModel> getSwapMasterKey({
    required NetworkEnv environment,
  }) async {
    final walletFingerprint = _swapMasterKeyWalletFingerprint;
    if (walletFingerprint == null) {
      throw StateError(
        'Swap master key not initialized — it must be derived at app startup '
        'before any swap operation',
      );
    }
    _requireEnvironment(environment);
    final network = BoltzNetwork.fromEnvironment(environment);
    final stored = await _boltzStore.fetchSwapMasterKey(
      network,
      walletFingerprint: walletFingerprint,
    );
    return stored.requireEnvironment(environment);
  }

  /// Reads the swap master key for [walletFingerprint] WITHOUT requiring the
  /// startup binding — used by the seed viewer to display/delete it. Returns
  /// null when no key is stored for that wallet+network.
  Future<SwapMasterKeyModel?> getSwapMasterKeyForWallet({
    required String walletFingerprint,
    required NetworkEnv environment,
  }) async {
    _requireEnvironment(environment);
    final network = BoltzNetwork.fromEnvironment(environment);
    final exists = await _boltzStore.swapMasterKeyExists(
      network,
      walletFingerprint: walletFingerprint,
    );
    if (!exists) return null;
    final stored = await _boltzStore.fetchSwapMasterKey(
      network,
      walletFingerprint: walletFingerprint,
    );
    return stored.requireEnvironment(environment);
  }

  Future<bool> deleteConfirmedSwapMasterKey({
    required String walletFingerprint,
    required String keyFingerprint,
    required NetworkEnv environment,
  }) async {
    _requireEnvironment(environment);
    final deleted = await _boltzStore.deleteSwapMasterKeyIfMatches(
      BoltzNetwork.fromEnvironment(environment),
      walletFingerprint: walletFingerprint,
      keyFingerprint: keyFingerprint,
    );
    if (deleted && _swapMasterKeyWalletFingerprint == walletFingerprint) {
      _swapMasterKeyWalletFingerprint = null;
    }
    return deleted;
  }

  // RESTORE — thin wrappers over the new boltz restore API; driven by usecases
  // in a later pass.

  // One restore call returning id/kind/status/amount per swap — for listing.
  Future<List<RestoredSwapSummary>> restoreSwapSummaries({
    required SwapMasterKeyModel swapMasterKey,
  }) => boltz.restoreSwapSummaries(
    swapMasterKey: swapMasterKey.requireEnvironment(environment).toBoltz(),
    boltzUrl: _httpsUrl,
  );

  Future<RestoredBtcLnSwaps> restoreBtcLnSwaps({
    required SwapMasterKeyModel swapMasterKey,
    required String electrumUrl,
  }) => boltz.restoreLnBtcSwaps(
    swapMasterKey: swapMasterKey.requireEnvironment(environment).toBoltz(),
    electrumUrl: electrumUrl,
    boltzUrl: _httpsUrl,
  );

  Future<RestoredLbtcLnSwaps> restoreLbtcLnSwaps({
    required SwapMasterKeyModel swapMasterKey,
    required String electrumUrl,
  }) => boltz.restoreLnLbtcSwaps(
    swapMasterKey: swapMasterKey.requireEnvironment(environment).toBoltz(),
    electrumUrl: electrumUrl,
    boltzUrl: _httpsUrl,
  );

  Future<RestoredChainSwaps> restoreChainSwaps({
    required SwapMasterKeyModel swapMasterKey,
    required String btcElectrumUrl,
    required String lbtcElectrumUrl,
  }) => boltz.restoreChainSwaps(
    swapMasterKey: swapMasterKey.requireEnvironment(environment).toBoltz(),
    btcElectrumUrl: btcElectrumUrl,
    lbtcElectrumUrl: lbtcElectrumUrl,
    boltzUrl: _httpsUrl,
  );

  /// The first swap-key index after every one Boltz has a swap for with this
  /// wallet's swap key, or 0 when it has none.
  Future<int> nextSwapIndex({required SwapMasterKeyModel swapMasterKey}) async {
    try {
      final next = await boltz.nextSwapIndex(
        swapMasterKey: swapMasterKey.requireEnvironment(environment).toBoltz(),
        boltzUrl: _httpsUrl,
      );
      return next.toInt();
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  /// Sats in Boltz's lockup of a restored reverse or chain swap, read through
  /// the user's own Electrum servers on the swap Boltz's restore entry
  /// rebuilds. Null while the lockup is not visible or not confirmed yet,
  /// and once it is spent.
  Future<int?> restoredServerLockupAmount({
    required SwapMasterKeyModel swapMasterKey,
    required String swapId,
    required ElectrumConnection btcElectrum,
    required ElectrumConnection lbtcElectrum,
  }) async {
    try {
      final amount = await boltz.restoredServerLockupAmount(
        swapMasterKey: swapMasterKey.requireEnvironment(environment).toBoltz(),
        boltzUrl: _httpsUrl,
        swapId: swapId,
        btcElectrumUrl: btcElectrum.url,
        lbtcElectrumUrl: lbtcElectrum.url,
        btcElectrumSettings: _electrumOverride(btcElectrum),
        lbtcElectrumSettings: _electrumOverride(lbtcElectrum),
      );
      return amount?.toInt();
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String?> chainSwapUserLockupTxid(ChainSwap swap) async {
    try {
      return await swap.getUserLockup();
    } catch (_) {
      return null;
    }
  }

  /// Sats in the largest output at the user's own lockup address of a chain
  /// swap, or null while none is visible or when it cannot be read.
  Future<int?> chainOwnLockupAmount(
    ChainSwap swap, {
    required ElectrumConnection btcElectrum,
    required ElectrumConnection lbtcElectrum,
  }) async {
    try {
      final own = await swap.userLockupAmount(
        btcElectrumSettings: _electrumOverride(btcElectrum),
        lbtcElectrumSettings: _electrumOverride(lbtcElectrum),
      );
      return own?.toInt();
    } on BoltzError {
      return null;
    }
  }

  // REVERSE SWAPS
  Future<SwapModel> createBtcReverseSwap({
    required String walletId,
    required int index,
    required int outAmount,
    required NetworkEnv environment,
    required ElectrumConnection electrum,
    required String magicRouteHintAddress,
    String? description,
  }) async {
    final attempt = SwapCreationAttempt();
    try {
      if (_reverseFeesAndLimits == null || _isStale(_reverseFeesFetchedAt)) {
        await updateFees(swapType: swap_entity.SwapType.lightningToBitcoin);
      }
      final swapMasterKey = (await getSwapMasterKey(environment: environment))
          .toBoltz();
      final btcLnSwap = await attempt.send(
        () => BtcLnSwap.newReverse(
          swapMasterKey: swapMasterKey,
          index: BigInt.from(index),
          outAmount: BigInt.from(outAmount),
          network: BoltzNetwork.fromEnvironment(environment)
              .nativeChain(isLiquid: false),
          electrumUrl: electrum.url,
          electrumSettings: _electrumOverride(electrum),
          boltzUrl: _httpsUrl,
          outAddress: magicRouteHintAddress,
          description: description,
          referralId: boltzReferralId,
        ),
      );
      await _refuseStoredId(btcLnSwap.id);
      await _requireReverseQuote(
        invoice: btcLnSwap.invoice,
        onchainAmount: btcLnSwap.expectedOnchainAmount?.toInt(),
        outAmount: outAmount,
        type: swap_entity.SwapType.lightningToBitcoin,
        fees: () => _reverseFeesAndLimits?.btcFees,
      );
      final reverseFees = _reverseFeesAndLimits!;
      await _boltzStore.storeBtcLnSwap(
        _swapNetwork(isLiquid: false),
        btcLnSwap,
      );
      final swapModel = SwapModel.lnReceive(
        id: btcLnSwap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swap_entity.SwapType.lightningToBitcoin.name,
        network: _swapNetwork(isLiquid: false).persistenceCode,
        keyIndex: index,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        receiveWalletId: walletId,
        invoice: btcLnSwap.invoice,
        expectedOnchainAmount: btcLnSwap.expectedOnchainAmount?.toInt(),
        boltzFees:
            (reverseFees.btcFees.percentage * outAmount / 100).ceil() as int?,
        lockupFees: reverseFees.btcFees.minerFees.lockup.toInt() as int?,
        claimFees: reverseFees.btcFees.minerFees.claim.toInt() as int?,
        receiveAddress: magicRouteHintAddress,
      );
      await _boltzStore.store(swapModel);
      subscribeToSwaps([swapModel.id]);
      return swapModel;
    } catch (e, stackTrace) {
      if (e is Error) rethrow;
      Error.throwWithStackTrace(
        attempt.classify(e is BoltzError ? boltzApiException(e) : e),
        stackTrace,
      );
    }
  }

  Future<ClaimTx> claimBtcReverseSwap({
    required String swapId,
    required String claimAddress,
    required TxFee fee,
    required bool tryCooperate,
    ElectrumConnection? electrum,
  }) async {
    try {
      final btcLnSwap = await fetchBtcLnSwap(swapId);
      effectAdmission?.call();
      return await _recordingSigned(
        _swapNetwork(isLiquid: false),
        swapId,
        claimAddress,
        () => btcLnSwap.claim(
          outAddress: claimAddress,
          minerFee: fee,
          tryCooperate: tryCooperate,
          electrumSettings: _electrumOverride(electrum),
        ),
      );
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<SwapModel> createLBtcReverseSwap({
    required String walletId,
    required int index,
    required int outAmount,
    required NetworkEnv environment,
    required ElectrumConnection electrum,
    required String magicRouteHintAddress,
    String? description,
  }) async {
    final attempt = SwapCreationAttempt();
    try {
      if (_reverseFeesAndLimits == null || _isStale(_reverseFeesFetchedAt)) {
        await updateFees(swapType: swap_entity.SwapType.lightningToLiquid);
      }
      final swapMasterKey = (await getSwapMasterKey(environment: environment))
          .toBoltz();
      final lbtcLnSwap = await attempt.send(
        () => LbtcLnSwap.newReverse(
          swapMasterKey: swapMasterKey,
          index: BigInt.from(index),
          outAmount: BigInt.from(outAmount),
          network: BoltzNetwork.fromEnvironment(environment)
              .nativeChain(isLiquid: true),
          electrumUrl: electrum.url,
          electrumSettings: _electrumOverride(electrum),
          boltzUrl: _httpsUrl,
          outAddress: magicRouteHintAddress,
          description: description,
          referralId: boltzReferralId,
        ),
      );

      await _refuseStoredId(lbtcLnSwap.id);
      await _requireReverseQuote(
        invoice: lbtcLnSwap.invoice,
        onchainAmount: lbtcLnSwap.expectedOnchainAmount?.toInt(),
        outAmount: outAmount,
        type: swap_entity.SwapType.lightningToLiquid,
        fees: () => _reverseFeesAndLimits?.lbtcFees,
      );
      final reverseFees = _reverseFeesAndLimits!;
      await _boltzStore.storeLbtcLnSwap(
        _swapNetwork(isLiquid: true),
        lbtcLnSwap,
      );

      final swapModel = SwapModel.lnReceive(
        id: lbtcLnSwap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swap_entity.SwapType.lightningToLiquid.name,
        network: _swapNetwork(isLiquid: true).persistenceCode,
        keyIndex: index,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        receiveWalletId: walletId,
        invoice: lbtcLnSwap.invoice,
        expectedOnchainAmount: lbtcLnSwap.expectedOnchainAmount?.toInt(),
        boltzFees:
            (reverseFees.lbtcFees.percentage * outAmount / 100).ceil() as int?,
        lockupFees: reverseFees.lbtcFees.minerFees.lockup.toInt() as int?,
        claimFees: reverseFees.lbtcFees.minerFees.claim.toInt() as int?,
        receiveAddress: magicRouteHintAddress,
      );

      await _boltzStore.store(swapModel);
      subscribeToSwaps([swapModel.id]);

      return swapModel;
    } catch (e, stackTrace) {
      if (e is Error) rethrow;
      Error.throwWithStackTrace(
        attempt.classify(e is BoltzError ? boltzApiException(e) : e),
        stackTrace,
      );
    }
  }

  Future<ClaimTx> claimLBtcReverseSwap({
    required String swapId,
    required String claimAddress,
    required TxFee fee,
    required bool tryCooperate,
    ElectrumConnection? electrum,
  }) async {
    try {
      final lbtcLnSwap = await fetchLbtcLnSwap(swapId);
      effectAdmission?.call();
      return await _recordingSigned(
        _swapNetwork(isLiquid: true),
        swapId,
        claimAddress,
        () => lbtcLnSwap.claim(
          outAddress: claimAddress,
          minerFee: fee,
          tryCooperate: tryCooperate,
          electrumSettings: _electrumOverride(electrum),
        ),
      );
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String> broadcastBtcLnSwap({
    required String swapId,
    required String signedTxHex,
    required bool broadcastViaBoltz,
    ElectrumConnection? electrum,
  }) async {
    try {
      final btcLnSwap = await fetchBtcLnSwap(swapId);

      return await (broadcastViaBoltz
          ? btcLnSwap.broadcastBoltz(signedHex: signedTxHex)
          : btcLnSwap.broadcastLocal(
              signedHex: signedTxHex,
              electrumSettings: _electrumOverride(electrum),
            ));
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String> broadcastLbtcLnSwap({
    required String swapId,
    required String signedTxHex,
    required bool broadcastViaBoltz,
    ElectrumConnection? electrum,
  }) async {
    try {
      final lbtcLnSwap = await fetchLbtcLnSwap(swapId);

      return await (broadcastViaBoltz
          ? lbtcLnSwap.broadcastBoltz(signedHex: signedTxHex)
          : lbtcLnSwap.broadcastLocal(
              signedHex: signedTxHex,
              electrumSettings: _electrumOverride(electrum),
            ));
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<SwapModel> createBtcSubmarineSwap({
    required String walletId,
    required int index,
    required String invoice,
    required NetworkEnv environment,
    required ElectrumConnection electrum,
  }) async {
    final attempt = SwapCreationAttempt();
    try {
      if (_submarineFeesAndLimits == null ||
          _isStale(_submarineFeesFetchedAt)) {
        await updateFees(swapType: swap_entity.SwapType.bitcoinToLightning);
      }
      final swapMasterKey = (await getSwapMasterKey(environment: environment))
          .toBoltz();
      final btcLnSwap = await attempt.send(
        () => BtcLnSwap.newSubmarine(
          swapMasterKey: swapMasterKey,
          index: BigInt.from(index),
          invoice: invoice,
          network: BoltzNetwork.fromEnvironment(environment)
              .nativeChain(isLiquid: false),
          electrumUrl: electrum.url,
          electrumSettings: _electrumOverride(electrum),
          boltzUrl: _httpsUrl,
          referralId: boltzReferralId,
        ),
      );

      await _refuseStoredId(btcLnSwap.id);
      await _requireSubmarineQuote(
        invoice: invoice,
        expectedAmount: btcLnSwap.outAmount.toInt(),
        type: swap_entity.SwapType.bitcoinToLightning,
        fees: () => _submarineFeesAndLimits?.btcFees,
      );
      final submarineFees = _submarineFeesAndLimits!;
      await _boltzStore.storeBtcLnSwap(
        _swapNetwork(isLiquid: false),
        btcLnSwap,
      );

      final swapModel = SwapModel.lnSend(
        id: btcLnSwap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swap_entity.SwapType.bitcoinToLightning.name,
        network: _swapNetwork(isLiquid: false).persistenceCode,
        keyIndex: index,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        sendWalletId: walletId,
        invoice: invoice,
        paymentAddress: btcLnSwap.scriptAddress,
        paymentAmount: btcLnSwap.outAmount.toInt(),
        boltzFees:
            (submarineFees.btcFees.percentage *
                        (btcLnSwap.outAmount.toInt()) /
                        100)
                    .ceil()
                as int?,
        lockupFees: submarineFees.btcFees.minerFees.toInt() as int?,
        claimFees: submarineFees.btcFees.minerFees.toInt() as int?,
      );
      await _boltzStore.store(swapModel);
      subscribeToSwaps([swapModel.id]);

      return swapModel;
    } catch (e, stackTrace) {
      if (e is Error) rethrow;
      Error.throwWithStackTrace(
        attempt.classify(e is BoltzError ? boltzApiException(e) : e),
        stackTrace,
      );
    }
  }

  Future<SwapModel> createLbtcSubmarineSwap({
    required String walletId,
    required int index,
    required String invoice,
    required NetworkEnv environment,
    required ElectrumConnection electrum,
  }) async {
    final attempt = SwapCreationAttempt();
    try {
      if (_submarineFeesAndLimits == null ||
          _isStale(_submarineFeesFetchedAt)) {
        await updateFees(swapType: swap_entity.SwapType.liquidToLightning);
      }
      final swapMasterKey = (await getSwapMasterKey(environment: environment))
          .toBoltz();
      final lbtcLnSwap = await attempt.send(
        () => LbtcLnSwap.newSubmarine(
          swapMasterKey: swapMasterKey,
          index: BigInt.from(index),
          invoice: invoice,
          network: BoltzNetwork.fromEnvironment(environment)
              .nativeChain(isLiquid: true),
          electrumUrl: electrum.url,
          electrumSettings: _electrumOverride(electrum),
          boltzUrl: _httpsUrl,
          referralId: boltzReferralId,
        ),
      );

      await _refuseStoredId(lbtcLnSwap.id);
      await _requireSubmarineQuote(
        invoice: invoice,
        expectedAmount: lbtcLnSwap.outAmount.toInt(),
        type: swap_entity.SwapType.liquidToLightning,
        fees: () => _submarineFeesAndLimits?.lbtcFees,
      );
      final submarineFees = _submarineFeesAndLimits!;
      await _boltzStore.storeLbtcLnSwap(
        _swapNetwork(isLiquid: true),
        lbtcLnSwap,
      );

      final swapModel = SwapModel.lnSend(
        id: lbtcLnSwap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swap_entity.SwapType.liquidToLightning.name,
        network: _swapNetwork(isLiquid: true).persistenceCode,
        keyIndex: index,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        sendWalletId: walletId,
        invoice: invoice,
        paymentAddress: lbtcLnSwap.scriptAddress,
        paymentAmount: lbtcLnSwap.outAmount.toInt(),
        boltzFees:
            (submarineFees.lbtcFees.percentage *
                        (lbtcLnSwap.outAmount.toInt()) /
                        100)
                    .ceil()
                as int?,
        lockupFees: submarineFees.lbtcFees.minerFees.toInt() as int?,
        claimFees: submarineFees.lbtcFees.minerFees.toInt() as int?,
      );

      await _boltzStore.store(swapModel);
      subscribeToSwaps([swapModel.id]);

      return swapModel;
    } catch (e, stackTrace) {
      if (e is Error) rethrow;
      Error.throwWithStackTrace(
        attempt.classify(e is BoltzError ? boltzApiException(e) : e),
        stackTrace,
      );
    }
  }

  Future<void> coopSignBtcSubmarineSwap({required String swapId}) async {
    try {
      final btcLnSwap = await fetchBtcLnSwap(swapId);
      effectAdmission?.call();
      return await btcLnSwap.coopCloseSubmarine();
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<void> coopSignLbtcSubmarineSwap({required String swapId}) async {
    try {
      final lbtcLnSwap = await fetchLbtcLnSwap(swapId);
      effectAdmission?.call();
      await lbtcLnSwap.coopCloseSubmarine();
      return;
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String> refundBtcSubmarineSwap({
    required String swapId,
    required String refundAddress,
    required int absoluteFees,
    required bool tryCooperate,
    ElectrumConnection? electrum,
  }) async {
    try {
      final btcLnSwap = await fetchBtcLnSwap(swapId);
      effectAdmission?.call();
      return await btcLnSwap.refund(
        outAddress: refundAddress,
        minerFee: TxFee.absolute(BigInt.from(absoluteFees)),
        tryCooperate: tryCooperate,
        electrumSettings: _electrumOverride(electrum),
      );
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String> refundLbtcSubmarineSwap({
    required String swapId,
    required String refundAddress,
    required int absoluteFees,
    required bool tryCooperate,
    ElectrumConnection? electrum,
  }) async {
    try {
      final lbtcLnSwap = await fetchLbtcLnSwap(swapId);
      effectAdmission?.call();
      return await lbtcLnSwap.refund(
        outAddress: refundAddress,
        minerFee: TxFee.absolute(BigInt.from(absoluteFees)),
        tryCooperate: tryCooperate,
        electrumSettings: _electrumOverride(electrum),
      );
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String?> getBtcLnSwapPreimage({required String swapId}) async {
    try {
      final btcLnSwap = await fetchBtcLnSwap(swapId);
      return await btcLnSwap.getPreimage();
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String?> getLbtcLnSwapPreimage({required String swapId}) async {
    try {
      final lbtcLnSwap = await fetchLbtcLnSwap(swapId);
      return await lbtcLnSwap.getPreimage();
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<SwapModel> createBtcToLbtcChainSwap({
    required String sendWalletId,
    required int index,
    required int amountSat,
    required NetworkEnv environment,
    required ElectrumConnection btcElectrum,
    required ElectrumConnection lbtcElectrum,
    String? receiveWalletId,
    String? externalRecipientAddress,
  }) async {
    final attempt = SwapCreationAttempt();
    try {
      if (_chainFeesAndLimits == null || _isStale(_chainFeesFetchedAt)) {
        await updateFees(swapType: swap_entity.SwapType.bitcoinToLiquid);
      }
      final swapMasterKey = (await getSwapMasterKey(environment: environment))
          .toBoltz();
      final chainSwap = await attempt.send(
        () => ChainSwap.newSwap(
          swapMasterKey: swapMasterKey,
          index: BigInt.from(index),
          boltzUrl: _httpsUrl,
          direction: ChainSwapDirection.btcToLbtc,
          amount: BigInt.from(amountSat),
          network: BoltzNetwork.fromEnvironment(environment).nativeNetwork,
          btcElectrumUrl: btcElectrum.url,
          btcElectrumSettings: _electrumOverride(btcElectrum),
          lbtcElectrumUrl: lbtcElectrum.url,
          lbtcElectrumSettings: _electrumOverride(lbtcElectrum),
          referralId: boltzReferralId,
        ),
      );

      await _refuseStoredId(chainSwap.id);
      await _requireChainQuote(
        lockupAmount: chainSwap.outAmount.toInt(),
        onchainAmount: chainSwap.expectedOnchainAmount?.toInt(),
        amountSat: amountSat,
        type: swap_entity.SwapType.bitcoinToLiquid,
        fees: () => _chainFeesAndLimits?.btcToLbtcFees,
      );
      final chainFees = _chainFeesAndLimits!;
      await _boltzStore.storeChainSwap(
        _swapNetwork(isLiquid: false),
        chainSwap,
      );
      final swapModel = SwapModel.chain(
        id: chainSwap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swap_entity.SwapType.bitcoinToLiquid.name,
        network: _swapNetwork(isLiquid: false).persistenceCode,
        keyIndex: index,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        sendWalletId: sendWalletId,
        receiveWalletId: receiveWalletId,
        paymentAddress: chainSwap.scriptAddress,
        paymentAmount: chainSwap.outAmount.toInt(),
        receiveAddress: externalRecipientAddress,
        expectedOnchainAmount: chainSwap.expectedOnchainAmount?.toInt(),
        boltzFees:
            (chainFees.btcToLbtcFees.percentage * amountSat / 100).ceil()
                as int?,
        lockupFees: chainFees.btcToLbtcFees.userLockup.toInt() as int?,
        claimFees:
            ((chainFees.btcToLbtcFees.userClaim.toInt() as int?) ?? 0) + 3,
        serverNetworkFees: chainFees.btcToLbtcFees.server.toInt() as int?,
      );
      await _boltzStore.store(swapModel);
      subscribeToSwaps([swapModel.id]);
      return swapModel;
    } catch (e, stackTrace) {
      if (e is Error) rethrow;
      Error.throwWithStackTrace(
        attempt.classify(e is BoltzError ? boltzApiException(e) : e),
        stackTrace,
      );
    }
  }

  Future<SwapModel> createLbtcToBtcChainSwap({
    required String sendWalletId,
    required int index,
    required int amountSat,
    required NetworkEnv environment,
    required ElectrumConnection btcElectrum,
    required ElectrumConnection lbtcElectrum,
    String? receiveWalletId,
    String? externalRecipientAddress,
  }) async {
    final attempt = SwapCreationAttempt();
    try {
      if (_chainFeesAndLimits == null || _isStale(_chainFeesFetchedAt)) {
        await updateFees(swapType: swap_entity.SwapType.liquidToBitcoin);
      }

      final swapMasterKey = (await getSwapMasterKey(environment: environment))
          .toBoltz();
      final chainSwap = await attempt.send(
        () => ChainSwap.newSwap(
          swapMasterKey: swapMasterKey,
          index: BigInt.from(index),
          boltzUrl: _httpsUrl,
          direction: ChainSwapDirection.lbtcToBtc,
          amount: BigInt.from(amountSat),
          network: BoltzNetwork.fromEnvironment(environment).nativeNetwork,
          btcElectrumUrl: btcElectrum.url,
          btcElectrumSettings: _electrumOverride(btcElectrum),
          lbtcElectrumUrl: lbtcElectrum.url,
          lbtcElectrumSettings: _electrumOverride(lbtcElectrum),
          referralId: boltzReferralId,
        ),
      );

      await _refuseStoredId(chainSwap.id);
      await _requireChainQuote(
        lockupAmount: chainSwap.outAmount.toInt(),
        onchainAmount: chainSwap.expectedOnchainAmount?.toInt(),
        amountSat: amountSat,
        type: swap_entity.SwapType.liquidToBitcoin,
        fees: () => _chainFeesAndLimits?.lbtcToBtcFees,
      );
      final chainFees = _chainFeesAndLimits!;
      await _boltzStore.storeChainSwap(_swapNetwork(isLiquid: true), chainSwap);

      final swapModel = SwapModel.chain(
        id: chainSwap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swap_entity.SwapType.liquidToBitcoin.name,
        network: _swapNetwork(isLiquid: true).persistenceCode,
        keyIndex: index,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        sendWalletId: sendWalletId,
        receiveWalletId: receiveWalletId,
        paymentAddress: chainSwap.scriptAddress,
        paymentAmount: chainSwap.outAmount.toInt(),
        receiveAddress: externalRecipientAddress,
        expectedOnchainAmount: chainSwap.expectedOnchainAmount?.toInt(),
        boltzFees:
            (chainFees.lbtcToBtcFees.percentage * amountSat / 100).ceil()
                as int?,
        lockupFees: chainFees.lbtcToBtcFees.userLockup.toInt() as int?,
        claimFees: chainFees.lbtcToBtcFees.userClaim.toInt() as int?,
        serverNetworkFees: chainFees.lbtcToBtcFees.server.toInt() as int?,
      );
      await _boltzStore.store(swapModel);
      subscribeToSwaps([swapModel.id]);

      return swapModel;
    } catch (e, stackTrace) {
      if (e is Error) rethrow;
      Error.throwWithStackTrace(
        attempt.classify(e is BoltzError ? boltzApiException(e) : e),
        stackTrace,
      );
    }
  }

  /// Preserve the configured transport and settings. The native swap stores
  /// only the Electrum host and port, so its URL cannot identify plaintext TCP.
  ElectrumSettings? _electrumOverride(ElectrumConnection? electrum) =>
      electrum == null
      ? null
      : ElectrumSettings(
          url: electrum.url,
          validateDomain: electrum.validateDomain,
          tls: !electrum.url.startsWith('tcp://'),
          timeout: electrum.timeout.clamp(1, 255),
        );

  Future<String> broadcastChainSwapRefund({
    required String swapId,
    required String signedTxHex,
    required bool broadcastViaBoltz,
    ElectrumConnection? electrum,
  }) async {
    try {
      final chainSwap = await _requireChainSwap(swapId);
      final txId = await (broadcastViaBoltz
          ? chainSwap.broadcastBoltz(
              signedHex: signedTxHex,
              kind: SwapTxKind.refund,
            )
          : chainSwap.broadcastLocal(
              signedHex: signedTxHex,
              kind: SwapTxKind.refund,
              electrumSettings: _electrumOverride(electrum),
            ));
      return txId;
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<ClaimTx> claimBtcToLbtcChainSwap({
    required String swapId,
    required String claimLiquidAddress,
    required TxFee fee,
    required bool tryCooperate,
    required ElectrumConnection counterpartyElectrum,
    ElectrumConnection? electrum,
  }) async {
    try {
      final (network, chainSwap) = await _requireStoredChainSwap(swapId);
      effectAdmission?.call();
      // The claim spends the server lockup on the RECEIVING chain (Liquid).
      return await _recordingSigned(
        network,
        swapId,
        claimLiquidAddress,
        () => chainSwap.claim(
          outAddress: claimLiquidAddress,
          minerFee: fee,
          tryCooperate: tryCooperate,
          btcElectrumSettings: _electrumOverride(counterpartyElectrum),
          lbtcElectrumSettings: _electrumOverride(electrum),
        ),
      );
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<ClaimTx> claimLbtcToBtcChainSwap({
    required String swapId,
    required String claimBitcoinAddress,
    required TxFee fee,
    required bool tryCooperate,
    required ElectrumConnection counterpartyElectrum,
    ElectrumConnection? electrum,
  }) async {
    try {
      final (network, chainSwap) = await _requireStoredChainSwap(swapId);
      effectAdmission?.call();
      // The claim spends the server lockup on the RECEIVING chain (Bitcoin).
      return await _recordingSigned(
        network,
        swapId,
        claimBitcoinAddress,
        () => chainSwap.claim(
          outAddress: claimBitcoinAddress,
          minerFee: fee,
          tryCooperate: tryCooperate,
          btcElectrumSettings: _electrumOverride(electrum),
          lbtcElectrumSettings: _electrumOverride(counterpartyElectrum),
        ),
      );
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String> broadcastChainSwapClaim({
    required String swapId,
    required String signedTxHex,
    required bool broadcastViaBoltz,
    ElectrumConnection? electrum,
  }) async {
    try {
      final chainSwap = await _requireChainSwap(swapId);
      return await (broadcastViaBoltz
          ? chainSwap.broadcastBoltz(
              signedHex: signedTxHex,
              kind: SwapTxKind.claim,
            )
          : chainSwap.broadcastLocal(
              signedHex: signedTxHex,
              kind: SwapTxKind.claim,
              electrumSettings: _electrumOverride(electrum),
            ));
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String> refundBtcToLbtcChainSwap({
    required String swapId,
    required String refundBitcoinAddress,
    required int absoluteFees,
    required bool tryCooperate,
    required ElectrumConnection counterpartyElectrum,
    ElectrumConnection? electrum,
  }) async {
    try {
      final chainSwap = await _requireChainSwap(swapId);
      effectAdmission?.call();
      // BtcToLbtc refunds spend the user's BITCOIN lockup.
      return await chainSwap.refund(
        refundAddress: refundBitcoinAddress,
        minerFee: TxFee.absolute(BigInt.from(absoluteFees)),
        tryCooperate: tryCooperate,
        btcElectrumSettings: _electrumOverride(electrum),
        lbtcElectrumSettings: _electrumOverride(counterpartyElectrum),
      );
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<String> refundLbtcToBtcChainSwap({
    required String swapId,
    required String refundLiquidAddress,
    required int absoluteFees,
    required bool tryCooperate,
    required ElectrumConnection counterpartyElectrum,
    ElectrumConnection? electrum,
  }) async {
    try {
      final chainSwap = await _requireChainSwap(swapId);
      effectAdmission?.call();

      // LbtcToBtc refunds spend the user's LIQUID lockup.
      final signedTxHex = await chainSwap.refund(
        refundAddress: refundLiquidAddress,
        minerFee: TxFee.absolute(BigInt.from(absoluteFees)),
        tryCooperate: tryCooperate,
        btcElectrumSettings: _electrumOverride(counterpartyElectrum),
        lbtcElectrumSettings: _electrumOverride(electrum),
      );
      return signedTxHex;
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<(int, int)> getBtcReverseSwapLimits() async {
    if (_reverseFeesAndLimits == null || _isStale(_reverseFeesFetchedAt)) {
      await updateFees(swapType: swap_entity.SwapType.lightningToBitcoin);
    }
    final reverse = _reverseFeesAndLimits!;
    return (
      reverse.btcLimits.minimal.toInt(),
      reverse.btcLimits.maximal.toInt(),
    );
  }

  Future<(int, int)> getLbtcReverseSwapLimits() async {
    if (_reverseFeesAndLimits == null || _isStale(_reverseFeesFetchedAt)) {
      await updateFees(swapType: swap_entity.SwapType.lightningToLiquid);
    }
    final reverse = _reverseFeesAndLimits!;
    return (
      reverse.lbtcLimits.minimal.toInt(),
      reverse.lbtcLimits.maximal.toInt(),
    );
  }

  Future<(int, int)> getBtcSubmarineSwapLimits() async {
    if (_submarineFeesAndLimits == null || _isStale(_submarineFeesFetchedAt)) {
      await updateFees(swapType: swap_entity.SwapType.bitcoinToLightning);
    }
    final submarine = _submarineFeesAndLimits!;
    return (
      submarine.btcLimits.minimal.toInt(),
      submarine.btcLimits.maximal.toInt(),
    );
  }

  Future<(int, int)> getLbtcSubmarineSwapLimits() async {
    if (_submarineFeesAndLimits == null || _isStale(_submarineFeesFetchedAt)) {
      await updateFees(swapType: swap_entity.SwapType.liquidToLightning);
    }
    final submarine = _submarineFeesAndLimits!;
    return (
      submarine.lbtcLimits.minimal.toInt(),
      submarine.lbtcLimits.maximal.toInt(),
    );
  }

  Future<(int, int)> getBtcToLbtcChainSwapLimits() async {
    if (_chainFeesAndLimits == null || _isStale(_chainFeesFetchedAt)) {
      await updateFees(swapType: swap_entity.SwapType.bitcoinToLiquid);
    }
    final chain = _chainFeesAndLimits!;
    return (
      chain.btcToLbtcLimits.minimal.toInt(),
      chain.btcToLbtcLimits.maximal.toInt(),
    );
  }

  Future<(int, int)> getLbtcToBtcChainSwapLimits() async {
    if (_chainFeesAndLimits == null || _isStale(_chainFeesFetchedAt)) {
      await updateFees(swapType: swap_entity.SwapType.liquidToBitcoin);
    }
    final chain = _chainFeesAndLimits!;
    return (
      chain.lbtcToBtcLimits.minimal.toInt(),
      chain.lbtcToBtcLimits.maximal.toInt(),
    );
  }

  Future<int> getBtcLnClaimTxSize({
    required String swapId,
    bool isCooperative = true,
    ElectrumConnection? electrum,
  }) async {
    final lnSwap = await fetchBtcLnSwap(swapId);
    final size = await _typed(
      () => lnSwap.claimTxSize(
        isCooperative: isCooperative,
        electrumSettings: _electrumOverride(electrum),
      ),
    );
    return size.toInt();
  }

  Future<int> getLbtcLnClaimTxSize({
    required String swapId,
    bool isCooperative = true,
    ElectrumConnection? electrum,
  }) async {
    final lnSwap = await fetchLbtcLnSwap(swapId);
    final size = await _typed(
      () => lnSwap.claimTxSize(
        isCooperative: isCooperative,
        electrumSettings: _electrumOverride(electrum),
      ),
    );
    return size.toInt();
  }

  Future<int> getChainClaimTxSize({
    required String swapId,
    required String claimAddress,
    bool isCooperative = true,
    required ElectrumConnection counterpartyElectrum,
    ElectrumConnection? electrum,
  }) async {
    final chainSwap = await _requireChainSwap(swapId);
    final override = _electrumOverride(electrum);
    final counterparty = _electrumOverride(counterpartyElectrum);
    // The claim tx spends Boltz's lockup on the RECEIVING chain.
    final claimOnLiquid = chainSwap.direction == ChainSwapDirection.btcToLbtc;
    final size = await _typed(
      () => chainSwap.claimTxSize(
        outAddress: claimAddress,
        tryCooperate: isCooperative,
        btcElectrumSettings: claimOnLiquid ? counterparty : override,
        lbtcElectrumSettings: claimOnLiquid ? override : counterparty,
      ),
    );
    return size.toInt();
  }

  Future<int> getLbtLnRefundTxSize({
    required String swapId,
    bool isCooperative = true,
    ElectrumConnection? electrum,
  }) async {
    final lnSwap = await fetchLbtcLnSwap(swapId);
    final size = await _typed(
      () => lnSwap.refundTxSize(
        isCooperative: isCooperative,
        electrumSettings: _electrumOverride(electrum),
      ),
    );
    return size.toInt();
  }

  Future<int> getBtcLnRefundTxSize({
    required String swapId,
    bool isCooperative = true,
    ElectrumConnection? electrum,
  }) async {
    final lnSwap = await fetchBtcLnSwap(swapId);
    final size = await _typed(
      () => lnSwap.refundTxSize(
        isCooperative: isCooperative,
        electrumSettings: _electrumOverride(electrum),
      ),
    );
    return size.toInt();
  }

  Future<int> getChainRefundTxSize({
    required String swapId,
    required String refundAddress,
    bool isCooperative = true,
    required ElectrumConnection counterpartyElectrum,
    ElectrumConnection? electrum,
  }) async {
    final chainSwap = await _requireChainSwap(swapId);
    final override = _electrumOverride(electrum);
    final counterparty = _electrumOverride(counterpartyElectrum);
    // The refund tx is built from the lockup on the SENDING chain.
    final refundOnLiquid = chainSwap.direction == ChainSwapDirection.lbtcToBtc;
    final size = await _typed(
      () => chainSwap.refundTxSize(
        refundAddress: refundAddress,
        tryCooperate: isCooperative,
        btcElectrumSettings: refundOnLiquid ? counterparty : override,
        lbtcElectrumSettings: refundOnLiquid ? override : counterparty,
      ),
    );
    return size.toInt();
  }

  Future<T> _typed<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  bool _swapNeedsProcessing(SwapModel swapModel) {
    final status = swap_entity.SwapStatus.values.firstWhere(
      (s) => s.name == swapModel.status,
      orElse: () => swap_entity.SwapStatus.pending,
    );

    switch (status) {
      case swap_entity.SwapStatus.claimable:
        if (swapModel is LnReceiveSwapModel) {
          return swapModel.receiveTxid == null;
        } else if (swapModel is ChainSwapModel) {
          return swapModel.receiveTxid == null;
        }
        return false;

      case swap_entity.SwapStatus.refundable:
        if (swapModel is LnSendSwapModel) {
          return swapModel.refundTxid == null;
        } else if (swapModel is ChainSwapModel) {
          return swapModel.refundTxid == null;
        }
        return false;

      case swap_entity.SwapStatus.canCoop:
        return true;

      default:
        return false;
    }
  }

  void _initializeBoltzWebSocket() {
    if (_disposed || _boltzWebSocket != null) return;

    final boltzWebSocket = webSocketFactory(
      _wsBaseUrl,
      headers: _authorizationHeaders,
      onDone: () {
        swapsLog.warning('[Boltz] websocket closed unexpectedly');
        _scheduleReconnect();
      },
      onError: (error) {
        swapsLog.warning(
          '[Boltz] websocket error op=websocket_transport '
          'category=${swapDiagnosticCategory(error)}',
        );
      },
    );
    _boltzWebSocket = boltzWebSocket;

    boltzWebSocket.stream.listen(
      (event) {
        _reconnectAttempt = 0;
        if (event.id.isEmpty) {
          // Connection-level error frames carry no swap id.
          swapsLog.warning('[Boltz] websocket error frame op=websocket_frame');
          return;
        }
        swapsLog.fine(
          '[Boltz] event status=${event.status.name} op=websocket_event',
        );
        _enqueueEvent(event.id, event.status, event.transaction?.id);
      },
      onError: (error) {
        _swapUpdatesController.addError(error.toString());
      },
      cancelOnError: false,
    );
  }

  /// On reconnect, reconcile each swap's status over REST: Boltz does not
  /// guarantee replay of events missed while disconnected.
  void _scheduleReconnect() {
    if (_boltzWebSocket == null) return;
    if (_reconnectTimer?.isActive ?? false) return;
    final delaySeconds = min(60, 1 << min(_reconnectAttempt, 6));
    _reconnectAttempt++;
    swapsLog.warning(
      '[Boltz] reconnecting websocket in ${delaySeconds}s '
      '(attempt $_reconnectAttempt)',
    );
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () async {
      try {
        _boltzWebSocket?.reconnect();
        final ids = _subscribedSwapIds.toList();
        _subscribedSwapIds.clear();
        subscribeToSwaps(ids);
        await reconcileSwaps(ids);
      } catch (e) {
        swapsLog.warning(
          '[Boltz] websocket reconnect failed op=websocket_reconnect '
          'category=${swapDiagnosticCategory(e)}',
        );
        _scheduleReconnect();
      }
    });
  }

  Future<void> _enqueueEvent(
    String swapId,
    SwapStatus boltzStatus,
    String? transactionId,
  ) {
    if (_disposed) return Future<void>.value();
    final previous = _eventChains[swapId] ?? Future.value();
    final next = previous.then(
      (_) =>
          _processSwapEvent(swapId, boltzStatus, transactionId: transactionId),
    );
    _eventChains[swapId] = next;
    next.whenComplete(() {
      if (identical(_eventChains[swapId], next)) {
        _eventChains.remove(swapId);
      }
    });
    return next;
  }

  /// Fetches each swap's current status over REST and runs it through the same
  /// mapping pipeline as websocket events, so recovery never depends on Boltz
  /// replaying events missed while disconnected.
  Future<void> reconcileSwaps(List<String> swapIds) {
    if (_disposed) return Future<void>.value();
    final active = _reconcileWork;
    if (active != null) return active;
    late final Future<void> work;
    work = _reconcileSwaps(swapIds).whenComplete(() {
      if (identical(_reconcileWork, work)) _reconcileWork = null;
    });
    _reconcileWork = work;
    return work;
  }

  Future<void> _reconcileSwaps(List<String> swapIds) async {
    // Refresh only between owned passes. Overlapping callers join the active
    // pass and supply their current membership on their next normal call.
    final ids = swapIds.toSet();
    _reconcileQueue.removeWhere((id) => !ids.contains(id));
    for (final id in ids) {
      if (!_reconcileQueue.contains(id)) _reconcileQueue.add(id);
    }
    final pending = _reconcileQueue.toList();
    final cancellation = CancelToken();
    final deadline = Timer(const Duration(seconds: 30), () {
      cancellation.cancel('status reconciliation deadline');
    });
    try {
      for (final swapId in pending) {
        if (_disposed || cancellation.isCancelled) break;
        var admitted = false;
        try {
          final response = await _http.get<Map<String, dynamic>>(
            '/swap/$swapId',
            cancelToken: cancellation,
          );
          if (_disposed || cancellation.isCancelled) break;
          admitted = true;
          final data = response.data;
          if (data == null) continue;
          final status = SwapStatusResponse.fromJson(json: jsonEncode(data));
          // An admitted mutation remains owned even after the HTTP budget.
          await _enqueueEvent(swapId, status.status, status.transaction?.id);
        } catch (e) {
          swapsLog.warning(
            '[Boltz] reconcile failed op=reconcile '
            'category=${swapDiagnosticCategory(e)}',
          );
        } finally {
          // Completed failures/null responses also yield their place. Keep an
          // interrupted HTTP attempt at the head for the next bounded pass.
          if (admitted || (!_disposed && !cancellation.isCancelled)) {
            _reconcileQueue.remove(swapId);
            _reconcileQueue.add(swapId);
          }
        }
      }
    } finally {
      deadline.cancel();
    }
  }

  /// Never throws: a failure here must not break the swap's event chain.
  ///
  /// A Boltz event names its swap by provider id alone, while the row identity
  /// is `(network, id)`. The id is looked up on the explicitly named networks
  /// of this environment, and only the row that exists is advanced.
  Future<void> _processSwapEvent(
    String swapId,
    SwapStatus boltzStatus, {
    String? transactionId,
  }) async {
    if (_disposed) return;
    try {
      // A swap id names no chain, and the store may hold it on both candidate
      // chains of this environment. Resolving it first refuses that case
      // instead of applying the same event to whichever row a loop reached:
      // no row is advanced from an unproven identity.
      final resolved = await _boltzStore.fetchUnique(_networks, swapId);
      if (_disposed) return;
      if (resolved == null) {
        unsubscribeToSwaps([swapId]);
        return;
      }
      // Every candidate lock is held for the fetch→map→store below. The row
      // is resolved again inside them, so the one row this event mutates is
      // the row that still holds the id at store time: a duplicate that
      // appeared in between is refused here too, and a repository write of
      // the same id can never interleave with this section.
      await _boltzStore.mutateAny(_networks, swapId, () async {
        final swapModel = await _boltzStore.fetchUnique(_networks, swapId);
        if (_disposed) return;
        if (swapModel == null) {
          unsubscribeToSwaps([swapId]);
          return;
        }

        final mapping = _mapper.map(
          swap: swapModel,
          boltzStatus: boltzStatus,
          transactionId: transactionId,
          now: DateTime.now(),
        );

        switch (mapping) {
          case SwapUnchanged():
            if (_isSettled(swapModel) && !_swapNeedsProcessing(swapModel)) {
              if (!_disposed) _swapUpdatesController.add(swapModel);
              unsubscribeToSwaps([swapId]);
            } else if (_swapNeedsProcessing(swapModel)) {
              // Status unchanged but the swap still needs a claim, refund or coop
              // close: re-emit so reconciliation un-sticks a missed action.
              if (!_disposed) _swapUpdatesController.add(swapModel);
            }

          case SwapUpdated(:final swap):
            await _boltzStore.store(swap);
            swapsLog.fine(
              '[Boltz] swap status ${swapDiagnosticStatus(swapModel.status)} '
              '-> ${swapDiagnosticStatus(swap.status)} '
              '(event ${boltzStatus.name}) op=process_event',
            );
            if (!_disposed) _swapUpdatesController.add(swap);
            if (_isSettled(swap) && !_swapNeedsProcessing(swap)) {
              unsubscribeToSwaps([swapId]);
            }
        }
      });
    } on SwapAmbiguousIdentityException catch (e) {
      // An id the store holds on both candidate chains can be advanced on
      // neither. This is a store-state refusal, not a transport failure: keep
      // the pipeline non-throwing and leave both rows untouched for review.
      swapsLog.warning(
        '[Boltz] swap id stored on both chains, event refused op=process_event '
        'category=${swapDiagnosticCategory(e)}',
      );
    } catch (e) {
      swapsLog.severe(
        '[Boltz] failed to process event op=process_event '
        'category=${swapDiagnosticCategory(e)}',
      );
    }
  }

  /// True when no watcher action can ever apply again: completed/refunded,
  /// or expired/failed without locked-and-unrefunded funds.
  bool _isSettled(SwapModel swapModel) {
    final status = swap_entity.SwapStatus.values.firstWhere(
      (s) => s.name == swapModel.status,
      orElse: () => swap_entity.SwapStatus.pending,
    );
    switch (status) {
      case swap_entity.SwapStatus.completed:
        if (swapModel is LnReceiveSwapModel) {
          return swapModel.receiveTxid != null || swapModel.wasDirectPayment;
        }
        if (swapModel is ChainSwapModel) {
          return swapModel.receiveTxid != null || swapModel.refundTxid != null;
        }
        return true;
      case swap_entity.SwapStatus.refunded:
        return true;
      case swap_entity.SwapStatus.expired:
      case swap_entity.SwapStatus.failed:
        final sendTxid = switch (swapModel) {
          LnSendSwapModel(:final sendTxid) => sendTxid,
          ChainSwapModel(:final sendTxid) => sendTxid,
          LnReceiveSwapModel() => null,
        };
        final refundTxid = switch (swapModel) {
          LnSendSwapModel(:final refundTxid) => refundTxid,
          ChainSwapModel(:final refundTxid) => refundTxid,
          LnReceiveSwapModel() => null,
        };
        return sendTxid == null || refundTxid != null;
      case swap_entity.SwapStatus.pending:
      case swap_entity.SwapStatus.paid:
      case swap_entity.SwapStatus.claimable:
      case swap_entity.SwapStatus.refundable:
      case swap_entity.SwapStatus.canCoop:
        return false;
    }
  }

  Future<void> reconnect() async {
    resetStream();
  }

  void resetStream() {
    _reconnectTimer?.cancel();
    _reconnectAttempt = 0;
    _boltzWebSocket?.dispose();
    _boltzWebSocket = null;
    _subscribedSwapIds.clear();
    _initializeBoltzWebSocket();
  }

  void subscribeToSwaps(List<String> swapIds) {
    final uniqueSwapIds = swapIds.toSet().toList();
    final newSwapIds = uniqueSwapIds
        .where((id) => !_subscribedSwapIds.contains(id))
        .toList();

    if (newSwapIds.isEmpty) {
      return;
    }
    _initializeBoltzWebSocket();
    final webSocket = _boltzWebSocket;
    if (webSocket == null) return;
    webSocket.subscribe(newSwapIds);
    _subscribedSwapIds.addAll(newSwapIds);
  }

  /// Stops all live traffic to this backend: the websocket, its reconnect
  /// timer and the HTTP client. Requests already in flight finish or fail on
  /// their own; nothing reconnects afterwards.
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    final webSocket = _boltzWebSocket;
    _boltzWebSocket = null;
    webSocket?.dispose();
    _subscribedSwapIds.clear();
    _http.close(force: true);
  }

  /// Close read transports and join mutations already admitted from events.
  Future<void> close() async {
    dispose();
    await Future.wait(_eventChains.values.toList());
  }

  void unsubscribeToSwaps(List<String> swapIds) {
    final uniqueSwapIds = swapIds.toSet().toList();
    final swapIdsToUnsubscribe = uniqueSwapIds
        .where((id) => _subscribedSwapIds.contains(id))
        .toList();
    if (swapIdsToUnsubscribe.isEmpty) {
      return;
    }
    _boltzWebSocket?.unsubscribe(swapIdsToUnsubscribe);
    _subscribedSwapIds.removeAll(swapIdsToUnsubscribe);
  }

  // The amounts Boltz answers with must match its published fees; a mismatch
  // against the cached quote refetches the fees once, and a mismatch against
  // fresh fees refuses the swap before anything is paid or locked.
  Future<void> _requireQuote<F>({
    required swap_entity.SwapType type,
    required F? Function() fees,
    required String? Function(F fees) mismatchFor,
  }) => requireQuote(
    fees: fees,
    refetch: () => updateFees(swapType: type),
    mismatchFor: mismatchFor,
  );

  Future<void> _refuseStoredId(String swapId) async {
    if (await _boltzStore.fetchUnique(_networks, swapId) != null) {
      throw SwapsException('swap $swapId is already stored on this device');
    }
  }

  Future<void> _requireReverseQuote({
    required swap_entity.SwapType type,
    required String invoice,
    required int? onchainAmount,
    required int outAmount,
    required RevSwapFees? Function() fees,
  }) async {
    final (invoiceSat, _, _, _) = await decodeInvoice(invoice);
    await _requireQuote(
      type: type,
      fees: fees,
      mismatchFor: (fees) => reverseQuoteMismatch(
        invoiceSat: invoiceSat,
        shownSat: swap_entity.Swap.invoiceAmountSat(invoice),
        onchainAmount: onchainAmount,
        outAmount: outAmount,
        percentage: fees.percentage,
        lockupFee: fees.minerFees.lockup.toInt(),
      ),
    );
  }

  Future<void> _requireSubmarineQuote({
    required swap_entity.SwapType type,
    required String invoice,
    required int expectedAmount,
    required SubSwapFees? Function() fees,
  }) async {
    final (invoiceSat, _, _, _) = await decodeInvoice(invoice);
    await _requireQuote(
      type: type,
      fees: fees,
      mismatchFor: (fees) => submarineQuoteMismatch(
        invoiceSat: invoiceSat,
        expectedAmount: expectedAmount,
        percentage: fees.percentage,
        minerFees: fees.minerFees.toInt(),
      ),
    );
  }

  Future<void> _requireChainQuote({
    required swap_entity.SwapType type,
    required int lockupAmount,
    required int? onchainAmount,
    required int amountSat,
    required ChainSwapFees? Function() fees,
  }) => _requireQuote(
    type: type,
    fees: fees,
    mismatchFor: (fees) => chainQuoteMismatch(
      lockupAmount: lockupAmount,
      onchainAmount: onchainAmount,
      amountSat: amountSat,
      percentage: fees.percentage,
      serverFee: fees.server.toInt(),
    ),
  );

  Future<(int, bool, String?, String?)> decodeInvoice(String invoice) async {
    try {
      final decoded = await DecodedInvoice.fromString(
        s: invoice,
        boltzUrl: _httpsUrl,
      );
      final sats = (decoded.msats ~/ BigInt.from(1000)).toInt();
      return (sats, decoded.isExpired, decoded.bip21, decoded.description);
    } on BoltzError catch (e) {
      throw boltzApiException(e);
    }
  }

  Future<void> fromBtcLnSwapObjectMigration(
    BtcLnSwap swap,
    String? receiveWalletId,
    String? sendWalletId,
    String? lockupTxid,
    String? claimAddress,
  ) async {
    final fees = Fees(boltzUrl: _httpsUrl);
    final reverseFees = await fees.reverse();
    final submarineFees = await fees.submarine();
    final swapType = swap.kind == SwapType.reverse
        ? swap_entity.SwapType.lightningToBitcoin
        : swap_entity.SwapType.bitcoinToLightning;
    if (swapType == swap_entity.SwapType.lightningToBitcoin) {
      if (receiveWalletId == null) {
        throw 'Receive wallet ID is required for lightning to bitcoin swaps';
      }
      final swapModel = SwapModel.lnReceive(
        id: swap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swapType.name,
        network: _swapNetwork(isLiquid: false).persistenceCode,
        keyIndex: swap.keyIndex.toInt(),
        receiveWalletId: receiveWalletId,
        invoice: swap.invoice,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        boltzFees:
            (reverseFees.btcFees.percentage * swap.outAmount.toInt() / 100)
                    .ceil()
                as int?,
        lockupFees: reverseFees.btcFees.minerFees.lockup.toInt() as int?,
        claimFees: reverseFees.btcFees.minerFees.claim.toInt() as int?,
        receiveAddress: claimAddress,
      );
      await _boltzStore.storeBtcLnSwap(_swapNetwork(isLiquid: false), swap);
      await _boltzStore.store(swapModel);
    }
    if (swapType == swap_entity.SwapType.bitcoinToLightning) {
      if (sendWalletId == null) {
        throw 'Send wallet ID is required for lightning to bitcoin swaps';
      }
      final swapModel = SwapModel.lnSend(
        id: swap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swapType.name,
        network: _swapNetwork(isLiquid: false).persistenceCode,
        keyIndex: swap.keyIndex.toInt(),
        sendWalletId: sendWalletId,
        invoice: swap.invoice,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        paymentAddress: swap.scriptAddress,
        paymentAmount: swap.outAmount.toInt(),
        sendTxid: lockupTxid,
        boltzFees:
            (submarineFees.btcFees.percentage * (swap.outAmount.toInt()) / 100)
                    .ceil()
                as int?,
        lockupFees: submarineFees.btcFees.minerFees.toInt() as int?,
        claimFees: submarineFees.btcFees.minerFees.toInt() as int?,
      );
      await _boltzStore.storeBtcLnSwap(_swapNetwork(isLiquid: false), swap);
      await _boltzStore.store(swapModel);
    }
  }

  Future<void> fromLbtcLnSwapObjectMigration(
    LbtcLnSwap swap,
    String? receiveWalletId,
    String? sendWalletId,
    String? lockupTxid,
    String? claimAddress,
  ) async {
    final fees = Fees(boltzUrl: _httpsUrl);
    final reverseFees = await fees.reverse();
    final submarineFees = await fees.submarine();
    final swapType = swap.kind == SwapType.reverse
        ? swap_entity.SwapType.lightningToLiquid
        : swap_entity.SwapType.liquidToLightning;
    if (swapType == swap_entity.SwapType.lightningToLiquid) {
      if (receiveWalletId == null) {
        throw 'Receive wallet ID is required for lightning to liquid swaps';
      }
      final swapModel = SwapModel.lnReceive(
        id: swap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swapType.name,
        network: _swapNetwork(isLiquid: true).persistenceCode,
        keyIndex: swap.keyIndex.toInt(),
        receiveWalletId: receiveWalletId,
        invoice: swap.invoice,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        boltzFees:
            (reverseFees.lbtcFees.percentage * swap.outAmount.toInt() / 100)
                    .ceil()
                as int?,
        lockupFees: reverseFees.lbtcFees.minerFees.lockup.toInt() as int?,
        claimFees: reverseFees.lbtcFees.minerFees.claim.toInt() as int?,
        receiveAddress: claimAddress,
      );
      await _boltzStore.storeLbtcLnSwap(_swapNetwork(isLiquid: true), swap);
      await _boltzStore.store(swapModel);
    }
    if (swapType == swap_entity.SwapType.liquidToLightning) {
      if (sendWalletId == null) {
        throw 'Send wallet ID is required for lightning to liquid swaps';
      }
      final swapModel = SwapModel.lnSend(
        id: swap.id,
        status: swap_entity.SwapStatus.pending.name,
        type: swapType.name,
        network: _swapNetwork(isLiquid: true).persistenceCode,
        keyIndex: swap.keyIndex.toInt(),
        sendWalletId: sendWalletId,
        invoice: swap.invoice,
        creationTime: DateTime.now().millisecondsSinceEpoch,
        paymentAddress: swap.scriptAddress,
        paymentAmount: swap.outAmount.toInt(),
        sendTxid: lockupTxid,
        boltzFees:
            (submarineFees.lbtcFees.percentage * (swap.outAmount.toInt()) / 100)
                    .ceil()
                as int?,
        lockupFees: submarineFees.lbtcFees.minerFees.toInt() as int?,
        claimFees: submarineFees.lbtcFees.minerFees.toInt() as int?,
      );
      await _boltzStore.storeLbtcLnSwap(_swapNetwork(isLiquid: true), swap);
      await _boltzStore.store(swapModel);
    }
  }

  Future<void> fromChainSwapObjectMigration(
    ChainSwap swap,
    String sendWalletId,
    String receiveWalletId,
    bool isReceiveWalletExternal,
    String? lockupTxid,
  ) async {
    final fees = Fees(boltzUrl: _httpsUrl);
    final chainFees = await fees.chain();
    final swapType = swap.direction == ChainSwapDirection.lbtcToBtc
        ? swap_entity.SwapType.liquidToBitcoin
        : swap_entity.SwapType.bitcoinToLiquid;
    switch (swapType) {
      case swap_entity.SwapType.liquidToBitcoin:
        final swapModel = SwapModel.chain(
          id: swap.id,
          status: swap_entity.SwapStatus.pending.name,
          type: swapType.name,
          network: _swapNetwork(isLiquid: true).persistenceCode,
          keyIndex: swap.claimIndex.toInt(),
          creationTime: DateTime.now().millisecondsSinceEpoch,
          sendWalletId: sendWalletId,
          paymentAddress: swap.scriptAddress,
          paymentAmount: swap.outAmount.toInt(),
          sendTxid: lockupTxid,
          receiveWalletId: isReceiveWalletExternal == false
              ? receiveWalletId
              : null,
          receiveAddress: isReceiveWalletExternal == true
              ? receiveWalletId
              : null,
          boltzFees:
              (chainFees.lbtcToBtcFees.percentage *
                          swap.outAmount.toInt() /
                          100)
                      .ceil()
                  as int?,
          lockupFees: chainFees.lbtcToBtcFees.userLockup.toInt() as int?,
          claimFees: chainFees.lbtcToBtcFees.userClaim.toInt() as int?,
          serverNetworkFees: chainFees.lbtcToBtcFees.server.toInt() as int?,
        );
        await _boltzStore.storeChainSwap(_swapNetwork(isLiquid: true), swap);
        await _boltzStore.store(swapModel);
      case swap_entity.SwapType.bitcoinToLiquid:
        final swapModel = SwapModel.chain(
          id: swap.id,
          status: swap_entity.SwapStatus.pending.name,
          type: swapType.name,
          network: _swapNetwork(isLiquid: false).persistenceCode,
          keyIndex: swap.claimIndex.toInt(),
          creationTime: DateTime.now().millisecondsSinceEpoch,
          sendWalletId: sendWalletId,
          paymentAddress: swap.scriptAddress,
          paymentAmount: swap.outAmount.toInt(),
          sendTxid: lockupTxid,
          receiveWalletId: isReceiveWalletExternal == false
              ? receiveWalletId
              : null,
          receiveAddress: isReceiveWalletExternal == true
              ? receiveWalletId
              : null,
          boltzFees:
              (chainFees.btcToLbtcFees.percentage *
                          swap.outAmount.toInt() /
                          100)
                      .ceil()
                  as int?,
          lockupFees: chainFees.btcToLbtcFees.userLockup.toInt() as int?,
          claimFees: chainFees.btcToLbtcFees.userClaim.toInt() as int?,
          serverNetworkFees: chainFees.btcToLbtcFees.server.toInt() as int?,
        );
        await _boltzStore.storeChainSwap(_swapNetwork(isLiquid: false), swap);
        await _boltzStore.store(swapModel);
      default:
        throw Exception('Invalid swap type');
    }
  }

  /// Lists the spends of the swap's lockup transaction outputs (server
  /// lockup for claims, our own lockup for refunds): one entry per already
  /// spent vout. No entry is proof of OUR claim/refund — the covenant can
  /// sit at any vout and Boltz spends its own change/refunds through the
  /// same tx — so callers must verify a spender actually paid them.
  @visibleForTesting
  String? lockupExplorer({
    required swap_entity.SwapType swapType,
    required bool isClaim,
  }) {
    final lockupIsLiquid = switch (swapType) {
      swap_entity.SwapType.lightningToBitcoin ||
      swap_entity.SwapType.bitcoinToLightning => false,
      swap_entity.SwapType.lightningToLiquid ||
      swap_entity.SwapType.liquidToLightning => true,
      swap_entity.SwapType.bitcoinToLiquid => isClaim,
      swap_entity.SwapType.liquidToBitcoin => !isClaim,
    };
    final explorerUrl = lockupIsLiquid
        ? _liquidExplorerUrl
        : _bitcoinExplorerUrl;
    if (environment == NetworkEnv.regtest && explorerUrl == null) {
      throw SwapsException('Regtest requires an explicit lockup explorer');
    }
    return explorerUrl;
  }

  Future<List<SwapTxOutspendModel>> checkLockupOutspends({
    required String swapId,
    required swap_entity.SwapType swapType,
    required Network network,
    SwapDirection? swapDirection,
    bool isClaim = true,
  }) async {
    final boltzSwapType = switch (swapType) {
      swap_entity.SwapType.lightningToBitcoin ||
      swap_entity.SwapType.lightningToLiquid => SwapType.reverse,
      swap_entity.SwapType.bitcoinToLightning ||
      swap_entity.SwapType.liquidToLightning => SwapType.submarine,
      swap_entity.SwapType.bitcoinToLiquid ||
      swap_entity.SwapType.liquidToBitcoin => SwapType.chain,
    };

    final boltzChain = BoltzNetwork.fromEnvironment(network.env)
        .nativeChain(isLiquid: network is LiquidNetwork);

    final chainSwapDirection = swapDirection != null
        ? switch (swapDirection) {
            SwapDirection.bitcoinToLiquid => ChainSwapDirection.btcToLbtc,
            SwapDirection.liquidToBitcoin => ChainSwapDirection.lbtcToBtc,
          }
        : null;

    _requireEnvironment(network.env);
    final explorerUrl = lockupExplorer(swapType: swapType, isClaim: isClaim);
    final outspends = await boltz.checkLockupOutspends(
      swapId: swapId,
      swapType: boltzSwapType,
      txKind: isClaim ? SwapTxKind.claim : SwapTxKind.refund,
      network: boltzChain,
      boltzUrl: _httpsUrl,
      chainSwapDirection: chainSwapDirection,
      explorerUrl: explorerUrl,
    );

    swapsLog.fine(
      '[Boltz] outspend report kind=${isClaim ? 'claim' : 'refund'} '
      'empty=${outspends.isEmpty}',
    );

    return [
      for (final outspend in outspends)
        if (outspend.spenderTxid != null)
          SwapTxOutspendModel(
            txid: outspend.spenderTxid,
            timestamp: outspend.timestamp != null
                ? DateTime.fromMillisecondsSinceEpoch(
                    outspend.timestamp!.toInt() * 1000,
                  )
                : null,
          ),
    ];
  }
}

int _percentOf(int amount, double percentage) =>
    (percentage * amount / 100).ceil();

/// Passes when Boltz's amounts match the cached fees, or else the fees
/// [refetch]ed once; throws otherwise.
@visibleForTesting
Future<void> requireQuote<F>({
  required F? Function() fees,
  required Future<void> Function() refetch,
  required String? Function(F fees) mismatchFor,
}) async {
  final quoted = fees();
  if (quoted != null && mismatchFor(quoted) == null) return;
  await refetch();
  final fresh = fees();
  final mismatch = fresh == null ? 'quote' : mismatchFor(fresh);
  if (mismatch == null) return;
  throw SwapsException('Boltz $mismatch does not match the quoted fees');
}

/// The reverse-swap amount Boltz got wrong, or null when its invoice asks for
/// exactly [outAmount] and its lockup leaves at most the quoted fees off it.
@visibleForTesting
String? reverseQuoteMismatch({
  required int invoiceSat,
  required int shownSat,
  required int? onchainAmount,
  required int outAmount,
  required double percentage,
  required int lockupFee,
}) {
  if (invoiceSat != outAmount || shownSat != outAmount) return 'invoice amount';
  final minimum = outAmount - _percentOf(outAmount, percentage) - lockupFee - 1;
  if (onchainAmount == null || onchainAmount < minimum) return 'lockup amount';
  return null;
}

/// The submarine-swap amount Boltz got wrong, or null when it asks for at
/// most the invoice plus the quoted fees.
@visibleForTesting
String? submarineQuoteMismatch({
  required int invoiceSat,
  required int expectedAmount,
  required double percentage,
  required int minerFees,
}) {
  final maximum =
      invoiceSat + _percentOf(invoiceSat, percentage) + minerFees + 1;
  return expectedAmount > maximum ? 'expected amount' : null;
}

/// The chain-swap amount Boltz got wrong, or null when our lockup is exactly
/// [amountSat] and Boltz's leaves at most the quoted fees off it.
@visibleForTesting
String? chainQuoteMismatch({
  required int lockupAmount,
  required int? onchainAmount,
  required int amountSat,
  required double percentage,
  required int serverFee,
}) {
  if (lockupAmount != amountSat) return 'lockup amount';
  final minimum = amountSat - _percentOf(amountSat, percentage) - serverFee - 1;
  if (onchainAmount == null || onchainAmount < minimum) {
    return 'server lockup amount';
  }
  return null;
}
