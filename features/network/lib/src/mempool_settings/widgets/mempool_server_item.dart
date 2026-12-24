import '../presentation/mempool_server_row.dart';

import '../../network_l10n.dart';
import '../presentation/mempool_server_encryption.dart';

import 'package:network_pages/network_pages.dart'
    show NetworkServerStatus, NetworkServerTile;
import 'package:material_ui/material_ui.dart';

class MempoolServerItem extends StatelessWidget {
  const MempoolServerItem({
    super.key,
    required this.row,
    this.isDefault = false,
    this.disabled = false,
    this.onDelete,
  });

  final MempoolServerRow row;
  final bool isDefault;
  final bool disabled;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final (status, label) = switch (row.status) {
      MempoolServerStatus.online => (
        NetworkServerStatus.online,
        context.loc.mempoolServerStatusOnline,
      ),
      MempoolServerStatus.offline => (
        NetworkServerStatus.offline,
        context.loc.mempoolServerStatusOffline,
      ),
      MempoolServerStatus.checking => (
        NetworkServerStatus.checking,
        context.loc.mempoolServerStatusChecking,
      ),
      MempoolServerStatus.unknown => (
        NetworkServerStatus.unknown,
        context.loc.mempoolServerStatusUnknown,
      ),
    };

    return NetworkServerTile(
      server: (
        title: row.server.url,
        status: status,
        statusLabel: label,
        badgeLabel: row.server.isEncrypted
            ? context.loc.serverEncrypted
            : context.loc.serverUnencrypted,
        encrypted: row.server.isEncrypted,
        originLabel: isDefault ? context.loc.networkServerDefault : null,
        showDragHandle: false,
        disabled: disabled,
        disabledLabel: context.loc.electrumServerNotUsed,
        onDelete: onDelete,
        deleteTooltip: context.loc.delete,
      ),
    );
  }
}
