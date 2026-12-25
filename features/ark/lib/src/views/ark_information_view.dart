import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

class ArkInformationView extends StatelessWidget {
  final ArkSnapshot snapshot;
  final ArkAccountConfig config;

  const ArkInformationView({
    super.key,
    required this.snapshot,
    required this.config,
  });

  @override
  Widget build(BuildContext context) {
    final info = snapshot.serverInfo;
    return ArkInformationPage(
      data: ArkInformationData(
        arkUrl: config.arkUrl,
        primaryEsploraUrl: config.primaryEsploraUrl,
        fallbackEsploraUrl: config.fallbackEsploraUrl,
        hasServerInfo: info != null,
        serverPublicKey: info?.publicKey,
        minimumBoardSats: info?.minimumBoard?.value,
        maximumVtxoSats: info?.maximumVtxo?.value,
        boardConfirmations: info?.boardConfirmations,
        vtxoLifetimeBlocks: info?.vtxoLifetimeBlocks,
        roundIntervalSeconds: info?.roundIntervalSeconds,
        renewalThresholdBlocks: config.renewalThresholdBlocks,
      ),
      onBack: () => Navigator.pop(context),
    );
  }
}
