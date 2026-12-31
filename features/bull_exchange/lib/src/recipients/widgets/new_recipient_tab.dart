import 'package:bull_exchange/src/exchange_l10n.dart';

import 'dart:async';

import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/widgets/jurisdiction_dropdown.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/bank_account_cop_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/bank_transfer_cad_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/bill_payment_cad_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/cbu_cvu_argentina_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/interac_email_cad_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/nequi_cop_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/sepa_eur_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/sinpe_iban_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/sinpe_movil_crc_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/spei_card_mxn_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/spei_clabe_mxn_form.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/spei_sms_mxn_form.dart';
import 'package:bull_exchange/src/recipients/widgets/recipient_type_selector.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/views/virtual_iban_onboarding_view.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullSpacing, BullThemeX, BullTypographyX, Gap;

class NewRecipientTab extends StatefulWidget {
  const NewRecipientTab({this.hookError, this.fixedRecipientType, super.key});

  final String? hookError;
  final RecipientType? fixedRecipientType;

  @override
  NewRecipientTabState createState() => NewRecipientTabState();
}

class NewRecipientTabState extends State<NewRecipientTab> {
  Jurisdiction? _selectedJurisdiction;
  RecipientType? _selectedRecipientType;
  StreamSubscription<RecipientsState>? stateSubscription;

  @override
  void initState() {
    super.initState();
    final bloc = context.read<RecipientsBloc>();
    _selectedJurisdiction = bloc.state.selectedJurisdiction;
    if (_selectedJurisdiction == null) {
      // Listen for state updates in case the tab is opened before
      // the preferred jurisdiction is loaded
      stateSubscription = bloc.stream.listen((state) {
        if (state.selectedJurisdiction != null &&
            _selectedJurisdiction == null) {
          setState(() {
            _selectedJurisdiction = state.selectedJurisdiction;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    stateSubscription?.cancel();
    super.dispose();
  }

  Future<void> _onTypeSelected(RecipientType type) async {
    final bloc = context.read<RecipientsBloc>();
    if (type != _selectedRecipientType) {
      bloc.add(const RecipientsEvent.newRecipientFormChanged());
    }
    setState(() => _selectedRecipientType = type);
    if (type != RecipientType.confidentialSepaEur ||
        bloc.state.confidentialSepaAvailability !=
            ConfidentialSepaAvailability.needsVirtualIban) {
      return;
    }

    final next = await VirtualIbanOnboardingView.showForWithdraw(context);
    if (!mounted) return;
    if (next == RecipientType.confidentialSepaEur) {
      bloc.add(const RecipientsEvent.virtualIbanActivated());
    }
    setState(() => _selectedRecipientType = next);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<RecipientsBloc>().state;
    final selectedType = widget.fixedRecipientType ?? _selectedRecipientType;
    if (widget.fixedRecipientType != null &&
        (!state.selectableRecipientTypes.contains(selectedType) ||
            (selectedType == RecipientType.confidentialSepaEur &&
                state.failedToLoadConfidentialSepaAvailability != null))) {
      return const SizedBox.shrink();
    }
    final header = <Widget>[
      if (widget.fixedRecipientType == null) ...[
        JurisdictionsDropdown(
          label: context.loc.recipientsCountry,
          sheetTitle: context.loc.recipientsCountry,
          selectedJurisdiction: _selectedJurisdiction,
          onChanged: (newJurisdiction) {
            if (newJurisdiction == null) return;
            if (newJurisdiction != _selectedJurisdiction) {
              context.read<RecipientsBloc>().add(
                const RecipientsEvent.newRecipientFormChanged(),
              );
            }
            setState(() {
              _selectedJurisdiction = newJurisdiction;
              // Reset selected type as well since for the possible types
              // depend on the selected jurisdiction
              _selectedRecipientType = null;
            });
          },
        ),
        const Gap(12.0),
        RecipientTypeSelector(
          selectedJurisdiction: _selectedJurisdiction,
          selectedType: _selectedRecipientType,
          onTypeSelected: _onTypeSelected,
        ),
      ],
      if (selectedType == RecipientType.confidentialSepaEur) ...[
        const Gap(BullSpacing.xs),
        Text(
          context.loc.recipientsTypeConfidentialSepaDescription,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
        ),
      ],
      const Gap(BullSpacing.lg),
    ];

    return switch (selectedType?.rail) {
      InteracEmailRail() => InteracEmailCadForm(
        header: header,
        hookError: widget.hookError,
      ),
      BillPaymentRail() => BillPaymentCadForm(
        header: header,
        hookError: widget.hookError,
      ),
      BankTransferCadRail() => BankTransferCadForm(
        header: header,
        hookError: widget.hookError,
      ),
      SepaRail() => SepaEurForm(header: header, hookError: widget.hookError),
      ConfidentialSepaRail() => SepaEurForm(
        header: header,
        hookError: widget.hookError,
        isConfidential: true,
      ),
      SpeiClabeRail() => SpeiClabeMxnForm(
        header: header,
        hookError: widget.hookError,
      ),
      SpeiSmsRail() => SpeiSmsMxnForm(
        header: header,
        hookError: widget.hookError,
      ),
      SpeiCardRail() => SpeiCardMxnForm(
        header: header,
        hookError: widget.hookError,
      ),
      SinpeIbanUsdRail() => SinpeIbanForm(
        header: header,
        recipientType: RecipientType.sinpeIbanUsd,
        hookError: widget.hookError,
      ),
      SinpeIbanCrcRail() => SinpeIbanForm(
        header: header,
        recipientType: RecipientType.sinpeIbanCrc,
        hookError: widget.hookError,
      ),
      SinpeMovilRail() => SinpeMovilCrcForm(
        header: header,
        hookError: widget.hookError,
      ),
      ArsBankTransferRail() => BankAccountArgentinaForm(
        header: header,
        hookError: widget.hookError,
      ),
      PseRail() => BankAccountCopForm(
        header: header,
        hookError: widget.hookError,
      ),
      NequiRail() => NequiCopForm(header: header, hookError: widget.hookError),
      null => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: header,
        ),
      ),
    };
  }
}
