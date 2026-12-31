import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show FocusScope, Form, FormState, WrapAlignment, WrapCrossAlignment;

import '../generated/l10n/exchange_localizations.dart';

final class ExchangeOrderAccountCaption extends StatelessWidget {
  final String account;

  const ExchangeOrderAccountCaption({required this.account, super.key});

  @override
  Widget build(BuildContext context) => Text(
    account,
    textAlign: TextAlign.center,
    style: context.bullType.caption.copyWith(color: context.bull.textMuted),
  );
}

final class ExchangeRecurringBuyCaption extends StatelessWidget {
  final String balance;
  final String? error;
  final Set<String> frequencies;
  final String? selected;
  final String Function(String) frequencyLabel;
  final ValueChanged<String> onFrequency;

  const ExchangeRecurringBuyCaption({
    required this.balance,
    this.error,
    required this.frequencies,
    this.selected,
    required this.frequencyLabel,
    required this.onFrequency,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExchangeAmountCaption(error: error, text: loc.dcaFromBalance(balance)),
        const Gap(BullSpacing.xl),
        BullSectionHeader(title: loc.exchangeHowOften),
        BullSegmented(
          items: frequencies,
          initialValue: selected,
          outlined: true,
          fitLabels: true,
          labelBuilder: frequencyLabel,
          onSelected: onFrequency,
        ),
      ],
    );
  }
}

/// The amount line under an exchange amount: what the amount can reach, then
/// Max when there is one (prototype `ex-buy`, `ex-withdraw`). An [error],
/// such as an amount over the balance, goes in red under it.
class ExchangeAmountCaption extends StatelessWidget {
  const ExchangeAmountCaption({
    super.key,
    this.text,
    this.maxLabel,
    this.onMax,
    this.error,
  });

  final String? text;
  final String? maxLabel;

  /// Null hides Max.
  final VoidCallback? onMax;

  /// Why the amount is refused, under the line.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    final line = text;
    final max = onMax;
    final label = maxLabel;
    final problem = error;
    final hasLine = line != null && line.isNotEmpty;
    final hasMax = max != null && label != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasLine || hasMax)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (hasLine) Text(line, style: style),
              if (hasMax) ...[
                if (hasLine) Text(' · ', style: style),
                BullInlineTextButton(
                  onPressed: max,
                  child: Text(
                    label.toUpperCase(),
                    style: style.copyWith(
                      fontWeight: FontWeight.w700,
                      color: context.bull.primary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        if (problem != null) ...[
          const Gap(BullSpacing.xs),
          Semantics(
            liveRegion: true,
            child: Text(
              problem,
              textAlign: TextAlign.center,
              style: style.copyWith(color: context.bull.error),
            ),
          ),
        ],
      ],
    );
  }
}

/// An exchange amount step (prototype `ex-buy`, `ex-sell`, `ex-withdraw`):
/// the amount in the middle of the screen, the choices that go with it as
/// rows at the bottom, then any notice and the one action.
class ExchangeAmountPage extends StatelessWidget {
  const ExchangeAmountPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.amount,
    required this.actionLabel,
    required this.onAction,
    this.caption,
    this.header,
    this.rows = const [],
    this.notices = const [],
    this.secondaryActions = const [],
    this.progress,
    this.form,
    this.actionLoading = false,
  });

  final String title;
  final VoidCallback onBack;

  /// The amount field, usually a `BullHeroAmountField`.
  final Widget amount;

  /// Under the amount, usually an [ExchangeAmountCaption].
  final Widget? caption;

  /// Above the amount, such as the recipient being paid.
  final Widget? header;

  /// The choices for the amount, such as Pay with and Send to, each a row.
  final List<Widget> rows;

  /// Problems and next steps, shown over the action.
  final List<Widget> notices;

  final String actionLabel;

  /// Null disables the action.
  final VoidCallback? onAction;

  /// The action is running, such as a check before the next step.
  final bool actionLoading;

  /// Further actions under the main one, such as Retry.
  final List<Widget> secondaryActions;

  /// A progress strip under the top bar.
  final Widget? progress;

  /// A form key wraps the page in a `Form`, for fields that validate.
  final GlobalKey<FormState>? form;

  @override
  Widget build(BuildContext context) {
    final strip = progress;
    final key = form;
    final page = BullScaffold(
      backgroundColor: context.bull.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: title, onBack: onBack),
            ?strip,
            Expanded(
              // Tapping outside the field closes the keyboard: the iOS number
              // pad has no key to do it.
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                // Dismissing the keyboard is not an action to announce.
                excludeFromSemantics: true,
                onTap: () => FocusScope.of(context).unfocus(),
                child: _body(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                0,
                BullSpacing.page,
                BullSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final notice in notices) ...[
                    notice,
                    const Gap(BullSpacing.sm),
                  ],
                  BullButton.primary(
                    label: actionLabel,
                    uppercase: true,
                    loading: actionLoading,
                    onPressed: onAction,
                  ),
                  for (final action in secondaryActions) ...[
                    const Gap(BullSpacing.xs),
                    action,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return key == null ? page : Form(key: key, child: page);
  }

  Widget _body(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    const padding = EdgeInsets.fromLTRB(
      BullSpacing.page,
      BullSpacing.xs,
      BullSpacing.page,
      BullSpacing.xs,
    );
    final top = header;
    final under = caption;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        reverse: keyboard,
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.maxHeight.isFinite
                ? constraints.maxHeight - padding.vertical
                : 0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              top ?? const SizedBox.shrink(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: BullSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    amount,
                    if (under != null) ...[const Gap(BullSpacing.xs), under],
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
