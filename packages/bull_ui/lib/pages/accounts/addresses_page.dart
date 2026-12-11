import 'package:bull_ui/bull_ui.dart'
    show
        BullFadingLinearProgress,
        BullSegmented,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';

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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Semantics(header: true, child: Text(title)),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          trigger: loading,
          backgroundColor: context.bull.surface,
          foregroundColor: context.bull.primary,
        ),
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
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

  Widget _list(BuildContext context) {
    final error = errorMessage;
    if (itemCount == 0) {
      if (loading) return const SizedBox.shrink();
      if (error != null) return _error(context, error);
      return Center(
        child: Text(
          emptyMessage,
          style: context.bullType.body.copyWith(color: context.bull.onSurface),
          textAlign: TextAlign.center,
        ),
      );
    }
    return ListView.separated(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      separatorBuilder: (_, _) => const Gap(16),
      itemCount: itemCount + (error == null ? 0 : 1),
      itemBuilder: (context, index) => index == itemCount && error != null
          ? _error(context, error)
          : itemBuilder(context, index),
    );
  }

  Widget _error(BuildContext context, String message) => Center(
    child: Text(
      message,
      style: context.bullType.body.copyWith(color: context.bull.error),
      textAlign: TextAlign.center,
    ),
  );
}
