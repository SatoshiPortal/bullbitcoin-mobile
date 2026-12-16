import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'external_web_content_preview.dart';

typedef _KycFailure = ({
  String message,
  VoidCallback onClose,
  VoidCallback onRetry,
});

enum ExchangeKycPhase { loading, failure, ready }

/// Native presentation for a host that supplies the verification body.
final class ExchangeKycPage extends StatelessWidget {
  final bool _loading;
  final Widget? _body;
  final _KycFailure? _failure;
  final String? hostContentLabel;
  final bool _includeDashboardShell;

  const ExchangeKycPage.loading({super.key})
    : _loading = true,
      _body = null,
      _failure = null,
      hostContentLabel = null,
      _includeDashboardShell = false;

  const ExchangeKycPage.failure({
    required String message,
    required VoidCallback onClose,
    required VoidCallback onRetry,
    super.key,
  }) : _loading = false,
       _body = null,
       hostContentLabel = null,
       _includeDashboardShell = false,
       _failure = (message: message, onClose: onClose, onRetry: onRetry);

  const ExchangeKycPage.ready({required Widget this._body, super.key})
    : _loading = false,
      _failure = null,
      hostContentLabel = null,
      _includeDashboardShell = false;

  const ExchangeKycPage.preview({
    required ExchangeKycPhase phase,
    required String message,
    required VoidCallback onClose,
    required VoidCallback onRetry,
    super.key,
  }) : _loading = phase == ExchangeKycPhase.loading,
       _body = null,
       _failure = phase == ExchangeKycPhase.failure
           ? (message: message, onClose: onClose, onRetry: onRetry)
           : null,
       hostContentLabel = phase == ExchangeKycPhase.ready ? message : null,
       _includeDashboardShell = true;

  @override
  Widget build(BuildContext context) {
    final hostContentLabel = this.hostContentLabel;
    final content = SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullFadingLinearProgress(trigger: _loading),
          Expanded(
            child: switch (_failure) {
              final failure? => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CloseButton(
                    onPressed: failure.onClose,
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(48),
                    ),
                  ),
                  BullInfoCard(
                    description: failure.message,
                    tagColor: context.bull.error,
                    bgColor: context.bull.errorContainer,
                    onTap: failure.onRetry,
                  ),
                ],
              ),
              null =>
                hostContentLabel == null
                    ? _body ?? const SizedBox.shrink()
                    : ExternalWebContentPreview(message: hostContentLabel),
            },
          ),
        ],
      ),
    );
    return _includeDashboardShell
        ? Scaffold(extendBodyBehindAppBar: true, body: content)
        : content;
  }
}
