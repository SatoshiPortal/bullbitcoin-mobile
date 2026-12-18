import 'package:gif/gif.dart';
import 'package:material_ui/material_ui.dart';

class NfcPollingAnimation extends StatelessWidget {
  const NfcPollingAnimation({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox.square(
      dimension: 250,
      child: Gif(
        image: const AssetImage(
          'assets/animations/nfc_poll.gif',
          package: 'bull_ui',
        ),
        autostart: Autostart.loop,
      ),
    ),
  );
}
