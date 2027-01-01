import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

import '../domain/ark_exit_groups.dart';
import '../ark_activity_list.dart';
import '../public/ark_navigation.dart';
import '../ark_amount.dart';
import '../ark_attention_message.dart';
import '../domain/ark_display_data_port.dart';
import '../domain/ark_failure.dart' show ArkOperationBusyFailure;
import '../presentation/ark_cubit.dart';

enum _AccountAction { send, receive, vtxos, settings }

/// Caller owns the cubit lifetime and supplies navigation capabilities. The
/// screen never reaches into a host feature, repository, locator or router.
class ArkAccountView extends StatefulWidget {
  final ArkCubit cubit;
  final bool enabled;

  final VoidCallback onSend;
  final VoidCallback onReceive;
  final VoidCallback onVtxos;

  /// Ark settings, home of board, VTXOs, emergency exit and Ark info.
  final VoidCallback onSettings;
  final ArkDisplayData? displayData;
  const ArkAccountView({
    super.key,
    this.displayData,
    required this.cubit,
    required this.enabled,
    required this.onSend,
    required this.onReceive,
    required this.onVtxos,
    required this.onSettings,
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

  /// Refreshes the account and reads the movement again; null when it could
  /// not be read.
  Future<ArkMovement?> _refreshMovement(
    ArkCubit owner,
    ArkAccountId account,
    String id,
  ) async {
    await _refresh(owner, account);
    if (!_bound(owner, account)) return null;
    return switch (owner.state) {
      ArkObserved(:final snapshot) when snapshot.account == account =>
        snapshot.shownMovements
            .where((movement) => movement.id == id)
            .firstOrNull,
      _ => null,
    };
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
        ? ArkAccountQualifier.loading
        : snapshot != null &&
              (snapshot.stale ||
                  // Busy is Ark's own background work: the data is current.
                  (state is ArkViewFailed &&
                      state.failure is! ArkOperationBusyFailure))
        ? ArkAccountQualifier.stale
        : null;
    final spendable = snapshot?.spendable;
    final visible = arkAmountsVisible(context);
    final price = widget.displayData?.account == account
        ? widget.displayData?.price
        : null;
    final attention = snapshot == null
        ? null
        : arkAttentionKind(snapshot: snapshot, enabled: widget.enabled);
    return ArkAccountPage(
      data: ArkAccountData(
        enabled: widget.enabled,
        hasSnapshot: snapshot != null,
        loading: state is ArkLoading,
        sats: spendable?.value,
        hidden: !visible,
        qualifier: qualifier,
        attention: attention,
      ),
      fiat: spendable == null ? null : arkFiat(context, spendable, price),
      activity: snapshot == null
          ? null
          : ArkActivityList(
              movements: snapshot.shownMovements,
              isCanceled: (movement) => arkExitCanceled(snapshot, movement),
              onRefresh: (id) => _refreshMovement(owner, account, id),
              onOpenExit: (exit) =>
                  ArkNavigation.exits(context, account, exit: exit),
            ),
      onBack: () => Navigator.pop(context),
      onSend: () => _open(owner, account, _AccountAction.send),
      onReceive: () => _open(owner, account, _AccountAction.receive),
      onSettings: () => _open(owner, account, _AccountAction.settings),
      onVtxos: () => _open(owner, account, _AccountAction.vtxos),
      onRefresh: () => _refresh(owner, account),
      onRetry: () => unawaited(owner.refresh()),
    );
  }
}
