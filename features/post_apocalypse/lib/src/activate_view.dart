import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

import 'data_backup_sheet.dart';
import 'domain/post_apocalypse_failure.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_l10n.dart';

/// Activation screen for the Post-Apocalypse wallet.
class ActivateView extends StatefulWidget {
  const ActivateView(
    this.facade,
    this.homePath, {
    super.key,
    this.dataBackupEnabled,
    this.openDataBackup,
  });

  final PostApocalypse facade;
  final String homePath;
  final bool? Function()? dataBackupEnabled;
  final Future<void> Function(BuildContext context)? openDataBackup;

  @override
  State<ActivateView> createState() => _ActivateViewState();
}

class _ActivateViewState extends State<ActivateView> {
  ({bool busy, PostApocalypseFailure? err}) _s = (busy: false, err: null);

  Future<void> _activate() async {
    if (_s.busy) return;
    setState(() => _s = (busy: true, err: null));
    final res = await widget.facade.activate();
    if (!mounted) return;
    switch (res) {
      case Ok():
        setState(() => _s = (busy: false, err: null));
        final open = widget.openDataBackup;
        if (widget.dataBackupEnabled?.call() == false && open != null) {
          final turnOn = await showDataBackupSheet(context);
          if (!mounted) return;
          if (turnOn) {
            await open(context);
            if (!mounted) return;
          }
        }
        context.go(widget.homePath);
      case Err(:final failure):
        setState(() => _s = (busy: false, err: failure));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.paLoc;
    final err = switch (_s.err) {
      final f? => context.errText(f),
      null => null,
    };
    return SpSetupPage(
      title: l.activateTitle,
      isBusy: _s.busy,
      form: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.activatePrompt, style: context.bullType.body),
          if (err != null) ...[
            const Gap(16),
            Text(
              err,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
          ],
          const Gap(24),
          BullButton.primary(
            label: l.activateButton,
            loading: _s.busy,
            onPressed: _s.busy ? null : _activate,
          ),
        ],
      ),
    );
  }
}
