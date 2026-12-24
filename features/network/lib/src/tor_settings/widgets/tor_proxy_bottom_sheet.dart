import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart'
    show TorPortInputSheet, TorProxySheet, showTorSettingsSheet;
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
    final loc = context.loc;
    final port = await showTorSettingsSheet<int>(
      context,
      Builder(
        builder: (context) => TorPortInputSheet(
          currentPort: _port,
          copy: (
            title: loc.torSettingsProxyPort,
            number: loc.torSettingsPortNumber,
            hint: loc.torSettingsPortHint,
            helper: loc.torSettingsLocalProxyPortHelper,
            empty: loc.torSettingsPortValidationEmpty,
            invalid: loc.torSettingsPortValidationInvalid,
            range: loc.torSettingsPortValidationRange,
            done: loc.doneButton,
            save: loc.torSettingsSaveButton,
          ),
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
