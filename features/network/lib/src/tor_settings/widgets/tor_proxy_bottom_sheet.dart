import 'package:bull_ui/bull_ui.dart';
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
  late bool _external = widget.external;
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
    return BullSheetContent(
      title: loc.torSettingsExternalProxyTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullPickerRow(
            label: loc.torSettingsEmbeddedTitle,
            selected: !_external,
            onPressed: () => setState(() => _external = false),
          ),
          BullPickerRow(
            label: 'Orbot',
            selected: _external,
            onPressed: () => setState(() => _external = true),
          ),
          BullListRow(
            title: loc.torSettingsProxyPort,
            subtitle: _port.toString(),
            onTap: _editPort,
          ),
          BullSectionHeader(
            title: loc.torSettingsHelp,
            actionLabel: loc.torSettingsLearnAboutOrbot,
            onAction: _learnAboutOrbot,
          ),
          Text(
            loc.torSettingsOrbotVpnNote,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(BullSpacing.md),
        ],
      ),
      footer: BullButton.primary(
        label: loc.torSettingsSaveButton,
        uppercase: true,
        onPressed: () => Navigator.pop(context, (_external, _port)),
      ),
    );
  }
}
