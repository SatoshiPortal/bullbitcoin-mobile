import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart';
import 'package:material_ui/material_ui.dart' show Builder;
import 'package:url_launcher/url_launcher.dart';

import '../../network_l10n.dart';

final class TorProxyBottomSheet extends StatefulWidget {
  final bool external;
  final int port;

  const TorProxyBottomSheet({
    super.key,
    required this.external,
    required this.port,
  });

  static Future<(bool, int)?> show(
    BuildContext context, {
    required bool external,
    required int port,
  }) => showTorSettingsSheet<(bool, int)>(
    context,
    TorProxyBottomSheet(external: external, port: port),
  );

  @override
  State<TorProxyBottomSheet> createState() => _TorProxyBottomSheetState();
}

final class _TorProxyBottomSheetState extends State<TorProxyBottomSheet> {
  late int _port = widget.port;

  Future<void> _editPort() async {
    final port = await showTorSettingsSheet<int>(
      context,
      Builder(
        builder: (context) => TorPortInputSheet(
          currentPort: _port,
          onSave: (port) => Navigator.pop(context, port),
        ),
      ),
    );
    if (mounted && port != null) setState(() => _port = port);
  }

  Future<void> _learnAboutOrbot() async {
    try {
      final launched = await launchUrl(
        Uri.https('orbot.app', '/'),
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
    } on Exception {
      // The OS can reject an external launch instead of returning false.
    }
    if (!mounted) return;
    BullSnackBar.show(context, message: context.loc.torSettingsOrbotLinkFailed);
  }

  @override
  Widget build(BuildContext context) {
    return TorProxySheet(
      port: _port,
      onEditPort: _editPort,
      onLearnAboutOrbot: _learnAboutOrbot,
      initialExternal: widget.external,
      onSave: (external) => Navigator.pop(context, (external, _port)),
    );
  }
}
