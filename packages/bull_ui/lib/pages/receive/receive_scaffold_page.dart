import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Shared receive header, progress and body layout.
class ReceiveScaffoldPage extends StatelessWidget {
  const ReceiveScaffoldPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.loading,
    required this.networkSelection,
    required this.child,
  });

  final String title;
  final VoidCallback onBack;
  final bool loading;
  final Widget networkSelection;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: () => FocusScope.of(context).unfocus(),
    excludeFromSemantics: true,
    behavior: HitTestBehavior.translucent,
    child: Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: ReceiveTopBar(title: title, onBack: onBack),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: BullFadingLinearProgress(
            trigger: loading,
            backgroundColor: context.bull.onPrimary,
            foregroundColor: context.bull.primary,
          ),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          networkSelection,
          Expanded(child: child),
        ],
      ),
    ),
  );
}

/// Keep the kit's icon size but give the receive header 48 dp targets.
class ReceiveTopBar extends StatelessWidget {
  const ReceiveTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.onClose,
  });

  final String title;
  final VoidCallback? onBack;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(fixedSize: const Size.square(48)),
    ),
    child: BullTopBar(title: title, onBack: onBack, onAction: onClose),
  );
}

/// Network labels and the selected network are resolved by the caller.
class ReceiveNetworkPage extends StatelessWidget {
  const ReceiveNetworkPage({
    super.key,
    required this.labels,
    required this.selectedLabel,
    required this.onSelected,
  });

  final Set<String> labels;
  final String selectedLabel;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: BullSegmented(
        items: labels,
        initialValue: selectedLabel,
        onSelected: onSelected,
        height: 48,
      ),
    );
  }
}
