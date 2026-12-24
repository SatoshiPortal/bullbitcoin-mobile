import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart'
    show NetworkServerStatus, NetworkServerTile;
import 'package:electrum/electrum.dart';

import '../../network_l10n.dart';
import '../presentation/electrum_server_view_model.dart';

class ServerListItem extends StatelessWidget {
  const ServerListItem({
    super.key,
    required this.server,
    this.isDraggable = false,
    this.isDefault = false,
    this.disabled = false,
    this.onDelete,
  });

  final ElectrumServerViewModel server;
  final bool isDraggable;
  final bool isDefault;
  final bool disabled;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final (status, label) = switch (server.status) {
      ElectrumServerStatus.online => (
        NetworkServerStatus.online,
        context.loc.electrumServerOnline,
      ),
      ElectrumServerStatus.offline => (
        NetworkServerStatus.offline,
        context.loc.electrumServerOffline,
      ),
      ElectrumServerStatus.unknown => (
        NetworkServerStatus.unknown,
        context.loc.statusCheckUnknown,
      ),
    };

    return NetworkServerTile(
      server: (
        title: server.displayName,
        status: status,
        statusLabel: label,
        badgeLabel: server.isEncrypted
            ? context.loc.serverEncrypted
            : context.loc.serverUnencrypted,
        encrypted: server.isEncrypted,
        originLabel: isDefault ? context.loc.networkServerDefault : null,
        showDragHandle: isDraggable,
        disabled: disabled,
        disabledLabel: context.loc.electrumServerNotUsed,
        onDelete: onDelete,
        deleteTooltip: context.loc.electrumDelete,
      ),
    );
  }
}
