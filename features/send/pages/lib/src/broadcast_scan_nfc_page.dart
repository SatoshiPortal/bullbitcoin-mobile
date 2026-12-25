import '../generated/l10n/send_localizations.dart' show SendLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// NFC scanning chrome. The caller supplies the scanner or its preview.
class BroadcastScanNfcPage extends StatelessWidget {
  const BroadcastScanNfcPage({
    super.key,
    required this.onBack,
    required this.scanner,
  });

  final VoidCallback onBack;
  final Widget scanner;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(
        title: SendLocalizations.of(context).broadcastSignedTxNfcTitle,
        onBack: onBack,
      ),
    ),
    body: scanner,
  );
}
