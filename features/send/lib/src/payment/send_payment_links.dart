import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart' show Preferences;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Err, NetworkEnv, Ok;
import 'package:satoshifier/payment_request.dart' show Bip21PaymentRequest;
import 'package:silent/silent.dart'
    show Silent, SilentSendLinkAvailability, SilentSendLinkChange;

import 'domain/incoming_payment_link.dart';
import 'domain/usecases/select_silent_payment_link_usecase.dart';
import 'public/send_route.dart';
import 'public/send_route_args.dart';

typedef PaymentLinkHostState = ({
  NetworkEnv? network,
  bool foreground,
  bool unlocked,
  bool navigationReady,
  bool homeVisible,
  bool waitingForUnlock,
});

/// Admits one transient OS event to a new Send. The route only receives a
/// revocable, single-use claim; no payment data belongs to navigation state.
final class SendPaymentLinks {
  StreamSubscription<String>? _subscription;
  StreamSubscription<SilentSendLinkChange>? _configurationChanges;
  StreamSubscription<bool>? _environmentTransitions;
  GoRouter? _router;
  PaymentLinkHostState Function()? _readHostState;
  Silent? _silent;
  ({IncomingPaymentLink link, Digest fingerprint})? _pending;
  Timer? _expiry;
  final _recentDeliveries = <Digest, Timer>{};
  Completer<void>? _claim;
  SendRouteArgs? _occurrence;
  RouteInformation? _entryInformation;
  int? _entryRevision;
  bool _mounted = false;
  bool? _retrySpRail;
  _UnbuiltSendRemoval? _unbuiltRemoval;
  SendRouteArgs? _returningHome;
  ({Bip21PaymentRequest request, Future<bool> Function() recheckRail})?
  _selected;
  int _generation = 0;
  int _configurationRevision = 0;
  Completer<void> _configurationChanged = Completer<void>();
  int _networkApplication = 0;
  Future<void> _latestWalletApplication = Future.value();
  bool _environmentChanging = false;
  NetworkEnv? _appliedNetwork;
  bool _silentClaim = false;
  bool _railRechecked = false;
  bool _walletsReady = false;
  bool _onboarding = false;
  bool _scheduled = false;
  bool _closed = false;

  SendPaymentLinks._();

  static SendPaymentLinks capture({Stream<String>? source}) {
    final links = SendPaymentLinks._();
    if (source == null &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      // The plugin stream already emits the cold-start event.
      source = AppLinks().stringLinkStream;
    }
    links._subscription = source?.listen(
      links._received,
      onError: (Object _) => log.warning('Payment link delivery unavailable'),
    );
    return links;
  }

  void attach({
    required GoRouter router,
    required PaymentLinkHostState Function() readHostState,
    Silent? silent,
    Preferences? preferences,
    Future<NetworkEnv?> Function()? refreshPersistedNetwork,
  }) {
    detach();
    _router = router;
    _readHostState = readHostState;
    _silent = silent;
    if (preferences != null && refreshPersistedNetwork != null) {
      _environmentChanging = preferences.isEnvironmentChanging;
      _environmentTransitions = preferences.environmentTransitions.listen((
        changing,
      ) {
        _environmentChanging = changing;
        if (changing) {
          ++_networkApplication;
          _appliedNetwork = null;
          discard();
        } else {
          unawaited(
            applyWalletNetwork(refreshPersistedNetwork, changingNetwork: false),
          );
        }
      });
    }
    _configurationChanges = silent?.sendLinkConfigurationChanges.listen((
      event,
    ) {
      _configurationRevision++;
      _railRechecked = false;
      final changed = _configurationChanged;
      _configurationChanged = Completer<void>();
      changed.complete();
      if (event == SilentSendLinkChange.revocation && _hasSilentDelivery) {
        discard();
      }
      admissionChanged();
    });
    router.routerDelegate.addListener(admissionChanged);
    admissionChanged();
  }

  void detach() {
    _router?.routerDelegate.removeListener(admissionChanged);
    _unbuiltRemoval = null;
    _returningHome = null;
    _router = null;
    _readHostState = null;
    _silent = null;
    unawaited(_configurationChanges?.cancel());
    _configurationChanges = null;
    unawaited(_environmentTransitions?.cancel());
    _environmentTransitions = null;
    _environmentChanging = false;
    ++_networkApplication;
    revokeDelivery();
  }

  /// Wrap the app's router config to observe completed, unchanged navigation.
  RouterConfig<RouteMatchList> navigationConfig(GoRouter router) =>
      RouterConfig(
        routeInformationProvider: router.routeInformationProvider,
        routeInformationParser: _LinkRouteParser(
          router,
          (request, current) =>
              _retryAfterUnchangedNavigation(router, request, current),
        ),
        routerDelegate: router.routerDelegate,
        backButtonDispatcher: router.backButtonDispatcher,
      );

  void walletsReady() {
    _walletsReady = true;
    _onboarding = false;
    admissionChanged();
  }

  NetworkEnv? get appliedNetwork => _appliedNetwork;
  Future<void> get latestWalletApplication => _latestWalletApplication;

  /// The host owns the refresh; only its latest completed application can
  /// admit a link, including when the selection changes A → B → A.
  Future<void> applyWalletNetwork(
    Future<NetworkEnv?> Function() refresh, {
    required bool changingNetwork,
  }) {
    if (_environmentChanging) return Future.value();
    final applying = _applyWalletNetwork(refresh, changingNetwork);
    _latestWalletApplication = applying;
    return applying;
  }

  Future<void> _applyWalletNetwork(
    Future<NetworkEnv?> Function() refresh,
    bool changingNetwork,
  ) async {
    final application = ++_networkApplication;
    if (changingNetwork) discard();
    _appliedNetwork = null;
    final network = await refresh();
    if (_closed || application != _networkApplication) return;
    _appliedNetwork = network;
    walletsReady();
  }

  void onboardingStarted() {
    _onboarding = true;
    discard();
  }

  void revokeDelivery() {
    if (_claim != null) discard();
  }

  void discard() {
    _generation++;
    _expiry?.cancel();
    _expiry = null;
    _pending = null;
    _retrySpRail = null;
    _releaseClaim();
    _removeUnbuiltOccurrence();
  }

  void _releaseClaim() {
    final occurrence = _occurrence;
    final information = _entryInformation;
    if (!_mounted && occurrence != null && information != null) {
      _unbuiltRemoval = _UnbuiltSendRemoval(occurrence, information);
    }
    final claim = _claim;
    _claim = null;
    claim?.complete();
    _occurrence = null;
    _entryInformation = null;
    _entryRevision = null;
    _mounted = false;
    _selected = null;
    _silentClaim = false;
    _railRechecked = false;
  }

  /// Imperative overlays are not in GoRouter's route configuration. Observe
  /// both navigators so a modal opened and closed during a read still revokes.
  NavigatorObserver observeNavigator() => _LinkNavigatorObserver(() {
    if (_hasSilentDelivery) discard();
  });

  bool get _hasSilentDelivery =>
      _silentClaim || _pending?.link.silentPayment != null;

  void leftForeground() {
    if (_hasSilentDelivery && _readHostState?.call().waitingForUnlock != true) {
      discard();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    detach();
    discard();
    for (final timer in _recentDeliveries.values) {
      timer.cancel();
    }
    _recentDeliveries.clear();
    await _subscription?.cancel();
  }

  void _received(String raw) {
    if (_closed ||
        _environmentChanging ||
        _onboarding ||
        _pending != null ||
        _claim != null) {
      return;
    }
    final state = _readHostState?.call();
    if (_walletsReady &&
        state != null &&
        state.navigationReady &&
        !state.homeVisible &&
        !state.waitingForUnlock) {
      return;
    }
    final link = IncomingPaymentLink.parse(raw);
    if (link == null) return;
    final network = state?.network;
    if (network != null && !link.supports(network)) return;
    final fingerprint = sha256.convert(utf8.encode(link.identity));
    if (_recentDeliveries.containsKey(fingerprint)) return;
    _pending = (link: link, fingerprint: fingerprint);
    _expiry = Timer(const Duration(minutes: 5), discard);
    admissionChanged();
  }

  void admissionChanged() {
    _removeUnbuiltOccurrence();
    if (_isAt(_returningHome)) return;
    _returningHome = null;
    final claim = _claim;
    if (claim != null &&
        !_mounted &&
        _atOccurrence &&
        _entryRevision != _configurationRevision) {
      _retryBeforeMount(claim);
      return;
    }
    final state = _readHostState?.call();
    if (_hasSilentDelivery &&
        state != null &&
        state.navigationReady &&
        !(state.waitingForUnlock && !_silentClaim) &&
        (_occurrence == null
            ? !state.homeVisible
            : !_atOccurrence && (_mounted || !state.homeVisible))) {
      discard();
    }
    if (_closed || _scheduled || _pending == null || _claim != null) return;
    _scheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _scheduled = false;
      _deliver();
    });
    binding.ensureVisualUpdate();
  }

  void _deliver() {
    final router = _router;
    final pending = _pending;
    final state = _readHostState?.call();
    if (_environmentChanging ||
        !_walletsReady ||
        _onboarding ||
        router == null ||
        pending == null ||
        _claim != null ||
        state == null ||
        !state.navigationReady) {
      return;
    }
    if (!state.homeVisible && !state.waitingForUnlock) {
      discard();
      return;
    }
    final network = state.network;
    if (!state.foreground ||
        !state.unlocked ||
        !state.homeVisible ||
        network == null) {
      return;
    }
    if (!pending.link.supports(network)) {
      discard();
      return;
    }
    final claim = Completer<void>();
    _claim = claim;
    final sp = pending.link.silentPayment;
    if (sp == null) {
      unawaited(_openSend(router, claim, network));
    } else {
      _silentClaim = true;
      unawaited(_selectSilentLink(router, claim, _generation, sp));
    }
  }

  Future<void> _selectSilentLink(
    GoRouter router,
    Completer<void> claim,
    int generation,
    SilentPaymentLink link,
  ) async {
    final silent = _silent;
    final environment = link.network;
    final network = environment == NetworkEnv.mainnet
        ? BitcoinNetwork.mainnet
        : BitcoinNetwork.testnet;
    bool current() =>
        _current(claim, generation, environment) &&
        _readHostState?.call().homeVisible == true;
    if (silent == null || !current()) {
      _abandon(claim);
      return;
    }
    final configuration = _configurationRevision;
    final selection = await SelectSilentPaymentLinkUsecase(silent)
        .execute(link, network, isCurrent: current);
    if (!current()) {
      _abandon(claim);
      return;
    }
    if (selection is Err || configuration != _configurationRevision) {
      // An inconclusive local read is not a fallback decision. Keep the
      // pending link until the next admission notification or expiration.
      _claim = null;
      claim.complete();
      _silentClaim = false;
      if (configuration != _configurationRevision) admissionChanged();
      return;
    }
    final selected = selection.fold((value) => value, (_) => null);
    if (selected == null) {
      _abandon(claim);
      return;
    }
    final (:request, :useSp) = selected;
    if (_retrySpRail case final previous? when previous != useSp) {
      _abandon(claim);
      return;
    }
    _selected = (
      request: request,
      recheckRail: () async {
        _railRechecked = false;
        bool admitted() =>
            _current(claim, generation, environment) && _atOccurrence;
        while (admitted()) {
          final changed = _configurationChanged.future;
          final revision = _configurationRevision;
          final latest = await silent.canReceiveSendLink(network);
          if (!admitted()) return false;
          if (_configurationRevision != revision) continue;
          switch (latest) {
            case Ok(:final value):
              _railRechecked =
                  value ==
                  (useSp
                      ? SilentSendLinkAvailability.available
                      : SilentSendLinkAvailability.absent);
              return _railRechecked;
            case Err():
              await Future.any<void>([changed, claim.future]);
          }
        }
        return false;
      },
    );
    await _openSend(
      router,
      claim,
      environment,
      useSp: useSp,
      selectedRevision: configuration,
    );
  }

  bool _current(Object claim, int generation, NetworkEnv network) =>
      _generation == generation &&
      identical(_claim, claim) &&
      _isAdmitted(network);

  bool get _atOccurrence => _isAt(_occurrence);

  bool _isAt(SendRouteArgs? occurrence) {
    final match = _router?.routerDelegate.currentConfiguration.lastOrNull;
    return occurrence != null &&
        match is ImperativeRouteMatch &&
        identical(match.matches.extra, occurrence);
  }

  void _retryBeforeMount(Object claim) {
    if (!identical(_claim, claim)) return;
    _retrySpRail = _occurrence?.isSpMode;
    _releaseClaim();
    admissionChanged();
  }

  void _removeUnbuiltOccurrence() {
    final removal = _unbuiltRemoval;
    final router = _router;
    if (removal == null || router == null) return;
    final current = router.routerDelegate.currentConfiguration;
    final information = router.routeInformationProvider.value;
    final match = _findOccurrence(current.matches, removal.occurrence);
    if (match == null) {
      if (removal.seen || !identical(information, removal.entryInformation)) {
        _unbuiltRemoval = null;
      }
      return; // An allowed push may not have reached the delegate yet.
    }
    removal.seen = true;
    if (!identical(current.lastOrNull, match)) {
      // GoRouter's remove truncates the stack at the target. Do not touch a
      // newer page above this match; keep the identity until it is exposed.
      removal.covered = true;
      return;
    }
    final restoreTarget = removal.restoreTarget;
    if (restoreTarget != null && _isRestoreOf(information, restoreTarget)) {
      return;
    }
    if (identical(information, removal.entryInformation)) {
      _restoreWithoutUnbuiltSend(router, removal, current, match);
      return;
    }
    if (!removal.covered || removal.scheduled) return;
    removal.scheduled = true;
    scheduleMicrotask(() {
      removal.scheduled = false;
      if (!identical(_unbuiltRemoval, removal) ||
          !identical(_router, router) ||
          !identical(router.routerDelegate.currentConfiguration, current)) {
        return;
      }
      // GoRouter.pop synchronously requests a restore of the just-revealed
      // stack after notifying delegate listeners. Leave any newer request alone.
      final latest = router.routeInformationProvider.value;
      final state = latest.state;
      final reflectsPop = _isRestoreOf(latest, current);
      final alreadyReported =
          state is! RouteInformationState && identical(information, latest);
      if (reflectsPop || alreadyReported) {
        _restoreWithoutUnbuiltSend(router, removal, current, match);
      }
    });
  }

  ImperativeRouteMatch? _findOccurrence(
    List<RouteMatchBase> matches,
    SendRouteArgs occurrence,
  ) {
    for (final match in matches) {
      if (match is ImperativeRouteMatch &&
          identical(match.matches.extra, occurrence)) {
        return match;
      }
      if (match is ShellRouteMatch) {
        final nested = _findOccurrence(match.matches, occurrence);
        if (nested != null) return nested;
      }
    }
    return null;
  }

  void _retryAfterUnchangedNavigation(
    GoRouter router,
    RouteInformation request,
    RouteMatchList current,
  ) {
    if (!identical(_router, router)) return;
    final removal = _unbuiltRemoval;
    final match = current.lastOrNull;
    if (removal == null ||
        match is! ImperativeRouteMatch ||
        !identical(match.matches.extra, removal.occurrence)) {
      return;
    }
    final target = removal.restoreTarget;
    // A guard can also refuse our own restore. Don't bypass it or loop.
    if (target != null && _isRestoreOf(request, target)) return;
    _restoreWithoutUnbuiltSend(router, removal, current, match);
  }

  bool _isRestoreOf(RouteInformation information, RouteMatchList matches) {
    final state = information.state;
    return state is RouteInformationState &&
        state.type == NavigatingType.restore &&
        identical(state.baseRouteMatchList, matches);
  }

  void _restoreWithoutUnbuiltSend(
    GoRouter router,
    _UnbuiltSendRemoval removal,
    RouteMatchList current,
    ImperativeRouteMatch match,
  ) {
    _returningHome = removal.occurrence;
    // There need not be a Navigator page to pop yet. Remove just this match.
    final target = current.remove(match);
    // Keep the identity until the delegate confirms removal: a newer push
    // can still use the old stack as its base while this restore is pending.
    removal.restoreTarget = target;
    router.restore(target);
  }

  /// Run after any host navigation guard that may await. A blocked GoRouter
  /// push stays on the current route; its returned future need not complete.
  static OnEnterResult guardEntry(GoRouterState next) {
    final args = next.extra;
    if (args is SendRouteArgs &&
        args.isSilentPaymentLink &&
        args.admitEntry?.call() != true) {
      args.abandonRecipient?.call();
      return const Block.stop();
    }
    return const Allow();
  }

  Future<void> _openSend(
    GoRouter router,
    Completer<void> claim,
    NetworkEnv network, {
    bool useSp = false,
    int? selectedRevision,
  }) async {
    var abandoned = false;
    void abandon() {
      if (abandoned) return;
      abandoned = true;
      _abandon(claim);
    }

    try {
      final strict = selectedRevision != null;
      final generation = _generation;
      var mountedOnce = false;
      bool admitsSelectedRail() =>
          selectedRevision == _configurationRevision &&
          _current(claim, generation, network);
      final extra = SendRouteArgs.incoming(
        isSpMode: useSp,
        isSilentPaymentLink: _silentClaim,
        admitEntry: strict
            ? () {
                if (!_current(claim, generation, network) ||
                    _readHostState?.call().homeVisible != true) {
                  return false;
                }
                if (selectedRevision != _configurationRevision) {
                  _retryBeforeMount(claim);
                  return false;
                }
                _entryInformation = router.routeInformationProvider.value;
                return true;
              }
            : null,
        admitView: strict
            ? () => mountedOnce || (admitsSelectedRail() && _atOccurrence)
            : null,
        admitMount: strict
            ? () {
                if (!admitsSelectedRail() || !_atOccurrence) return false;
                mountedOnce = true;
                _mounted = true;
                return true;
              }
            : null,
        claimRecipient: () => _take(claim, network, abandon),
        abandonRecipient: abandon,
      );
      if (strict) {
        _occurrence = extra;
        _entryRevision = selectedRevision;
      }
      final pushed = router.pushNamed<void>(SendRoute.send.name, extra: extra);
      await (strict ? Future.any<void>([pushed, claim.future]) : pushed);
    } on Exception {
      log.warning('Payment link could not open Send');
    } finally {
      abandon();
    }
  }

  void _abandon(Object claim) {
    if (identical(_claim, claim)) discard();
  }

  IncomingRecipientClaim? _take(
    Object claim,
    NetworkEnv network,
    void Function() abandon,
  ) {
    final pending = _pending;
    final selected = _selected;
    if (!identical(_claim, claim) || pending == null) return null;
    if (!_isAdmitted(network) || (_silentClaim && !_atOccurrence)) {
      discard();
      return null;
    }
    // Drop the coordinator's copy of the payload but keep the token revocable
    // (and subject to expiry) while Send waits on its local detector.
    _pending = null;
    _selected = null;
    final fingerprint = pending.fingerprint;
    return (
      input: selected?.request.address ?? pending.link.input,
      selectedRequest: selected?.request,
      recheckRail: selected?.recheckRail,
      admitPublication: () => _admitPublication(claim, network, fingerprint),
      abandon: abandon,
    );
  }

  bool _isAdmitted(NetworkEnv network) {
    final state = _readHostState?.call();
    return !_environmentChanging &&
        state != null &&
        state.network == network &&
        state.foreground &&
        state.unlocked;
  }

  bool _admitPublication(Object claim, NetworkEnv network, Digest fingerprint) {
    if (!identical(_claim, claim)) return false;
    final allowed =
        _isAdmitted(network) &&
        (!_silentClaim || (_railRechecked && _atOccurrence));
    discard();
    if (!allowed) return false;
    _recentDeliveries[fingerprint]?.cancel();
    _recentDeliveries[fingerprint] = Timer(
      const Duration(seconds: 2),
      () => _recentDeliveries.remove(fingerprint),
    );
    return true;
  }
}

final class _UnbuiltSendRemoval {
  final SendRouteArgs occurrence;
  final RouteInformation entryInformation;
  bool seen = false;
  bool covered = false;
  bool scheduled = false;
  RouteMatchList? restoreTarget;

  _UnbuiltSendRemoval(this.occurrence, this.entryInformation);
}

final class _LinkRouteParser extends RouteInformationParser<RouteMatchList> {
  final GoRouter _router;
  final void Function(RouteInformation, RouteMatchList) _onUnchanged;
  int _parseRevision = 0;

  _LinkRouteParser(this._router, this._onUnchanged);

  @override
  Future<RouteMatchList> parseRouteInformationWithDependencies(
    RouteInformation request,
    BuildContext context,
  ) {
    final revision = ++_parseRevision;
    return _router.routeInformationParser
        .parseRouteInformationWithDependencies(request, context)
        .then((parsed) {
          final current = _router.routerDelegate.currentConfiguration;
          // GoRouter 18.1.4 returns the current stack on Block; its delegate
          // doesn't notify on an equal result. Don't infer refusal from time
          // elapsed, a pending push future, or a route information report.
          if (parsed == current) {
            // Let Flutter capture the transaction token before a new restore
            // can start another parse, even if this parser resolved inline.
            scheduleMicrotask(() {
              if (!context.mounted ||
                  revision != _parseRevision ||
                  !identical(
                    _router.routerDelegate.currentConfiguration,
                    current,
                  )) {
                return;
              }
              final latest = _router.routeInformationProvider.value;
              // Flutter may report the encoded stack during an async guard.
              // A report doesn't start another parse, but a newer request does.
              if (identical(latest, request) ||
                  latest.state is! RouteInformationState) {
                _onUnchanged(request, current);
              }
            });
          }
          return parsed;
        });
  }

  @override
  RouteInformation? restoreRouteInformation(RouteMatchList configuration) =>
      _router.routeInformationParser.restoreRouteInformation(configuration);
}

final class _LinkNavigatorObserver extends NavigatorObserver {
  final VoidCallback _covered;

  _LinkNavigatorObserver(this._covered);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings is! Page) _covered();
  }
}
