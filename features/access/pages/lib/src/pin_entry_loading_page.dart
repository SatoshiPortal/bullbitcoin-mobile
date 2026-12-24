import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Layout-matched shimmer shown briefly while PIN status resolves.
class PinEntryLoadingPage extends StatelessWidget {
  final String title;
  final VoidCallback onBack;

  const PinEntryLoadingPage({
    super.key,
    required this.title,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(onBack: onBack, title: title),
      ),
      body: const SafeArea(child: BullPinEntryShimmer()),
    );
  }
}
