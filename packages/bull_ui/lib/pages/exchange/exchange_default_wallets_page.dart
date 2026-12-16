import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeDefaultWalletsPage extends StatelessWidget {
  final String title;
  final Widget editor;
  final VoidCallback onBack;

  const ExchangeDefaultWalletsPage({
    required this.title,
    required this.editor,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bull.background,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: title, onBack: onBack),
      ),
      body: editor,
    );
  }
}

class ExchangeDefaultWalletsEditor extends StatelessWidget {
  final Widget bitcoin;
  final Widget lightning;
  final Widget liquid;
  final String? description;
  final EdgeInsetsGeometry padding;
  final Widget? footer;

  const ExchangeDefaultWalletsEditor({
    required this.bitcoin,
    required this.lightning,
    required this.liquid,
    this.description,
    this.padding = const EdgeInsets.all(16),
    this.footer,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (description case final description?) ...[
                BullText(
                  description,
                  style: context.bullType.body.copyWith(
                    color: context.bull.outline,
                  ),
                ),
                const SizedBox(height: 24),
              ],
              bitcoin,
              const SizedBox(height: 24),
              lightning,
              const SizedBox(height: 24),
              liquid,
              if (footer case final footer?) ...[
                const SizedBox(height: 24),
                footer,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

typedef ExchangeWalletAction = ({String label, VoidCallback? onPressed});

/// The presentation of a single destination, independent of address validation.
final class ExchangeWalletField extends StatelessWidget {
  final String label;
  final Widget destination;
  final ExchangeWalletAction? delete;
  final ExchangeWalletAction? cancel;
  final ExchangeWalletAction? save;
  final ExchangeWalletAction? checkAgain;
  final String? error;
  final bool saving;
  final bool checkingOutcome;

  const ExchangeWalletField({
    required this.label,
    required this.destination,
    this.delete,
    this.cancel,
    this.save,
    this.checkAgain,
    this.error,
    this.saving = false,
    this.checkingOutcome = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: BullText(
              label,
              style: context.bullType.body.copyWith(
                color: context.bull.onSurface,
              ),
            ),
          ),
          if (delete case final action?)
            BullButton.secondary(
              label: action.label,
              onPressed: action.onPressed,
              size: BullButtonSize.small,
              compact: true,
            ),
        ],
      ),
      const SizedBox(height: 8),
      destination,
      if (error case final message?) ...[
        const SizedBox(height: 8),
        BullText(
          message,
          style: context.bullType.caption.copyWith(color: context.bull.error),
        ),
      ],
      if ((cancel, save) case (final cancel?, final save?)) ...[
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: BullButton.secondary(
                label: cancel.label,
                onPressed: cancel.onPressed,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: BullButton.primary(
                label: save.label,
                onPressed: save.onPressed,
                loading: saving,
              ),
            ),
          ],
        ),
      ],
      if (checkingOutcome) ...[
        const SizedBox(height: 12),
        _walletProgress(context),
      ],
      if (checkAgain case final action?) ...[
        const SizedBox(height: 12),
        BullButton.secondary(label: action.label, onPressed: action.onPressed),
      ],
    ],
  );
}

final class ExchangeWalletsLoading extends StatelessWidget {
  const ExchangeWalletsLoading({super.key});

  @override
  Widget build(BuildContext context) =>
      Column(children: [_walletProgress(context), const Spacer()]);
}

final class ExchangeWalletsMessage extends StatelessWidget {
  final String text;
  final ExchangeWalletAction? action;

  const ExchangeWalletsMessage({required this.text, this.action, super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          BullText(
            text,
            style: context.bullType.body.copyWith(color: context.bull.error),
          ),
          if (action case final action?) ...[
            const SizedBox(height: 16),
            BullButton.secondary(
              label: action.label,
              onPressed: action.onPressed,
            ),
          ],
        ],
      ),
    ),
  );
}

Widget _walletProgress(BuildContext context) => LinearProgressIndicator(
  backgroundColor: context.bull.surface,
  color: context.bull.primary,
);
