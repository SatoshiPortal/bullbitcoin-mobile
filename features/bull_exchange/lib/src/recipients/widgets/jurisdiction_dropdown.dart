import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_ui/bull_ui.dart' show BullDropdown, BullPickerItem;
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/presentation/jurisdiction_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class JurisdictionsDropdown extends StatelessWidget {
  const JurisdictionsDropdown({
    super.key,
    required this.selectedJurisdiction,
    required this.onChanged,
    this.includeAllOption = false,
    this.caption,
    this.topDivider = true,
    this.sheetTitle,
  });

  final Jurisdiction? selectedJurisdiction;
  final void Function(Jurisdiction?) onChanged;
  final bool includeAllOption;

  /// Shown over the value, as the prototype's list-row pickers.
  final String? caption;

  /// False for the first row of a list, which has no hairline above.
  final bool topDivider;

  /// Opens the countries in a bottom sheet with this title.
  final String? sheetTitle;

  @override
  Widget build(BuildContext context) {
    final filters = context.select(
      (RecipientsBloc bloc) => bloc.state.allowedRecipientFilters,
    );
    final jurisdictions = filters.types
        .map((type) => type.jurisdiction)
        .toSet();

    return BullDropdown<Jurisdiction?>(
      caption: caption,
      topDivider: topDivider,
      sheetTitle: sheetTitle,
      value: selectedJurisdiction,
      onChanged: onChanged,
      items: [
        if (includeAllOption && jurisdictions.length > 1)
          BullPickerItem<Jurisdiction?>(
            value: null,
            label: context.loc.recipientsJurisdictionAll,
          ),
        for (final jurisdiction in jurisdictions)
          BullPickerItem<Jurisdiction?>(
            value: jurisdiction,
            label: jurisdiction.label(context),
          ),
      ],
    );
  }
}
