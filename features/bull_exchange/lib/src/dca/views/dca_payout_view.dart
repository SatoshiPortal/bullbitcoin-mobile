import 'dart:async';

import 'package:bull_exchange/src/dca/presentation/dca_flow.dart';
import 'package:bull_exchange/src/default_wallets/default_wallets_router.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_payout_field.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_exchange/src/widgets/flow_option.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullListGroup,
        BullListRow,
        BullListRowDensity,
        BullNotice,
        BullPageShell,
        BullSpacing,
        BullSwitch,
        BullTextLink,
        Gap,
        bullShortIdentifier;
import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';

/// Where every run pays out: the exchange default wallet of the network,
/// a typed address, or a Lightning address (the saved one or typed). The
/// typed text and its validation live here until Continue sends the payout.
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

class _DcaPayoutViewState extends State<DcaPayoutView> {
  BtcNetwork? _network;
  bool _networkMissing = false;
  String _lightningInput = '';
  String? _validatedLightning;
  bool _useDefaultLightning = false;
  bool _useDefaultWallet = true;
  String _typedInput = '';
  String? _validatedTyped;

  void _selectNetwork(BtcNetwork? network) => setState(() {
    _network = network;
    _networkMissing = false;
    _useDefaultWallet = true;
    _typedInput = '';
    _validatedTyped = null;
  });

  @override
  Widget build(BuildContext context) {
    final dca = widget.pick.open.context;
    final network = _network;
    final defaultAddress = network == null
        ? null
        : dca.defaultAddressOf(network);
    final usesDefaultWallet = defaultAddress != null && _useDefaultWallet;
    final address = switch (network) {
      null => null,
      BtcNetwork.lightning => _validatedLightning,
      BtcNetwork.bitcoin ||
      BtcNetwork.liquid => usesDefaultWallet ? defaultAddress : _validatedTyped,
    };
    final defaultLightning = dca.defaultLightningAddress;
    void next() {
      if (network == null || address == null) {
        setState(() => _networkMissing = true);
        return;
      }
      widget.onEvent(
        DcaPayoutChosen(
          DcaPayout(
            network,
            address,
            isDefault: switch (network) {
              BtcNetwork.lightning => _useDefaultLightning,
              BtcNetwork.bitcoin || BtcNetwork.liquid => usesDefaultWallet,
            },
          ),
        ),
      );
    }

    String subtitle(BtcNetwork rail) => switch (rail) {
      BtcNetwork.lightning => switch (defaultLightning) {
        final saved? => context.loc.exchangeYourDefault(saved),
        null => context.loc.dcaWalletLightningSubtitle,
      },
      BtcNetwork.bitcoin || BtcNetwork.liquid => switch (dca.defaultAddressOf(
        rail,
      )) {
        final saved? => context.loc.exchangeYourDefault(
          bullShortIdentifier(saved),
        ),
        null => switch (rail) {
          BtcNetwork.liquid => context.loc.dcaWalletLiquidSubtitle,
          _ => context.loc.dcaWalletBitcoinSubtitle,
        },
      },
    };

    // Prototype `ex-dca-wallet`: the networks with the default wallet of
    // each, then the address of the one picked.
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
                for (final rail in const [
                  BtcNetwork.bitcoin,
                  BtcNetwork.lightning,
                  BtcNetwork.liquid,
                ])
                  flowOption(
                    context,
                    title: switch (rail) {
                      BtcNetwork.bitcoin => context.loc.dcaWalletTypeBitcoin,
                      BtcNetwork.lightning =>
                        context.loc.dcaWalletTypeLightning,
                      BtcNetwork.liquid => context.loc.dcaWalletTypeLiquid,
                    },
                    description: subtitle(rail),
                    leading: ExchangeRailMarker(rail),
                    selected: network == rail,
                    onTap: () => _selectNetwork(rail),
                  ),
              ],
            ),
            if (network == BtcNetwork.lightning) ...[
              if (defaultLightning != null)
                BullListRow(
                  title: context.loc.dcaUseDefaultLightningAddress,
                  density: BullListRowDensity.compact,
                  trailing: BullSwitch(
                    value: _useDefaultLightning,
                    semanticLabel: context.loc.dcaUseDefaultLightningAddress,
                    onChanged: (value) => setState(() {
                      _useDefaultLightning = value;
                      if (value) {
                        if (_lightningInput != defaultLightning) {
                          _validatedLightning = null;
                        }
                        _lightningInput = defaultLightning;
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
                onValidated: (value) =>
                    setState(() => _validatedLightning = value),
              ),
            ],
            if (network case final rail? when rail != BtcNetwork.lightning) ...[
              if (defaultAddress != null)
                BullListRow(
                  title: switch (rail) {
                    BtcNetwork.liquid => context.loc.dcaUseDefaultLiquidWallet,
                    BtcNetwork.bitcoin || BtcNetwork.lightning =>
                      context.loc.dcaUseDefaultBitcoinWallet,
                  },
                  density: BullListRowDensity.compact,
                  trailing: BullSwitch(
                    value: _useDefaultWallet,
                    onChanged: (value) =>
                        setState(() => _useDefaultWallet = value),
                  ),
                )
              else
                BullNotice(
                  body: switch (rail) {
                    BtcNetwork.liquid => context.loc.dcaNoDefaultLiquidWallet,
                    BtcNetwork.bitcoin || BtcNetwork.lightning =>
                      context.loc.dcaNoDefaultBitcoinWallet,
                  },
                ),
              if (!usesDefaultWallet) ...[
                const Gap(BullSpacing.sm),
                widget.payoutField(
                  value: _typedInput,
                  label: switch (rail) {
                    BtcNetwork.liquid => context.loc.dcaEnterLiquidAddressLabel,
                    BtcNetwork.bitcoin || BtcNetwork.lightning =>
                      context.loc.dcaEnterBitcoinAddressLabel,
                  },
                  hint: context.loc.exchangeBitcoinWalletsEnterAddressHint,
                  type: rail,
                  enabled: true,
                  onChanged: (value) => setState(() {
                    _typedInput = value;
                    _validatedTyped = null;
                  }),
                  onValidated: (value) =>
                      setState(() => _validatedTyped = value),
                ),
              ],
            ],
            const Gap(BullSpacing.md),
            Center(
              child: BullTextLink(
                text: context.loc.dcaManageDefaultWallets,
                bold: true,
                uppercase: true,
                onTap: () => unawaited(
                  DefaultWalletsNavigation.open(context).then(
                    (_) => widget.onEvent(const DcaDefaultWalletsReturned()),
                  ),
                ),
              ),
            ),
          ],
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_networkMissing) ...[
              ExchangeAmountProblem(context.loc.dcaNetworkValidationError),
              const Gap(BullSpacing.xs),
            ],
            BullButton.primary(
              label: context.loc.dcaWalletSelectionContinueButton,
              uppercase: true,
              onPressed: network != null && address == null ? null : next,
            ),
          ],
        ),
      ),
    );
  }
}
