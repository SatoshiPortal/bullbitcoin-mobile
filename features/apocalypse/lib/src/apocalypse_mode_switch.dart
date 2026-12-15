import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';
import 'apocalypse.dart';
import 'apocalypse_warning_overlay.dart';

/// Settings switch for toggling apocalypse mode when applicable.
class ApocalypseModeSwitch extends StatefulWidget {
  final Apocalypse apocalypse;

  const ApocalypseModeSwitch({super.key, required this.apocalypse});

  @override
  State<ApocalypseModeSwitch> createState() => _ApocalypseModeSwitchState();
}

class _ApocalypseModeSwitchState extends State<ApocalypseModeSwitch> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onChanged(BuildContext context, bool next) async {
    if (_busy) return;
    if (next) return _run(widget.apocalypse.turnOn);
    if (!widget.apocalypse.state.value.on) {
      return _run(widget.apocalypse.turnOff);
    }
    final loc = ApocalypseLocalizations.of(context);
    final confirmed = await BullBottomSheet.show<bool>(
      context: context,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ApocalypseSheetContent(
            title: loc.apocalypseTurnOffTitle,
            paragraphs: [
              (16.0, loc.apocalypseTurnOffBody1),
              (8.0, loc.apocalypseTurnOffBody2),
            ],
            actions: [
              Row(
                children: [
                  Expanded(
                    child: BullButton.secondary(
                      label: loc.apocalypseTurnOffCancel,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const Gap(12),
                  Expanded(
                    child: BullButton.primary(
                      label: loc.apocalypseTurnOffConfirm,
                      onPressed: () => Navigator.of(context).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true && mounted) await _run(widget.apocalypse.turnOff);
  }

  @override
  Widget build(BuildContext context) {
    final loc = ApocalypseLocalizations.of(context);
    return ValueListenableBuilder<ApocalypseState>(
      valueListenable: widget.apocalypse.state,
      builder: (context, state, _) {
        if (!state.applies) {
          return const SizedBox.shrink();
        }
        return MergeSemantics(
          child: BullSettingsEntryItem(
            icon: Icons.warning_amber_rounded,
            title: loc.apocalypseModeTitle,
            subtitle: state.on
                ? loc.apocalypseModeOnSubtitle
                : (state.preparing
                      ? loc.apocalypseModePreparingSubtitle
                      : loc.apocalypseModeOffSubtitle),
            trailing: BullSwitch(
              value: state.on || state.preparing,
              onChanged: _busy ? null : (v) => _onChanged(context, v),
            ),
          ),
        );
      },
    );
  }
}
