import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef _KycFailure = ({
  String message,
  VoidCallback onClose,
  VoidCallback onRetry,
});

/// Native presentation for a host that supplies the verification body.
final class ExchangeKycView extends StatelessWidget {
  final bool _loading;
  final Widget? _body;
  final _KycFailure? _failure;

  const ExchangeKycView.loading({super.key})
    : _loading = true,
      _body = null,
      _failure = null;

  const ExchangeKycView.failure({
    required String message,
    required VoidCallback onClose,
    required VoidCallback onRetry,
    super.key,
  }) : _loading = false,
       _body = null,
       _failure = (message: message, onClose: onClose, onRetry: onRetry);

  const ExchangeKycView.ready({required Widget this._body, super.key})
    : _loading = false,
      _failure = null;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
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
              null => _body ?? const SizedBox.shrink(),
            },
          ),
        ],
      ),
    );
  }
}
