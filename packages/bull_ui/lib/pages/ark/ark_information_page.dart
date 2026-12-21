import 'package:bull_ui/bull_ui.dart';

final class ArkInformationData {
  final List<ArkInformationSectionData> sections;

  const ArkInformationData({required this.sections});
}

final class ArkInformationCopy {
  final String arkInfo;
  final String backgroundNotice;
  final String copyLabel;
  final String copied;

  const ArkInformationCopy({
    required this.arkInfo,
    required this.backgroundNotice,
    required this.copyLabel,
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
                  BullSpacing.page,
                  BullSpacing.zero,
                  BullSpacing.page,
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
                            if (row.copyValue case final value?)
                              BullDetailsTableItem(
                                label: row.label,
                                displayWidget: BullTextLink(
                                  text: row.displayValue,
                                  textAlign: TextAlign.end,
                                  semanticsLabel:
                                      '${row.label}: ${row.displayValue}',
                                  copyValue: value,
                                  copiedMessage: copy.copied,
                                  onLongPressHint: copy.copyLabel,
                                  onTap: () => BullIdentifierSheet.show(
                                    context,
                                    title: row.label,
                                    value: value,
                                    copyLabel: copy.copyLabel,
                                    copiedMessage: copy.copied,
                                  ),
                                ),
                              )
                            else
                              BullDetailsTableItem(
                                label: row.label,
                                displayValue: row.displayValue,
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
    padding: const EdgeInsets.only(top: BullSpacing.md, bottom: BullSpacing.xs),
    child: BullSectionHeader(title: title),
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
      BullDetailsTable(framed: false, items: items),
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
