import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import 'sp_header_validation_page.dart';

/// The read-only network in the server sheet: fixed once the wallet exists,
/// since another network would be another wallet.
class SpSettingsNetwork extends StatelessWidget {
  final String network;
  final String label;
  final String helperText;

  const SpSettingsNetwork({
    super.key,
    required this.network,
    required this.label,
    required this.helperText,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      BullSummaryRow.text(label: label, value: network, divider: false),
      Text(
        helperText,
        style: context.bullType.caption.copyWith(color: context.bull.textMuted),
      ),
    ],
  );
}

/// Silent Payments settings (prototype `sp-settings`): one row per setting,
/// each opening its sheet or dialog, and deletion at the foot.
class SpSettingsPage extends StatelessWidget {
  final int minScanAmountSat;
  final bool autoScanEnabled;
  final ValueChanged<bool>? onAutoScanChanged;
  final SpHeaderValidationDisplay headerValidationStatus;
  final VoidCallback onBack;
  final VoidCallback? onServers;
  final VoidCallback? onMinScan;
  final VoidCallback onScan;
  final VoidCallback onHeaderValidation;
  final VoidCallback? onClear;
  final VoidCallback onConsole;
  final VoidCallback? onDelete;
  final bool isBusy;
  final String? error;

  const SpSettingsPage({
    super.key,
    required this.minScanAmountSat,
    required this.autoScanEnabled,
    required this.onAutoScanChanged,
    required this.headerValidationStatus,
    required this.onBack,
    required this.onServers,
    required this.onMinScan,
    required this.onScan,
    required this.onHeaderValidation,
    required this.onClear,
    required this.onConsole,
    required this.onDelete,
    this.isBusy = false,
    this.error,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = SilentLocalizations.of(context);
    final delete = onDelete;
    final minScanValue = loc.silentMinScanAmountValue(
      bullSatsMagnitude(minScanAmountSat, BitcoinUnit.sats, loc.localeName),
    );
    return BullPageShell(
      title: loc.silentNetworkName,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: isBusy),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullListGroup(
            children: [
              BullListRow(
                title: loc.silentSettingsBackendConfig,
                subtitle: loc.silentServerSettingsSubtitle,
                onTap: onServers,
                enabled: onServers != null,
                density: BullListRowDensity.standard,
              ),
              // A trailing widget drops the row's own button role: restore it.
              MergeSemantics(
                child: Semantics(
                  button: true,
                  enabled: onMinScan != null,
                  child: BullListRow(
                    title: loc.silentMinScanAmount,
                    // A short value as trailing text keeps the title on one line
                    // and the chevron in line with the other rows; `value` would
                    // take half the row.
                    trailing: Text(
                      minScanValue,
                      style: context.bullType.label.copyWith(
                        color: colors.text,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    showChevron: true,
                    onTap: onMinScan,
                    enabled: onMinScan != null,
                  ),
                ),
              ),
              BullListRow(
                title: loc.silentAutoScanEntry,
                subtitle: autoScanEnabled
                    ? loc.silentAutoScanOnSubtitle
                    : loc.silentAutoScanOffSubtitle,
                trailing: BullSwitch(
                  value: autoScanEnabled,
                  onChanged: onAutoScanChanged,
                  semanticLabel: loc.silentAutoScanEntry,
                ),
              ),
              // The wallet's status line leads to header validation while that
              // is not valid, so the scanner keeps an entry of its own here.
              BullListRow(title: loc.silentScan, onTap: onScan),
              BullListRow(
                title: loc.silentHeaderValidationTitle,
                subtitle: headerValidationStatus.label(loc),
                trailing: BullStatusDot(tone: headerValidationStatus.tone),
                showChevron: true,
                onTap: onHeaderValidation,
              ),
              BullListRow(
                title: loc.silentClearScanStateEntry,
                subtitle: loc.silentClearScanStateSubtitle,
                onTap: onClear,
                enabled: onClear != null,
              ),
              BullListRow(
                title: loc.silentNotificationsDebug,
                onTap: onConsole,
              ),
            ],
          ),
          if (error case final message?) ...[
            const Gap(BullSpacing.md),
            BullText(
              message,
              role: BullTextRole.body,
              fontWeight: FontWeight.w500,
              color: colors.error,
              textAlign: TextAlign.center,
              maxLines: 5,
            ),
          ],
          const Gap(BullSpacing.lg),
        ],
      ),
      footer: delete == null
          ? Semantics(
              button: true,
              enabled: false,
              child: SizedBox(
                height: BullSizes.touchTarget,
                child: Center(
                  child: Text(
                    loc.silentDeleteWalletEntry,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
            )
          : BullTextLink(
              text: loc.silentDeleteWalletEntry,
              onTap: delete,
              tone: BullStatusTone.error,
              textAlign: TextAlign.center,
              bold: true,
            ),
    );
  }
}

/// Minimum scan amount (prototype `sp-minscan`): the amount in sats, what it
/// trades off, and Save, which is offered only for a valid new amount.
class SpMinScanAmountSheet extends StatefulWidget {
  final String title;
  final int initialAmount;
  final String unitLabel;
  final List<String> notes;
  final String saveLabel;
  final bool Function(int amount) isValid;
  final ValueChanged<int> onSave;

  const SpMinScanAmountSheet({
    super.key,
    required this.title,
    required this.initialAmount,
    required this.unitLabel,
    required this.notes,
    required this.saveLabel,
    required this.isValid,
    required this.onSave,
  });

  @override
  State<SpMinScanAmountSheet> createState() => _SpMinScanAmountSheetState();
}

class _SpMinScanAmountSheetState extends State<SpMinScanAmountSheet> {
  late String _text = '${widget.initialAmount}';

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final parsed = int.tryParse(_text);
    final canSave =
        parsed != null &&
        parsed != widget.initialAmount &&
        widget.isValid(parsed);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.xs,
        BullSpacing.page,
        BullSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              widget.title,
              style: type.sheetTitle.copyWith(color: colors.text),
            ),
          ),
          const Gap(BullSpacing.md),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  label: widget.title,
                  child: BullInputText(
                    value: _text,
                    digitsOnly: true,
                    maxLines: 1,
                    onChanged: (value) => setState(() => _text = value),
                  ),
                ),
              ),
              const Gap(BullSpacing.sm),
              Text(
                widget.unitLabel,
                style: type.caption.copyWith(color: colors.textMuted),
              ),
            ],
          ),
          for (final note in widget.notes) ...[
            const Gap(BullSpacing.xs),
            Text(note, style: type.caption.copyWith(color: colors.textMuted)),
          ],
          const Gap(BullSpacing.md),
          BullButton.primary(
            label: widget.saveLabel,
            uppercase: true,
            onPressed: canSave ? () => widget.onSave(parsed) : null,
          ),
        ],
      ),
    );
  }
}

/// The Silent Payments notification log for debugging, newest first, with
/// Clear.
class SpNotificationsSheet extends StatelessWidget {
  final String title;
  final String emptyLabel;
  final String clearLabel;
  final List<String> lines;
  final VoidCallback? onClear;

  const SpNotificationsSheet({
    super.key,
    required this.title,
    required this.emptyLabel,
    required this.clearLabel,
    required this.lines,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.xs,
        BullSpacing.page,
        BullSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: type.sheetTitle.copyWith(color: colors.text),
                  ),
                ),
              ),
              BullButton.secondary(
                size: BullButtonSize.small,
                compact: true,
                label: clearLabel,
                onPressed: onClear,
                textStyle: type.caption,
              ),
            ],
          ),
          const Gap(BullSpacing.md),
          SizedBox(
            height: 320,
            child: lines.isEmpty
                ? Center(
                    child: Text(
                      emptyLabel,
                      style: type.label.copyWith(
                        fontWeight: FontWeight.w400,
                        color: colors.textMuted,
                      ),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    itemCount: lines.length,
                    itemBuilder: (context, i) => Text(
                      lines[lines.length - 1 - i],
                      style: type.mono.copyWith(color: colors.onSurface),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
