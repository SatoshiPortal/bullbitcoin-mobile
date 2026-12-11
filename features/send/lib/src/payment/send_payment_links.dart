import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;

import 'domain/incoming_payment_link.dart';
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
  GoRouter? _router;
  PaymentLinkHostState Function()? _readHostState;
  ({IncomingPaymentLink link, Digest fingerprint})? _pending;
  Timer? _expiry;
  final _recentDeliveries = <Digest, Timer>{};
  Object? _claim;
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
  }) {
    detach();
    _router = router;
    _readHostState = readHostState;
    router.routerDelegate.addListener(admissionChanged);
    admissionChanged();
  }

  void detach() {
    _router?.routerDelegate.removeListener(admissionChanged);
    _router = null;
    _readHostState = null;
    revokeDelivery();
  }

  void walletsReady() {
    _walletsReady = true;
    _onboarding = false;
    admissionChanged();
  }

  void onboardingStarted() {
    _onboarding = true;
    discard();
  }

  void revokeDelivery() {
    if (_claim != null) discard();
  }

  void discard() {
    _expiry?.cancel();
    _expiry = null;
    _pending = null;
    _claim = null;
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
    if (_closed || _onboarding || _pending != null || _claim != null) return;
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
    final fingerprint = sha256.convert(utf8.encode(link.input));
    if (_recentDeliveries.containsKey(fingerprint)) return;
    _pending = (link: link, fingerprint: fingerprint);
    _expiry = Timer(const Duration(minutes: 5), discard);
    admissionChanged();
  }

  void admissionChanged() {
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
    if (!_walletsReady ||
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
    final claim = Object();
    _claim = claim;
    unawaited(_openSend(router, claim, network));
  }

  Future<void> _openSend(
    GoRouter router,
    Object claim,
    NetworkEnv network,
  ) async {
    void abandon() => _abandon(claim);

    try {
      await router.pushNamed<void>(
        SendRoute.send.name,
        extra: SendRouteArgs.incoming(
          claimRecipient: () => _take(claim, network, abandon),
          abandonRecipient: abandon,
        ),
      );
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
    if (!identical(_claim, claim) || pending == null) return null;
    if (!_isAdmitted(network)) {
      discard();
      return null;
    }
    // Drop the coordinator's copy of the payload but keep the token revocable
    // (and subject to expiry) while Send waits on its local detector.
    _pending = null;
    final fingerprint = pending.fingerprint;
    return (
      input: pending.link.input,
      admitPublication: () => _admitPublication(claim, network, fingerprint),
      abandon: abandon,
    );
  }

  bool _isAdmitted(NetworkEnv network) {
    final state = _readHostState?.call();
    return state != null &&
        state.network == network &&
        state.foreground &&
        state.unlocked;
  }

  bool _admitPublication(Object claim, NetworkEnv network, Digest fingerprint) {
    if (!identical(_claim, claim)) return false;
    final allowed = _isAdmitted(network);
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
