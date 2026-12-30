import 'package:bull_ui/bull_ui.dart';

/// One page of the journey: a top bar, the content and an optional footer.
///
/// A null [onBack] leaves the bar without a back button: a page that is busy
/// or that ends the journey.
class BackupPage extends StatelessWidget {
  final String title;
  final VoidCallback? onBack;
  final List<Widget> children;
  final Widget? footer;
  final bool loading;

  const BackupPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.children,
    this.footer,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    backgroundColor: context.bull.background,
    body: SafeArea(
      child: Column(
        children: [
          BullTopBar(title: title, onBack: onBack),
          BullFadingLinearProgress(trigger: loading),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(BullSpacing.md),
              children: children,
            ),
          ),
          if (footer case final action?)
            Padding(
              padding: const EdgeInsets.all(BullSpacing.md),
              child: SizedBox(width: double.infinity, child: action),
            ),
        ],
      ),
    ),
  );
}

/// Stacked footer buttons.
class BackupActions extends StatelessWidget {
  final List<Widget> children;

  const BackupActions(this.children, {super.key});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const Gap(BullSpacing.sm),
        children[i],
      ],
    ],
  );
}

class BackupSectionTitle extends StatelessWidget {
  final String title;

  const BackupSectionTitle(this.title, {super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: Text(
        title,
        style: context.bullType.label.copyWith(color: context.bull.textMuted),
      ),
    ),
  );
}

class BackupRowText extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool selected;

  const BackupRowText({
    super.key,
    required this.title,
    this.subtitle,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: context.bullType.body.copyWith(
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: context.bull.text,
        ),
      ),
      if (subtitle case final detail?)
        Text(
          detail,
          style: context.bullType.label.copyWith(
            color: context.bull.textMuted,
            fontWeight: FontWeight.w400,
          ),
        ),
    ],
  );
}

/// A row of a list. With [onTap] it is one choice of a mutually exclusive
/// group, exposed as selected or not; without it, plain information.
class BackupPickerRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  const BackupPickerRow({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.selected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final content = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(
        horizontal: BullSpacing.sm,
        vertical: BullSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: selected ? colors.surfaceContainerHighest : null,
        border: Border(
          top: BorderSide(color: colors.border),
          left: BorderSide(
            width: 4,
            color: selected ? colors.primary : colors.transparent,
          ),
        ),
      ),
      child: Row(
        children: [
          BullIcon(icon, color: colors.text),
          const Gap(BullSpacing.md),
          Expanded(
            child: BackupRowText(
              title: title,
              subtitle: subtitle,
              selected: selected,
            ),
          ),
          if (onTap != null) ...[
            const Gap(BullSpacing.sm),
            selected
                ? BullIcon(BullIcons.checkCircle, color: colors.primary)
                : Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(width: 2, color: colors.outline),
                    ),
                  ),
          ],
        ],
      ),
    );
    if (onTap case final select?) {
      return Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        onTap: select,
        label: [title, ?subtitle].join('\n'),
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: select,
            child: content,
          ),
        ),
      );
    }
    return content;
  }
}

/// A wallet of the draft: its name and kind, and a switch that a wallet which
/// cannot be backed up shows disabled with its [note].
class BackupSwitchRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? note;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String semanticLabel;

  const BackupSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    void toggle() => change?.call(!value);
    return Semantics(
      label: [semanticLabel, ?subtitle, ?note].join(', '),
      toggled: value,
      enabled: change != null,
      onTap: change == null ? null : toggle,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: change == null ? null : toggle,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.bull.border)),
            ),
            padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BackupRowText(title: title, subtitle: subtitle),
                      if (note case final reason?)
                        Padding(
                          padding: const EdgeInsets.only(top: BullSpacing.xxs),
                          child: Text(
                            reason,
                            style: context.bullType.label.copyWith(
                              color: context.bull.warning,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Gap(BullSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: IgnorePointer(
                      child: BullSwitch(value: value, onChanged: change),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A key and value pair, read as one sentence.
class BackupFact extends StatelessWidget {
  final String name;
  final String value;

  const BackupFact(this.name, this.value, {super.key});

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(top: BullSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              name,
              style: context.bullType.label.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: context.bullType.label.copyWith(
                color: context.bull.text,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Key and value card of the confirmation and management pages.
class BackupFactsCard extends StatelessWidget {
  final Widget? header;
  final List<BackupFact> facts;

  const BackupFactsCard({super.key, required this.facts, this.header});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(BullSpacing.md),
    decoration: BoxDecoration(
      color: context.bull.surface,
      border: Border.all(color: context.bull.border),
      borderRadius: BorderRadius.circular(context.bullShapes.card),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header case final top?) ...[top, const Gap(BullSpacing.sm)],
        ...facts,
      ],
    ),
  );
}

/// A centered outcome: an icon, a heading and a sentence. Without a [tint] it is
/// a success and the icon is on a green disc.
class BackupOutcome extends StatelessWidget {
  final IconData icon;
  final Color? tint;
  final String title;
  final String? text;
  final List<Widget> details;

  const BackupOutcome({
    super.key,
    required this.icon,
    required this.title,
    this.tint,
    this.text,
    this.details = const [],
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Gap(BullSpacing.xl),
      Center(
        child: switch (tint) {
          final tint? => BullIcon(icon, size: 64, color: tint),
          null => BullSuccessIcon(icon),
        },
      ),
      const Gap(BullSpacing.lg),
      Semantics(
        header: true,
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: context.bullType.title,
        ),
      ),
      if (text case final sentence?) ...[
        const Gap(BullSpacing.sm),
        Text(
          sentence,
          textAlign: TextAlign.center,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
      ],
      for (final detail in details) ...[const Gap(BullSpacing.sm), detail],
    ],
  );
}

class BackupInlineAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const BackupInlineAction({
    super.key,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: Text(
            label,
            style: context.bullType.label.copyWith(color: context.bull.primary),
          ),
        ),
      ),
    ),
  );
}
