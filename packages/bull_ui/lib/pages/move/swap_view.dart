import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AppBar, BackButton, Form, FormState, PreferredSize, Scaffold, Size;

class SwapView extends StatelessWidget {
  static const _actionHeight = 52.0;
  static const _actionGap = 16.0;
  static const _actionsPadding = EdgeInsets.fromLTRB(16, 8, 16, 16);

  final String title;
  final String doneLabel;
  final bool loading;
  final VoidCallback? onBack;
  final GlobalKey<FormState>? formKey;
  final String description;
  final ({String label, bool value, ValueChanged<bool>? onChanged})
  transferMode;
  final Widget from;
  final Widget to;
  final Widget amount;
  final Widget balance;
  final Widget? consolidation;
  final Widget? error;
  final ({String label, bool value, ValueChanged<bool>? onChanged})? feeMode;
  final String continueLabel;
  final VoidCallback? onContinue;
  final ({String label, VoidCallback onPressed})? advanced;

  const SwapView({
    super.key,
    required this.title,
    required this.doneLabel,
    this.loading = false,
    this.onBack,
    this.formKey,
    required this.description,
    required this.transferMode,
    required this.from,
    required this.to,
    required this.amount,
    required this.balance,
    this.consolidation,
    this.error,
    this.feeMode,
    required this.continueLabel,
    this.onContinue,
    this.advanced,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: loading,
          backgroundColor: context.appColors.onPrimary,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: SafeArea(
      child: BullKeyboardActions(
        doneText: doneLabel,
        disableScroll: true,
        child: Form(
          key: formKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Keep the action pinned except where split-screen or the
              // keyboard leaves too little space for a separate form.
              final footerHeight =
                  _actionsPadding.vertical +
                  _actionHeight +
                  (advanced == null ? 0 : _actionHeight + _actionGap);
              final pinActions = constraints.maxHeight >= footerHeight * 2;
              final actions = _actions();
              return Column(
                crossAxisAlignment: .stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Column(
                              crossAxisAlignment: .start,
                              children: [
                                const Gap(12),
                                BullInfoCard(
                                  description: description,
                                  tagColor: context.appColors.inverseSurface,
                                  bgColor: context.appColors.inverseSurface
                                      .withValues(alpha: 0.1),
                                ),
                                const Gap(12),
                                _SwapToggle(
                                  label: transferMode.label,
                                  value: transferMode.value,
                                  onChanged: transferMode.onChanged,
                                ),
                                const Gap(12),
                                from,
                                to,
                                const Gap(12),
                                amount,
                                const Gap(12),
                                balance,
                                const Gap(12),
                                consolidation ?? const SizedBox.shrink(),
                                error ?? const SizedBox.shrink(),
                                if (feeMode case final feeMode?)
                                  Column(
                                    children: [
                                      const Gap(24),
                                      _SwapToggle(
                                        label: feeMode.label,
                                        value: feeMode.value,
                                        onChanged: feeMode.onChanged,
                                      ),
                                    ],
                                  )
                                else
                                  const SizedBox.shrink(),
                                const Gap(12),
                              ],
                            ),
                          ),
                          if (!pinActions) actions,
                        ],
                      ),
                    ),
                  ),
                  if (pinActions) actions,
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _actions() => Padding(
    padding: _actionsPadding,
    child: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        if (advanced case final advanced?) ...[
          BullSettingsEntryTile(
            label: advanced.label,
            onPressed: advanced.onPressed,
          ),
          const Gap(_actionGap),
        ],
        BullButton.primary(
          label: continueLabel,
          height: _actionHeight,
          onPressed: onContinue,
        ),
      ],
    ),
  );
}

class _SwapToggle extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SwapToggle({required this.label, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: .spaceBetween,
    children: [
      ExcludeSemantics(
        child: Text(
          label,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
      ),
      BullSwitch(value: value, semanticLabel: label, onChanged: onChanged),
    ],
  );
}
