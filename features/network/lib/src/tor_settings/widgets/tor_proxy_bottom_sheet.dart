import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../network_l10n.dart';
import 'tor_port_input_bottom_sheet.dart';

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
  }) => BullBottomSheet.show<(bool, int)>(
    context: context,
    child: TorProxyBottomSheet(external: external, port: port),
  );

  @override
  State<TorProxyBottomSheet> createState() => _TorProxyBottomSheetState();
}

final class _TorProxyBottomSheetState extends State<TorProxyBottomSheet> {
  late int _port = widget.port;

  Future<void> _editPort() async {
    final port = await TorPortInputBottomSheet.show(context, _port);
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
    final loc = context.loc;
    return TorProxySheet(
      title: loc.torSettingsExternalProxyTitle,
      embeddedLabel: loc.torSettingsEmbeddedTitle,
      externalLabel: 'Orbot',
      portTitle: loc.torSettingsProxyPort,
      portSubtitle: _port.toString(),
      onEditPort: _editPort,
      helpTitle: loc.torSettingsHelp,
      learnAboutOrbotLabel: loc.torSettingsLearnAboutOrbot,
      onLearnAboutOrbot: _learnAboutOrbot,
      orbotVpnNote: loc.torSettingsOrbotVpnNote,
      saveLabel: loc.torSettingsSaveButton,
      initialExternal: widget.external,
      onSave: (external) => Navigator.pop(context, (external, _port)),
    );
  }
}
