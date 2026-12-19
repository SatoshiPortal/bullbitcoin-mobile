import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_ui/bull_ui.dart' show BullSnackBar, BullStackAction;
import 'package:bull_ui/pages.dart' show ExchangeExplainerPage;

import '../../../generated/l10n/exchange_localizations.dart';

class ExchangeSupportLoginView extends StatefulWidget {
  final Future<Result<void, ExchangeFailure>> Function(BuildContext) enable;
  final void Function(BuildContext) onLogin;
  final String Function(BuildContext) loginLabel;
  final String Function(BuildContext, ExchangeFailure) failureMessage;

  /// Leaves the screen. The route can be opened with nothing under it, so
  /// its host decides where Back goes.
  final VoidCallback onBack;

  const ExchangeSupportLoginView({
    super.key,
    required this.enable,
    required this.onLogin,
    required this.loginLabel,
    required this.failureMessage,
    required this.onBack,
  });

  @override
  State<ExchangeSupportLoginView> createState() =>
      _ExchangeSupportLoginViewState();
}

class _ExchangeSupportLoginViewState extends State<ExchangeSupportLoginView> {
  bool _busy = false;

  Future<void> _login() async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await widget.enable(context);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Ok():
        widget.onLogin(context);
      case Err(:final failure):
        BullSnackBar.show(
          context,
          message: widget.failureMessage(context, failure),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return ExchangeExplainerPage(
      title: loc.exchangeSupportChatTitle,
      headline: loc.exchangeSupportLoginHeadline,
      lines: [loc.exchangeSupportLoginChatRequired],
      onBack: widget.onBack,
      action: BullStackAction(
        label: widget.loginLabel(context),
        onPressed: _busy ? null : _login,
      ),
    );
  }
}
