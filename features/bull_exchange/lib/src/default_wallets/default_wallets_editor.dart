import 'package:bull_ui/pages.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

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
      WalletsLoading() => const ExchangeWalletsLoading(),
      WalletsLoadFailed() => ExchangeWalletsMessage(
        text: context.loc.exchangeBitcoinWalletsLoadFailed,
        action: (
          label: context.loc.retry,
          onPressed: () => context.read<DefaultWalletsBloc>().add(
            const WalletsRetryPressed(),
          ),
        ),
      ),
      WalletsSessionEnded() => ExchangeWalletsMessage(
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
      bitcoin: _WalletAddressField(
        payoutFields: payoutFields,
        ready: ready,
        type: BtcNetwork.bitcoin,
        label: context.loc.exchangeBitcoinWalletsBitcoinAddressLabel,
      ),
      lightning: _WalletAddressField(
        payoutFields: payoutFields,
        ready: ready,
        type: BtcNetwork.lightning,
        label: context.loc.exchangeBitcoinWalletsLightningAddressLabel,
      ),
      liquid: _WalletAddressField(
        payoutFields: payoutFields,
        ready: ready,
        type: BtcNetwork.liquid,
        label: context.loc.exchangeBitcoinWalletsLiquidAddressLabel,
      ),
      footer: builder?.call(context, ready.saved, (
        isLoading: false,
        isSaving: ready.slots.mutating,
        isEditing: BtcNetwork.values.any(
          (n) => ready.slots.of(n) is! SlotShowing,
        ),
      )),
    );
  }
}

class _WalletAddressField extends StatefulWidget {
  final BtcNetwork type;
  final String label;
  final WalletsReady ready;
  final DefaultWalletsPayoutFields payoutFields;

  const _WalletAddressField({
    required this.type,
    required this.label,
    required this.ready,
    required this.payoutFields,
  });

  @override
  State<_WalletAddressField> createState() => _WalletAddressFieldState();
}

class _WalletAddressFieldState extends State<_WalletAddressField> {
  bool _isValid = false;

  @override
  Widget build(BuildContext context) {
    final type = widget.type;
    final ready = widget.ready;
    final slot = ready.slots.of(type);
    final bloc = context.read<DefaultWalletsBloc>();
    final savedAddress = ready.saved.getWallet(type)?.address ?? '';
    final value = switch (slot) {
      SlotShowing() || SlotUnsetting() => savedAddress,
      SlotEditing(:final draft) ||
      SlotChecking(:final draft) ||
      SlotSaving(:final draft) => draft,
      SlotVerifying(:final intent) ||
      SlotUnverified(:final intent) => switch (intent) {
        SlotSaveIntent(:final draft) => draft,
        SlotUnsetIntent() => savedAddress,
      },
    };

    final saving = slot is SlotChecking || slot is SlotSaving;
    final editing = slot is SlotEditing;
    return ExchangeWalletField(
      label: widget.label,
      destination: widget.payoutFields.buildField(
        type: type,
        value: value,
        hint: context.loc.exchangeBitcoinWalletsEnterAddressHint,
        enabled: !slotMutating(slot),
        onChanged: (text) {
          setState(() => _isValid = false);
          bloc.add(SlotTyped(type, text));
        },
        onValidationChanged: (isValid) {
          if (_isValid != isValid) setState(() => _isValid = isValid);
        },
      ),
      delete: savedAddress.isNotEmpty && slot is SlotShowing
          ? (
              label: context.loc.delete,
              onPressed: ready.slots.mutating
                  ? null
                  : () => bloc.add(SlotUnsetPressed(type)),
            )
          : null,
      cancel: editing || saving
          ? (
              label: context.loc.cancel,
              onPressed: editing
                  ? () => bloc.add(SlotCancelPressed(type))
                  : null,
            )
          : null,
      save: editing || saving
          ? (
              label: context.loc.save,
              onPressed: editing && _isValid && !ready.slots.mutating
                  ? () => bloc.add(SlotSavePressed(type))
                  : null,
            )
          : null,
      saving: saving,
      checkingOutcome: slot is SlotUnsetting || slot is SlotVerifying,
      error: switch (slot) {
        SlotEditing(:final problem) => problem?.toTranslated(context),
        SlotUnverified(:final intent) => switch (intent) {
          SlotSaveIntent() =>
            context.loc.exchangeBitcoinWalletsSaveOutcomeUnknown,
          SlotUnsetIntent() =>
            context.loc.exchangeBitcoinWalletsUnsetOutcomeUnknown,
        },
        _ => null,
      },
      checkAgain: slot is SlotUnverified
          ? (
              label: context.loc.exchangeBitcoinWalletsCheckAgain,
              onPressed: () => bloc.add(SlotVerifyRetryPressed(type)),
            )
          : null,
    );
  }
}
