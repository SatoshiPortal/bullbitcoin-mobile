import '../generated/l10n/exchange_localizations.dart'
    show ExchangeLocalizations;

import 'package:bull_ui/bull_ui.dart';

import 'exchange_failure_panel.dart';

typedef _KycFailure = ({
  String? message,
  VoidCallback onClose,
  VoidCallback onRetry,
});

/// Native presentation for a host that supplies the verification body.
final class ExchangeKycPage extends StatelessWidget {
  final bool _loading;
  final Widget? _body;
  final _KycFailure? _failure;

  const ExchangeKycPage.loading({super.key})
    : _loading = true,
      _body = null,
      _failure = null;

  const ExchangeKycPage.failure({
    String? message,
    required VoidCallback onClose,
    required VoidCallback onRetry,
    super.key,
  }) : _loading = false,
       _body = null,
       _failure = (message: message, onClose: onClose, onRetry: onRetry);

  const ExchangeKycPage.ready({required Widget this._body, super.key})
    : _loading = false,
      _failure = null;

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullFadingLinearProgress(trigger: _loading),
          Expanded(
            child: switch (_failure) {
              final failure? => ExchangeFailurePanel(
                message: failure.message ?? loc.oopsSomethingWentWrong,
                retryLabel: loc.exchangeKycRetry,
                onClose: failure.onClose,
                onRetry: failure.onRetry,
              ),
              null => _body ?? const SizedBox.shrink(),
            },
          ),
        ],
      ),
    );
  }
}
