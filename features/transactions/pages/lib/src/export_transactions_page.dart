import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ExportDateFieldData = ({
  String label,
  String? value,
  VoidCallback onTap,
  VoidCallback? onClear,
});

class ExportTransactionsPage extends StatelessWidget {
  const ExportTransactionsPage({
    super.key,
    required this.title,
    required this.description,
    required this.start,
    required this.end,
    required this.anyDateLabel,
    required this.exportLabel,
    required this.onBack,
    required this.onExport,
    required this.loading,
  });

  final String title;
  final String description;
  final ExportDateFieldData start;
  final ExportDateFieldData end;
  final String anyDateLabel;
  final String exportLabel;
  final VoidCallback onBack;
  final VoidCallback onExport;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullScaffold(
      appBar: SettingsPageBar(title: title, onBack: onBack),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                  vertical: BullSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    BullText(
                      description,
                      style: context.bullType.body.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const Gap(BullSpacing.lg),
                    BullListGroup(
                      children: [
                        _DateField(data: start, anyDateLabel: anyDateLabel),
                        _DateField(data: end, anyDateLabel: anyDateLabel),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.xs,
                BullSpacing.page,
                BullSpacing.lg,
              ),
              child: BullButton.primary(
                label: exportLabel,
                onPressed: loading ? null : onExport,
                loading: loading,
                uppercase: true,
                iconData: BullIcons.fileDownload,
                iconFirst: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom-sheet content for exporting transaction history as CSV over Activity.
///
/// The sheet words itself and opens its own date picker; the caller keeps the
/// chosen range and receives every change through [onChanged].
class ExportTransactionsSheet extends StatelessWidget {
  const ExportTransactionsSheet({
    super.key,
    required this.start,
    required this.end,
    required this.onChanged,
    required this.onExport,
    required this.loading,
  });

  final DateTime? start;
  final DateTime? end;
  final void Function(DateTime? start, DateTime? end) onChanged;
  final VoidCallback onExport;
  final bool loading;

  /// Presents the sheet over [context] with the app's sheet chrome.
  static Future<T?> show<T>({
    required BuildContext context,
    required WidgetBuilder builder,
  }) => BullBottomSheet.show<T>(
    context: context,
    child: Builder(builder: builder),
  );

  Future<void> _pick(BuildContext context, {required bool isStart}) async {
    final picked = await _pickExportDate(
      context,
      isStart: isStart,
      current: isStart ? start : end,
    );
    if (picked == null || !context.mounted) return;
    if (isStart) {
      onChanged(picked, end);
    } else {
      onChanged(start, picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    final format = MaterialLocalizations.of(context).formatShortDate;
    final start = this.start;
    final end = this.end;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          BullSpacing.page,
          BullSpacing.xs,
          BullSpacing.page,
          BullSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: .stretch,
          children: [
            Semantics(
              header: true,
              child: BullText(
                loc.transactionHistoryTitle,
                style: context.bullType.title,
              ),
            ),
            const Gap(BullSpacing.sm),
            BullListGroup(
              children: [
                _DateField(
                  data: (
                    label: loc.exportTransactionsStartDate,
                    value: start == null ? null : format(start),
                    onTap: () => _pick(context, isStart: true),
                    onClear: start == null ? null : () => onChanged(null, end),
                  ),
                  anyDateLabel: loc.exportTransactionsAnyDate,
                ),
                _DateField(
                  data: (
                    label: loc.exportTransactionsEndDate,
                    value: end == null ? null : format(end),
                    onTap: () => _pick(context, isStart: false),
                    onClear: end == null ? null : () => onChanged(start, null),
                  ),
                  anyDateLabel: loc.exportTransactionsAnyDate,
                ),
              ],
            ),
            const Gap(BullSpacing.lg),
            BullButton.primary(
              label: loc.exportTransactionsButton,
              onPressed: loading ? null : onExport,
              loading: loading,
              uppercase: true,
              iconData: BullIcons.fileDownload,
              iconFirst: true,
            ),
          ],
        ),
      ),
    );
  }
}

Future<DateTime?> _pickExportDate(
  BuildContext context, {
  required bool isStart,
  required DateTime? current,
}) {
  final now = DateTime.now();
  final loc = TransactionsLocalizations.of(context);
  final title = isStart
      ? loc.exportTransactionsStartDate
      : loc.exportTransactionsEndDate;
  var selected = current ?? now;
  return BullBottomSheet.show<DateTime>(
    context: context,
    child: SafeArea(
      top: false,
      child: StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.page,
            BullSpacing.sm,
            BullSpacing.page,
            BullSpacing.md,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: .stretch,
            children: [
              Semantics(
                header: true,
                child: BullText(title, style: sheetContext.bullType.title),
              ),
              CalendarDatePicker(
                initialDate: selected,
                firstDate: DateTime(2009),
                lastDate: now,
                onDateChanged: (date) => setSheetState(() => selected = date),
              ),
              const Gap(BullSpacing.sm),
              BullButton.primary(
                label: MaterialLocalizations.of(sheetContext).okButtonLabel,
                onPressed: () => Navigator.of(sheetContext).pop(selected),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DateField extends StatelessWidget {
  const _DateField({required this.data, required this.anyDateLabel});

  final ExportDateFieldData data;
  final String anyDateLabel;

  @override
  Widget build(BuildContext context) {
    final clear = data.onClear;
    return BullListRow(
      icon: BullIcons.calendarToday,
      title: data.label,
      value: data.value ?? anyDateLabel,
      onTap: data.onTap,
      showChevron: clear == null,
      trailing: clear == null
          ? null
          : BullInlineIconButton(
              icon: const BullIcon(BullIcons.close, size: 18),
              tooltip: MaterialLocalizations.of(context).clearButtonTooltip,
              onPressed: clear,
            ),
    );
  }
}
