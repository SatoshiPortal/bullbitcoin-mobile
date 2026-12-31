import 'package:exchange/exchange.dart' show RecipientField;
import 'package:bull_exchange/src/recipients/widgets/recipient_server_field_error.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/cop_document_type_label.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_forms/cop_holder_fields.dart';
import 'package:bull_exchange/src/recipients/widgets/recipient_form_continue_button.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/presentation/models/cop_bank_account_type.dart';
import 'package:bull_exchange/src/recipients/presentation/models/cop_bank_institution.dart';
import 'package:bull_exchange/src/recipients/presentation/models/cop_document_type.dart';
import 'package:bull_exchange/src/recipients/presentation/models/recipient_form_data_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullDropdown,
        BullPickerItem,
        BullSectionHeader,
        BullSegmented,
        BullSpacing,
        Gap,
        BullTextFormField;

class BankAccountCopForm extends StatefulWidget {
  const BankAccountCopForm({super.key, this.hookError});

  final String? hookError;

  @override
  BankAccountCopFormState createState() => BankAccountCopFormState();
}

class BankAccountCopFormState extends State<BankAccountCopForm> {
  final _formKey = GlobalKey<FormState>();
  final FocusNode _accountNumberFocusNode = FocusNode();
  final FocusNode _documentIdFocusNode = FocusNode();
  final FocusNode _labelFocusNode = FocusNode();
  CopBankInstitution? _institutionNumber;
  CopBankAccountType _accountType = CopBankAccountType.savings;
  String _accountNumber = '';
  CopDocumentType _documentType = CopDocumentType.cc;
  String _documentId = '';
  CopHolderFormData _holder = const CopIndividualFormData(
    firstName: '',
    lastName: '',
  );
  String _email = '';
  String _label = '';

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _accountNumberFocusNode.dispose();
    _documentIdFocusNode.dispose();
    _labelFocusNode.dispose();
    super.dispose();
  }

  void _submitForm() {
    if (_formKey.currentState?.validate() ?? false) {
      final formData = PseColombiaFormDataModel(
        bankCode: _institutionNumber!.code,
        accountType: _accountType.value,
        bankAccount: _accountNumber,
        documentType: _documentType.value,
        documentId: _documentId,
        holder: _holder,
        email: _email,
        label: _label.isEmpty ? null : _label,
      );

      context.read<RecipientsBloc>().add(RecipientsEvent.added(formData));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.disabled,
      child: Column(
        crossAxisAlignment: .start,
        mainAxisSize: .min,
        children: [
          // Institution Number Dropdown
          BullDropdown<CopBankInstitution?>(
            label: context.loc.recipientsFieldBankInstitution,
            sheetTitle: context.loc.recipientsFieldBankInstitution,
            value: _institutionNumber,
            onChanged: (value) {
              setState(() {
                _institutionNumber = value;
              });
            },
            validator: (v) => (v == null)
                ? context.loc.recipientsValidationBankInstitution
                : null,
            items: [
              BullPickerItem<CopBankInstitution?>(
                value: null,
                label: context.loc.recipientsFieldBankInstitutionPlaceholder,
              ),
              for (final institution in CopBankInstitution.values)
                BullPickerItem<CopBankInstitution?>(
                  value: institution,
                  label: switch (institution) {
                    CopBankInstitution.bancolombia =>
                      'Bancolombia (${institution.code})',
                  },
                ),
            ],
          ),
          const Gap(12.0),
          BullSectionHeader(title: context.loc.recipientsFieldAccountType),
          const Gap(BullSpacing.sm),
          BullSegmented(
            items: CopBankAccountType.values.map((type) => type.name).toSet(),
            initialValue: _accountType.name,
            outlined: true,
            fitLabels: true,
            labelBuilder: (name) =>
                switch (CopBankAccountType.values.byName(name)) {
                  CopBankAccountType.savings =>
                    context.loc.recipientsAccountTypeSavings,
                  CopBankAccountType.checking =>
                    context.loc.recipientsAccountTypeChecking,
                },
            onSelected: (name) => setState(() {
              _accountType = CopBankAccountType.values.byName(name);
            }),
          ),
          const Gap(12.0),
          BullTextFormField(
            labelText: context.loc.recipientsFieldBankAccountNumber,
            errorText: context.recipientServerFieldError(
              RecipientField.bankAccount,
            ),
            hintText: context.loc.recipientsFieldBankAccountNumberHint,
            focusNode: _accountNumberFocusNode,
            autofocus: true,
            textInputAction: .next,
            onFieldSubmitted: (_) => _documentIdFocusNode.requestFocus(),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? context.loc.recipientsValidationFieldRequired
                : null,
            onChanged: (value) {
              setState(() {
                _accountNumber = value;
              });
            },
          ),
          const Gap(12.0), // Account Type Dropdown
          BullDropdown<CopDocumentType>(
            label: context.loc.recipientsFieldDocumentType,
            sheetTitle: context.loc.recipientsFieldDocumentType,
            value: _documentType,
            onChanged: (value) {
              setState(() {
                _documentType = value;
              });
            },
            items: [
              for (final type in CopDocumentType.values)
                BullPickerItem(
                  value: type,
                  label: copDocumentTypeLabel(context, type),
                ),
            ],
          ),
          const Gap(12.0),
          BullTextFormField(
            labelText: copDocumentTypeRecipientNumberLabel(
              context,
              _documentType,
            ),
            hintText: context.loc.recipientsFieldDocumentNumberHint,
            errorText: context.recipientServerFieldError(
              RecipientField.documentId,
            ),
            focusNode: _documentIdFocusNode,
            textInputAction: .next,
            onFieldSubmitted: (_) => FocusScope.of(context).nextFocus(),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? context.loc.recipientsValidationFieldRequired
                : null,
            onChanged: (value) {
              setState(() {
                _documentId = value;
              });
            },
          ),
          const Gap(12.0),
          CopHolderFields(
            onChanged: (holder, email) {
              _holder = holder;
              _email = email;
            },
            onDone: _labelFocusNode.requestFocus,
          ),
          const Gap(12.0),
          BullTextFormField(
            labelText: context.loc.recipientsLabelOptional,
            errorText: context.recipientServerFieldError(RecipientField.label),
            hintText: context.loc.recipientsLabelHint,
            focusNode: _labelFocusNode,
            textInputAction: .done,
            onFieldSubmitted: (_) => _submitForm(),
            validator: null,
            onChanged: (value) {
              setState(() {
                _label = value;
              });
            },
          ),
          const Gap(24.0),
          RecipientFormContinueButton(
            onPressed: _submitForm,
            hookError: widget.hookError,
            shownFields: const {
              RecipientField.bankAccount,
              RecipientField.documentId,
              RecipientField.label,
              RecipientField.name,
              RecipientField.lastname,
              RecipientField.corporateName,
              RecipientField.email,
            },
          ),
        ],
      ),
    );
  }
}
