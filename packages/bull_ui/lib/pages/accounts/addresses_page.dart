import 'package:bull_ui/bull_ui.dart'
    show
        BullFadingLinearProgress,
        BullScaffold,
        BullSegmented,
        BullShimmerLine,
        BullSpacing,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';

import '../settings/settings_list_page.dart' show SettingsPageBar;

class AddressesPage extends StatelessWidget {
  const AddressesPage({
    super.key,
    required this.title,
    required this.receiveLabel,
    required this.changeLabel,
    required this.selectedTab,
    required this.onTabSelected,
    required this.emptyMessage,
    required this.loading,
    required this.scrollController,
    required this.itemCount,
    required this.itemBuilder,
    this.errorMessage,
  });

  final String title;
  final String receiveLabel;
  final String changeLabel;
  final String selectedTab;
  final ValueChanged<String> onTabSelected;
  final String emptyMessage;
  final bool loading;
  final ScrollController scrollController;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullScaffold(
      appBar: SettingsPageBar(
        title: title,
        onBack: () => Navigator.maybePop(context),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullFadingLinearProgress(
              trigger: loading && itemCount > 0,
              height: 3,
              backgroundColor: colors.surface,
              foregroundColor: colors.primary,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.sm,
                BullSpacing.page,
                BullSpacing.md,
              ),
              child: BullSegmented(
                items: {receiveLabel, changeLabel},
                initialValue: selectedTab,
                onSelected: onTabSelected,
                height: kMinInteractiveDimension,
              ),
            ),
            Expanded(child: _list(context)),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final colors = context.bull;
    final error = errorMessage;
    if (itemCount == 0) {
      if (loading) return const _AddressesSkeleton();
      if (error != null) return _error(context, error);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: Text(
            emptyMessage,
            style: context.bullType.body.copyWith(color: colors.textMuted),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.separated(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        0,
        BullSpacing.page,
        BullSpacing.xl,
      ),
      separatorBuilder: (_, _) =>
          Divider(height: 1, thickness: 1, color: colors.border),
      itemCount: itemCount + (error == null ? 0 : 1),
      itemBuilder: (context, index) => index == itemCount && error != null
          ? _error(context, error)
          : itemBuilder(context, index),
    );
  }

  Widget _error(BuildContext context, String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(BullSpacing.page),
      child: Text(
        message,
        style: context.bullType.body.copyWith(color: context.bull.error),
        textAlign: TextAlign.center,
      ),
    ),
  );
}

class _AddressesSkeleton extends StatelessWidget {
  const _AddressesSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
      itemCount: 6,
      separatorBuilder: (_, _) =>
          Divider(height: 1, thickness: 1, color: colors.border),
      itemBuilder: (_, _) => const Padding(
        padding: EdgeInsets.symmetric(vertical: BullSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                BullShimmerLine(width: 110, height: 12),
                BullShimmerLine(width: 72, height: 14),
              ],
            ),
            Gap(BullSpacing.xs),
            BullShimmerLine(width: 240, height: 16),
          ],
        ),
      ),
    );
  }
}
