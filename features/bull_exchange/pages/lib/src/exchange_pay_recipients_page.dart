import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        AlwaysScrollableScrollPhysics,
        ListView,
        MaterialLocalizations,
        ScrollController;

import '../generated/l10n/exchange_localizations.dart';

enum ExchangeRecipientsStep { list, add, details }

final class ExchangePayRecipientsPage extends StatelessWidget {
  final ExchangeRecipientsStep step;
  final VoidCallback onBack;
  final VoidCallback? onSearch;
  final Widget progress;
  final List<Widget> notices;
  final Widget content;

  const ExchangePayRecipientsPage({
    this.step = ExchangeRecipientsStep.list,
    required this.onBack,
    this.onSearch,
    this.progress = const SizedBox.shrink(),
    this.notices = const [],
    required this.content,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullScaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullTopBar(
                title: switch (step) {
                  ExchangeRecipientsStep.list => loc.recipientsScreenTitle,
                  ExchangeRecipientsStep.add => loc.recipientsTabNew,
                  ExchangeRecipientsStep.details => loc.recipientsDetailTitle,
                },
                onBack: onBack,
                actionIcon: onSearch == null ? null : BullIcons.search,
                actionTooltip: onSearch == null
                    ? null
                    : MaterialLocalizations.of(context).searchFieldLabel,
                onAction: onSearch,
              ),
              progress,
              const Gap(BullSpacing.md),
              ...notices,
              Expanded(child: content),
            ],
          ),
        ),
      ),
    );
  }
}

final class ExchangeRecipientTile extends StatelessWidget {
  final String flag;
  final String name;
  final String details;
  final VoidCallback? onTap;
  final VoidCallback onDetails;

  const ExchangeRecipientTile({
    required this.flag,
    required this.name,
    required this.details,
    required this.onTap,
    required this.onDetails,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullListRow(
    leading: ExcludeSemantics(child: Text(flag, style: context.bullType.title)),
    title: name,
    subtitle: details,
    tapLabel: '$name\n$details',
    density: BullListRowDensity.tall,
    enabled: onTap != null,
    onTap: onTap,
    showChevron: false,
    trailing: BullFieldAction(
      icon: BullIcons.infoOutline,
      label: ExchangeLocalizations.of(context).recipientsShowDetails,
      onPressed: onDetails,
    ),
  );
}

/// The resolved body of the details step, shared by recipient pickers and Atlas.
final class ExchangeRecipientDetailsContent extends StatelessWidget {
  final String? name;
  final String? label;
  final String method;
  final List<({String label, String value})> accountFields;
  final String country;
  final VoidCallback? onUse;

  const ExchangeRecipientDetailsContent({
    super.key,
    required this.name,
    this.label,
    required this.method,
    required this.accountFields,
    required this.country,
    required this.onUse,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    final name = this.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (name != null) ...[
                  Text(name, style: context.bullType.pageTitle),
                  const Gap(BullSpacing.md),
                ],
                BullDetailsTable(
                  framed: false,
                  items: [
                    if (label case final value? when value.isNotEmpty)
                      BullDetailsTableItem(
                        label: loc.recipientsInfoLabel,
                        displayValue: value,
                      ),
                    BullDetailsTableItem(
                      label: loc.recipientsPayoutMethod,
                      displayValue: method,
                    ),
                    for (final field in accountFields)
                      if (field.value.isNotEmpty)
                        BullDetailsTableItem(
                          label: field.label,
                          displayWidget: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Flexible(
                                child: Text(
                                  field.value,
                                  textAlign: TextAlign.end,
                                  style: context.bullType.mono,
                                ),
                              ),
                              BullCopyAction(
                                label: loc.copyDialogButton,
                                onCopy: () => copyWithFeedback(
                                  context,
                                  field.value,
                                  loc.copiedToClipboard,
                                ),
                              ),
                            ],
                          ),
                        ),
                    if (name != null)
                      BullDetailsTableItem(
                        label: loc.recipientsFieldName,
                        displayValue: name,
                      ),
                    BullDetailsTableItem(
                      label: loc.recipientsCountry,
                      displayValue: country,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const Gap(BullSpacing.md),
        BullButton.primary(
          label: loc.recipientsContinue,
          uppercase: true,
          onPressed: onUse,
        ),
        const Gap(BullSpacing.md),
      ],
    );
  }
}

final class ExchangeAddRecipientButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const ExchangeAddRecipientButton({required this.onPressed, super.key});

  @override
  Widget build(BuildContext context) => BullButton.primary(
    label: ExchangeLocalizations.of(context).recipientsTabNew,
    iconData: BullIcons.add,
    iconFirst: true,
    uppercase: true,
    onPressed: onPressed,
  );
}

final class ExchangeRecipientsListLayout extends StatelessWidget {
  final List<Widget> above;
  final Widget list;
  final List<Widget> below;
  final VoidCallback? onNew;

  const ExchangeRecipientsListLayout({
    this.above = const [],
    required this.list,
    this.below = const [],
    required this.onNew,
    super.key,
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ...above,
      Expanded(child: list),
      ...below,
      ExchangeAddRecipientButton(onPressed: onNew),
      const Gap(16),
    ],
  );
}

final class ExchangeRecipientResults extends StatelessWidget {
  final int count;
  final bool firstPageLoading;
  final String? failure;
  final ScrollController? controller;
  final Widget Function(BuildContext, int) itemBuilder;

  const ExchangeRecipientResults({
    required this.count,
    this.firstPageLoading = false,
    this.failure,
    this.controller,
    required this.itemBuilder,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    const physics = AlwaysScrollableScrollPhysics();
    if (count > 0) {
      return ListView.builder(
        controller: controller,
        physics: physics,
        itemBuilder: itemBuilder,
        itemCount: count,
      );
    }
    final loc = ExchangeLocalizations.of(context);
    final problem = failure;
    return ListView(
      controller: controller,
      physics: physics,
      children: firstPageLoading
          ? const [
              BullShimmerBox(height: 112, padding: EdgeInsets.zero),
              BullShimmerBox(height: 112, padding: EdgeInsets.zero),
              BullShimmerBox(height: 112, padding: EdgeInsets.zero),
            ]
          : [
              const Gap(96),
              Text(
                problem ?? loc.recipientsListEmpty,
                textAlign: TextAlign.center,
                style: context.bullType.body.copyWith(
                  color: problem == null
                      ? context.bull.textMuted
                      : context.bull.error,
                ),
              ),
              if (problem != null) ...[
                const Gap(8),
                Text(
                  loc.recipientsListPullToRetry,
                  textAlign: TextAlign.center,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              ],
            ],
    );
  }
}
