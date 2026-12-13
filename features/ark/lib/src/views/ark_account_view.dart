import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show ValueListenableBuilder;

import '../domain/ark_display_data_port.dart';
import '../ark_amount.dart';

import '../presentation/ark_l10n.dart';
import '../presentation/ark_cubit.dart';
import '../domain/ark_failure.dart' show ArkOperationBusyFailure;
import '../ark_activity_list.dart';
import '../ark_attention_message.dart';

enum _AccountAction { send, receive, vtxos, settings }

/// Caller owns the cubit lifetime and supplies navigation capabilities. The
/// screen never reaches into a host feature, repository, locator or router.
class ArkAccountView extends StatefulWidget {
  final ArkCubit cubit;
  final bool enabled;

  /// Card artwork supplied by the host app; a dark surface without it.
  final Widget? walletBackground;
  final VoidCallback onSend;
  final VoidCallback onReceive;
  final VoidCallback onVtxos;

  /// Ark settings, home of board, VTXOs, emergency exit and Ark info.
  final VoidCallback onSettings;
  final ArkDisplayData? displayData;
  final ValueListenable<bool>? sendingOff;
  const ArkAccountView({
    super.key,
    this.displayData,
    required this.cubit,
    required this.enabled,
    this.walletBackground,
    required this.onSend,
    required this.onReceive,
    required this.onVtxos,
    required this.onSettings,
    this.sendingOff,
  });
  @override
  State<ArkAccountView> createState() => _ArkAccountViewState();
}

class _ArkAccountViewState extends State<ArkAccountView> {
  late StreamSubscription<ArkViewState> _subscription;
  bool _bound(ArkCubit owner, ArkAccountId account) =>
      mounted &&
      identical(owner, widget.cubit) &&
      account == widget.cubit.account;

  void _listen() {
    final owner = widget.cubit;
    final account = owner.account;
    _subscription = owner.stream.listen((_) {
      if (_bound(owner, account)) setState(() {});
    });
    unawaited(owner.load());
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(ArkAccountView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.cubit, widget.cubit)) {
      unawaited(_subscription.cancel());
      _listen();
    }
  }

  void _open(ArkCubit owner, ArkAccountId account, _AccountAction action) {
    if (!_bound(owner, account)) return;
    if (!widget.enabled &&
        (action == _AccountAction.send || action == _AccountAction.receive)) {
      return;
    }
    if (action == _AccountAction.send && widget.sendingOff?.value == true) {
      return;
    }
    final callback = switch (action) {
      _AccountAction.send => widget.onSend,
      _AccountAction.receive => widget.onReceive,
      _AccountAction.vtxos => widget.onVtxos,
      _AccountAction.settings => widget.onSettings,
    };
    callback();
  }

  Future<void> _refresh(ArkCubit owner, ArkAccountId account) async {
    if (!_bound(owner, account)) return;
    await owner.refresh(renew: false);
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.loc;
    final owner = widget.cubit;
    final account = owner.account;
    final state = owner.state;
    final observed = switch (state) {
      ArkObserved(:final snapshot) => snapshot,
      ArkViewFailed(:final lastObserved) => lastObserved,
      _ => null,
    };
    final snapshot = observed?.account == account ? observed : null;
    final qualifier = state is ArkLoading
        ? l10n.loading
        : snapshot != null &&
              (snapshot.stale ||
                  // Busy is Ark's own background work: the data is current.
                  (state is ArkViewFailed &&
                      state.failure is! ArkOperationBusyFailure))
        ? l10n.stale
        : null;
    final spendable = snapshot?.spendable;
    final price = widget.displayData?.account == account
        ? widget.displayData?.price
        : null;
    final attention = snapshot == null
        ? null
        : arkAttentionMessage(
            snapshot: snapshot,
            enabled: widget.enabled,
            l10n: l10n,
          );
    Widget page(bool off) => ArkAccountPage(
      data: ArkAccountData(
        enabled: widget.enabled,
        hasSnapshot: snapshot != null,
        loading: state is ArkLoading,
        balance: formatArkObservedSats(context, spendable),
        qualifier: qualifier,
        attention: attention,
      ),
      copy: ArkAccountCopy(
        receive: l10n.receive,
        send: l10n.send,
        title: l10n.title,
        walletArkSettings: l10n.walletArkSettings,
        refresh: l10n.refresh,
        unavailable: l10n.unavailable,
        tryAgain: l10n.tryAgain,
      ),
      walletBackground: widget.walletBackground,
      fiat: spendable == null
          ? null
          : ArkFiatAmount(
              amount: spendable,
              price: price,
              color: context.bull.onPrimary,
              chip: true,
            ),
      activity: snapshot == null
          ? null
          : ArkActivityList(movements: snapshot.movements),
      onBack: () => Navigator.pop(context),
      onSend: off ? null : () => _open(owner, account, _AccountAction.send),
      onReceive: () => _open(owner, account, _AccountAction.receive),
      onSettings: () => _open(owner, account, _AccountAction.settings),
      onVtxos: () => _open(owner, account, _AccountAction.vtxos),
      onRefresh: () => _refresh(owner, account),
      onRetry: () => unawaited(owner.refresh()),
    );
    final sendingOff = widget.sendingOff;
    return sendingOff == null
        ? page(false)
        : ValueListenableBuilder<bool>(
            valueListenable: sendingOff,
            builder: (context, off, _) => page(off),
          );
  }
}
