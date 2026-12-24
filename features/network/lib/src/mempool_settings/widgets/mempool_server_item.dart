import '../presentation/mempool_server_row.dart';

import '../presentation/mempool_server_encryption.dart';

import 'package:network_pages/network_pages.dart';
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
    final status = switch (row.status) {
      MempoolServerStatus.online => NetworkServerStatus.online,
      MempoolServerStatus.offline => NetworkServerStatus.offline,
      MempoolServerStatus.checking => NetworkServerStatus.checking,
      MempoolServerStatus.unknown => NetworkServerStatus.unknown,
    };

    return NetworkServerTile(
      server: (
        host: row.server.url,
        family: NetworkServerFamily.mempool,
        status: status,
        encrypted: row.server.isEncrypted,
        isDefault: isDefault,
        showDragHandle: false,
        disabled: disabled,
        onDelete: onDelete,
      ),
    );
  }
}
