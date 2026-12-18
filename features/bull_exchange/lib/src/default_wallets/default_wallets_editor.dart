import 'package:bull_exchange/src/btc_network_l10n.dart';

import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../widgets/exchange_amount_field.dart'
    show ExchangeRailColor, exchangeRailIconData;
import 'default_wallets_payout_fields.dart';
import 'domain/validate_default_wallet_destination_usecase.dart';
import 'presentation/default_wallets_bloc.dart';
import 'presentation/default_wallets_failure_l10n.dart';
import 'presentation/default_wallets_machine.dart';

typedef DefaultWalletsFooterBuilder = Widget Function(
  BuildContext context,
  DefaultWallets wallets,
  ({bool isLoading, bool isSaving, bool isEditing}) status,
);

class DefaultWalletsEditor extends StatelessWidget {
  final Exchange exchange;
  final DefaultWalletsPayoutFields payoutFields;
  final bool? showDescription;
  final EdgeInsetsGeometry? padding;
  final DefaultWalletsFooterBuilder? footerBuilder;

  const DefaultWalletsEditor({
    required this.exchange,
    required this.payoutFields,
    this.showDescription,
    this.padding,
    this.footerBuilder,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => DefaultWalletsBloc(
      exchange: exchange,
      validateDestination: ValidateDefaultWalletDestinationUsecase(
        payoutFields.validate,
      ),
    ),
    child: _SlotNotices(
      child: _EditorContent(
        payoutFields: payoutFields,
        showDescription: showDescription,
        padding: padding,
        footerBuilder: footerBuilder,
      ),
    ),
  );
}

/// Shows a slot's notice once, when the slot enters it.
class _SlotNotices extends StatefulWidget {
  final Widget child;

  const _SlotNotices({required this.child});

  @override
  State<_SlotNotices> createState() => _SlotNoticesState();
}

class _SlotNoticesState extends State<_SlotNotices> {
  late DefaultWalletsState _last = context.read<DefaultWalletsBloc>().state;

  @override
  Widget build(BuildContext context) =>
      BlocListener<DefaultWalletsBloc, DefaultWalletsState>(
        listener: (context, state) {
          final entered = _entered(_last, state);
          _last = state;
          for (final notice in entered) {
            BullSnackBar.show(context, message: _noticeText(context, notice));
          }
        },
        child: widget.child,
      );

  static List<SlotNotice> _entered(
    DefaultWalletsState previous,
    DefaultWalletsState current,
  ) {
    if (current is! WalletsReady) return const [];
    final before = previous is WalletsReady ? previous.slots : null;
    return [
      for (final network in BtcNetwork.values)
        if (current.slots.of(network) case SlotShowing(:final notice?)
            when before?.of(network) != current.slots.of(network))
          notice,
    ];
  }

  static String _noticeText(BuildContext context, SlotNotice notice) =>
      switch (notice) {
        SlotNoticeSaved() => context.loc.exchangeBitcoinWalletsSaveSuccess,
        SlotNoticeUnset() => context.loc.exchangeBitcoinWalletsUnsetSuccess,
        SlotNoticeFailed(:final failure) => failure.toTranslated(context),
      };
}

class _EditorContent extends StatelessWidget {
  static const _defaultPadding = EdgeInsets.all(16);

  final bool? showDescription;
  final EdgeInsetsGeometry? padding;
  final DefaultWalletsFooterBuilder? footerBuilder;
  final DefaultWalletsPayoutFields payoutFields;

  const _EditorContent({
    required this.payoutFields,
    required this.showDescription,
    required this.padding,
    required this.footerBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.watch<DefaultWalletsBloc>().state;
    return switch (state) {
      WalletsLoading() => Column(
        children: [
          LinearProgressIndicator(
            backgroundColor: context.appColors.surface,
            color: context.appColors.primary,
          ),
          const Spacer(),
        ],
      ),
      WalletsLoadFailed() => _Message(
        text: context.loc.exchangeBitcoinWalletsLoadFailed,
        action: (
          label: context.loc.retry,
          onPressed: () => context.read<DefaultWalletsBloc>().add(
            const WalletsRetryPressed(),
          ),
        ),
      ),
      WalletsSessionEnded() => _Message(
        text: context.loc.exchangeBitcoinWalletsSessionEnded,
      ),
      final WalletsReady ready => _ready(context, ready),
    };
  }

  Widget _ready(BuildContext context, WalletsReady ready) {
    final builder = footerBuilder;
    return ExchangeDefaultWalletsEditor(
      padding: padding ?? _defaultPadding,
      description: (showDescription ?? true)
          ? context.loc.exchangeBitcoinWalletsDescription
          : null,
      notSetLabel: context.loc.exchangeDefaultWalletNotSet,
      addLabel: context.loc.exchangeDefaultWalletAdd,
      rows: [
        for (final type in const [
          BtcNetwork.bitcoin,
          BtcNetwork.lightning,
          BtcNetwork.liquid,
        ])
          (
            icon: exchangeRailIconData(type),
            iconColor: type.color(context),
            title: exchangeNetworkName(context, type),
            address: switch (ready.saved.getWallet(type)?.address) {
              final address? when address.isNotEmpty => address,
              _ => null,
            },
            onTap: () => _open(context, type),
          ),
      ],
      footer: builder?.call(context, ready.saved, (
        isLoading: false,
        isSaving: ready.slots.mutating,
        isEditing: BtcNetwork.values.any(
          (n) => ready.slots.of(n) is! SlotShowing,
        ),
      )),
    );
  }

  void _open(BuildContext context, BtcNetwork type) {
    final bloc = context.read<DefaultWalletsBloc>();
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => BlocProvider.value(
            value: bloc,
            child: _WalletEditView(type: type, payoutFields: payoutFields),
          ),
        ),
      ),
    );
  }
}

String _addressTitle(BuildContext context, BtcNetwork type) => switch (type) {
  BtcNetwork.bitcoin => context.loc.exchangeBitcoinWalletsBitcoinAddressLabel,
  BtcNetwork.lightning =>
    context.loc.exchangeBitcoinWalletsLightningAddressLabel,
  BtcNetwork.liquid => context.loc.exchangeBitcoinWalletsLiquidAddressLabel,
};

class _Message extends StatelessWidget {
  final String text;
  final ({String label, VoidCallback onPressed})? action;

  const _Message({required this.text, this.action});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          BullText(
            text,
            style: context.bullType.body.copyWith(
              color: context.appColors.error,
            ),
          ),
          if (action case final action?) ...[
            const SizedBox(height: 16),
            BullButton.secondary(
              label: action.label,
              onPressed: action.onPressed,
            ),
          ],
        ],
      ),
    ),
  );
}

/// Prototype `ex-payout-edit`: one rail's address, closed once the exchange
/// confirms the save or the delete.
class _WalletEditView extends StatefulWidget {
  final BtcNetwork type;
  final DefaultWalletsPayoutFields payoutFields;

  const _WalletEditView({required this.type, required this.payoutFields});

  @override
  State<_WalletEditView> createState() => _WalletEditViewState();
}

class _WalletEditViewState extends State<_WalletEditView> {
  bool _isValid = false;

  void _leave(WalletSlot? slot) {
    if (slot is SlotEditing) {
      context.read<DefaultWalletsBloc>().add(SlotCancelPressed(widget.type));
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    final bloc = context.read<DefaultWalletsBloc>();
    return BlocConsumer<DefaultWalletsBloc, DefaultWalletsState>(
      listenWhen: (previous, current) => _slotOf(previous) != _slotOf(current),
      listener: (context, state) {
        if (_slotOf(state) case SlotShowing(
          notice: SlotNoticeSaved() || SlotNoticeUnset(),
        )) {
          Navigator.of(context).pop();
        }
      },
      builder: (context, state) {
        final slot = _slotOf(state);
        final ready = state is WalletsReady ? state : null;
        final savedAddress = ready?.saved.getWallet(type)?.address ?? '';
        final mutating = slot != null && slotMutating(slot);
        final value = switch (slot) {
          null || SlotShowing() || SlotUnsetting() => savedAddress,
          SlotEditing(:final draft) ||
          SlotChecking(:final draft) ||
          SlotSaving(:final draft) => draft,
          SlotVerifying(:final intent) ||
          SlotUnverified(:final intent) => switch (intent) {
            SlotSaveIntent(:final draft) => draft,
            SlotUnsetIntent() => savedAddress,
          },
        };
        final anyMutating = ready?.slots.mutating ?? true;
        return PopScope(
          canPop: !mutating,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop && slot is SlotEditing) {
              bloc.add(SlotCancelPressed(type));
            }
          },
          child: ExchangeDefaultWalletEditPage(
            title: _addressTitle(context, type),
            busy: slot is SlotUnsetting || slot is SlotVerifying,
            onBack: () {
              if (!mutating) _leave(slot);
            },
            field: widget.payoutFields.buildField(
              type: type,
              value: value,
              hint: context.loc.exchangeBitcoinWalletsEnterAddressHint,
              enabled: !mutating && ready != null,
              onChanged: (text) {
                setState(() => _isValid = false);
                bloc.add(SlotTyped(type, text));
              },
              onValidationChanged: (isValid) {
                if (_isValid != isValid) setState(() => _isValid = isValid);
              },
            ),
            problem: switch (slot) {
              SlotEditing(:final problem?) => problem.toTranslated(context),
              SlotUnverified(:final intent) => switch (intent) {
                SlotSaveIntent() =>
                  context.loc.exchangeBitcoinWalletsSaveOutcomeUnknown,
                SlotUnsetIntent() =>
                  context.loc.exchangeBitcoinWalletsUnsetOutcomeUnknown,
              },
              _ => null,
            },
            delete: savedAddress.isEmpty
                ? null
                : (
                    label: context.loc.exchangeDefaultWalletDelete,
                    onPressed: slot is SlotShowing && !anyMutating
                        ? () => bloc.add(SlotUnsetPressed(type))
                        : null,
                  ),
            cancelLabel: context.loc.cancel,
            onCancel: mutating ? null : () => _leave(slot),
            primary: switch (slot) {
              SlotUnverified() => (
                label: context.loc.exchangeBitcoinWalletsCheckAgain,
                onPressed: () => bloc.add(SlotVerifyRetryPressed(type)),
                loading: false,
              ),
              SlotChecking() || SlotSaving() => (
                label: context.loc.save,
                onPressed: null,
                loading: true,
              ),
              SlotEditing() when _isValid && !anyMutating => (
                label: context.loc.save,
                onPressed: () => bloc.add(SlotSavePressed(type)),
                loading: false,
              ),
              _ => (label: context.loc.save, onPressed: null, loading: false),
            },
          ),
        );
      },
    );
  }

  WalletSlot? _slotOf(DefaultWalletsState state) =>
      state is WalletsReady ? state.slots.of(widget.type) : null;
}
