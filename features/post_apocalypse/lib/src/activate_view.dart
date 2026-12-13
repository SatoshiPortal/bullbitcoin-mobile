import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';

import 'domain/post_apocalypse_failure.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_l10n.dart';

/// Activation and active-status screen for the Post-Apocalypse wallet.
class ActivateView extends StatefulWidget {
  const ActivateView(
    this.facade,
    this.homePath, {
    super.key,
    this.isActive = false,
  });
  final PostApocalypse facade;
  final String homePath;
  final bool isActive;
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
        context.go(widget.homePath);
      case Err(:final failure):
        setState(() => _s = (busy: false, err: failure));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.paLoc;
    final err = switch ((widget.isActive, _s.err)) {
      (false, final f?) => context.errText(f),
      _ => null,
    };
    return SpSetupPage(
      title: l.activateTitle,
      isBusy: !widget.isActive && _s.busy,
      form: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.isActive ? l.activeMessage : l.activatePrompt,
            style: context.bullType.body,
          ),
          if (err != null) ...[
            const Gap(16),
            Text(
              err,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
          ],
          const Gap(24),
          BullButton.primary(
            label: widget.isActive ? l.doneButton : l.activateButton,
            loading: !widget.isActive && _s.busy,
            onPressed: widget.isActive
                ? () => context.go(widget.homePath)
                : (_s.busy ? null : _activate),
          ),
        ],
      ),
    );
  }
}
