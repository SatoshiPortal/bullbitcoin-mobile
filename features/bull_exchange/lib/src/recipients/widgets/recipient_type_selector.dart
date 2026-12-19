import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/recipient_type_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart' show BullDropdown, BullPickerItem;

class RecipientTypeSelector extends StatelessWidget {
  const RecipientTypeSelector({
    super.key,
    this.selectedJurisdiction,
    required this.selectedType,
    required this.onTypeSelected,
  });

  final Jurisdiction? selectedJurisdiction;
  final RecipientType? selectedType;
  final Function(RecipientType) onTypeSelected;

  @override
  Widget build(BuildContext context) {
    // Get the possible recipient types based on the selected jurisdiction
    final options = context.select(
      (RecipientsBloc bloc) => switch (selectedJurisdiction) {
        null => <RecipientType>{},
        final jurisdiction => bloc.state.recipientTypesForJurisdiction(
          jurisdiction,
        ),
      },
    );

    // Prototype `ex-recipient`: a Method row under Country, listing only
    // that country's methods; the form below follows the pick.
    return BullDropdown<RecipientType>(
      caption: context.loc.recipientsMethod,
      sheetTitle: context.loc.recipientsChooseMethod,
      hint: context.loc.recipientsChooseMethod,
      items: [
        for (final type in options)
          BullPickerItem(value: type, label: type.label(context)),
      ],
      value: selectedType,
      onChanged: options.isEmpty ? null : onTypeSelected,
    );
  }
}
