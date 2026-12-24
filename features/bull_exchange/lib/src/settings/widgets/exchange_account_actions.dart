import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';

import '../presentation/account_deletion_machine.dart';
import 'exchange_account_sheets.dart';
import '../../exchange_l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:bull_ui/pages.dart' show ExchangeDeleteAccountEntry;

class ExchangeAccountActions extends StatefulWidget {
  final Exchange Function() exchange;
  final String Function(BuildContext, ExchangeFailure) failureMessage;

  const ExchangeAccountActions({
    required this.exchange,
    required this.failureMessage,
    super.key,
  });

  @override
  State<ExchangeAccountActions> createState() => _ExchangeAccountActionsState();
}

class _ExchangeAccountActionsState extends State<ExchangeAccountActions> {
  AccountDeletionState _deletion = const AccountDeletionIdle();

  void _addDeletion(AccountDeletionEvent event) {
    if (!mounted) return;
    final next = transitionAccountDeletion(_deletion, event);
    if (next == _deletion) return;
    setState(() => _deletion = next);
    switch (next) {
      case AccountDeletionRequesting():
        if (event case AccountDeletionConfirmed(:final session)) {
          unawaited(_requestDeletion(session));
        }
      case AccountDeletionRequested():
        // The settings screen may leave once signed out: show the notice
        // above it.
        final overlay = Navigator.of(context, rootNavigator: true).overlay;
        if (overlay != null) {
          unawaited(
            ExchangeAccountSheets.showDeletionRequested(overlay.context),
          );
        }
      case AccountDeletionFailed(:final failure):
        BullSnackBar.show(
          context,
          message: widget.failureMessage(context, failure),
        );
      case AccountDeletionIdle():
        break;
    }
  }

  Future<void> _requestDeletion(ExchangeSession session) async {
    final result = await widget.exchange().deleteAccount(
      expectedSession: session,
    );
    _addDeletion(switch (result) {
      Ok(value: ExchangeAccountDeletionOutcome.completed) =>
        const AccountDeletionSent(),
      Ok(value: ExchangeAccountDeletionOutcome.stale) =>
        const AccountDeletionStale(),
      Err(:final failure) => AccountDeletionNotSent(failure),
    });
  }

  @override
  Widget build(BuildContext context) => ExchangeDeleteAccountEntry(
    label: context.loc.exchangeSettingsDeleteAccountTitle,
    onTap: _deletion is AccountDeletionRequesting
        ? null
        : () {
            final session = widget.exchange().currentAccess.signedInSession;
            if (session == null) return;
            ExchangeAccountSheets.confirmDeletion(
              context,
              onConfirm: () async {
                if (!mounted ||
                    widget.exchange().currentAccess.signedInSession !=
                        session) {
                  return;
                }
                _addDeletion(AccountDeletionConfirmed(session));
              },
            );
          },
  );
}
