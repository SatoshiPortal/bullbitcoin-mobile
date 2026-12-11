import 'package:bull_ui/bull_ui.dart';

final class ArkInformationData {
  final List<ArkInformationSectionData> sections;

  const ArkInformationData({required this.sections});
}

final class ArkInformationCopy {
  final String arkInfo;
  final String backgroundNotice;
  final String copied;

  const ArkInformationCopy({
    required this.arkInfo,
    required this.backgroundNotice,
    required this.copied,
  });
}

class ArkInformationPage extends StatelessWidget {
  final ArkInformationData data;
  final ArkInformationCopy copy;
  final VoidCallback onBack;

  const ArkInformationPage({
    super.key,
    required this.data,
    required this.copy,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: copy.arkInfo, onBack: () => onBack()),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.md,
                  BullSpacing.zero,
                  BullSpacing.md,
                  BullSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final section in data.sections)
                      _Section(
                        title: section.title,
                        footer: section.footer,
                        items: [
                          for (final row in section.rows)
                            BullDetailsTableItem(
                              label: row.label,
                              displayValue: row.displayValue,
                              copyValue: row.copyValue,
                              copiedMessage: copy.copied,
                            ),
                        ],
                      ),
                    const Gap(BullSpacing.md),
                    BullText(
                      copy.backgroundNotice,
                      role: BullTextRole.caption,
                      color: context.bull.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class ArkInformationRowData {
  final String label;
  final String displayValue;
  final String? copyValue;

  const ArkInformationRowData({
    required this.label,
    required this.displayValue,
    this.copyValue,
  });
}

final class ArkInformationSectionData {
  final String title;
  final List<ArkInformationRowData> rows;
  final String? footer;

  const ArkInformationSectionData({
    required this.title,
    required this.rows,
    this.footer,
  });
}

class _SectionTitle extends StatelessWidget {
  final String title;

  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      BullSpacing.md,
      BullSpacing.md,
      BullSpacing.md,
      BullSpacing.xs,
    ),
    child: Semantics(
      header: true,
      child: BullText(
        title.toUpperCase(),
        role: BullTextRole.label,
        color: context.bull.textMuted,
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> items;
  final String? footer;

  const _Section({required this.title, required this.items, this.footer});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SectionTitle(title),
      BullDetailsTable(items: items),
      if (footer case final text?)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.md,
            BullSpacing.xs,
            BullSpacing.md,
            BullSpacing.zero,
          ),
          child: BullText(
            text,
            role: BullTextRole.caption,
            color: context.bull.textMuted,
          ),
        ),
    ],
  );
}
