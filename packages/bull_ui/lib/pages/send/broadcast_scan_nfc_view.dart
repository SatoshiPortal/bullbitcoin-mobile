import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// NFC scanning chrome. The caller supplies the scanner or its preview.
class BroadcastScanNfcView extends StatelessWidget {
  const BroadcastScanNfcView({
    super.key,
    required this.title,
    required this.onBack,
    required this.scanner,
  });

  final String title;
  final VoidCallback onBack;
  final Widget scanner;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(title: title, onBack: onBack),
    ),
    body: scanner,
  );
}
