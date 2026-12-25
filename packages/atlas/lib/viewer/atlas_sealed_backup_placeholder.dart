import 'package:bull_ui/bull_ui.dart' show BullMnemonicWordsShimmer;
import 'package:material_ui/material_ui.dart';

/// A synthetic visual stand-in that never reads or displays recovery words.
class AtlasSealedBackupPlaceholder extends StatelessWidget {
  const AtlasSealedBackupPlaceholder({super.key});

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: const ExcludeSemantics(child: BullMnemonicWordsShimmer()),
  );
}
