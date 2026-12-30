import 'package:bull_exchange/src/buy/buy_payout_method_label.dart';
import 'package:bull_exchange/src/buy/presentation/buy_flow.dart'
    show BuyPayoutWallet;
import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_payout_field.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_exchange/src/widgets/flow_option.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullIcon,
        BullListGroup,
        BullListRow,
        BullListRowDensity,
        BullPageShell,
        BullSpacing,
        BullSwitch,
        Gap;
import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';

/// Where every run pays out: one of the app's wallets as in Buy, a Lightning address (the saved one or typed), or an external Bitcoin address. The choice, the typed text and its validation live here until Next sends the payout.
class DcaPayoutView extends StatefulWidget {
  const DcaPayoutView({
    super.key,
    required this.pick,
    required this.payoutField,
    required this.onEvent,
  });

  final DcaPayoutPick pick;
  final ExchangePayoutField payoutField;
  final void Function(DcaFlowEvent event) onEvent;

  @override
  State<DcaPayoutView> createState() => _DcaPayoutViewState();
}

@immutable
sealed class _Choice {
  const _Choice();
}

final class _AppWallet extends _Choice {
  final BuyPayoutWallet wallet;

  const _AppWallet(this.wallet);
}

final class _LightningAddress extends _Choice {
  const _LightningAddress();
}

final class _ExternalBitcoin extends _Choice {
  const _ExternalBitcoin();
}

class _DcaPayoutViewState extends State<DcaPayoutView> {
  _Choice? _choice;
  bool _choiceMissing = false;
  String _lightningInput = '';
  String? _validatedLightning;
  bool _useDefaultLightning = false;
  String _bitcoinInput = '';
  String? _validatedBitcoin;

  void _choose(_Choice choice) => setState(() {
    _choice = choice;
    _choiceMissing = false;
  });

  /// What Next sends; null while the chosen address is not valid yet.
  DcaFlowEvent? get _next => switch (_choice) {
    null => null,
    _AppWallet(:final wallet) => DcaWalletChosen(wallet),
    _LightningAddress() => switch (_validatedLightning) {
      final address? => DcaPayoutChosen(
        DcaPayout(BtcNetwork.lightning, address),
      ),
      null => null,
    },
    _ExternalBitcoin() => switch (_validatedBitcoin) {
      final address? => DcaPayoutChosen(DcaPayout(BtcNetwork.bitcoin, address)),
      null => null,
    },
  };

  Widget _walletOption(BuyPayoutWallet wallet, {required bool enabled}) =>
      flowOption(
        context,
        title: wallet.displayLabel(context),
        description: buyPayoutMethodLabel(
          context,
          isLiquid: wallet.rail == BtcNetwork.liquid,
        ),
        leading: ExchangeRailMarker(wallet.rail),
        selected: switch (_choice) {
          _AppWallet(wallet: final chosen) => chosen == wallet,
          _LightningAddress() || _ExternalBitcoin() || null => false,
        },
        enabled: enabled,
        onTap: () => _choose(_AppWallet(wallet)),
      );

  @override
  Widget build(BuildContext context) {
    final pick = widget.pick;
    final dca = pick.open.context;
    final resolving = pick.resolving != null;
    final choice = _choice;
    final next = _next;
    final problem = _choiceMissing
        ? context.loc.dcaPayoutChoiceMissing
        : pick.addressUnavailable && choice is _AppWallet
        ? context.loc.buyPayoutAddressUnavailable
        : null;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: BullPageShell(
        collapsingTitle: context.loc.exchangeSendBitcoinTo,
        onBack: () => widget.onEvent(const DcaBackPressed()),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullListGroup(
              children: [
                for (final wallet in dca.wallets)
                  if (wallet.rail == BtcNetwork.bitcoin)
                    _walletOption(wallet, enabled: !resolving),
                flowOption(
                  context,
                  title: context.loc.dcaWalletTypeLightning,
                  description: switch (dca.defaultLightningAddress) {
                    final saved? => context.loc.exchangeYourDefault(saved),
                    null => context.loc.dcaWalletLightningSubtitle,
                  },
                  leading: const ExchangeRailMarker(BtcNetwork.lightning),
                  selected: choice is _LightningAddress,
                  enabled: !resolving,
                  onTap: () => _choose(const _LightningAddress()),
                ),
                for (final wallet in dca.wallets)
                  if (wallet.rail == BtcNetwork.liquid)
                    _walletOption(wallet, enabled: !resolving),
                flowOption(
                  context,
                  title: context.loc.buyConfirmExternalWallet,
                  description: context.loc.dcaWalletBitcoinSubtitle,
                  leading: const BullIcon(Icons.content_paste),
                  selected: choice is _ExternalBitcoin,
                  enabled: !resolving,
                  onTap: () => _choose(const _ExternalBitcoin()),
                ),
              ],
            ),
            ...switch (choice) {
              _LightningAddress() => _lightningFields(
                context,
                dca.defaultLightningAddress,
              ),
              _ExternalBitcoin() => [
                const Gap(BullSpacing.sm),
                widget.payoutField(
                  value: _bitcoinInput,
                  label: context.loc.dcaEnterBitcoinAddressLabel,
                  hint: context.loc.exchangeBitcoinWalletsEnterAddressHint,
                  type: BtcNetwork.bitcoin,
                  enabled: true,
                  onChanged: (value) => setState(() {
                    _bitcoinInput = value;
                    _validatedBitcoin = null;
                  }),
                  onValidated: (value) =>
                      setState(() => _validatedBitcoin = value),
                ),
              ],
              _AppWallet() || null => const <Widget>[],
            },
          ],
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (problem != null) ...[
              ExchangeAmountProblem(problem),
              const Gap(BullSpacing.xs),
            ],
            BullButton.primary(
              label: context.loc.dcaWalletSelectionContinueButton,
              uppercase: true,
              loading: resolving,
              onPressed: resolving || (choice != null && next == null)
                  ? null
                  : () {
                      if (next == null) {
                        setState(() => _choiceMissing = true);
                      } else {
                        widget.onEvent(next);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _lightningFields(BuildContext context, String? saved) => [
    if (saved != null)
      BullListRow(
        title: context.loc.dcaUseDefaultLightningAddress,
        density: BullListRowDensity.compact,
        trailing: BullSwitch(
          value: _useDefaultLightning,
          semanticLabel: context.loc.dcaUseDefaultLightningAddress,
          onChanged: (value) => setState(() {
            _useDefaultLightning = value;
            if (value) {
              if (_lightningInput != saved) _validatedLightning = null;
              _lightningInput = saved;
            }
          }),
        ),
      ),
    const Gap(BullSpacing.sm),
    widget.payoutField(
      value: _lightningInput,
      label: context.loc.dcaEnterLightningAddressLabel,
      hint: context.loc.limitOrdersLightningAddressHint,
      type: BtcNetwork.lightning,
      enabled: !_useDefaultLightning,
      onChanged: (value) => setState(() {
        _lightningInput = value;
        _validatedLightning = null;
      }),
      onValidated: (value) => setState(() => _validatedLightning = value),
    ),
  ];
}
